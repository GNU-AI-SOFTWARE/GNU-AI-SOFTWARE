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

## Phase 3 — stress `launch_inference.py` (même utilisateur, base JSON partagée)

- 100 × `db put` concurrentes (xargs -P 50) sur un seul utilisateur :
  - **avant correctif** : 100 commandes OK mais **3/100 clés persistées**
    (mises à jour perdues, race read-modify-write) ;
  - **après correctif** (flock + os.replace + clés µs) : 100/100 OK en 2,1 s,
    **100/100 clés persistées**, JSON valide.
- 30 utilisateurs × 4 requêtes (`inbox`, `db put`, `db get`, `inbox list`) :
  120 requêtes en 2,58 s → **46,5 req/s**, 30/30 terminés, isolation OK.

## Phase 4 — robustesse `auto` et `url`

- `url file:///etc/shadow` → refusé (« schéma refusé, http/https uniquement »).
- `auto` avec 2 URL mortes → 2 lignes « échec », puis « 0 chargée, 2 échec(s) », exit 0.
