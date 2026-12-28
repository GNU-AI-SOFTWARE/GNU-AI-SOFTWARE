# Tests — Bsp Engineer (team kernel-team)

Agent source: `.opencode/agents/kernel-team/bsp-engineer.md`

## Test cases

1. **QEMU boot x86_64 + i686**: kernel boots in < 30 s
2. **PCI/ACPI**: device enumeration (lspci in the VM)

## Success criteria

- All cases pass in CI (exit 0).
- No warnings at compile time (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Reproducible results (fixed seed for randomized tests).

## Associated load test

See `.opencore/loadtest/` — "many users" scenario (30+ concurrent users
on `launch_inference.py` + concurrent `/db` writes).
