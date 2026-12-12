# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>

#!/bin/sh
# unit-tests.sh — run every translator's unit suite (make check) and
# summarize.  Run from the repo root of the 5 translators, on Linux
# (host) or inside the Hurd VM.
#
#   cd GNU-AI
#   sh GNU-AI-SOFTWARE/benchmarks/unit-tests.sh [dir ...]
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
DIRS=${*:-"data-base-translator httpfs-translator neuron-translator orchestrator-translator inference-translator"}

total=0; pass=0; fail=0
for d in $DIRS; do
    [ -d "$ROOT/$d" ] || continue
    (cd "$ROOT/$d" && make -C src >/dev/null 2>&1 && make -C tests >/dev/null 2>&1)
    out=$(cd "$ROOT/$d" && timeout 280 make check 2>&1)
    t=$(printf '%s\n' "$out" | sed -n 's/^# TOTAL: *//p')
    p=$(printf '%s\n' "$out" | sed -n 's/^# PASS: *//p')
    f=$(printf '%s\n' "$out" | sed -n 's/^# FAIL: *//p')
    t=${t:-0}; p=${p:-0}; f=${f:-0}
    total=$((total + t)); pass=$((pass + p)); fail=$((fail + f))
    printf '%-28s %s/%s PASS (%s FAIL)\n' "$d" "$p" "$t" "$f"
done
echo "----------------------------------------"
printf 'TOTAL: %d/%d PASS, %d FAIL\n' "$pass" "$total" "$fail"
[ "$fail" -eq 0 ]
