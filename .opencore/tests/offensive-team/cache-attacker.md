# Tests — Cache Attacker (team offensive-team)

Agent source: `.opencode/agents/offensive-team/cache-attacker.md`

## Test cases

1. **Flush+Reload attack**: measured success rate, countermeasure tested
2. **Test**: the side channel leaks < 1 bit/access after mitigation

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
