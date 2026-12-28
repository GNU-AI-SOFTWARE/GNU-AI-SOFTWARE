# Tests — Hardware Accelerator Engineer (team pqc-team)

Agent source: `.opencode/agents/pqc-team/hardware-accelerator-engineer.md`

## Test cases

1. **Accelerator**: HW/SW co-simulation test, measured throughput vs target
2. **Regression**: benchmark before/after each commit

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
