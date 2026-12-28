# GNU-AI-SOFTWARE code reviews — index (2026-12-20)

Reviews conducted by agent (teams `.opencode/agents`), detailed reports:

| Team | Report | Key findings |
|---|---|---|
| kernel-team | `kernel-team-review.md` | 14 findings (4 high) — Hurd concurrency, C23, 14 unsafe `strcpy`/`sprintf`, root password in clear in VM scripts |
| offensive-team | `offensive-team-review.md` | 6 severe — shell injection (`system()` in `cmd_workflow`, `fetch_url_h`), total SSRF (httpfs), redirect not revalidated, DB conninfo logged in clear |
| pqc-team | `pqc-team-review.md` | 5 (4 low, 1 info) — SHA-256 comparison properly constant-time; non-secret xorshift32 PRNG to document |
| verification-team | `verification-team-review.md` | 18 gaps — missing CI (agent/neuron-translator), no httpfs fuzz, no load tests in CI |
| chief / reporter | `chief-architecture-review.md` | overall architecture + 3 recommendations (netfs `/db`, harden `launch_inference.py`, real README) |
| (focus) | `review-2026-12-20.md` | 4 bugs in `launch_inference.py` — **fixed and verified** (see below) |

## Fixes applied to `launch_inference.py` (2026-12-20)

1. ✅ Atomic write (`tmp` + `os.replace`) + `fcntl.flock` lock covering
   the whole read-modify-write cycle (`db_lock`) — test: 100 concurrent `db put`
   (P=50) → **100/100 keys persisted** (3/100 before).
2. ✅ Keys timestamped to the microsecond (`%Y%m%dT%H%M%S%f`).
3. ✅ `fetch_url` rejects any scheme other than `http(s)://` (`file://` tested).
4. ✅ `auto` catches `(Exception, SystemExit)` per URL: 2 dead URLs →
   report « 0 chargée, 2 échec(s) », exit 0, the queue continues.

Script redeployed: host (claire, marie, coralie, load01..30) + VM (`/root/launch_inference.py`).
