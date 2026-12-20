<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# Revue d'architecture globale — Chief Engineer Review

**Date** : 2026-12-20
**Périmètre** : `GNU-AI-SOFTWARE` (v0.2.0), `launch_inference.py`, les six translators (`data-base`, `neuron`, `orchestrator`, `httpfs`, `inference`, `agent`), contrats des nœuds POSIX `/db`, `/inference`, `/orchestrate`, `/llm1..N`, `/agent`, `/web`.
**Méthode** : lecture complète des README/SPEC/contrats, analyse croisée des flux de données inter-translators, vérification des limites et cohrences de protocoles.

---

## 1. Vue d'ensemble de GNU-AI-SOFTWARE

### 1.1 Rôle du dépôt

`GNU-AI-SOFTWARE` est le dépôt **orchestrateur de la distribution** : il ne contient pas de code C de translator, mais tout l'outillage de build, déploiement, CI, benchmarks, tests de souveraineté et documentation transverse. C'est le « meta-paquet » qui installe et monte la pile complète sur une VM Hurd.

### 1.2 Structure

| Répertoire | Contenu | Évaluation |
|---|---|---|
| `README.md` | Splash image uniquement (271 octets) | ⚠️ Pas de doc d'entrée — le vrai README est dans `docs/SYNTHESE.md` |
| `VERSION` | `0.2.0` — semver unique, source de vérité | ✅ conforme à `docs/VERSIONING.md` |
| `scripts/` | 17 scripts (1994 lignes) : install, release, deploy-canary, promote-fleet, rollback-fleet, SBOM, tests | ✅ Couvre tout le cycle de vie (phases 7-9) |
| `deploy/` | `mirrors/` (souveraineté réseau), `prometheus/` (métriques + alerting) | ✅ Phase 9.4/9.5 adressée |
| `benchmarks/` | `unit-tests.sh`, `loadtest-hurd.sh`, `security-tests.sh`, `neuron-microbench.c` | ✅ Harnais complet, seuils de non-régression |
| `docs/` | 9 documents : SYNTHESE, SOUVERAINETE, VERSIONING, feuille de route Vsora, GUIDE-VM, BENCHMARKS, etc. | ✅ Documentation vivante et à jour |
| `src/` | `debuglog.c`/`debuglog.h` — logging partagé | ✅ Utilitaire minimal |
| `.github/workflows/check.yml` | CI Linux (5 translators) + Hurd QEMU (build + unit + loadtest) | ✅ Double CI host/VM |
| `.opencore/` | `reviews/`, `loadtest/`, `tests/` — revues et tests internes | ✅ Gouvernance en place |

### 1.3 install.sh — point d'entrée critique

`scripts/install.sh` (318 lignes) est le script de montage complet. Il :
1. Configure APT (Hurd ports sid + unreleased)
2. Installe les dépendances (gcc, PostgreSQL, libpq, libcurl, libmicrohttpd)
3. Crée la base `gnuai` + user `gnuai` (trust localhost)
4. Compile les 6 translators via `build_repo()`
5. Monte les nœuds : `/db`, `/orchestrate`, `/agent`, `/web`
6. Lance `gnuai-api` sur le port 18080
7. Vérifie chaque nœud (status, modèle chargé sur `/llm1..N`)

**Points forts** : idempotent (`settrans -g` avant `-a`), vérifications post-montée, chargement du modèle sur tous les `/llm`.
**Point de vigilance** : la base PostgreSQL est créée en `trust` (dev/test uniquement — commenté dans le code).

---

## 2. launch_inference.py — workspace ontologique personnel

### 2.1 Rôle

Script Python autonome (398 lignes, exécutable `~/launch_inference.py`) qui gère un **workspace ontologique GTD** dans `~/workspace` avec 5 branches (`inbox`, `projets`, `casquettes`, `developpement-personnel`, `contexte`) et une base JSON dans `~/db/workspace.json`.

### 2.2 Commandes

`init`, `note`, `list`, `branche`, `db put/get`, `url`, `auto`, `install-cron`, `inbox`, `projet`, `casquette`.

### 2.3 Cohérence avec la pile Hurd

Le script partage le point de montage `~/db` avec le `data-base-translator` Hurd (même répertoire `~/db`, mais fichier `workspace.json` distinct de la base PostgreSQL). C'est un **client léger** du paradigme « tout est fichier » : il écrit/lie des JSON dans `~/db` comme le ferait un utilisateur du nœud `/db`.

### 2.4 Findings (hérités de la revue 2026-12-20)

- 🔴 `db_save` non atomique, sans verrou → risque de corruption en concurrent
- 🔴 Clé horodatée à la seconde → collision en même seconde
- 🟡 `fetch_url` accepte `file://` → lecture de fichiers locaux
- 🟡 `auto_ingest` : une URL injoignable bloque la file

Ces findings restent valides et sont documentés dans `.opencore/reviews/review-2026-12-20.md`.

---

## 3. Architecture inter-translators et cohérence

### 3.1 Graphe de dépendances

```
launch_inference.py ──► ~/db/workspace.json (local, autonome)
                              │
                              ▼ (même répertoire ~/db, base différente)
                         /db ◄── data-base-translator ──► PostgreSQL
                          ▲         ▲
                          │         │
  /inference ──► /orchestrate ──┘ (écrit runs, run_instances, training_data, etc.)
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

### 3.2 Contrats des nœuds POSIX

| Nœud | Translator | Protocole | Limites clés |
|---|---|---|---|
| `/db` | data-base-translator (trivfs) | 1 ligne JSON in → 1 ligne JSON out | `DBT_MAX_LINE` = 256 Kio, tables gelées : runs, run_instances, training_data, incidents, ingest_jobs, aggregator_state, feedback, models, curated, eval_runs, fix_proposals + users/access_keys/auth_failures |
| `/orchestrate` | orchestrator-translator (netfs) | commande JSON line → status/result en fichiers | `ORC_MAX_LINE` = 64 Kio, `ORC_MAX_INSTANCES` = 64, `ORC_MAX_INPUT` = 64 valeurs |
| `/llm<N>` | neuron-translator (trivfs) | commande texte (topology/input/load/save/gen) → status texte | 2-8 couches, ≤ 65535 neurones/couche (dense), ≤ 1M (sparsique v3), commande ≤ 1 MiB |
| `/inference` | inference-translator (netfs) | arborescence fixe : prompt/request/urls/task/params/status/version | prompt → JSON type 1 parsé, task détecté par regex |
| `/agent` | agent-translator (trivfs) | prompt JSON → /orchestrate agent loop | budget compute configurable, tools allowlist |
| `/web` | httpfs-translator (netfs) | arbre URL → content/headers/status | read-only, 64 Kio blocks, cache MRU 64 entrées |

### 3.3 Cohérence des protocoles ligne-par-ligne

**✅ Cohérent** : `/db` et `/orchestrate` partagent le même paradigme « une ligne JSON en entrée, une ligne JSON en sortie, un curseur par lecteur ». Les réponses d'erreur de contrat sont des statuts lisibles (`{"invalid": "..."}`, `{"duplicate": N}`), jamais des erreurs POSIX fatales — seules les pannes de transport remontent en `EIO`. C'est une discipline uniforme et bien documentée.

**✅ Cohérent** : le trio JSON (request/status/result) entre `inference-translator` et `orchestrator-translator` est gelé dans les deux SPEC respectifs — type 1 (`request` avec prompt/task/urls/params), type 2 (`status` avec run_id/state/instances), type 3 (`result` avec run_id/aggregate_strategy/output/confidence).

**✅ Cohérent** : le contrat orchestrator → neuron est stable : write topologie (`"10,20,5"`), write input (`"0.5,0.3"`), read status (extraction des `[i]: valeur`). La limite `ORC_MAX_INPUT = 64` correspond à la limite de commande du neuron-translator.

**⚠️ Point d'attention** : `/db` est en trivfs (un seul nœud) tandis que `/orchestrate` et `/inference` sont passés en netfs (arborescence de fichiers). La SPEC de data-base-translator prévoit le passage netfs en phase 2+ (`/db/status`, `/db/runs/<id>`), pas encore livré. C'est cohérent avec la roadmap mais crée une asymétrie temporaire.

### 3.4 Flux de données de bout en bout

1. **Prompt utilisateur** → `/inference/prompt` (write) → parse en `request` JSON (type 1)
2. **Soumission** → `/orchestrate` (write descripteur) → scheduler monte/drive `/llm1..N`
3. **Calcul** → chaque `/llm<N>` : topology → input → forward pass → output lu
4. **Persistance** → chaque instance écrite dans `/db` (`runs` + `run_instances`) dès collecte
5. **Agrégation** → majorité/mean → `result` JSON (type 3) servi par `/orchestrate/result`
6. **Boucle d'apprentissage** → autolearn archive les runs confiants → curate → train → eval → canary → promote/rollback
7. **Boucle logicielle** → releases signées → canary → flotte → rollback auto (phases 8.1-8.5)
8. **Interface holistique** → `/agent` bridge prompt → orchestrator agent loop
9. **API externe** → `gnuai-api :18080` expose `/run`, `/feedback`, `/metrics`, `/health`, `/agent`, `/train`

### 3.5 Limites et cohrences numériques

| Paramètre | Valeur | Cohérence |
|---|---|---|
| Taille max ligne `/db` | 256 Kio | ✅ Supérieure à `/orchestrate` (64 Kio) — le db transporte les gros contenus |
| Taille max ligne `/orchestrate` | 64 Kio | ✅ Liée à `ORC_MAX_INPUT` = 64 valeurs |
| Instances max par run | 64 | ✅ Cohérent avec la flotte `/llm1..32` déployée |
| Valeurs max par input | 64 | ✅ Correspond à la limite de commande neuron (1023 octets) |
| Neurones max/couche (dense) | 65 535 | ✅ uint16, cohérent avec `.nn` v2 |
| Neurones max/couche (sparsique) | 1 000 000 | ✅ `.nn` v3, 10^12 params logiques |
| Blocs httpfs | 64 Kio | ⚠️ Limite connue : les gros fichiers HF sont tronqués à la première fenêtre (documenté dans SPEC inference §12) |

---

## 4. Points forts de l'architecture

1. **Séparation des responsabilités nette** : chaque translator a un contrat gelé, testable indépendamment (mode vérification stdio sur tout POSIX). Aucune dépendance croisée en dehors des nœuds POSIX.
2. **Discipline « contrat = donnée lisible »** : les violations de contrat sont des réponses JSON (`invalid`, `duplicate`), jamais des crashs ou des erreurs POSIX. Uniforme sur `/db`, `/orchestrate`, `/llm`.
3. **Boucles fermées complètes** : auto-entraînement (phases 7.1-7.5) et auto-upgrade (8.1-8.5) avec revue humaine obligatoire pour le code (8.5) et évaluation shadow avant promotion (7.4-7.5).
4. **Souveraineté adressée** : GPLv3+ uniforme, build reproductible (`SOURCE_DATE_EPOCH`), SBOM CycloneDX, miroirs internes, tests de licence automatisés.
5. **CI double** : Linux (rapide, 5 translators + benchmarks) + Hurd QEMU (réel, mount + loadtest).

## 5. Points de vigilance

1. **README.md de GNU-AI-SOFTWARE est un splash image** — la documentation d'entrée fait défaut au niveau du dépôt meta.
2. **Asymétrie trivfs/netfs** : `/db` reste en trivfs (phase 1) alors que `/orchestrate` et `/inference` sont en netfs. La SPEC prévoit la migration mais ce n'est pas livré.
3. **Troncature httpfs à 64 Kio** : les gros fichiers de corpus (HF LFS) sont ingérés partiellement. Contournement documenté (split + serveur local) mais pas résolu structurellement.
4. **launch_inference.py** : écritures non atomiques, clés à la seconde, `file://` accepté — 4 findings ouverts depuis la revue 2026-12-20.
5. **PostgreSQL en trust** dans install.sh : acceptable pour dev/test, à durcir pour la production (phase 9.3 prévoit TLS + pgcrypto).

---

## 6. Recommandations principales

### 🔴 Recommandation 1 — Finaliser le passage netfs de `/db` et harmoniser les nœuds

`/db` est le seul nœud majeur encore en trivfs (phase 1) alors que `/orchestrate` et `/inference` sont en netfs avec arborescence de fichiers (`/orchestrate/status`, `/inference/prompt`, etc.). La SPEC de data-base-translator prévoit `/db/status`, `/db/runs/<id>`, `/db/training_data/<id>` en netfs. **Livrer cette migration** pour uniformiser l'accès POSIX pur à tous les nœuds, simplifier les clients (plus besoin du protocole ligne-par-ligne côté lecture), et permettre le streaming de statut comme sur `/orchestrate`.

### 🟡 Recommandation 2 — Durcir launch_inference.py avant usage multi-utilisateurs

Les 4 findings de la revue 2026-12-20 sont toujours ouverts : écriture non atomique de `workspace.json` (risque de corruption), clés horodatées à la seconde (collision), `fetch_url` accepte `file://` (lecture de fichiers locaux), `auto_ingest` bloquée par une URL injoignable. **Appliquer les correctifs recommandés** (écriture atomique `os.replace` + `flock`, microsecondes, restriction `http(s)://`, `try/except` large) avant de monter au-delà de ~50 utilisateurs concurrents.

### 🟢 Recommandation 3 — Documenter le contrat d'entrée de GNU-AI-SOFTWARE

Le `README.md` du dépôt meta est réduit à une image splash. **Rédiger un README digne de ce nom** pointant vers `docs/SYNTHESE.md`, `docs/GUIDE-VM.md`, `scripts/install.sh` et la feuille de route Vsora — c'est la porte d'entrée de tout le projet pour un nouvel arrivant.

---

## 7. Conclusion

L'architecture de la pile GNU AI est **cohérente et mature** : six translators avec des contrats gelés, testables sur tout POSIX, une discipline uniforme de gestion d'erreurs (statuts lisibles, jamais de crash), des boucles fermées d'auto-entraînement et d'auto-upgrade complètes, et une gouvernance (revues, tests de charge, CI double, souveraineté) exemplaire. Les trois recommandations ci-dessus sont des affinages prioritaires, pas des failles bloquantes.

**Rapport généré le 2026-12-20 — Chief Engineer Review.**
