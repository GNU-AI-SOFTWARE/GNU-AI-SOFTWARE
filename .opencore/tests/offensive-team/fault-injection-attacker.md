# Tests — Fault Injection Attacker (team offensive-team)

Agent source: `.opencode/agents/offensive-team/fault-injection-attacker.md`

## Test cases

1. **Fault injection**: 10000 bit-flip campaigns, reproducible crashes
2. **Robustness**: the system withstands N injected faults without corruption

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
