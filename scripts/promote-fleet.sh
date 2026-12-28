#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# promote-fleet.sh — phase 8.3: progressive fleet promotion, node by
# node, each step traced in /db.
#
# For each node:
#   1. deploy-canary.sh runs on the node (verified release, node
#      checks, bench gate) — a rejected node stops the rollout;
#   2. the canary tree is installed over the node (previous VERSION
#      saved as .previous-version);
#   3. the step is recorded in /db ingest_jobs
#      (release://repo/vX.Y.Z, status fleet:<node>:ok).
# When every node is at the new version, a final fleet-promoted row is
# written with the elapsed time (acceptance: 100 % in < 1 h).
#
# Usage:
#   promote-fleet.sh --repo R --version V --dir PUB --nodes "n1 n2 n3" \
#       [--db gnuai] [--max-seconds 3600]
#
# Exit codes: 0 = fleet promoted, 4 = rollout stopped (node rejected or
# timeout), 1 = usage error.
set -u
REPO=""; VERSION=""; DIR=""; NODES=""; DB=gnuai; MAX_S=3600
while [ $# -gt 0 ]; do
    case "$1" in
        --repo) REPO=$2; shift 2 ;;
        --version) VERSION=$2; shift 2 ;;
        --dir) DIR=$2; shift 2 ;;
        --nodes) NODES=$2; shift 2 ;;
        --db) DB=$2; shift 2 ;;
        --max-seconds) MAX_S=$2; shift 2 ;;
        *) echo "promote-fleet: bad arg $1" >&2; exit 1 ;;
    esac
done
[ -n "$REPO" ] && [ -n "$DIR" ] && [ -n "$NODES" ] || {
    echo "usage: promote-fleet.sh --repo R [--version V] --dir D --nodes \"n1 n2 ...\" [--db D] [--max-seconds S]" >&2; exit 1; }
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
DEPLOY="$SCRIPT_DIR/deploy-canary.sh"


sq() {  # SQL-quote a string literal
    printf '%s' "$1" | sed "s/'/''/g"
}
say() { echo "# $*" >&2; }
record() {  # record <status>
    _u=$(sq "release://$REPO/v$RELVER"); _s=$(sq "$1")
    psql -d "$DB" -tA -c "insert into ingest_jobs (source_url, status, records_added) values ('$_u', '$_s', 0)" >/dev/null 2>&1
}
RELVER=${VERSION:-}
T0=$(date +%s)

# private scratch dir for the per-node canary log (not a fixed
# world-readable /tmp path)
WORK=$(mktemp -d /tmp/gnuai-fleet.XXXXXX) || exit 1
trap 'rm -rf "$WORK"' EXIT
chmod 700 "$WORK"

DONE=0; TOTAL=0
for node in $NODES; do
    TOTAL=$((TOTAL + 1))
    [ -d "$node" ] || { say "node $node missing"; record "fleet:$node:missing"; exit 4; }
    say "node $node: canary deploy"
    if ! sh "$DEPLOY" --repo "$REPO" ${VERSION:+--version "$VERSION"} \
            --dir "$DIR" --node "$node" --db "$DB" >"$WORK/fleet-canary-$TOTAL.log" 2>&1; then
        say "node $node: canary REJECTED, rollout stopped"
        record "fleet:$node:canary-failed"
        echo "{\"repo\": \"$REPO\", \"version\": \"$RELVER\", \"verdict\": \"fleet-stopped\", \"node\": \"$node\", \"done\": $DONE, \"total\": $TOTAL}"
        exit 4
    fi
    # install: canary tree over the node, keep the previous VERSION
    STAGE="$node/.canary/$REPO-v$RELVER"
    [ -f "$node/VERSION" ] && cp "$node/VERSION" "$node/.previous-version"
    cp -r "$STAGE"/. "$node"/ || { record "fleet:$node:install-failed"; exit 4; }
    DONE=$((DONE + 1))
    record "fleet:$node:ok"
    ELAPSED=$(( $(date +%s) - T0 ))
    [ $ELAPSED -gt $MAX_S ] && { say "timeout ${ELAPSED}s > ${MAX_S}s"; record "fleet-timeout"; exit 4; }
    say "node $node: installed v$RELVER ($DONE/$TOTAL, ${ELAPSED}s)"
done

ELAPSED=$(( $(date +%s) - T0 ))
record "fleet-promoted:${ELAPSED}s"
say "fleet 100% at v$RELVER in ${ELAPSED}s (< ${MAX_S}s)"
echo "{\"repo\": \"$REPO\", \"version\": \"$RELVER\", \"verdict\": \"fleet-promoted\", \"nodes\": $DONE, \"elapsed_s\": $ELAPSED}"
exit 0
