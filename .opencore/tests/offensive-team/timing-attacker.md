# Tests — Timing Attacker (team offensive-team)

Agent source: `.opencode/agents/offensive-team/timing-attacker.md`

## Test cases

1. **Timing attack**: measured response time variance (n=10000)
2. **Countermeasure**: constant time (stddev < threshold)

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
