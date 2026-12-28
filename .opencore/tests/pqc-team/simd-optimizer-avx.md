# Tests — Simd Optimizer Avx (team pqc-team)

Agent source: `.opencode/agents/pqc-team/simd-optimizer-avx.md`

## Test cases

1. **SIMD**: measured speedup (AVX2/AVX-512/NEON) vs scalar (speedup > 4x)
2. **Correctness**: SIMD results == scalar (bit-exact) on 1M vectors

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
