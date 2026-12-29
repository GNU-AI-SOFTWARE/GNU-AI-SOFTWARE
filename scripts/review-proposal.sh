#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# review-proposal.sh — phase 8.5: HUMAN review gate for fix proposals.
#
#   review-proposal.sh --id N --approve --reviewer NAME [--db gnuai]
#   review-proposal.sh --id N --reject  --reviewer NAME [--db gnuai]
#
# Only a human reviewer can move a proposal out of 'proposed'.
# merge-proposal.sh refuses anything not approved.
set -u
sq() { printf '%s' "$1" | sed "s/'/''/g"; }
ID=""; ACTION=""; REVIEWER=""; DB=gnuai
while [ $# -gt 0 ]; do
    case "$1" in
        --id) ID=$2; shift 2 ;;
        --approve) ACTION=approved; shift ;;
        --reject) ACTION=rejected; shift ;;
        --reviewer) REVIEWER=$2; shift 2 ;;
        --db) DB=$2; shift 2 ;;
        *) echo "review: bad arg $1" >&2; exit 1 ;;
    esac
done
[ -n "$ID" ] && [ -n "$ACTION" ] && [ -n "$REVIEWER" ] || {
    echo "usage: review-proposal.sh --id N --approve|--reject --reviewer NAME [--db D]" >&2; exit 1; }
# $ID is interpolated into the SQL below (where id = ...): numeric-only,
# so no SQL injection through --id.
case $ID in ''|*[!0-9]*) echo "review: bad --id '$ID' (numeric only)" >&2; exit 1 ;; esac
_a=$(sq "$ACTION"); _r=$(sq "$REVIEWER"); _i=$ID
R=$(psql -d "$DB" -tA -c "update fix_proposals set status = '$_a', reviewer = '$_r', reviewed_at = now() where id = $_i and status = 'proposed' returning id" 2>/dev/null)
[ -n "$R" ] || { echo "review: proposal $ID not in 'proposed' state (already reviewed?)" >&2; exit 4; }
echo "{\"id\": $ID, \"status\": \"$ACTION\", \"reviewer\": \"$REVIEWER\"}"
exit 0
