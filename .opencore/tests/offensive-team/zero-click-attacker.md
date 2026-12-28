# Tests — Zero Click Attacker (team offensive-team)

Agent source: `.opencode/agents/offensive-team/zero-click-attacker.md`

## Test cases

1. **Zero-click**: PoC without user interaction, patched afterwards
2. **Attack surface**: audit of incoming network vectors

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
