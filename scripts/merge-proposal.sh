#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# merge-proposal.sh — phase 8.5: merge a fix proposal.
#
# HARD GATES (phase 8.5 acceptance: no merge without human review +
# green tests):
#   1. the proposal must be status 'approved' with a reviewer set
#      (review-proposal.sh) — 'proposed' or 'rejected' are refused;
#   2. the target repo's test suite (--check-cmd, default "make check")
#      must be green AFTER applying the patch on a scratch copy.
# Only then is the patch applied for real and the row marked 'merged'.
#
# Usage:
#   merge-proposal.sh --id N --repo-dir /path/to/repo [--db gnuai] \
#       [--check-cmd "make check"]
#
# Exit codes: 0 = merged, 4 = refused (not approved / tests red), 1 = error.
set -u
ID=""; REPODIR=""; DB=gnuai; CHECK_CMD="make check"
while [ $# -gt 0 ]; do
    case "$1" in
        --id) ID=$2; shift 2 ;;
        --repo-dir) REPODIR=$2; shift 2 ;;
        --db) DB=$2; shift 2 ;;
        --check-cmd) CHECK_CMD=$2; shift 2 ;;
        *) echo "merge: bad arg $1" >&2; exit 1 ;;
    esac
done
[ -n "$ID" ] && [ -n "$REPODIR" ] || {
    echo "usage: merge-proposal.sh --id N --repo-dir DIR [--db D] [--check-cmd C]" >&2; exit 1; }
# $ID is interpolated UNQUOTED into the SQL below (where id = $ID):
# numeric-only, so no SQL injection through --id.
case $ID in ''|*[!0-9]*) echo "merge: bad --id '$ID' (numeric only)" >&2; exit 1 ;; esac

say() { echo "# $*" >&2; }
ST=$(psql -d "$DB" -tA -c "select status || '|' || coalesce(reviewer,'') || '|' || patch_path from fix_proposals where id = $ID" 2>/dev/null)
[ -n "$ST" ] || { say "proposal $ID not found"; exit 1; }
STATUS=${ST%%|*}; REST=${ST#*|}; REVIEWER=${REST%%|*}; PATCH=${REST#*|}

# gate 1: human review
if [ "$STATUS" != "approved" ] || [ -z "$REVIEWER" ]; then
    say "REFUSED: proposal $ID is '$STATUS' (reviewer='$REVIEWER') — human approval required"
    exit 4
fi
[ -f "$PATCH" ] || { say "patch file missing: $PATCH"; exit 1; }

# gate 2: green tests on a scratch copy with the patch applied
SCRATCH=$(mktemp -d /tmp/merge-scratch-XXXXXX)
# check log inside the private scratch dir (not a fixed world-readable
# /tmp path); removed with $SCRATCH on exit
CHECK_LOG="$SCRATCH/merge-check.log"
trap 'rm -rf "$SCRATCH"' EXIT
cp -r "$REPODIR"/. "$SCRATCH"/
if ! (cd "$SCRATCH" && git apply --check "$PATCH" 2>/dev/null); then
    say "REFUSED: patch does not apply cleanly on $REPODIR"
    exit 4
fi
(cd "$SCRATCH" && git apply "$PATCH") || { say "patch apply failed"; exit 1; }
if (cd "$SCRATCH" && sh -c "$CHECK_CMD") >"$CHECK_LOG" 2>&1; then
    say "tests green on scratch copy"
else
    say "REFUSED: tests red after patch (see $CHECK_LOG)"
    exit 4
fi

# both gates passed: apply for real and mark merged
(cd "$REPODIR" && git apply "$PATCH") || { say "real apply failed"; exit 1; }
psql -d "$DB" -tA -c "update fix_proposals set status = 'merged' where id = $ID" >/dev/null 2>&1
say "proposal $ID merged (reviewer=$REVIEWER)"
echo "{\"id\": $ID, \"status\": \"merged\", \"reviewer\": \"$REVIEWER\"}"
exit 0
