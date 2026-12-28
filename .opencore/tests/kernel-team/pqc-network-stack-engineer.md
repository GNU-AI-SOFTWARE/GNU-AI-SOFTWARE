# Tests — Pqc Network Stack Engineer (team kernel-team)

Agent source: `.opencode/agents/kernel-team/pqc-network-stack-engineer.md`

## Test cases

1. **PQC network stack**: Kyber/Dilithium handshake under 100 clients
2. **Packet replay**: no throughput regression vs classic stack

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
