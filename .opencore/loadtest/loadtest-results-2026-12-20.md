# Résultats du test de montée en charge — 2026-12-20

Scénario : `.opencore/loadtest/loadtest-multi-users.sh`

## Phase 1 — 30 utilisateurs concurrents (hôte)

- 30 utilisateurs `load01..load30` créés, chacun avec son `launch_inference.py`.
- 30 processus parallèles (`xargs -P 30`) : `init` + `inbox` + `db put` + `db get`.
- **Résultat : 30/30 OK en 2,52 s** — chaque utilisateur retrouve sa propre valeur
  (`db get contexte` → `loadNN`), workspaces isolés (`/home/loadNN/workspace`).

## Phase 2 — 20 écritures `/db` concurrentes (VM GNU/Hurd, QEMU)

- 20 clients `inference --batch` parallèles (`xargs -P 20`), chacun
  `/db put loadtest-NN …` via le db-translator → PostgreSQL 19.
- **Résultat : 20/20 « enregistré dans /db » en 6,49 s** (~3,1 écritures/s
  en parallèle, latence ~6,5 s pour 20 sessions SSH+translator complètes).
- Persistance vérifiée côté SQL : `select count(*) from feedback where
  source_url='cli://db-put'` → **22 lignes** (20 charge + 2 tests manuels).

## Bilan

| Phase | Charge | Résultat | Durée |
|---|---|---|---|
| Utilisateurs workspace | 30 concurrents | 30/30 isolés OK | 2,52 s |
| Écritures /db (PostgreSQL via translator) | 20 concurrentes | 20/20 OK | 6,49 s |

Aucun échec, aucune corruption de `workspace.json` observée à cette échelle.
La revue de code (`.opencore/reviews/review-2026-12-20.md`) recommande néanmoins
un verrou `flock` + écriture atomique (`os.replace`) avant de monter au-delà
de ~50 utilisateurs concurrents sur la même base JSON.
