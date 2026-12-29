#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rollback-fleet.sh — phase 8.4: automatic fleet rollback on incident.
#
# Watches /db incidents (detected_at > --since).  On a triggering
# incident (crash | timeout | restart | regression | error |
# canary-rollback), every node of the fleet is restored to its
# previous version (.previous-version saved by promote-fleet.sh at
# install time), each step is traced in /db
# (rollback:<node>:ok, final fleet-rolled-back:<elapsed>s), and the
# whole rollback must complete in under --max-seconds (default 60).
# The run queue (phase 4.2) keeps accepting work during the rollback:
# no service hole.
#
# Modes: --once (single check, default for tests) or --watch
# (poll every --interval seconds until an incident is handled).
#
# Usage:
#   rollback-fleet.sh --repo R --version V --nodes "n1 n2 n3" \
#       --since $(date +%s) [--once|--watch] [--db gnuai]
#
# Exit codes: 0 = stable (no incident) or rolled back in time,
# 4 = rollback needed but exceeded the time budget, 1 = usage error.
set -u
REPO=""; VERSION=""; NODES=""; DB=gnuai; SINCE=0; MAX_S=60; INTERVAL=5
WATCH=0
while [ $# -gt 0 ]; do
    case "$1" in
        --repo) REPO=$2; shift 2 ;;
        --version) VERSION=$2; shift 2 ;;
        --nodes) NODES=$2; shift 2 ;;
        --db) DB=$2; shift 2 ;;
        --since) SINCE=$2; shift 2 ;;
        --max-seconds) MAX_S=$2; shift 2 ;;
        --interval) INTERVAL=$2; shift 2 ;;
        --watch) WATCH=1; shift ;;
        --once) WATCH=0; shift ;;
        *) echo "rollback-fleet: bad arg $1" >&2; exit 1 ;;
    esac
done
[ -n "$REPO" ] && [ -n "$NODES" ] || {
    echo "usage: rollback-fleet.sh --repo R [--version V] --nodes \"n1 ...\" --since EPOCH [--once|--watch] [--db D]" >&2; exit 1; }
# SINCE is interpolated UNQUOTED into SQL (to_timestamp($SINCE)) and the
# other numbers into shell arithmetic: numeric-only, no injection.
case $SINCE in ''|*[!0-9]*) echo "rollback-fleet: bad --since '$SINCE' (epoch, numeric only)" >&2; exit 1 ;; esac
case $MAX_S in ''|*[!0-9]*) echo "rollback-fleet: bad --max-seconds '$MAX_S' (numeric only)" >&2; exit 1 ;; esac
case $INTERVAL in ''|*[!0-9]*) echo "rollback-fleet: bad --interval '$INTERVAL' (numeric only)" >&2; exit 1 ;; esac


sq() {  # SQL-quote a string literal
    printf '%s' "$1" | sed "s/'/''/g"
}
say() { echo "# $*" >&2; }
record() {
    _u=$(sq "release://$REPO/v${VERSION:-unknown}"); _s=$(sq "$1")
    psql -d "$DB" -tA -c "insert into ingest_jobs (source_url, status, records_added) values ('$_u', '$_s', 0)" >/dev/null 2>&1
}
TRIGGERS='crash|timeout|restart|regression|error|canary-rollback'

find_incident() {  # prints the first triggering kind since $SINCE, or empty
    psql -d "$DB" -tA -c \
        "select kind from incidents where detected_at > to_timestamp($SINCE) and kind ~ '^($TRIGGERS)' order by id limit 1" 2>/dev/null
}

do_rollback() {  # $1 = triggering kind
    T0=$(date +%s)
    say "incident '$1' since $SINCE -> rolling back $NODES to previous version"
    for node in $NODES; do
        if [ -f "$node/.previous-version" ]; then
            cp "$node/.previous-version" "$node/VERSION"
            record "rollback:$node:ok"
            say "node $node restored to $(cat "$node/VERSION")"
        else
            record "rollback:$node:no-previous"
            say "node $node: no .previous-version, left as-is"
        fi
    done
    ELAPSED=$(( $(date +%s) - T0 ))
    record "fleet-rolled-back:${ELAPSED}s"
    if [ $ELAPSED -gt $MAX_S ]; then
        say "rollback took ${ELAPSED}s > ${MAX_S}s"
        echo "{\"repo\": \"$REPO\", \"verdict\": \"rollback-late\", \"elapsed_s\": $ELAPSED}"
        exit 4
    fi
    say "fleet rolled back in ${ELAPSED}s (< ${MAX_S}s)"
    echo "{\"repo\": \"$REPO\", \"verdict\": \"rolled-back\", \"trigger\": \"$1\", \"elapsed_s\": $ELAPSED}"
    exit 0
}

if [ "$WATCH" = "1" ]; then
    while :; do
        K=$(find_incident)
        [ -n "$K" ] && do_rollback "$K"
        sleep "$INTERVAL"
    done
else
    K=$(find_incident)
    if [ -z "$K" ]; then
        echo "{\"repo\": \"$REPO\", \"verdict\": \"stable\"}"
        exit 0
    fi
    do_rollback "$K"
fi
