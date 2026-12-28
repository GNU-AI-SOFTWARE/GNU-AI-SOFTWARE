# Tests — Memory Allocator Engineer (team kernel-team)

Agent source: `.opencode/agents/kernel-team/memory-allocator-engineer.md`

## Test cases

1. **Allocator**: leak test (valgrind/ASan) on 1M alloc/free
2. **Fragmentation**: benchmark before/after random frees
3. **ckd_***: arithmetic overflow tests (static_assert + runtime)

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
