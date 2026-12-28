# Tests — Counting Entropy Attacker (team offensive-team)

Agent source: `.opencode/agents/offensive-team/counting-entropy-attacker.md`

## Test cases

1. **Entropy analysis**: weak source detected (chi-square test)
2. **Countermeasure**: entropy per bit > 0.99 after fix

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
