# Tests — Reviewer Engineer (team kernel-team)

Agent source: `.opencode/agents/kernel-team/reviewer-engineer.md`

## Test cases

1. **Code review**: each PR has a signed checklist (readability, C23, -Werror)
2. **Audit**: no secrets/credentials in recent commits

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
