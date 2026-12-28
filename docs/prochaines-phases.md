<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# Next phases — GNU AI (after A1b/A3/B3/A4/B4 + phase 4 neuron + autolearn)

> **Status at 2026-11-30**: full stack delivered and on `main` —
> netfs orchestrator (A1b), replay/history (A3), idempotent multi-source
> ingestion + cron (B3), scores + learned weights + `auto` + `watch` (A4),
> `/good` `/bad` feedback + `--from-feedback` + versioned models (B4),
> sparse 10^12-parameter neuron `.nn` v3 (phase 4), `autolearn` loop with
> 32 `/llm` (run 32/32 OK, `autolearn://run-13` archived), `/stats` with
> the /llm1..32 fleet.
> VM benchmarks: dense forward 75.9 µs, sparse 10^12 forward
> 200 ms, 32-instance run ~1 s (`/root/benchmarks/RESULTS.md`).

## C — Proposed next phases

### C1 — Automated benchmarks in Hurd CI
- `bench32.sh` script + versioned JSON/MD results in the repo
  (`benchmarks/` directory), replayed at each VM build.
- **Acceptance**: `make check` publishes a comparative perf report
  (non-regression thresholds: dense forward < 200 µs, 32-run < 10 s).

### C2 — Persistence of learned weights on the neuron side (real training) ✅ delivered (v5)

- `.nn` **v5**: v4 payload + 48-byte `TRN5` trailer (lr, epochs, final
  loss, timestamp) ; v2/v3/v4 remain loadable, v1 rejected ;
  command `traininfo <lr> <epochs> <loss>` + line `Trained (v5):` in
  the node state (test_model.c, fuzz seed v5).
- `train-from-db.py`: SGD backprop, also reads the
  `agent://run-N` transcripts (goal → answer), writes v5, `--archive` versions
  the model in the `models` table (version = max+1).
- Verified end to end on the Hurd VM: trainer → v5 → `load` on
  /llm1 → `Trained (v5): lr=0.5, epochs=15, final loss=1.8e-06`.
- Currently the weights are deterministic pseudo-random ; B4
  versions the model but does not train it. Add a `train` on the
  neuron-translator side (backpropagation on the `autolearn://`
  and `feedback://` examples), new `.nn` v4 format.
- **Acceptance**: after N passes over a fixed set, the loss
  decreases measurably ; the reloadable v4 model gives stable outputs.

### C3 — Permanent 32 /llm fleet + sharding of the 10^12 model ✅ delivered (2026-11-30)
- `mistral-vm-debian-hurd/scripts/guest-boot-translators.sh` mounts at boot
  /db, /llm1..32, /orchestrate (with `--no-mount`: the fleet is already
  mounted, a `settrans -a` of the orchestrator would fail EBUSY), /api, /web.
- `{"command": "shard", ...}` splits the model into chained slices
  (`load` + `slice A:B` + `input` on each /llm).  Slice boundaries can
  only fall after a layer whose width fits in an input vector
  (ORC_MAX_INPUT = 64): a 10^12 model loads and runs locally, but text
  chaining can only distribute intermediate layers ≤ 64
  (e.g. 64,10^6,64,10^6,64,10 ≈ 2.56×10^8 logical weights over 3 shards).
- **Acceptance**: `tests/test_shard_big_e2e.sh` on the Hurd VM — sharded
  forward (3 slices on /llm1..3) == full local forward on /llm1 at
  1e-6 (measured max diff: 0) ; /llm1..32 fleet mounted at boot.

### C4 — HTTP/JSON API on top of /orchestrate and /db
- Small HTTP translator (or Hurd-side CGI) exposing `POST /run`,
  `GET /watch`, `POST /feedback`.
- **Acceptance**: `curl` against the VM answers JSON ; contracts
  identical to the file protocol.

### C5 — Observability: Prometheus-style metrics
- `/metrics` on /orchestrate and /inference: runs, latency, incidents,
  learned weights, archived autolearn.
- **Acceptance**: regular scrape on the VM, counters consistent with
  the database.

### C6 — Robustness: /db reconnection, replay of queued runs
- Persisted queue of descriptors (resume after a translator crash),
  automatic PostgreSQL reconnection.
- **Acceptance**: kill the translator mid-run, relaunch it → the run
  resumes or is replayed, no gaps in `runs`.

## F — Post-0.1.2 delivered (2026-11-30, this session)

- **F1 — World-agent** ✅ delivered (orchestrator `{"command": "agent"}` v1+v2 :
  `"fleet": N` fleet vote, `web_get` via /web, sandboxed `node_write`,
  `agent://run-N`, `gnuai_agent_*` metrics, host + Hurd VM tests)
- **F2 — Project security/robustness** ✅ delivered: `system()` /
  `where_val` / 404 API injections fixed, orchestrator thread race, inference
  stack overflow, stdin stash, dirent overflow, `..` deadlock and
  HTTP 414/405 ; `benchmarks/security-tests.sh` (+ `--asan`) ALL OK
- **C2 — `.nn` v5** ✅ delivered (see section C2)
- **VM tooling** ✅ `scripts/sync-to-vm.sh` (host→VM sync + build)

## D — Next phases (tests, benchmarks, industrialization)

### D1 — Versioned benchmark harness (done, to maintain)
- `GNU-AI-SOFTWARE/benchmarks/`: `unit-tests.sh` (26 tests), `neuron-microbench.c`,
  `loadtest-hurd.sh` ; reference results in `docs/BENCHMARKS.md`.
- **Acceptance**: a green `sh benchmarks/unit-tests.sh` on host and VM ;
  non-regression thresholds in the loadtest (32-run latency < 2 s, throughput > 60 runs/min).

### D2 — Multi-platform CI
- GitHub Actions: build + `make check` on Linux for the 5 translators,
  separate Hurd VM (QEMU) job for the same tests + loadtest.
- **Acceptance**: green badge on `main`, benchmark artifacts published.

### D3 — Continuous load tests
- Hurd loadtest in cron on the VM, historized throughput curve,
  alert if regression > 20 %.
- **Acceptance**: 7 days of curves without unexplained drops.

### D4 — Fuzz of file/command contracts
- Home-made fuzzer (or libFuzzer) on `network_load` (.nn v2/v3/v4) and on
  the /db, /orchestrate, neuron command parsers.
- **Acceptance**: 0 crash in 1 h of fuzz ; clean rejections (EINVAL) only.

### D5 — Systematic code review + sanitizers in CI
- ASan/UBSan on all C tests in CI (already clean locally in 0.1.2).
- Documented review of the Hurd translators (threads, static arenas).

## E — Post-0.1.2 roadmap (2026-11-30)

Recommended order, each phase has a measurable acceptance criterion :

1. **E1 — Green multi-platform CI** ✅ delivered (`.github/workflows/check.yml`: Linux job 5 translators + `unit-tests.sh` + micro-bench, Hurd QEMU job + `loadtest-hurd.sh`)
   GitHub Actions: build + `benchmarks/unit-tests.sh` (26 tests) on Linux,
   QEMU Hurd job for the same tests + `loadtest-hurd.sh` with thresholds
   (32-run latency < 2 s, throughput > 60 runs/min). Badge on `main`.
2. **E2 — Real training** ✅ delivered (inference-translator 0.1.2: `/entrainement --train`)

   **Objective**: go from a network with deterministic pseudo-random
   weights to a really learned model, without ever modifying
   weights during inference (frozen neuron-translator contract: plasticity
   stays an external component that emits `.nn` files).

   - **External trainer** `scripts/train-from-db.py` (inference-translator
     or GNU-AI-SOFTWARE/scripts): reads the (input, output) pairs from
     `/db` `training_data` (`autolearn://`, `feedback://`,
     `conversation://`), trains by backpropagation (SGD + momentum,
     MSE or cross-entropy loss) on the `.nn` format, writes a `.nn` v5.
   - **`.nn` v5 format**: backward compatible (v2/v3/v4 loadable, v1
     rejected) ; v5 adds the training hyperparameters (lr, epochs,
     final loss) in the dynamic block, no change to the weight layout.
   - **Versioning**: each trained model is archived in `/db`
     `models` table (name, version, hex payload), version = max+1.
   - **Deployment**: `load /path/model.nn` on /llm1..32 ; the
     orchestrator re-reads `models` to pick the current version.
   - **Complete loop**: run → score (A4) → autolearn archive →
     E2 trains → new versioned model → deployed → better score.
   - **Acceptance**: (a) monotonically decreasing loss on a fixed set of
     100 pairs, visible in the trainer log ; (b) after N positive
     feedbacks, `/reply` ranks the right source first on a fixed
     query set (deterministic test) ; (c) `make check` stays
     green, v2/v3/v4 loadable ; (d) benchmark: the trained forward
     is not slower than the pseudo-random forward
     (same arena, no allocation in the forward pass).
3. **E3 — Model sharding over the fleet** ✅ delivered (neuron `slice A:B` + orchestrator `{"command": "shard", ...}`)
   Layers 1..L-1 of the model are split into N contiguous slices ; slice i runs on /llm i+1
   (`load`, `slice A:B`, `input`), the output of each slice is the input of the next.
   Verified acceptance: sharded output (3 slices, Hurd VM) identical to the local forward within 1e-6
   (`tests/test_slice.c` neuron, `tests/test_shard.c` orchestrator, E2E QEMU).
4. **E4 — HTTP/JSON API** ✅ delivered (httpfs-translator: `gnuai-api` binary)
   `gnuai-api --port 8080 --orchestrate /orchestrate --db /db` serves HTTP/JSON :
   `POST /run` `/watch` `/conversation` `/shard` `/replay` `/autolearn` → `/orchestrate`,
   `POST /feedback` → `/db`, `GET /status` `/history` `/health`, clean 404 JSON.
   The request body IS the command written on the node ; the node's answer is
   returned as-is in `application/json`. Verified E2E on the QEMU VM
   (`tests/test_api.sh` host 9/9, E2E: POST /run → run_id 1, POST /shard → output
   identical to the local forward).
5. **E5 — Observability** ✅ delivered (`{"command": "metrics"}` on /orchestrate + `GET /metrics` on gnuai-api)
   Prometheus counters (`text/plain; version=0.0.4`) from the storage (mem and /db) :
   `gnuai_runs_total`, `gnuai_run_instances_total`, `gnuai_incidents_total`,
   `gnuai_learned_weights_total`, `gnuai_training_records_total`, `gnuai_models_total`,
   `gnuai_current_run_id`, `gnuai_instances_online`. Verified E2E on QEMU VM.
   Remaining: continuous load in VM cron with a regression alert > 20 % (D3).
6. **E6 — Fuzz + robustness** ✅ fuzz delivered (crash recovery = persisted descriptors + `replay`, covered by A3/test_pg.sh)
   - neuron-translator `tests/fuzz.sh` + drivers `fuzz_nn`/`fuzz_cmd`: mutation of `.nn` v2/v3/v4
     and of commands ; 2000 mutations x 4 drivers, **0 crash** (host + Hurd VM), clean EINVAL rejections.
   - orchestrator-translator `tests/fuzz.sh` + `fuzz_orc`: 300+ JSON command mutations,
     0 crash, clean `invalid` rejections. `ITERS=100000` for a long soak.
   - **Busy queue** (debug E5/E6): a run submitted during an active run is no longer
     rejected `{"busy": true}` — it is persisted in `/db` and enqueued (bounded FIFO, 16),
     started at the end of the current run ; answer `{"state": "queued", "position": N}`.
     Verified host (test_shard) and VM via `POST /run` ×3 → submitted/queued/queued,
     `gnuai_runs_total 3`, `gnuai_runs_rejected_busy_total 0`.
   - Crash recovery: each run is persisted in `/db` at submission (A3) and `replay`
     replays it after a translator restart (covered by test_pg.sh against PostgreSQL).
7. **E7 — Living documentation**: BENCHMARKS.md regenerated at each
   release, SYNTHESE.md up to date, changelog per version (0.1.3…).

## Report — where the project stands (2026-11-30, release 0.1.2)

| Layer | Status | Proof |
|---|---|---|
| neuron-translator | v1.0 + phase 5 sparse 10^12 (`.nn` v3) + **v4 brain-inspired** (leaky, rec, mod, energy, rate, vote) | `make check` 3/3 host+VM ; 1 001 002 000 000 logical params, 31 MiB on disk |
| data-base-translator | frozen contract + A3 select + B3 ingest_jobs + A4 aggregator_state + B4 feedback/models | `make check` 4/4 host+VM |
| orchestrator-translator | netfs, A3 replay/history, A4 scores/auto/watch, autolearn, **conversation 32 /llm** | `make check` 5/5 host+VM ; run 32/32 done, `conversation://run-18` archived |
| inference-translator | B3 `--from`, B4 `/good` `/bad` `--from-feedback`, `/stats` fleet 32 | `make check` 6/6 host+VM |
| benchmarks | `benchmarks/unit-tests.sh` 26/26 Linux, 23/23 Hurd ; load 117 runs/min at 32 instances | `docs/BENCHMARKS.md`, `/root/benchmarks/` |

Complete learning loop: run → score (A4) → autolearn archive
the confident runs → `--from-feedback` re-ingests → versioned model
(B4) ; the 32 instances converse (`conversation`) and everything is stored
in `/db`. The most useful next step: **E1** (green CI), then
**E2** (real training).

---

## Report — update 2026-12-03 (phases 7 and 8 delivered)

The Vsora roadmap (`feuille-de-route-vsora-datacenter.md`) is
the up-to-date source of truth ; this file remains the history. Current state :

| Phase | Status | Proof |
|---|---|---|
| 7.1–7.5 auto-training | ✅ | `test_autolearn_e2e` (VM), `test_curate_e2e` (VM), `test_train(_e2e)`, `test_eval(_e2e)`, `test_promote(_e2e)` — host 19/19 make check inference, 0 skip |
| 8.1 signed releases | ✅ | `test_release.sh`: checksum + signature verified at ingestion, tampered rejected (rc=4) |
| 8.2 node canary | ✅ | `test_deploy_canary.sh`: checks+fuzz+security on the node, bench > 20 % rejects |
| 8.3 fleet rollout | ✅ | `test_promote_fleet.sh`: 3/3 nodes, steps traced in `/db` |
| 8.4 auto rollback | ✅ | `test_rollback_fleet.sh`: rollback < 60 s, nodes restored |
| 8.5 self-improvement | ✅ | `test_proposals.sh`: no merge without human review + green tests |

**Remaining**: phase 9 (sovereign data center) — 9.2 multi-tenant, 9.3
encryption, 9.4 metrics/alerting, 9.5 reproducible build are
codable ; 9.1 (400 GbE network) and phase 0 (Vsora silicon) blocked
without the chip.
