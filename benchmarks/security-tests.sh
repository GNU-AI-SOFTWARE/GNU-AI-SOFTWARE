#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# security-tests.sh — project-wide security/robustness pass.
# Runs, for each translator, the dedicated hostile-input test plus the
# mutation fuzzers, and reports a summary.  Any crash (signal) or any
# malformed answer fails the run.
#
#   benchmarks/security-tests.sh [--asan]
#
# --asan rebuilds the C drivers with -fsanitize=address,undefined in a
# scratch copy and runs the security tests against those binaries
# (slower; catches memory errors the normal build misses).
#
# Environment: GNU_AI_DIR (default ~/GNU-AI).

set -u

ASAN=0
[ "${1:-}" = "--asan" ] && ASAN=1

ROOT=${GNU_AI_DIR:-$HOME/GNU-AI}
FAIL=0

say() { printf '%s\n' "$*"; }
fail() { say "security: FAIL: $*"; FAIL=1; }

run() { # run <label> <cmd...>
    label=$1; shift
    if "$@" >/tmp/security-last.log 2>&1; then
        say "  OK   $label"
    else
        rc=$?
        if [ "$rc" -eq 77 ]; then
            say "  SKIP $label (prerequisite missing)"
        elif [ "$rc" -ge 128 ]; then
            fail "$label: CRASH (rc=$rc)"
        else
            fail "$label (rc=$rc)"; sed 's/^/       /' /tmp/security-last.log | tail -5
        fi
    fi
}

for repo in neuron-translator data-base-translator orchestrator-translator httpfs-translator inference-translator; do
    [ -d "$ROOT/$repo" ] || continue
    say "== $repo"
    # build src + the check_PROGRAMS (fuzz drivers) without running the suite
    (cd "$ROOT/$repo" && make -C src >/dev/null 2>&1 && make -C tests check TESTS= >/dev/null 2>&1)
    case $repo in
        neuron-translator)
            run "fuzz (mutation, hostile seeds)" env ITERS=300 sh "$ROOT/$repo/tests/fuzz.sh" ;;
        data-base-translator)
            run "test_security.sh (protocol injection)" sh "$ROOT/$repo/tests/test_security.sh" ;;
        orchestrator-translator)
            run "test_security.sh (command injection)" sh "$ROOT/$repo/tests/test_security.sh"
            run "fuzz.sh (JSON commands + agent)" sh "$ROOT/$repo/tests/fuzz.sh" ;;
        httpfs-translator)
            run "test_security_api.sh (HTTP hostility)" sh "$ROOT/$repo/tests/test_security_api.sh" ;;
        inference-translator)
            run "test_security.sh (trainer injection)" sh "$ROOT/$repo/tests/test_security.sh" ;;
    esac
done

if [ "$ASAN" = 1 ]; then
    say "== ASan/UBSan pass (orchestrator + httpfs api-core)"
    TMPD=$(mktemp -d /tmp/gnuai-asan-XXXXXX)
    (cd "$ROOT/orchestrator-translator/src" && \
     gcc -DHAVE_CONFIG_H -I. -I.. -I../src -std=c23 -g -O0 \
         -fsanitize=address,undefined -o "$TMPD/orc-asan" \
         scanner.c descriptor.c parse.c responses.c neuron.c instio.c \
         storage.c storage_db.c scheduler.c aggregator.c orchestrate.c \
         agent.c sha256.c tokenize.c main.c -lpthread -lm) \
        || fail "asan build orchestrator"
    run "orchestrator test_security (ASan)" sh "$ROOT/orchestrator-translator/tests/test_security.sh" "$TMPD/orc-asan"
    (cd "$ROOT/httpfs-translator/src" && \
     gcc -DHAVE_CONFIG_H -I. -I.. -I../src -std=c23 -g -O0 \
         -fsanitize=address,undefined -o "$TMPD/api-asan" \
         gnuai-api.c api-core.c) \
        || fail "asan build gnuai-api"
    run "gnuai-api hostile HTTP (ASan)" sh "$ROOT/httpfs-translator/tests/test_security_api.sh" "$TMPD/api-asan"
    rm -rf "$TMPD"
fi

if [ "$FAIL" = 0 ]; then
    say "security-tests: ALL OK"
    exit 0
fi
exit 1
