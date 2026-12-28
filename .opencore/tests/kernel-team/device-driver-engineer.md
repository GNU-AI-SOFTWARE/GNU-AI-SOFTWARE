# Tests — Device Driver Engineer (team kernel-team)

Agent source: `.opencode/agents/kernel-team/device-driver-engineer.md`

## Test cases

1. **Driver**: mock test of EIO error paths
2. **Trivfs**: io_seek/io_stat conform to the POSIX contract
3. **Test under QEMU (hurd-vm)**: mount, read, write, unmount

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
