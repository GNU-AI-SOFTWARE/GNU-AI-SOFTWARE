# Tests — Tee Enclave Architect (team offensive-team)

Agent source: `.opencode/agents/offensive-team/tee-enclave-architect.md`

## Test cases

1. **Enclave**: seal/unseal round-trip OK
2. **Isolation**: code outside the enclave cannot read enclave memory (intrusion test)

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
