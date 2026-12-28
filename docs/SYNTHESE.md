<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# GNU AI — summary (2026-12-08, version 0.1.2, phases 7 + 8 delivered + host e2e tests)

A stack of GNU/Hurd translators running a sigmoid “LLM” :
an orchestrator dispatches tasks to neurons mounted at
`/llmN`, persists everything in PostgreSQL via `/db`, and improves
itself in a loop. Everything is tested on a Debian GNU/Hurd VM (QEMU).

```
prompt → /inference → /orchestrate → /llm1..32 (neurons) → /db (PostgreSQL)
              ↑________________________________________↓
                    autolearn (confident runs → training_data)
                    /good /bad → feedback → --from-feedback → versioned model
```

## The 4 building blocks

| Block | Role | Key contract |
|---|---|---|
| `neuron-translator` | sigmoid neuron, forward pass, `.nn` models | v2 dense, **v3 sparse 10^12 params** |
| `data-base-translator` | `/db`: PostgreSQL persistence | frozen tables: runs, run_instances, training_data, incidents, ingest_jobs, aggregator_state, feedback, models, curated_datasets, eval_runs, fix_proposals (+ users/access_keys/auth_failures on the /inference side) |
| `orchestrator-translator` | `/orchestrate`: asynchronous multi-instance runs | status/result as files, replay, watch, **autolearn** |
| `inference-translator` | `/inference` CLI client | `/reply`, `/entrainement`, `/good /bad`, `/stats` (CPU/MEM/DISK/NET + /llm fleet) |

## Delivered phases

### Executable e2e tests everywhere + robustness (2026-12-08)

- **No more SKIP outside the VM**: the 10 e2e tests (8 orchestrator, `curate`,
  `test_api_e2e`) also run on a Linux host thanks to
  `orchestrator-translator/tests/e2e-env.sh`, which emulates the Hurd nodes
  (`/orchestrate`, `/db`, `/llm1..32`) with `.in`/`.out` file pairs
  pumped to persistent stdio engines, with a disposable local PostgreSQL. `gnuai.sh`, `llm-say.sh` and `gnuai-api` (via `.in`/`.out`) know
  how to use this emulation. Purely VM assertions (mounts
  `settrans`, strict canary score, numerical LLM decoding) remain
  gated by `ON_VM=1`.
- **Fix wedge /orchestrate**: 30 s timeout (poll + `O_NONBLOCK`) on
  the I/O of the `/llm<N>` nodes (`instio.c`) — a dead neuron no longer
  blocks the command thread indefinitely (canary hung in infinite read under QEMU).
- **Fix Hurd build** (httpfs): declaration of `processor_name_array_t`
  before any mach header.
- `+x` bits restored on shebang scripts ; SPDX uniformized
  « Claire Marie Coralie Énée » across the 7 repos.

### Recent closed loops (2026-12-02 → 2026-12-03, see roadmap)

- **Phase 7 — auto-training**: 7.1 collection (autolearn + feedback) ·
  7.2 curation (`curate` → `curated_datasets` + reproducible hash) ·
  7.3 incremental training (`train-from-db.py --curated/--init/--adamw`, `.nn` v5 archived in `models`) ·
  7.4 shadow evaluation (`evaluate-model.py`: held-out perplexity + QA + A4 → `eval_runs`) ·
  7.5 canary promotion + watchdog rollback < 60 s (`promote-model.py`).
- **Phase 8 — auto-upgrade**: 8.1 signed releases verified at ingestion
  (`publish-release.sh` / `ingest-release.py`) · 8.2 node
  canary (`deploy-canary.sh`, checks + bench on the node) · 8.3 fleet
  rollout node by node traced (`promote-fleet.sh`) · 8.4 auto rollback < 60 s
  (`rollback-fleet.sh`) · 8.5 agent fix proposals with
  **mandatory human review** + green tests (`agent-propose.py`,
  `review-proposal.sh`, `merge-proposal.sh`, table `fix_proposals`).
- **Tests**: `make check` inference-translator **19/19 host, 0 skip** ;
  e2e replayable on host (disposable PG) and Hurd VM (`GNUAI_VM_TEST=1`).

### History (2026-11-30)

- **World-agent** (orchestrator): `{"command": "agent"}` v1 + v2 (`fleet`
  vote on /llm1..N, `web_get` via /web, sandboxed `node_write`
  /tmp/gnuai-agent/), persistence `agent://run-N`, metrics
  `gnuai_agent_*`, host + Hurd VM tests.
- **C2 — `.nn` v5**: trailer `TRN5` (lr/epochs/loss), `traininfo`,
  v5 trainer + `agent://` reading + `--archive` into `models`.
- **Security/robustness**: `system()`/`where_val`/404 injection
  fixed, orchestrator thread race, inference stack overflow,
  stdin stash, dirent, `..` deadlock and HTTP 414/405 ; suite
  `benchmarks/security-tests.sh` (+ `--asan`) ALL OK host + VM.

A1b netfs · A3 replay/history · B3 idempotent ingestion+cron ·
A4 learned scores+weights+`auto`+watch · B4 feedback+versioned models ·
phase 4 sparse neuron 10^12 · autolearn 32 /llm.

## VM numbers (2026-11-30, release 0.1.2)

Tests: 26/26 on Linux host, 23/23 on Hurd VM (make check, + clean ASan/UBSan
on the C cores). Hurd load (32 /llm): run latency 0.51 s
(1→32 instances), throughput 117 runs/min at 32 instances, 5 conversations
4×32 OK.

forward dense 75.9 µs · forward 10^12 sparse 200 ms · run 32
instances ~1 s (32/32 OK) · `make check`: 3/3, 4/4, 5/5, 6/6 (host+VM).

## Long-term roadmap

- **Vsora / data center roadmap**: `docs/feuille-de-route-vsora-datacenter.md`
  (target « modern sovereign LLM on Vsora AD1028 chips », phases 0–9,
  V0.2 → V1.0 milestones, auto-training and auto-upgrade loops).
  Vsora datasheet: placeholder at `docs/vsora/README.md`.

## Next phases (roadmap E, post-0.1.2)

E1 green CI Linux+Hurd ✅ · E2 real training (backpropagation, `.nn` v5, detailed spec in `prochaines-phases.md`) ·
E3 sharding on /llm1..32 ✅ (C3: fleet of 32 at boot + chained slices, e2e VM test) · E4 HTTP/JSON API · E5 metrics + continuous
load · E6 fuzz + crash recovery · E7 living doc.
Details and acceptance criteria: `prochaines-phases.md`.
