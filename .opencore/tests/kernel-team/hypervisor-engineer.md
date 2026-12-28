# Tests — Hypervisor Engineer (team kernel-team)

Agent source: `.opencode/agents/kernel-team/hypervisor-engineer.md`

## Test cases

1. **Nested VM**: 4 concurrent guests, no host memory leak
2. **EPT/NPT**: address translation test under load

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
