<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# Global architecture review — Chief Engineer Review

**Date** : 2026-12-20
**Scope**: `GNU-AI-SOFTWARE` (v0.2.0), `launch_inference.py`, the six translators (`data-base`, `neuron`, `orchestrator`, `httpfs`, `inference`, `agent`), contracts of the POSIX nodes `/db`, `/inference`, `/orchestrate`, `/llm1..N`, `/agent`, `/web`.
**Method**: complete reading of README/SPEC/contracts, cross-analysis of inter-translator data flows, verification of protocol limits and consistency.

---

## 1. Overview of GNU-AI-SOFTWARE

### 1.1 Role of the repository

`GNU-AI-SOFTWARE` is the **distribution orchestrator** repository: it contains no translator C code, but all the build, deployment, CI, benchmarks, sovereignty tests and cross-cutting documentation tooling. It is the « meta-package » that installs and mounts the full stack on a Hurd VM.

### 1.2 Structure

| Directory | Contents | Assessment |
|---|---|---|
| `README.md` | Splash image only (271 bytes) | ⚠️ No entry-point doc — the real README is in `docs/SYNTHESE.md` |
| `VERSION` | `0.2.0` — single semver, source of truth | ✅ conforms to `docs/VERSIONING.md` |
| `scripts/` | 17 scripts (1994 lines): install, release, deploy-canary, promote-fleet, rollback-fleet, SBOM, tests | ✅ Covers the whole lifecycle (phases 7-9) |
| `deploy/` | `mirrors/` (network sovereignty), `prometheus/` (metrics + alerting) | ✅ Phase 9.4/9.5 addressed |
| `benchmarks/` | `unit-tests.sh`, `loadtest-hurd.sh`, `security-tests.sh`, `neuron-microbench.c` | ✅ Complete harness, non-regression thresholds |
| `docs/` | 9 documents: SYNTHESE, SOUVERAINETE, VERSIONING, Vsora roadmap, GUIDE-VM, BENCHMARKS, etc. | ✅ Living, up-to-date documentation |
| `src/` | `debuglog.c`/`debuglog.h` — shared logging | ✅ Minimal utility |
| `.github/workflows/check.yml` | Linux CI (5 translators) + Hurd QEMU (build + unit + loadtest) | ✅ Dual CI host/VM |
| `.opencore/` | `reviews/`, `loadtest/`, `tests/` — internal reviews and tests | ✅ Governance in place |

### 1.3 install.sh — critical entry point

`scripts/install.sh` (318 lines) is the full setup script. It:
1. Configures APT (Hurd sid + unreleased ports)
2. Installs dependencies (gcc, PostgreSQL, libpq, libcurl, libmicrohttpd)
3. Creates the `gnuai` database + `gnuai` user (trust localhost)
4. Compiles the 6 translators via `build_repo()`
5. Mounts the nodes: `/db`, `/orchestrate`, `/agent`, `/web`
6. Starts `gnuai-api` on port 18080
7. Checks each node (status, model loaded on `/llm1..N`)

**Strengths**: idempotent (`settrans -g` before `-a`), post-mount checks, model loaded on all `/llm`s.
**Point of attention**: the PostgreSQL database is created in `trust` (dev/test only — commented in the code).

---

## 2. launch_inference.py — personal ontological workspace

### 2.1 Role

Self-contained Python script (398 lines, executable `~/launch_inference.py`) that manages a **GTD ontological workspace** in `~/workspace` with 5 branches (`inbox`, `projets`, `casquettes`, `developpement-personnel`, `contexte`) and a JSON store in `~/db/workspace.json`.

### 2.2 Commands

`init`, `note`, `list`, `branche`, `db put/get`, `url`, `auto`, `install-cron`, `inbox`, `projet`, `casquette`.

### 2.3 Consistency with the Hurd stack

The script shares the `~/db` mount point with the Hurd `data-base-translator` (same `~/db` directory, but a `workspace.json` file distinct from the PostgreSQL database). It is a **lightweight client** of the « tout est fichier » paradigm: it writes/reads JSON in `~/db` just as a user of the `/db` node would.

### 2.4 Findings (inherited from the 2026-12-20 review)

- 🔴 `db_save` non-atomic, no lock → corruption risk under concurrency
- 🔴 Second-resolution timestamp key → collision within the same second
- 🟡 `fetch_url` accepts `file://` → local file read
- 🟡 `auto_ingest`: one unreachable URL blocks the queue

These findings remain valid and are documented in `.opencore/reviews/review-2026-12-20.md`.

---

## 3. Inter-translator architecture and consistency

### 3.1 Dependency graph

```
launch_inference.py ──► ~/db/workspace.json (local, autonome)
                              │
                              ▼ (same ~/db directory, different store)
                         /db ◄── data-base-translator ──► PostgreSQL
                          ▲         ▲
                          │         │
  /inference ──► /orchestrate ──┘ (writes runs, run_instances, training_data, etc.)
     ▲              │
     │              ├──► /llm1..N (neuron-translator, instances de calcul)
     │              │      - topologie, input, read output
     │              │      - 64 valeurs max par input (ORC_MAX_INPUT)
     │              │
     │              └──► /web (httpfs-translator, fetch de corpus)
     │                     - content/headers/status views
     │
  /agent ──► /orchestrate (agent loop) + /db
     │
  gnuai-api (:18080) ──► /orchestrate + /db (HTTP/JSON)
```

### 3.2 POSIX node contracts

| Node | Translator | Protocol | Key limits |
|---|---|---|---|
| `/db` | data-base-translator (trivfs) | 1 JSON line in → 1 JSON line out | `DBT_MAX_LINE` = 256 KiB, frozen tables: runs, run_instances, training_data, incidents, ingest_jobs, aggregator_state, feedback, models, curated, eval_runs, fix_proposals + users/access_keys/auth_failures |
| `/orchestrate` | orchestrator-translator (netfs) | JSON command line → status/result in files | `ORC_MAX_LINE` = 64 KiB, `ORC_MAX_INSTANCES` = 64, `ORC_MAX_INPUT` = 64 values |
| `/llm<N>` | neuron-translator (trivfs) | text command (topology/input/load/save/gen) → text status | 2-8 layers, ≤ 65535 neurons/layer (dense), ≤ 1M (sparse v3), command ≤ 1 MiB |
| `/inference` | inference-translator (netfs) | fixed tree: prompt/request/urls/task/params/status/version | prompt → parsed JSON type 1, task detected by regex |
| `/agent` | agent-translator (trivfs) | JSON prompt → /orchestrate agent loop | configurable compute budget, tools allowlist |
| `/web` | httpfs-translator (netfs) | URL tree → content/headers/status | read-only, 64 KiB blocks, MRU cache 64 entries |

### 3.3 Line-by-line protocol consistency

**✅ Consistent**: `/db` and `/orchestrate` share the same paradigm « one JSON line in, one JSON line out, one cursor per reader ». Contract error responses are readable statuses (`{"invalid": "..."}`, `{"duplicate": N}`), never fatal POSIX errors — only transport failures surface as `EIO`. It is a uniform, well-documented discipline.

**✅ Consistent**: the JSON trio (request/status/result) between `inference-translator` and `orchestrator-translator` is frozen in both respective SPECs — type 1 (`request` with prompt/task/urls/params), type 2 (`status` with run_id/state/instances), type 3 (`result` with run_id/aggregate_strategy/output/confidence).

**✅ Consistent**: the orchestrator → neuron contract is stable: write topology (`"10,20,5"`), write input (`"0.5,0.3"`), read status (extraction of `[i]: valeur`). The `ORC_MAX_INPUT = 64` limit matches the neuron-translator's command limit.

**⚠️ Point of attention**: `/db` is in trivfs (a single node) while `/orchestrate` and `/inference` have moved to netfs (file tree). The data-base-translator SPEC plans the netfs migration in phase 2+ (`/db/status`, `/db/runs/<id>`), not yet delivered. This is consistent with the roadmap but creates a temporary asymmetry.

### 3.4 End-to-end data flow

1. **User prompt** → `/inference/prompt` (write) → parsed as `request` JSON (type 1)
2. **Submission** → `/orchestrate` (write descriptor) → scheduler mounts/drives `/llm1..N`
3. **Compute** → each `/llm<N>`: topology → input → forward pass → output read
4. **Persistence** → each instance written to `/db` (`runs` + `run_instances`) upon collection
5. **Aggregation** → majority/mean → `result` JSON (type 3) served by `/orchestrate/result`
6. **Learning loop** → autolearn archives confident runs → curate → train → eval → canary → promote/rollback
7. **Software loop** → signed releases → canary → fleet → auto rollback (phases 8.1-8.5)
8. **Holistic interface** → `/agent` bridges prompt → orchestrator agent loop
9. **External API** → `gnuai-api :18080` exposes `/run`, `/feedback`, `/metrics`, `/health`, `/agent`, `/train`

### 3.5 Numerical limits and consistency

| Parameter | Value | Consistency |
|---|---|---|
| Max `/db` line size | 256 KiB | ✅ Larger than `/orchestrate` (64 KiB) — the db carries the big payloads |
| Max `/orchestrate` line size | 64 KiB | ✅ Tied to `ORC_MAX_INPUT` = 64 values |
| Max instances per run | 64 | ✅ Consistent with the deployed `/llm1..32` fleet |
| Max values per input | 64 | ✅ Matches the neuron command limit (1023 bytes) |
| Max neurons/layer (dense) | 65 535 | ✅ uint16, consistent with `.nn` v2 |
| Max neurons/layer (sparse) | 1 000 000 | ✅ `.nn` v3, 10^12 logical params |
| httpfs blocks | 64 KiB | ⚠️ Known limit: large HF files are truncated at the first window (documented in inference SPEC §12) |

---

## 4. Architecture strengths

1. **Clean separation of concerns**: each translator has a frozen contract, independently testable (stdio verification mode on any POSIX). No cross-dependency outside POSIX nodes.
2. **« contrat = donnée lisible » discipline**: contract violations are JSON responses (`invalid`, `duplicate`), never crashes or POSIX errors. Uniform across `/db`, `/orchestrate`, `/llm`.
3. **Complete closed loops**: self-training (phases 7.1-7.5) and self-upgrade (8.1-8.5) with mandatory human review for code (8.5) and shadow evaluation before promotion (7.4-7.5).
4. **Sovereignty addressed**: uniform GPLv3+, reproducible build (`SOURCE_DATE_EPOCH`), CycloneDX SBOM, internal mirrors, automated license tests.
5. **Dual CI**: Linux (fast, 5 translators + benchmarks) + Hurd QEMU (real, mount + loadtest).

## 5. Points of attention

1. **GNU-AI-SOFTWARE's README.md is a splash image** — entry-point documentation is lacking at the meta-repository level.
2. **trivfs/netfs asymmetry**: `/db` remains in trivfs (phase 1) while `/orchestrate` and `/inference` are in netfs. The SPEC plans the migration but it is not delivered.
3. **httpfs truncation at 64 KiB**: large corpus files (HF LFS) are partially ingested. Documented workaround (split + local server) but not structurally fixed.
4. **launch_inference.py**: non-atomic writes, second-resolution keys, `file://` accepted — 4 findings open since the 2026-12-20 review.
5. **PostgreSQL in trust** in install.sh: acceptable for dev/test, to be hardened for production (phase 9.3 plans TLS + pgcrypto).

---

## 6. Main recommendations

### 🔴 Recommendation 1 — Finalize the netfs migration of `/db` and harmonize the nodes

`/db` is the only major node still in trivfs (phase 1) while `/orchestrate` and `/inference` are in netfs with a file tree (`/orchestrate/status`, `/inference/prompt`, etc.). The data-base-translator SPEC plans `/db/status`, `/db/runs/<id>`, `/db/training_data/<id>` in netfs. **Deliver this migration** to uniformize pure-POSIX access to all nodes, simplify clients (no more line-by-line protocol on the read side), and allow status streaming as on `/orchestrate`.

### 🟡 Recommendation 2 — Harden launch_inference.py before multi-user use

The 4 findings from the 2026-12-20 review are still open: non-atomic write of `workspace.json` (corruption risk), second-resolution timestamp keys (collision), `fetch_url` accepts `file://` (local file read), `auto_ingest` blocked by an unreachable URL. **Apply the recommended fixes** (atomic write `os.replace` + `flock`, microseconds, `http(s)://` restriction, broad `try/except`) before scaling beyond ~50 concurrent users.

### 🟢 Recommendation 3 — Document the entry contract of GNU-AI-SOFTWARE

The meta-repository's `README.md` is reduced to a splash image. **Write a proper README** pointing to `docs/SYNTHESE.md`, `docs/GUIDE-VM.md`, `scripts/install.sh` and the Vsora roadmap — it is the entry point of the whole project for a newcomer.

---

## 7. Conclusion

The GNU AI stack architecture is **consistent and mature**: six translators with frozen contracts, testable on any POSIX, a uniform error-handling discipline (readable statuses, never crashes), complete self-training and self-upgrade closed loops, and exemplary governance (reviews, load tests, dual CI, sovereignty). The three recommendations above are priority refinements, not blocking flaws.

**Report generated on 2026-12-20 — Chief Engineer Review.**
