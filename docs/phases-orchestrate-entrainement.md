<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# Next phases — `/orchestrate` and `/entrainement`

> **Progress status (2026-11-28, tested on Debian GNU/Hurd VM)** :
> - ✅ **A1** delivered: asynchronous run (`{"run_id":N,"state":"submitted"}`),
>   supervisor (1 retry + persisted incidents), `busy` if a run is active.
> - ✅ **B1** delivered: `/entrainement` mounts an ephemeral neuron on
>   `/llm1` when no `/llmN` answers, and unmounts it afterwards.
> - ✅ **A2** delivered: orchestrator commands `fetch` / `fetch_run`
>   (httpfs → archive `training_data` with SHA-256 → tokenization 64
>   values → run). The `incidents` table is now writable via
>   the `/db` protocol (extended data-base-translator contract + tests).
> - ✅ **B2** delivered: `/hf sync` marks truncated files (> httpfs 64 KiB
>   window) with `http_status=206` instead of a misleading 200 ;
>   `/hf sync --resume <hf://…> <dir>` skips URLs already in cache
>   (idempotence verified: 133 → 133 rows on the second pass).
> - 🧠 **1M multi-neuron system**: `MAX_NEURONS_PER_LAYER` capped
>   at 65535 (uint16_t, clean rejection beyond), system of
>   **16 instances × `64,65535` = 1 049 584 neurons** via `/orchestrate`
>   (run done, 16/16 instances OK, ~17 MB/instance).
> - ✅ **A1b** delivered: `/orchestrate` switched to **netfs** (nodes
>   `status`/`result` in pure POSIX read, command channel on the
>   root). `make check` 5/5 host + Hurd VM.
> - ✅ **A3** delivered: `{"command":"history"}` and
>   `{"command":"replay","run_id":N}` on `/orchestrate`, `{"select":…}`
>   reading on the `/db` side (extended contract, `make check` 4/4).
>   Replay verified `match:true` on VM.
> - ✅ **B3** delivered: `/entrainement --from FILE [--resume]
>   [--cron "EXPR"]` — idempotent multi-source ingestion (table
>   `ingest_jobs`), processed/skipped/duplicates/errors counters,
>   crontab entry + log `/root/.entrainement.log`. Verified on VM :
>   `count(*)` stable on the second pass.
> - ✅ **A4** delivered: cosine score per instance persisted in
>   `run_instances.score`, learned aggregation weights (EMA 0.7/0.3)
>   versioned in `aggregator_state`, `"topologies": "auto"`
>   (top-K of the history), command `{"command":"watch"}`.
> - ✅ **B4** delivered: `/good` `/bad` rate the last `/reply`
>   in the `feedback` table ; `/entrainement
>   --from-feedback` re-ingests the « good » examples (idempotent,
>   SHA-256) and versions the neuron's `.nn` model (hex) in the
>   `models` table. Verified on VM: `duplicates=2` on the second run,
>   model v1→v3.
> - 🎉 **All phases A1b/A3/B3/A4/B4 are delivered, tested on
>   Debian GNU/Hurd VM and pushed to `main`** (2026-11-28).
> - ✅ **Autolearn** (2026-11-30): self-learning loop on the
>   `/orchestrate` side — `{"command":"autolearn","enabled":true,
>   "threshold":0.8}` archives confident runs into `training_data`
>   (`autolearn://run-N`, SHA-256 dedup). Verified with **32 /llm
>   mounted**: run 32 instances done 32/32, `autolearn://run-13`
>   archived. See also **phase 4** of the neuron-translator (sparse
>   10^12-parameter model, `.nn` v3), the VM benchmarks
>   (`/root/benchmarks/RESULTS.md`) and the enriched `/stats` (/llm1..32
>   fleet). Next phases: `prochaines-phases.md` ;
>   digest summary: `SYNTHESE.md`.

Proposed continuation, in line with the existing `PLAN.md`
(`orchestrator-translator`: phases 0–1 delivered and verified on
Debian GNU/Hurd in VM ; `inference-translator`: phases 0–3 delivered,
`/entrainement` still at manual-script stage).

Each phase has a deliverable and a measurable acceptance criterion.

---

## A. `/orchestrate` — next phases

### A1 (ex-phase 2 of the PLAN) — Supervisor and asynchronous execution

- The `write` of a descriptor returns **immediately** (asynchronous
  run) ; execution continues in the background.
- `netfs` nodes (contract frozen in phase 0, SPEC §5 « phase 2+ ») :
  `/orchestrate/status` (type 2, streaming) and
  `/orchestrate/result` (type 3), one cursor per reader.
- Per-instance no-answer timeout, restart, persistence of
  each incident in the `incidents` table.
- Queue of descriptors + parallel execution of several
  tasks, resource limit (max simultaneous instances).
- **Deliverable**: `/orchestrate` in netfs, operational supervisor.
- **Acceptance**: `cat /orchestrate/status` reflects the state during
  a run ; an instance killed mid-run is replaced, the incident is
  in `incidents`, the aggregated result is still returned ;
  `make check` green on Hurd (QEMU VM).

### A2 (ex-phase 3) — Network acquisition on the orchestrator side

- Reading `/inference/request` (type 1), URL extraction.
- Dynamic mounting of `httpfs` on each URL, reading
  `content`/`status`, documented policy for non-200
  (retry / skip / abort).
- Archiving **before** use: each content goes into
  `training_data` (URL, HTTP status, content, SHA-256) via `/db`.
- Minimal tokenization of the content into an input vector (normalization,
  64-value limit, neuron contract §2).
- **Deliverable**: complete chain prompt → URL → content → N neurons
  → aggregated result, driven by `/orchestrate` alone.
- **Acceptance**: end-to-end demo with a 200 URL and a voluntary
  404 URL ; both traces are in `training_data`.

### A3 (ex-phase 4) — Replayability

- `replay <run_id>`: replays an execution from the archived
  data, network off, and compares the outputs to the history.
- `history`: performance per topology from `run_instances`.
- **Acceptance**: `replay` of an A2 run without network produces the
  same aggregated result (seed fixed on the neuron side).

### A4 (ex-phase 5/7) — Evaluator and improvement loop

- Score per instance (inter-instance agreement), learned weighted
  aggregation, persisted and versioned in PostgreSQL.
- Automatic topology selection from the history.
- `watch` on `/orchestrate`: instance states, counters,
  recent incidents — pure POSIX read.
- **Acceptance**: on a labeled set, the learned weighted aggregation
  beats the uniform average ; `watch` answers without shared global state.

---

## B. `/entrainement` — next phases

### B1 — Neuron autonomy (fixes the observed blockage)

Today `/entrainement` fails with « no neuron mounted
(/llm1..N) » if the orchestrator is not active. Make it autonomous :

- if no `/llm<N>` is mounted, mount an ephemeral neuron on
  `/llm1` (default topology `2,4,1`), unmount it on exit ;
- or `--neuron-none` option: direct ingestion into `/db` without
  going through the neuron (equivalent to `/hf sync`).
- **Acceptance**: `/entrainement hf://…` works outside the
  orchestrator, in batch, on the Hurd VM.

### B2 — Robust ingestion

- Split the content into excerpts (max size, overlap),
  pass each excerpt through the neuron (input → output), write
  `{input, output}` into `training_data` **and** the NDJSON cache.
- Cleanly skip binary or truncated contents at the 64 KiB httpfs
  window (mark them `http_status=206/truncated` rather
  than ingesting noise).
- Dedup by checksum (already guaranteed on the `/db` side) + `duplicates`
  counter reported in the command output.
- Resume on error: a failing file does not block the rest,
  it is logged and resumable (`/entrainement --resume`).
- **Acceptance**: `/hf sync` of a mixed repo (text + binary)
  ingests 100 % of the text files, marks the binaries, 0 duplicates
  on the second pass.

### B3 — Multi-source and scheduling

- `/entrainement` accepts a list of sources (URL file
  `hf://`/`https://`, one per line): incremental scheduled
  ingestion (cron on the Hurd side), with `/watch`-style progress.
- Priority to never-ingested sources (anti-duplicate by checksum).
- **Acceptance**: two successive runs on the same list add
  no rows (idempotence verified by `select count(*)`).

### B4 — Learning loop (link phase A4 / evaluator)

- Rate the answers (`/reply`, orchestration results) :
  user feedback stored in `/db` (table `feedback` to freeze).
- `/entrainement --from-feedback`: re-ingests the positively
  rated examples, adjusts the weights of the neuron (`save`/`load`
  of the `.nn` model), versions the model in `/db`.
- **Acceptance**: after N positive feedbacks on a type of
  query, `/reply` ranks the good sources first (measurable
  on a fixed query set).

---

## Proposed order

1. **A1** (asynchronous + status/result netfs) — unblocks client-side
   streaming (`/watch`, `/submit` followed by `/status`).
2. **B1** — fixes `/entrainement` blocking outside the orchestrator.
3. **A2 + B2** — clean network acquisition on both sides.
4. **B3, A3** — idempotence and replayability.
5. **A4 + B4** — measurable improvement loop.

## Dependencies

- A1/A2 depend on phase 1 of `inference-translator` (done) and
  on the frozen PostgreSQL schema (done).
- B4 depends on A4 (scores) and on a `feedback` schema to freeze in
  `data-base-translator` (bump of the `/db` contract version).

---

## Detailed specification of delivered phases (archive)

### B3 — Multi-source and scheduling of `/entrainement`

**Objective**: ingest whole corpora incrementally and
resumably, without an interactive session.

- Command contract :
  - `/entrainement --from FILE`: FILE contains one `hf://` or
    `https://` URL per line (`#` = comment) ;
  - `/entrainement --from FILE --resume`: skips URLs already
    in cache (B2 mechanism) ;
  - `/entrainement --from FILE --cron "*/30 * * * *"`: Hurd-side
    scheduling (crontab entry), each run logged in
    `/root/.entrainement.log` with counters (processed / skipped /
    duplicates / errors).
- Persistence of the ingestion state: table `ingest_jobs` (to freeze
  in `data-base-translator`, contract bump): `source_url`,
  `last_run`, `status`, `records_added` — to avoid re-listing the
  HF tree at each pass (24 h tree cache).
- **Deliverable**: idempotent multi-source ingestion + cron.
- **Acceptance**: two successive executions of the same `--from`
  add no rows (`select count(*)` stable) ; a file deleted from the
  local repo is not re-downloaded with `--resume` ;
  the cron log shows the counters.
- **Tests**: `make check` + VM scenario (list of 3 sources, run
  twice, `count(*)` identical).

### A3 — Replayability: `replay` and `history` on `/orchestrate`

**Objective**: replay and audit executions from the database,
network off.

- New commands (contract to freeze, SPEC §5 phase 2+) :
  - `{"command": "replay", "run_id": N}`: reads the descriptor and the
    inputs of `runs`/`run_instances`, relaunches the instances with the
    same seed (neuron `seed`), compares the outputs, answers
    `{"run_id": N, "replay_id": M, "match": true|false, "diff": [...]}` ;
  - `{"command": "history", "limit": 20}`: latest executions with
    strategy, confidence, number of incidents ;
  - `{"command": "stats"}`: performance per topology (mean
    confidence, failure rate) computed from `run_instances`.
- Phase 1 reading via the line protocol (trivfs) ; the
  `/orchestrate/status|result|history` file nodes arrive with the
  netfs switch (A1, next section).
- **Deliverable**: operational replay/history/stats.
- **Acceptance**: `replay` of an A2 run with the network off produces
  an identical result (fixed seed) ; `stats` reflects the incidents
  persisted in A1.

### A1b — netfs switch of `/orchestrate` (file nodes)

A1 delivered asynchrony via the line protocol. The frozen
contract provides the netfs tree for streaming :

- `/orchestrate/status`, `/orchestrate/result`, `/orchestrate/history`
  served as files, **one cursor per reader** (same mechanism
  as `/db`): looping `cat /orchestrate/status` follows the run
  live.
- trivfs → netfs migration in `main-hurd.c`/`trivfs-hooks.c` ;
  the engine (`orchestrate.c`) does not change.
- **Acceptance**: `watch`-like in pure POSIX (`while :; do
  cat /orchestrate/status; sleep 1; done`) shows running → done ;
  `make check` still green (the REPL stays trivfs-compatible).

### A4 — Evaluator and learned weighted aggregation

- Score per instance: inter-instance agreement (cosine of the
  output vectors) + consistency with the history ; the `score` field of
  `run_instances` is finally filled in.
- Learned aggregation weights: table `aggregator_state`
  (topology → weights), updated after each run from the
  scores, versioned (`version` increasing).
- Topology selection: the descriptor accepts
  `"topologies": "auto"` → picks the K best topologies of
  the history.
- **Acceptance**: on a labeled set of 20 runs, the learned
  weighted aggregation beats the uniform `majority` and `mean`
  (measured accuracy) ; `auto` selects a topology from the top-3 history.

### B4 — Learning loop (feedback → retraining)

- New `/db` contract: table `feedback` (to freeze) :
  `id, run_id NULLABLE, source_url, query, rating INT, created_at`.
- Client side: `/good` / `/bad` after a `/reply` answer or an
  orchestration result → writes a `feedback` row in `/db`.
- `/entrainement --from-feedback`: re-ingests the examples rated
  `rating > 0`, adjusts the weights of the ephemeral neuron (`save`/`load`
  `.nn`), and stores the versioned model in `/db` (`model_blob`
  column or `models` table to freeze).
- **Acceptance**: after 10 positive feedbacks on a type of
  query, `/reply` ranks the right source first on a fixed query
  set (deterministic test) ; the versioned model is
  reloadable (`load`) and gives back the same outputs.

### Recommended order — ✅ everything is delivered (2026-11-28)

1. ✅ **A1b** (netfs) — pure POSIX streaming, base of `watch`.
2. ✅ **A3** (replay/history/stats) — audit + replayability, network off.
3. ✅ **B3** (multi-source + cron + `--resume`) — corpus ingestion.
4. ✅ **A4** (scores + learned aggregation + `topologies: "auto"`).
5. ✅ **B4** (feedback + retraining + versioned model).

Commits on `main`: orchestrator `a277406`, data-base `06214ce`,
inference `8a16e84`. Tests: `make check` green on host and Hurd VM
(orchestrator 5/5, data-base 4/4, inference 6/6 on Hurd).

### To freeze (bump of the `/db` contract)

- `ingest_jobs` (B3), `feedback` + `models` (B4),
  `aggregator_state` (A4) — schema in `data-base-translator`,
  tests `test_contract`/`test_pg.sh` to extend for each table.
