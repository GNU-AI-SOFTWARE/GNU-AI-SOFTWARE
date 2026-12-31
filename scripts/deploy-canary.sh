#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# deploy-canary.sh — phase 8.2: deploy a VERIFIED release on ONE node
# and play the node test suite on it (make check + fuzz + security),
# then compare a fixed benchmark against the current deployment.
#
#   1. the release must pass ingest verification (checksum + signature)
#      — ingest-release.py refuses unverified artifacts;
#   2. the artifact is unpacked into a staging dir on the node;
#   3. the node test suite runs IN the unpacked tree: --check-cmd
#      (default "make check"), plus tests/fuzz.sh and any
#      test_security.sh present — 0 crash required;
#   4. a fixed benchmark runs in the baseline (current) tree and in the
#      canary tree — a regression > 20 % rejects the canary;
#   5. the verdict is recorded in /db ingest_jobs
#      (release://repo/vX.Y.Z, status canary-ok | canary-failed:...).
#
# Usage:
#   deploy-canary.sh --repo neuron-translator --version 0.1.2 \
#       --dir /srv/releases --node /root/GNU-AI/neuron-translator
#   ... --check-cmd "make check" --bench-cmd "sh tests/bench.sh"
#
# Exit codes: 0 = canary-ok, 4 = rejected (verification/check/bench),
# 1 = usage error.
set -u
#
# ---------------------------------------------------------------------
#  DEVELOPER NOTE (Delannoy style)
# ---------------------------------------------------------------------
#  Role of this script : deploy a release on ONE node as a canary :
#  1. verified ingest (sha256 + signature) ;
#  2. re-hash of the artifact just before the tar (anti-TOCTOU: the file
#     may have been swapped between the verification and the extraction) ;
#  3. unpack into <node>/.canary/... ;
#  4. canary test suite (make check + fuzz + security), 0 crash ;
#  5. promote/rollback decision logged in /db.
# ---------------------------------------------------------------------
set -u
REPO=""; VERSION=""; DIR=""; NODE=""; DB=gnuai; RELVER=""
CHECK_CMD="make check"; BENCH_CMD=""
while [ $# -gt 0 ]; do
    case "$1" in
        --repo) REPO=$2; shift 2 ;;
        --version) VERSION=$2; shift 2 ;;
        --dir) DIR=$2; shift 2 ;;
        --node) NODE=$2; shift 2 ;;
        --db) DB=$2; shift 2 ;;
        --check-cmd) CHECK_CMD=$2; shift 2 ;;
        --bench-cmd) BENCH_CMD=$2; shift 2 ;;
        *) echo "deploy-canary: bad arg $1" >&2; exit 1 ;;
    esac
done
[ -n "$REPO" ] && [ -n "$DIR" ] && [ -n "$NODE" ] || {
    echo "usage: deploy-canary.sh --repo R [--version V] --dir D --node N [--db D] [--check-cmd C] [--bench-cmd B]" >&2; exit 1; }
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
INGEST="$SCRIPT_DIR/../../inference-translator/scripts/ingest-release.py"
[ -f "$INGEST" ] || INGEST=$(dirname "$SCRIPT_DIR")/inference-translator/scripts/ingest-release.py

# Private scratch dir (0700) for the ingest/check logs instead of fixed
# world-readable /tmp paths; removed on exit.
WORK=$(mktemp -d /tmp/gnuai-canary.XXXXXX) || exit 1
trap 'rm -rf "$WORK"' EXIT
chmod 700 "$WORK"
INGEST_LOG="$WORK/canary-ingest.log"
CHECK_LOG="$WORK/canary-check.log"


sq() {  # SQL-quote a string literal
    printf '%s' "$1" | sed "s/'/''/g"
}
say() { echo "# $*" >&2; }
record() {  # record <status>
    _u=$(sq "release://$REPO/v$RELVER"); _s=$(sq "$1")
    psql -d "$DB" -tA -c "insert into ingest_jobs (source_url, status, records_added) values ('$_u', '$_s', 0)" >/dev/null 2>&1
}

# 1. verified ingestion first (checksum + signature)
# unsigned LOCAL TEST FIXTURES only: explicit env opt-in, forwarded
# as the auditable --allow-unsigned flag (ingest-release.py itself has
# no env bypass anymore)
ALLOW=""
[ "${INGEST_ALLOW_UNSIGNED:-0}" = "1" ] && ALLOW="--allow-unsigned"
ING=$(python3 "$INGEST" $ALLOW --dir "$DIR" --repo "$REPO" ${VERSION:+--version "$VERSION"} --db "$DB" 2>"$INGEST_LOG")
IRC=$?
RELVER=$(echo "$ING" | sed -n 's/.*"version": "\([^"]*\)".*/\1/p')
[ -n "$RELVER" ] || RELVER=${VERSION:-unknown}
if [ $IRC -ne 0 ]; then
    say "deploy-canary: release not verified (ingest rc=$IRC)"
    record 'canary-failed:unverified'
    exit 4
fi
ART=$(ls "$DIR/$REPO-v$RELVER.tar.gz" 2>/dev/null | head -1)
[ -n "$ART" ] || { say "artifact missing"; record 'canary-failed:no-artifact'; exit 4; }
say "release $REPO v$RELVER verified (sha256 ok)"

# RELVER and REPO are interpolated into the staging path below (which is
# rm -rf'ed): reject anything outside [A-Za-z0-9._-] and any ".." so a
# hostile version string cannot traverse out of <node>/.canary/.
case $RELVER in
    ''|*..*|*[!A-Za-z0-9._-]*) say "deploy-canary: bad version '$RELVER'"; record 'canary-failed:bad-version'; exit 1 ;;
esac
case $REPO in
    ''|*..*|*[!A-Za-z0-9._-]*) say "deploy-canary: bad repo '$REPO'"; record 'canary-failed:bad-repo'; exit 1 ;;
esac

# anti-TOCTOU: the ingest verified the hash earlier; re-hash the exact
# file we are about to unpack and refuse if it changed since
EXPECT=$(printf '%s' "$ING" | sed -n 's/.*"sha256": "\([0-9a-f]*\)".*/\1/p')
ACTUAL=$(sha256sum "$ART" 2>/dev/null | awk '{print $1}')
if [ -z "$EXPECT" ] || [ "$ACTUAL" != "$EXPECT" ]; then
    say "artifact changed since verification ($ACTUAL != $EXPECT)"
    record 'canary-failed:artifact-changed'
    exit 4
fi

# 2. unpack into the node staging dir
STAGE="$NODE/.canary/$REPO-v$RELVER"
rm -rf "$STAGE"; mkdir -p "$STAGE"
tar -xzf "$ART" -C "$STAGE" --strip-components=1 || { record 'canary-failed:unpack'; exit 4; }
say "unpacked into $STAGE"

# 3. node test suite in the canary tree: 0 crash required
CRASH=0
say "check: $CHECK_CMD"
( cd "$STAGE" && sh -c "$CHECK_CMD" ) >"$CHECK_LOG" 2>&1
CRC=$?
grep -qiE 'segmentation fault|core dumped|SIGSEGV' "$CHECK_LOG" && CRASH=1
[ $CRC -ne 0 ] && CRASH=1
if [ -f "$STAGE/tests/fuzz.sh" ]; then
    say "fuzz: tests/fuzz.sh"
    ( cd "$STAGE/tests" && sh fuzz.sh ) >>"$CHECK_LOG" 2>&1 || CRASH=1
    grep -qiE 'segmentation fault|core dumped|SIGSEGV' "$CHECK_LOG" && CRASH=1
fi
if [ -f "$STAGE/tests/test_security.sh" ]; then
    say "security: tests/test_security.sh"
    ( cd "$STAGE/tests" && sh test_security.sh ) >>"$CHECK_LOG" 2>&1 || CRASH=1
fi
if [ $CRASH -ne 0 ]; then
    say "canary REJECTED: check failed or crash (see $CHECK_LOG)"
    record 'canary-failed:check'
    echo "{\"repo\": \"$REPO\", \"version\": \"$RELVER\", \"verdict\": \"rejected\", \"reason\": \"check\"}"
    exit 4
fi
say "checks green (0 crash)"

# 4. benchmark: baseline (current node tree) vs canary
if [ -z "$BENCH_CMD" ]; then
    BENCH_CMD='i=0; while [ $i -lt 2000 ]; do i=$((i+1)); done'
fi
bench() {  # bench <dir> -> seconds (float), via date (dash has no time)
    ( cd "$1" && t0=$(date +%s%N) && sh -c "$BENCH_CMD" && t1=$(date +%s%N)         && awk -v a="$t0" -v b="$t1" 'BEGIN { printf "%.6f", (b - a) / 1e9 }' )
}
# min of 3 runs each: robust to scheduler noise (esp. under QEMU)
T_OLD=$(bench "$NODE"); for _ in 1 2; do
    t=$(bench "$NODE"); T_OLD=$(awk -v a="$T_OLD" -v b="$t" 'BEGIN { print (b < a) ? b : a }')
done
T_NEW=$(bench "$STAGE"); for _ in 1 2; do
    t=$(bench "$STAGE"); T_NEW=$(awk -v a="$T_NEW" -v b="$t" 'BEGIN { print (b < a) ? b : a }')
done
say "bench: baseline=${T_OLD}s canary=${T_NEW}s"
REJ=$(awk -v a="$T_OLD" -v b="$T_NEW" 'BEGIN { if (a <= 0) a = 0.0001; r = (b - a) / a; print (r > 0.20) ? 1 : 0 }')
if [ "$REJ" = "1" ]; then
    say "canary REJECTED: bench regression > 20% (${T_OLD}s -> ${T_NEW}s)"
    record 'canary-failed:bench'
    echo "{\"repo\": \"$REPO\", \"version\": \"$RELVER\", \"verdict\": \"rejected\", \"reason\": \"bench\", \"baseline_s\": $T_OLD, \"canary_s\": $T_NEW}"
    exit 4
fi
record 'canary-ok'
say "canary OK: $REPO v$RELVER"
echo "{\"repo\": \"$REPO\", \"version\": \"$RELVER\", \"verdict\": \"canary-ok\", \"baseline_s\": $T_OLD, \"canary_s\": $T_NEW}"
exit 0
