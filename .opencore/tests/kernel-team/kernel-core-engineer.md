# Tests — Kernel Core Engineer (team kernel-team)

Agent source: `.opencode/agents/kernel-team/kernel-core-engineer.md`

## Test cases

1. **Scheduler**: no starvation under 1000 concurrent threads
2. **New syscall**: unit test + I/O regression test
3. **IPC**: contention test (1000 producers/1000 consumers)

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
