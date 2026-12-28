# Test and CI review — verification-team

Date: 2026-12-20
Scope: `tests/`, `ci/` and `.github/workflows` directories of each repository under `/home/claire/GNU-AI/`, plus `.opencore/tests/` and `.opencore/loadtest/` of `GNU-AI-SOFTWARE`.

Criteria evaluated: nominal/error coverage, load tests, idempotence, reproducibility, CI presence.

## Matrix repo → tests found → gaps

| Repo | Tests found | CI found | Gaps |
|---|---|---|---|
| `agent-translator` | 1 nominal shell test (`test_agent.sh`, orchestrator stub) | none (no `.github/`, no `ci/`) | G1 no GitHub CI; G2 single test, no error cases; G3 no fuzzing; G4 no load test; G5 no idempotence test; G6 no e2e |
| `data-base-translator` | 10 tests (`make check`): C contract, C curate, CLI, protocol, PG, security (injection/malformed), curate e2e, tenant isolation, encryption, metrics | `ci/guest-hurd.sh` + `guest-serial.sh`; `.github/workflows/hurd.yml` (real QEMU Hurd) | G7 no load test (concurrency/parallel writes); G8 partial idempotence (only the duplicate checksum is tested) |
| `GNU-AI-SOFTWARE` | `.opencore/tests/` = 30 agent markdown sheets (definitions, **non-executable**); `.opencore/loadtest/loadtest-multi-users.sh` (30 users + 20 concurrent /db writes, results 2026-12-20) | `.github/workflows/check.yml` (build + `make check` only) | G9 the `.opencore/tests` sheets are not automated tests run in CI; G10 the load scenario is not wired into a CI workflow |
| `httpfs-translator` | 8 C binaries (url, json, html, csv, full_stream, range, ranged_reads, helpers) + scripts (smoke, api, api_node, api_e2e, cli, security_api) | `ci/guest-hurd.sh`, `guest-serial.sh`; `.github/workflows/hurd.yml` | G11 no fuzzing of parsers (json/html/csv); G12 no load test |
| `inference-translator` | 19 tests (`make check`): C contract/fs/client, CLI, posix, train/eval/promote/release + e2e, canary, fleet, rollback, proposals, security, dc_cli | `.github/workflows/check.yml` + `hurd-vm.yml` (Hurd VM) | G13 no load test |
| `neuron-translator` | 4 C binaries (model, regressions, slice, llm) + 3 fuzz drivers (`fuzz_nn`, `fuzz_cmd`, `fuzz_llm`, fixed seed, ITERS=300/soak 100000) + `test_cli.sh` | none (no `.github/`, no `ci/`) | G14 no GitHub CI; G15 no load test (the soak fuzz is not a functional load test) |
| `orchestrator-translator` | 17 tests (`make check`): C contract/engine/shard, fuzz_orc, CLI, orchestrate, PG, agent + e2e, scriptable, security, shard big/llm, multinode, queue, autoscale, canary, autolearn | `ci/guest-hurd.sh`, `guest-serial.sh`; `.github/workflows/hurd.yml` | G16 no load test |
| `hurd` | no `tests/`, `ci/`, `.github/` directory found | none | G17 total absence of tests and CI in this repository |
| `mistral-vm-debian-hurd` | no `tests/`, `ci/`, `.github/` directory (guest scripts + `hurd_vm.py` only) | none | G18 total absence of automated VM driver tests and CI |

## Evaluation by criterion

- **Nominal/error coverage**: good in `data-base-translator` (test_security: SQL injection, malformed JSON, deep nesting 5000, binary garbage), `httpfs-translator` (parsers + security_api), `inference-translator` (19 tests), `orchestrator-translator` (17 tests). Weak in `agent-translator` (1 nominal test only).
- **Load tests**: a single scenario exists (`GNU-AI-SOFTWARE/.opencore/loadtest/`, 30 users / 20 concurrent writes, run manually on 2026-12-20); no load test in the 7 translators nor in `hurd` / `mistral-vm-debian-hurd`, and none is integrated into a CI.
- **Idempotence**: tested only via the duplicate checksum (`data-base-translator`) and the `replay` command (`orchestrator-translator`); no test of full re-execution of a suite or a replayed deployment.
- **Reproducibility**: good — fixed seeds in the fuzzers (`random.seed(20261130)`), deterministic home-made harness, pinned Hurd images (`debian-hurd-amd64-20260314.img`, fixed-key CI cache).
- **CI**: Hurd QEMU workflows present for `data-base-translator`, `httpfs-translator`, `orchestrator-translator`, `inference-translator` (+ `check.yml` for the latter and `GNU-AI-SOFTWARE`); absent for `agent-translator`, `neuron-translator`, `hurd`, `mistral-vm-debian-hurd`.

## Summary

18 gaps total (G1–G18). Priorities: missing CI for `agent-translator` and `neuron-translator` (G1, G14), load tests missing from the translators and not wired into CI (G4, G7, G10, G12–G13, G15–G16), fuzzing missing from httpfs parsers (G11), total absence of tests for `hurd` and `mistral-vm-debian-hurd` (G17, G18).
