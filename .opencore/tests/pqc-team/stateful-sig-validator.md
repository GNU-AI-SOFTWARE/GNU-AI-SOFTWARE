# Tests — Stateful Sig Validator (team pqc-team)

Agent source: `.opencode/agents/pqc-team/stateful-sig-validator.md`

## Test cases

1. **Stateful signatures (XMSS/LMS)**: non-repudiation and state test
2. **State exhaustion**: clean refusal after N signatures

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
