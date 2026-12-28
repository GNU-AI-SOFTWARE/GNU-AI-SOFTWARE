<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# Benchmarks and load tests — GNU AI (0.1.2)

Harness in `GNU-AI-SOFTWARE/benchmarks/` :

| Script | Role | Where to run it |
|---|---|---|
| `unit-tests.sh` | `make check` of the 5 translators + total | Linux host **or** Hurd VM |
| `neuron-microbench.c` | dense vs sparse 10^12 forward latency, `.nn` size | Linux host (gcc build, see file comment) |
| `loadtest-hurd.sh` | full-stack load: latency 1→32 instances, throughput 20×32 runs, 5 conversations 4×32 | **inside the Hurd VM**, /db + /llm1..32 + /orchestrate mounted |

## Reference results (2026-11-30, release 0.1.2)

### Unit tests
- Linux host: **26/26 PASS** (db 4/4, httpfs 8/8, neuron 3/3, orchestrator 5/5, inference 6/6).
- Hurd VM: **23/23 PASS, 0 FAIL** (httpfs 5/5, 3 conditional tests not counted).
- C cores (neuron, orchestrator, db-contract) replayed under **ASan+UBSan**: 0 reports.

### Neuron micro-benchmark (Linux host, -O2)
- dense forward 10,20,5: **0.5 µs/pass**
- sparse forward 1000,1000000,1000000: **40.5 ms/pass**, 1 001 002 000 000 logical parameters, `.nn` v3 = 32 781 370 B

### Load under Hurd (QEMU VM 2 vCPU / 2 GiB, 32 /llm)
- run latency: **0.51 s** constant from 1 to 32 instances
- throughput: 20 runs × 32 instances → 20/20 OK, **117.6 runs/min**
- 5 conversations (4 rounds × 32): 5/5 OK in 8.0 s
- transcripts archived in `/db` (`conversation://`, `autolearn://`)

## Replay
```sh
cd GNU-AI
sh GNU-AI-SOFTWARE/benchmarks/unit-tests.sh            # host or VM
# neuron micro-bench :
cd neuron-translator && gcc -std=c23 -D_GNU_SOURCE -O2 -I include \
  -o /tmp/nb ../GNU-AI-SOFTWARE/benchmarks/neuron-microbench.c \
  src/neuron.c src/commands.c -lm && /tmp/nb
# load (inside the VM, stack mounted) :
sh /root/src/GNU-AI-SOFTWARE/benchmarks/loadtest-hurd.sh
```
