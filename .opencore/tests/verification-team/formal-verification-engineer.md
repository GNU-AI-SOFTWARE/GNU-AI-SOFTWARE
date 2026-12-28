# Tests — Formal Verification Engineer (team verification-team)

Agent source: `.opencode/agents/verification-team/formal-verification-engineer.md`

## Test cases

1. **Verification**: requirement->test matrix covering 100% of requirements
2. **Coverage report**: no critical path left untested

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
