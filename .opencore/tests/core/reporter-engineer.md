# Tests — Reporter Engineer (team core)

Agent source: `.opencode/agents/reporter-engineer.md`

## Test cases

1. **Report**: up-to-date changelog, complete compliance matrix
2. **Traceability**: each requirement linked to a test or a vulnerability

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
