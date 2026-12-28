# Tests — Chaos Engineer (team verification-team)

Agent source: `.opencode/agents/verification-team/chaos-engineer.md`

## Test cases

1. **Chaos**: randomly kill 30% of processes/VMs, system recovers
2. **Resilience test**: MTTR < 5 min after injected failure

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
