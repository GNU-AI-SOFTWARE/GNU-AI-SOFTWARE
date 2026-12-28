<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# Roadmap — modern GNU/Hurd LLM on Vsora chips (data center)

> **Status**: proposal (2026-12), to be validated. Supersedes/complements
> `prochaines-phases.md` for the target « French chip + data center ».
> Each phase has a measurable acceptance criterion, like the rest of the project.

## Vision

Turn the GNU/Hurd translator stack into a **modern, innovative and
sovereign LLM**, running on a **GNU/Hurd port to French Vsora inference
chips** (AD1028 architecture, Jotunn family),
deployed in a **data center**, with two closed loops :

- **auto-training**: the system collects, curates and integrates its
  own data, retrains the model and only promotes a version if it
  wins on the evaluations ;
- **auto-upgrade**: the system deploys new versions of its own
  translators (canary → fleet) and rolls itself back in case
  of an incident.

```
prompt → /inference → /orchestrate → /llm1..N (Vsora AD1028) → /db (PostgreSQL cluster)
            ↑__________________________↓
   auto-train: /web + feedback → training_data → trainer → models (versioned)
                → auto evaluation → promotion/rollback
   auto-upgrade: new versions of the translators → canary → /db → fleet
                → auto tests (make check + fuzz + security) → rollback on incident
```

## Hardware target — Vsora (to be validated by benchmark)

- French startup (Meudon-la-Forêt, founded in 2015), architecture
  **AD1028** « software-defined hardware », **Jotunn8** chip: 5 nm
  etching (TSMC), ~288 GiB of HBM3e (8 TiB/s), > 3 200 TFLOPS claimed,
  reduced power consumption claimed, explicit target: **large-model
  inference in data center**.
- **Caution**: these are figures communicated by the manufacturer. Phase
  0.3 consists in measuring them for real (tokens/s, p95, W)
  on silicon vs emulator, before any architecture commitment.
- **Official datasheet**: request in progress with VSORA ; to be filed
  in `docs/vsora/` on receipt (see `docs/vsora/README.md` for provenance
  and license conditions).
- **Design consequence**: Vsora targets **inference** ; massive
  pre-training stays on an external cluster (GPU or dedicated farm),
  the Hurd/Vsora stack provides **serving**, orchestration and the
  incremental auto-training loops (fine-tuning, feedback, distillation).

## Guiding principles (inherited from the project)

1. One translator = one frozen contract (SPEC.md), tested on a Linux host **and**
   on the target (VM/emulator then Vsora silicon).
2. Weights only change via `load` of a versioned file ; every
   artifact (model, software release, config) is versioned in `/db`.
3. Security and robustness continuously: fuzz, ASan/UBSan, suite
   `security-tests.sh`, translator review at each phase.
4. Benchmarks published at each release (`docs/BENCHMARKS.md`).
5. GPLv3+, C23/POSIX, zero external dependency for the cores.

---

## Phase 0 — Porting GNU/Hurd to Vsora (repo `hurd`)

| Sub-phase | Deliverables | Acceptance |
|---|---|---|
| 0.1 AD1028 emulator/simulator | QEMU-like target or simulator for the Vsora instruction set + CI harness | `make check` of the GNU AI stack runs in the emulator |
| 0.2 gnumach boot | Port of the microkernel (SMP, scheduling, memory) to the Vsora ISA | « hello world » boot + Hurd shell in the emulator |
| 0.3 Drivers | HBM3e as memory, network controller (100/400 GbE), NVMe, IOMMU | `dd`/`iperf` stable ; **real Vsora bench** (tokens/s, p95, W) vs claimed figures |
| 0.4 Base translators | trivfs/netfs stable on silicon, `settrans` of `/llm1`, `/db`, `/web` | `benchmarks/loadtest-hurd.sh` green on a Vsora node |
| 0.5 Compute layer | `/dev/vsora` translator exposing the accelerator (command queues, DMA, job queues) | measured accelerated forward of a mini-transformer, publishable p99 latency |

## Phase 1 — `neuron-translator`: the modern LLM core

| Sub-phase | Deliverables | Acceptance |
|---|---|---|
| 1.1 Full transformer ✅ delivered (2026-11-30) | `src/llm.c`: BPE (8k vocab), KV-cache + streaming decode (`llm_forward_step`, == full forward at 1e-5), top-k/top-p (`llm_generate_ex`), 4k context ; node commands `bpe` / `genx` ; `.llm` v2 | coherent generation on a test corpus (argmax continues the pattern), decreasing perplexity (test: loss 9.28 → 0.008 ; VM: 9.88 → 0.022) |
| 1.2 Vsora backend | compute backend via `/dev/vsora` (matmul/attention), CPU float32 fallback bit-compatible | same output CPU vs Vsora within 1e-4 ; benchmark published |
| 1.3 Quantization | int8/int4 weights to fit the chip's cache/HBM | quality (perplexity) within 1 % of float32 |
| 1.4 `.llm` v3 format ✅ delivered (2026-11-30) | immutable versioning, `traininfo` (lr/epochs/loss/date), SHA-256 checksum, transactional loading (model unchanged on error) ; v1/v2 readable | fuzz `.llm` v1/v2/v3 (300 mutations/driver): 0 crash, clean EINVAL/EIO rejections — `make check` 6/6 host + Hurd VM |
| 1.5 Sharding ✅ delivered (2026-11-30, measured on Hurd VM) | `shard` on `.llm`: block pipeline (`llm slice A:B`) on /llm1..N, hidden D=32 passed as %.9g, per-shard KV-cache, last shard samples ; `.nn`: chained slices (C3) | sharded forward == local forward: diff 0 (unit + e2e VM bit-identical in argmax) |

## Phase 2 — `httpfs-translator`: corpus ingestion at scale

| Sub-phase | Deliverables | Acceptance |
|---|---|---|
| 2.1 Distributed crawl | `/web` + persisted crawl queue in `/db`, resume after crash, politeness (robots, rate-limit) | 1 M pages ingested, 0 gaps after kill/reboot, duplicates = 0 (SHA-256) |
| 2.2 Parsers | hardened htmlfs/jsonfs/csvfs, streaming (files > 64 KiB window) | `http_status=206` traced, no misleading 200 |
| 2.3 Curation | quality/language/dedup filters applied on the fly, stats in `/db` | measurable, reproducible (seed) rejection rate |

## Phase 3 — `data-base-translator`: `/db` data-center cluster

| Sub-phase | Deliverables | Acceptance |
|---|---|---|
| 3.1 PostgreSQL cluster | replication (primary + replicas on Vsora nodes), automatic failover | 0 lost committed transaction when killing a node mid-run |
| 3.2 Partitioning | `runs`, `training_data`, `models` partitioned by time range | historical query < 1 s over 10^8 rows |
| 3.3 Snapshots | incremental backup/restore of `/db` as POSIX files | full restore verified in VM/emulator |
| 3.4 Extended contracts | `select` enriched (filters, aggregates) for auto-training and auto-upgrade | `make check` 4/4 + VM |

## Phase 4 — `orchestrator-translator`: data-center scheduler

| Sub-phase | Deliverables | Acceptance |
|---|---|---|
| 4.1 Multi-node placement ✅ delivered (2026-11-30, measured on Hurd VM) | `--nodes N --fleet M` on `/orchestrate`, round-robin placement `node = i % nodes`, JSON status: `nodes`, `node` per instance, final `placement` array | run with 32 instances spread over 4 nodes: `placement: [8,8,8,8]`, 32/32 OK (e2e VM `test_multinode_e2e.sh`) |
| 4.2 Queue ✅ delivered (2026-11-30, measured on Hurd VM) | `priority` in the descriptor, commands `queue`/`cancel`, `queue_len` in the status, recovery at mount (`orc_engine_recover`): run without `run_instances` replayed, `cancelled` ignored | kill mid-run → run resumed/replayed, no gaps (e2e VM `test_queue_e2e.sh` + `test_engine` 98 checks) |
| 4.3 Autoscaling ✅ delivered (2026-11-30, measured on Hurd VM) | `scale`/`autoscale` on `/orchestrate`, `online` in the status, gauges `gnuai_fleet_*` (E5), scale-up at submit + scale-down when idle | scale 4→32 in < 30 s (measured ~1 s), back to 4 after idle (e2e VM `test_autoscale_e2e.sh`) |
| 4.4 Model canary ✅ delivered (2026-12-02, measured on Hurd VM) | `canary` command (fleet baseline + 1/N probe, score 1-max\|diff\|, promote/rollback, incidents `canary-promote`/`canary-rollback`) | auto rollback if regression > threshold (e2e VM `test_canary_e2e.sh`: promote at score 1.0, rollback at 0.977 > threshold 0.01) |
| 4.5 World-agent v3 ✅ delivered (2026-12-02, measured on Hurd VM) | `agent` with `fleet` (majority vote), `web_get` (http:// via /web), sandboxed `node_write` (`/tmp/gnuai-agent/`), **compute budget** in bytes (default 1 MiB, cap 64 MiB, `state: budget_exceeded`, metric `gnuai_agent_budget_exceeded_total`) | host tests (`make check` 10/10, `test_agent.sh` budget 200 → exceeded / 65536 → done) + QEMU VM (`test_agent_e2e.sh` OK, 7/7 e2e) ; Vsora silicon: waiting for the chip |

## Phase 5 — `inference-translator`: operator interface

| Sub-phase | Deliverables | Acceptance |
|---|---|---|
| 5.1 Data-center CLI ✅ delivered (2026-12-02, measured on Hurd VM) | `/reply` (existing), **`/conversation [rounds]`** new (submits `{\"command\":\"conversation\"}` to /orchestrate in O_APPEND, prints run_id + `conversation://run-N` archive), **`/stats`** enriched with a **DC** block (run, state, nodes, online fleet, read from /orchestrate) | host `make check` 9/9 (incl. `test_dc_cli.sh` in --batch) + QEMU VM `test_dc_cli.sh` OK against the real /orchestrate |
| 5.2 Feedback ✅ delivered (2026-12-02, measured on Hurd VM) | `/good` `/bad` (B4) + **idempotent ingestion** into `feedback`: lookup `(prompt, response)` before INSERT in data-base-translator (frozen schema unchanged), answer `{\"duplicate\": id}` with the existing id | duplicates = 0 on second pass: `test_pg.sh` (disposable host PG cluster) + VM (`test_dc_cli.sh`: 2× `/good` → 1 row in /db) |
| 5.3 API ✅ delivered (2026-12-02) | `gnuai-api`: added routes **`/agent`, `/upgrade`** (→ /orchestrate) and **`/train`** (→ /db), `/run /conversation /feedback /metrics /health` + clean 404/405/413/502 | host: `test_api.sh` 11/11 (all routes, Prometheus content-type, 404 JSON) ; VM: `test_api_e2e.sh` (python3, no curl) — routes OK, metrics `gnuai_runs_total` == count `/db` ; QEMU VM 2 GiB instability observed (translators killed by EMIG/OOM in long sequences) |

## Phase 6 — Data-center node image (`mistral-vm-debian-hurd` → `vsora-node`)

| Sub-phase | Deliverables | Acceptance |
|---|---|---|
| 6.1 Vsora image ✅ delivered (2026-12-02, measured on Hurd VM) | `guest-boot-translators.sh` mounts /db, /llm1..32, /orchestrate, /api, /web at boot + **auto-check `guest-boot-check.sh`** writing `/root/boot-report.json` ; `build-node-image.sh` assembles `vsora-node.img`, `guest-prep-node.sh` prepares the guest (deps, PostgreSQL + gnuai DB, mach headers) | boot 8 s < 60 s, fleet 32/32, db/orchestrate/api/web up — `test-boot-check.sh` OK on VM ; `CHECK_FULL=1` runs `make check` on the node |
| 6.2 Supervision ✅ delivered (2026-12-02) | watchdog `guest-watchdog.sh` (poll 2 s, dead node = `settrans` OK/ESTALE): incident `node-dead:<node>` logged in `/db` (local backup spool), idempotent remount via boot (recovery 4.2 → runs redirected), status `/root/watchdog-status.json` ; gauge **`gnuai_heartbeat_timestamp`** in `/metrics` (Prometheus alert `time() - gnuai_heartbeat_timestamp > 10`) | VM: detection < 1 s proven (`test-watchdog.sh`) ; current QEMU instance unstable (translators killed under load) — to investigate |
| 6.3 Provisioning ✅ delivered (2026-12-02, measured on Hurd VM) | `node-config.sh`: versioned node config in `/db` (table `models`, `vsora-node-config`, version max+1) ; `provision-node.sh`: HTTP deployment (payload + verified `.sha256`, unpack, row `provision://<id>` in `ingest_jobs`) | VM `test-provision.sh` OK: **16 nodes in 5 s < 10 min**, identical payload (sha256), 16 rows in /db, config readable back |

## Phase 7 — Auto-training (closed model loop)

| Sub-phase | Deliverables | Acceptance |
|---|---|---|
| 7.1 Continuous collection ✅ delivered (2026-12-02) | autolearn at confidence threshold (existing, `autolearn://run-N` in `training_data`), `/good` `/bad` → `feedback` (5.2), `conversation://run-N` archived, fetch `/web` → `training_data` with checksum | host: `test_engine` sections 13–16 (archive + **SHA-256 dedup** + threshold) ; VM: `test_autolearn_e2e.sh` — autolearn:// archived and dedup verified against the real PostgreSQL /db |
| 7.2 Auto curation ✅ delivered (2026-12-03, measured on Hurd VM) | `/db` command `{\"command\": \"curate\"}`: quality filters (length bounds, trainer JSON shape, non-constant outputs, Shannon entropy), semantic dedup (canonical shape rounded to N digits, SHA-256, first id wins), balancing per source (`max_per_source`, oldest first) ; manifest persisted in `curated_datasets` (params, `dataset_hash`, rows, stats) | host: `make check` 6/6 (`test_contract` parsing, `test_curate` unit, `test_pg.sh` e2e: manifest persisted + reproducible hash) ; VM: `test_curate_e2e.sh` OK — identical hash over 2 passes, `dropped_dup >= 1` on a semantic pair ; reproducible set: `dataset_hash` = SHA-256 of the sorted selection (id, checksum) |
| 7.3 Incremental training ✅ delivered (2026-12-03, measured on Hurd VM) | `train-from-db.py`: `--curated N` (train only on `curated_datasets[N].selection`, new JSONB column from 7.2), `--init file.nn` (incremental weight resume), optimizers SGD / `--momentum` / `--adamw` ; emits `.nn` v5, archives into `models` (version = max+1) via `--archive` | host: `test_train.sh` — monotone mse over 100 fixed pairs, `--init` strictly improves a short run, momentum/adamw converge ; VM: `test_train_e2e.sh` OK — curate → selection of 74 ids persisted → train `--curated` → archive v1 → resume `--init` (decreasing loss) → version bumped |
| 7.4 Auto evaluation ✅ delivered (2026-12-03, measured on Hurd VM) | `evaluate-model.py`: held-out perplexity (deterministic 20 % split by id hash over the curated selection), fixed mini QA benchmark (8 pairs, cosine ≥ 0.9), A4 score = mean cosine vs the prod model (shadow) ; verdict `promote` only if all 3 criteria beat the baseline, result persisted in `eval_runs` (`--record`) | host: `test_eval.sh` — trained candidate promoted (ppl 1.45 < 2.03, qa 0.875), random baseline `hold`, a4 ∈ [0,1] ; VM: `test_eval_e2e.sh` OK — curate → train → archive → shadow eval → `eval_runs` row (ppl, qa, a4, verdict) + auto-agreement a4=1.0 |
| 7.5 Promotion/rollback ✅ delivered (2026-12-03, measured on Hurd VM) | `promote-model.py`: `promote` verdict from `eval_runs` (7.4) → `canary` command (4.4) on /orchestrate with candidate v_max and previous v_max-1 exported from `models` ; decision logged in `incidents` (`deploy:*`) ; `--watchdog` scans `incidents` and auto-rolls back to the previous version on regression | host: `test_promote.sh` (disposable PG) — promote plan (candidate=v_max, previous=v_max-1), hold if verdict hold or no eval ; VM: `test_promote_e2e.sh` OK — canary promote (score 0.958), `deploy` incident logged, watchdog auto rollback in 0.05 s < 60 s |

## Phase 8 — Auto-upgrade (closed software loop)

| Sub-phase | Deliverables | Acceptance |
|---|---|---|
| 8.1 Release source ✅ delivered (2026-12-03, host + Hurd VM) | `publish-release.sh` (GNU-AI-SOFTWARE): git tag vX.Y.Z → `releases/<repo>-vX.Y.Z.tar.gz` + `.sha256` + `.sig` (RELEASE_KEY) + `index.json` ; `ingest-release.py`: verifies sha256 (sidecar AND manifest) then the signature (RELEASE_PUBKEY) **before** recording in `/db` ingest_jobs (`release://repo/vX.Y.Z`, status ok) — mismatch → status error, exit 4, duplicate = no-op | host: `test_release.sh` PASS (15/15 make check, 0 skip) — publish, verified ingest, duplicate, tampered artifact rejected (rc=4), good signature + bad signature rejected ; VM: `GNUAI_VM_TEST=1 test_release.sh` PASS against the real /db |
| 8.2 Canary deployment ✅ delivered (2026-12-03, host + Hurd VM) | `deploy-canary.sh`: release verified first via `ingest-release.py` (checksum+signature, else immediate rejection), unpack into `<node>/.canary/`, then `make check` + `tests/fuzz.sh` + `tests/test_security.sh` **in the canary tree**, fixed bench baseline vs canary (regression > 20 % → reject), verdict in `/db` ingest_jobs (`canary-ok` / `canary-failed:*`) | host: `test_deploy_canary.sh` PASS (make check 16/16, 0 skip) — green release accepted+recorded, crashing release rejected (rc=4), tampered artifact rejected before deployment ; VM: `GNUAI_VM_TEST=1 test_deploy_canary.sh` PASS |
| 8.3 Fleet promotion ✅ delivered (2026-12-03, host + Hurd VM) | `promote-fleet.sh`: per node, gate `deploy-canary.sh` (verified release + checks + bench), install on the node (previous VERSION saved in `.previous-version`), step traced in `/db` (`fleet:<node>:ok`), final line `fleet-promoted:<elapsed>s` ; a rejected node stops the rollout (rc=4), the following nodes untouched | host: `test_promote_fleet.sh` PASS (make check 17/17, 0 skip) — 3/3 nodes at v0.2.0 + 3 step lines + fleet-promoted in 0 s, crashing node → clean stop ; VM: `GNUAI_VM_TEST=1 test_promote_fleet.sh` PASS |
| 8.4 Auto rollback ✅ delivered (2026-12-03, host + Hurd VM) | `rollback-fleet.sh`: scans `/db` incidents (`--since`, modes `--once`/`--watch`) ; on crash/timeout/restart/regression/error/canary-rollback, restores each node from `.previous-version` (placed by 8.3), traces `rollback:<node>:ok` + `fleet-rolled-back:<elapsed>s` in `/db`, budget `--max-seconds` 60 s ; without incident → `stable`, nodes untouched ; queue 4.2 keeps accepting during the rollback (no gaps) | host: `test_rollback_fleet.sh` PASS (make check 18/18, 0 skip) — stable without incident, rollback 0 s < 60 s with 0.1.0 restored on the 2 nodes + lines traced ; VM: `GNUAI_VM_TEST=1 test_rollback_fleet.sh` PASS |
| 8.5 Code self-improvement ✅ delivered (2026-12-03, host + Hurd VM) | `/db` table `fix_proposals` ; `agent-propose.py` opens proposals from `incidents` grouped by kind family (threshold `--min-incidents`, no duplicate) with a patch stub ; `review-proposal.sh` = the only exit from `proposed` (approve/reject + reviewer) ; `merge-proposal.sh` refuses any unapproved or red-test merge (check on a scratch copy), applies then marks `merged` | host: `test_proposals.sh` PASS (make check 19/19, 0 skip) — crash opened x3, no duplicate, merge refused without review (rc=4), rejected refused, approved+red refused, approved+green merged ; VM: `GNUAI_VM_TEST=1 test_proposals.sh` PASS |

## Phase 9 — Data center: cluster, network, sovereignty

| Sub-phase | Deliverables | Acceptance |
|---|---|---|
| 9.1 Network | network translator (socket ↔ files) or Vsora NIC drivers, 400 GbE | stable iperf, published inter-node p99 latency |
| 9.2 Multi-tenant | isolation by UID (existing Hurd contract), quotas per `models`/runs in `/db` | isolation test: one tenant cannot read another |
| 9.3 Encryption | data at rest (PostgreSQL) and in transit (TLS via `/web`) | external security audit |
| 9.4 Metrics/alerting | Prometheus (`gnuai_*` + per-node Vsora: tokens/s, W, temperature) | dashboard, alert on regression > 20 % (D3) |
| 9.5 Sovereignty | stack 100 % GPLv3+, reproducible build, internal mirrors | `scripts/release.sh` produces bit-identical artifacts |

## Proposed milestones

| Milestone | Content | Target |
|---|---|---|
| V0.2 | phases 0.1–0.2 + 1.1 in emulator | generative mini-transformer LLM on emulated Hurd |
| V0.3 | phases 0.3–0.5 + 1.2: first Vsora silicon, real bench published | tokens/s and W measured |
| V0.4 | phases 2–4: 4-node cluster, auto-training 7.1–7.3 | model v2 promoted automatically |
| V0.5 | phases 5–6 + 8: auto-upgrade canary on fleet | auto rollback demonstrated |
| V1.0 | phase 9 complete: operational sovereign data center | SLA 99.9 %, security audit |

## Risks and unknowns

- **Vsora ISA not publicly documented**: phase 0.1 depends on the
  manufacturer's disclosure (SDK, simulator) ; plan an abstraction
  contract (`/dev/vsora`) to keep the core portable.
- **Claimed Vsora figures**: to be measured (0.3) before any decision.
- **Massive pre-training outside the stack**: auto-training covers
  fine-tuning/feedback/distillation, not the initial pre-training.
- **Auto-upgrade security**: no automatic update without green tests
  + human review (8.5) — an absolute rule of the project.
