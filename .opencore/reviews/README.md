# Revues de code GNU-AI-SOFTWARE — index (2026-12-20)

Revues menées par agent (équipes `.opencode/agents`), rapports détaillés :

| Équipe | Rapport | Findings clés |
|---|---|---|
| kernel-team | `kernel-team-review.md` | 14 findings (4 haute) — concurrence Hurd, C23, 14 `strcpy`/`sprintf` non sûrs, mot de passe root en clair dans scripts VM |
| offensive-team | `offensive-team-review.md` | 6 graves — injection shell (`system()` dans `cmd_workflow`, `fetch_url_h`), SSRF total (httpfs), redirect non revalidé, conninfo DB loggé en clair |
| pqc-team | `pqc-team-review.md` | 5 (4 faibles, 1 info) — comparaison SHA-256 bien constant-time ; PRNG xorshift32 non-secret à documenter |
| verification-team | `verification-team-review.md` | 18 gaps — CI manquante (agent/neuron-translator), pas de fuzz httpfs, pas de tests de charge en CI |
| chief / reporter | `chief-architecture-review.md` | architecture globale + 3 recommandations (netfs `/db`, durcir `launch_inference.py`, vrai README) |
| (focus) | `review-2026-12-20.md` | 4 bugs `launch_inference.py` — **corrigés et vérifiés** (voir ci-dessous) |

## Correctifs appliqués à `launch_inference.py` (2026-12-20)

1. ✅ Écriture atomique (`tmp` + `os.replace`) + verrou `fcntl.flock` couvrant
   tout le cycle lecture-modification-écriture (`db_lock`) — test : 100 `db put`
   concurrentes (P=50) → **100/100 clés persistées** (3/100 avant).
2. ✅ Clés horodatées aux microsecondes (`%Y%m%dT%H%M%S%f`).
3. ✅ `fetch_url` refuse tout schéma autre que `http(s)://` (`file://` testé).
4. ✅ `auto` attrape `(Exception, SystemExit)` par URL : 2 URL mortes →
   rapport « 0 chargée, 2 échec(s) », exit 0, la file continue.

Script redéployé : hôte (claire, marie, coralie, load01..30) + VM (`/root/launch_inference.py`).
