# Tests — Constant Time Validator (team pqc-team)

Agent source: `.opencode/agents/pqc-team/constant-time-validator.md`

## Test cases

1. **Constant-time validation**: no branch depending on the secret (dudect/ct-grind)
2. **All PQC algorithms pass validation**:

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
