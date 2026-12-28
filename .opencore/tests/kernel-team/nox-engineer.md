# Tests — Nox Engineer (team kernel-team)

Agent source: `.opencode/agents/kernel-team/nox-engineer.md`

## Test cases

1. **Nox**: nox binary integration test (build -Werror, run under Hurd)
2. **Host<->guest communication**: latency < 1 ms locally

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
