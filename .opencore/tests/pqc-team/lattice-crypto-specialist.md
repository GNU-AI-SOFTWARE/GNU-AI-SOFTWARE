# Tests — Lattice Crypto Specialist (team pqc-team)

Agent source: `.opencode/agents/pqc-team/lattice-crypto-specialist.md`

## Test cases

1. **Lattice**: known-answer tests (NIST) Kyber/Dilithium/Falcon
2. **Sizes**: keys/signatures conform to spec (exact bytes)

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
