# Tests — Side Channel Mitigator (team offensive-team)

Agent source: `.opencode/agents/offensive-team/side-channel-mitigator.md`

## Test cases

1. **Mitigation**: side channel brought below background noise (SNR < 1)
2. **Test**: constant-time validation (ct-verif) on all sensitive paths

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
