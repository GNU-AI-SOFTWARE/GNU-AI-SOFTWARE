# Tests — Libc Free Refactorer (team pqc-team)

Agent source: `.opencode/agents/pqc-team/libc-free-refactorer.md`

## Test cases

1. **Libc-free**: freestanding build OK, direct syscalls tested
2. **Test**: static binary with no libc dependency (empty ldd)

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
