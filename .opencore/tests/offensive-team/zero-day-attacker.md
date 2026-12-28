# Tests — Zero Day Attacker (team offensive-team)

Agent source: `.opencode/agents/offensive-team/zero-day-attacker.md`

## Test cases

1. **Zero-day**: documented and fixed exploit chain
2. **Internal bug bounty**: each 0-day has an internal CVE-like ID + fix

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
