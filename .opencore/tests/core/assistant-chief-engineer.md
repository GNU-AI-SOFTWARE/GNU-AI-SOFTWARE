# Tests — Assistant Chief Engineer (team core)

Agent source: `.opencode/agents/assistant-chief-engineer.md`

## Test cases

1. **Architecture**: up-to-date ADR for each major decision
2. **Cross-team review**: inter-team consistency checked every sprint

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
