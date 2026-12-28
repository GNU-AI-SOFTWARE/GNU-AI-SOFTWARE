# Tests — Secure Boot Engineer (team offensive-team)

Agent source: `.opencode/agents/offensive-team/secure-boot-engineer.md`

## Test cases

1. **Secure boot**: verified trust chain (invalid signature = refusal)
2. **Test**: boot with tampered signature fails cleanly

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
