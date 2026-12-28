# Load test results — 2026-12-20

Scenario: `.opencore/loadtest/loadtest-multi-users.sh`

## Phase 1 — 30 concurrent users (host)

- 30 users `load01..load30` created, each with its own `launch_inference.py`.
- 30 parallel processes (`xargs -P 30`): `init` + `inbox` + `db put` + `db get`.
- **Result: 30/30 OK in 2.52 s** — each user gets back its own value
  (`db get contexte` → `loadNN`), isolated workspaces (`/home/loadNN/workspace`).

## Phase 2 — 20 concurrent `/db` writes (GNU/Hurd VM, QEMU)

- 20 parallel `inference --batch` clients (`xargs -P 20`), each
  `/db put loadtest-NN …` via the db-translator → PostgreSQL 19.
- **Result: 20/20 « enregistré dans /db » in 6.49 s** (~3.1 writes/s
  in parallel, ~6.5 s latency for 20 full SSH+translator sessions).
- Persistence verified on the SQL side: `select count(*) from feedback where
  source_url='cli://db-put'` → **22 rows** (20 load + 2 manual tests).

## Summary

| Phase | Load | Result | Duration |
|---|---|---|---|
| Workspace users | 30 concurrent | 30/30 isolated OK | 2.52 s |
| /db writes (PostgreSQL via translator) | 20 concurrent | 20/20 OK | 6.49 s |

No failure, no `workspace.json` corruption observed at this scale.
The code review (`.opencore/reviews/review-2026-12-20.md`) nevertheless recommends
a `flock` lock + atomic write (`os.replace`) before scaling beyond ~50 concurrent
users on the same JSON store.

## Phase 3 — stress `launch_inference.py` (same user, shared JSON store)

- 100 × concurrent `db put` (xargs -P 50) on a single user:
  - **before fix**: 100 commands OK but **3/100 keys persisted**
    (lost updates, read-modify-write race);
  - **after fix** (flock + os.replace + µs keys): 100/100 OK in 2.1 s,
    **100/100 keys persisted**, valid JSON.
- 30 users × 4 requests (`inbox`, `db put`, `db get`, `inbox list`):
  120 requests in 2.58 s → **46.5 req/s**, 30/30 completed, isolation OK.

## Phase 4 — `auto` and `url` robustness

- `url file:///etc/shadow` → refused (« schéma refusé, http/https uniquement »).
- `auto` with 2 dead URLs → 2 « échec » lines, then « 0 chargée, 2 échec(s) », exit 0.

## Phase 5 — 100 users (2026-12-20, post-fixes)

- 100 users `load01..load100`, 4 requests each (`init`, `inbox`, `db put`,
  `db get`) in parallel (xargs -P 100): **400 requests in 9.1 s → 43.8 req/s**,
  isolation verified **100/100** (each `db get` returns its own value).
- Stress: 100 users × 10 `db put` = **1000 requests in 26.3 s → 38.0 req/s**,
  **0 failures, 100/100 users with 10/10 keys persisted** (flock lock + atomic write
  + microsecond keys hold at this scale).
