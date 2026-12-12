<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# Prochaines phases — GNU AI (après A1b/A3/B3/A4/B4 + phase 4 neurone + autolearn)

> **État au 2026-11-30** : pile complète livrée et sur `main` —
> orchestrateur netfs (A1b), replay/history (A3), ingestion multi-sources
> idempotente + cron (B3), scores + poids appris + `auto` + `watch` (A4),
> feedback `/good` `/bad` + `--from-feedback` + modèles versionnés (B4),
> neurone sparsique 10^12 paramètres `.nn` v3 (phase 4), boucle
> d'auto-apprentissage `autolearn` avec 32 `/llm` (run 32/32 OK,
> `autolearn://run-13` archivé), `/stats` avec flotte /llm1..32.
> Benchmarks VM : forward dense 75,9 µs, forward sparsique 10^12
> 200 ms, run 32 instances ~1 s (`/root/benchmarks/RESULTS.md`).

## C — Prochaines phases proposées

### C1 — Benchmarks automatisés en CI Hurd
- Script `bench32.sh` + résultats JSON/MD versionnés dans le dépôt
  (répertoire `benchmarks/`), rejoués à chaque build de la VM.
- **Acceptation** : `make check` publie un rapport de perf comparatif
  (seuils de non-régression : forward dense < 200 µs, run 32 < 10 s).

### C2 — Persistance des poids appris côté neurone (vrai entraînement) ✅ livré (v5)

- `.nn` **v5** : payload v4 + trailer 48 octets `TRN5` (lr, epochs, loss
  finale, timestamp) ; v2/v3/v4 restent chargeables, v1 rejeté ;
  commande `traininfo <lr> <epochs> <loss>` + ligne `Trained (v5):` dans
  l'état du nœud (test_model.c, fuzz seed v5).
- `train-from-db.py` : backprop SGD, lit aussi les transcriptions
  `agent://run-N` (goal → answer), écrit du v5, `--archive` versionne
  le modèle dans la table `models` (version = max+1).
- Vérifié de bout en bout sur la VM Hurd : trainer → v5 → `load` sur
  /llm1 → `Trained (v5): lr=0.5, epochs=15, final loss=1.8e-06`.
- Actuellement les poids sont pseudo-aléatoires déterministes ; B4
  versionne le modèle mais n'entraîne pas. Ajouter un `train` côté
  neuron-translator (rétropropagation sur les exemples `autolearn://`
  et `feedback://`), nouveau format `.nn` v4.
- **Acceptation** : après N passes sur un jeu fixe, la loss baisse
  mesurable ; le modèle v4 rechargeable redonne des sorties stables.

### C3 — Flotte 32 /llm permanente + sharding du modèle 10^12 ✅ livré (2026-11-30)
- `mistral-vm-debian-hurd/scripts/guest-boot-translators.sh` monte au boot
  /db, /llm1..32, /orchestrate (avec `--no-mount` : la flotte est déjà
  montée, un `settrans -a` de l'orchestrateur échouerait EBUSY), /api, /web.
- `{"command": "shard", ...}` découpe le modèle en slices chaînées
  (`load` + `slice A:B` + `input` sur chaque /llm).  Les frontières de
  slices ne peuvent tomber que derrière une couche dont la largeur tient
  dans un vecteur d'entrée (ORC_MAX_INPUT = 64) : un modèle 10^12 se
  charge et tourne en local, mais le chaînage texte ne peut répartir que
  des couches intermédiaires ≤ 64 (ex. 64,10^6,64,10^6,64,10 ≈ 2.56×10^8
  poids logiques sur 3 shards).
- **Acceptation** : `tests/test_shard_big_e2e.sh` sur la VM Hurd — forward
  shardé (3 slices sur /llm1..3) == forward local complet sur /llm1 à
  1e-6 (diff max mesurée : 0) ; flotte /llm1..32 montée au boot.

### C4 — API HTTP/JSON au-dessus de /orchestrate et /db
- Petit translator HTTP (ou CGI côté Hurd) exposant `POST /run`,
  `GET /watch`, `POST /feedback`.
- **Acceptation** : `curl` contre la VM répond en JSON ; contrats
  identiques au protocole fichiers.

### C5 — Observabilité : métriques Prometheus-style
- `/metrics` sur /orchestrate et /inference : runs, latence, incidents,
  poids appris, autolearn archivés.
- **Acceptation** : scrape régulier sur la VM, compteurs cohérents avec
  la base.

### C6 — Robustesse : reconnexion /db, re-jeu des runs en file d'attente
- File d'attente persistée des descripteurs (reprise après crash du
  translator), reconnexion automatique PostgreSQL.
- **Acceptation** : tuer le translator mid-run, le relancer → le run
  reprend ou est rejoué, aucun trou dans `runs`.

## F — Post-0.1.2 livrées (2026-11-30, cette session)

- **F1 — World-agent** ✅ livré (orchestrator `{"command": "agent"}` v1+v2 :
  vote flotte `"fleet": N`, `web_get` via /web, `node_write` sandboxé,
  `agent://run-N`, métriques `gnuai_agent_*`, tests host + VM Hurd)
- **F2 — Sécurité/robustesse projet** ✅ livré : injection `system()` /
  `where_val` / 404 API corrigées, race threads orchestrator, stack
  overflow inference, stash stdin, dirent overflow, deadlock `..` et
  HTTP 414/405 ; `benchmarks/security-tests.sh` (+ `--asan`) ALL OK
- **C2 — `.nn` v5** ✅ livré (voir section C2)
- **Outils VM** ✅ `scripts/sync-to-vm.sh` (sync host→VM + build)

## D — Prochaines phases (tests, benchmarks, industrialisation)

### D1 — Harnais de benchmarks versionné (fait, à pérenniser)
- `GNU-AI-SOFTWARE/benchmarks/` : `unit-tests.sh` (26 tests), `neuron-microbench.c`,
  `loadtest-hurd.sh` ; résultats de référence dans `docs/BENCHMARKS.md`.
- **Acceptation** : un `sh benchmarks/unit-tests.sh` vert sur hôte et VM ;
  seuils de non-régression dans le loadtest (latence run 32 < 2 s, débit > 60 runs/min).

### D2 — CI multi-plateforme
- GitHub Actions : build + `make check` sur Linux pour les 5 translators,
  job séparé VM Hurd (QEMU) pour les mêmes tests + loadtest.
- **Acceptation** : badge vert sur `main`, artefacts de benchmark publiés.

### D3 — Tests de charge continus
- Loadtest Hurd en cron sur la VM, courbe de débit historisée,
  alerte si régression > 20 %.
- **Acceptation** : 7 jours de courbes sans chute inexpliquée.

### D4 — Fuzz des contrats de fichiers/commandes
- Fuzzer maison (ou libFuzzer) sur `network_load` (.nn v2/v3/v4) et sur
  les parsers de commandes /db, /orchestrate, neurone.
- **Acceptation** : 0 crash en 1 h de fuzz ; rejets propres (EINVAL) uniquement.

### D5 — Revue de code systématique + sanitizers en CI
- ASan/UBSan sur tous les tests C en CI (déjà propre localement en 0.1.2).
- Revue documentée des translators Hurd (threads, arènes statiques).

## E — Feuille de route post-0.1.2 (2026-11-30)

Ordre conseillé, chaque phase a un critère d'acceptation mesurable :

1. **E1 — CI verte multi-plateforme** ✅ livrée (`.github/workflows/check.yml` : job Linux 5 translators + `unit-tests.sh` + micro-bench, job Hurd QEMU + `loadtest-hurd.sh`)
   GitHub Actions : build + `benchmarks/unit-tests.sh` (26 tests) sur Linux,
   job QEMU Hurd pour les mêmes tests + `loadtest-hurd.sh` avec seuils
   (latence run-32 < 2 s, débit > 60 runs/min). Badge sur `main`.
2. **E2 — Vrai entraînement** ✅ livré (inference-translator 0.1.2 : `/entrainement --train`)

   **Objectif** : passer d'un réseau à poids pseudo-aléatoires
   déterministes à un modèle réellement appris, sans jamais modifier de
   poids pendant l'inférence (contrat gelé du neuron-translator : la
   plasticité reste un composant externe qui émet des `.nn`).

   - **Trainer externe** `scripts/train-from-db.py` (inférence-translator
     ou GNU-AI-SOFTWARE/scripts) : lit les paires (entrée, sortie) de
     `/db` `training_data` (`autolearn://`, `feedback://`,
     `conversation://`), entraîne par rétropropagation (SGD + momentum,
     loss MSE ou cross-entropy) sur le format `.nn`, écrit un `.nn` v5.
   - **Format `.nn` v5** : rétrocompatible (v2/v3/v4 chargeables, v1
     rejeté) ; v5 ajoute les hyperparamètres d'entraînement (lr, epochs,
     loss finale) dans le bloc dynamique, pas de changement de layout
     des poids.
   - **Versionnage** : chaque modèle entraîné est archivé dans `/db`
     table `models` (name, version, payload hex), version = max+1.
   - **Déploiement** : `load /path/model.nn` sur les /llm1..32 ; le
     orchestrateur relit `models` pour choisir la version courante.
   - **Boucle complète** : run → score (A4) → autolearn archive →
     E2 entraîne → nouveau modèle versionné → déployé → meilleur score.
   - **Acceptation** : (a) loss en baisse monotone sur un jeu fixe de
     100 paires, mesurable dans le log du trainer ; (b) après N
     feedbacks positifs, `/reply` classe la bonne source en rang 1 sur
     un jeu de requêtes fixe (test déterministe) ; (c) `make check`
     toujours vert, v2/v3/v4 loadables ; (d) benchmark : le forward
     entraîné n'est pas plus lent que le forward pseudo-aléatoire
     (même arène, pas d'allocation dans le passe avant).
3. **E3 — Sharding du modèle sur la flotte** ✅ livré (neuron `slice A:B` + orchestrator `{"command": "shard", ...}`)
   Les couches 1..L-1 du modèle sont découpées en N tranches contiguës ; la tranche i tourne sur /llm i+1
   (`load`, `slice A:B`, `input`), la sortie de chaque tranche est l'entrée de la suivante.
   Acceptation vérifiée : sortie shardée (3 tranches, VM Hurd) identique au forward local à 1e-6 près
   (`tests/test_slice.c` neurone, `tests/test_shard.c` orchestrateur, E2E QEMU).
4. **E4 — API HTTP/JSON** ✅ livré (httpfs-translator : binaire `gnuai-api`)
   `gnuai-api --port 8080 --orchestrate /orchestrate --db /db` sert en HTTP/JSON :
   `POST /run` `/watch` `/conversation` `/shard` `/replay` `/autolearn` → `/orchestrate`,
   `POST /feedback` → `/db`, `GET /status` `/history` `/health`, 404 JSON propre.
   Le corps de la requête EST la commande écrite sur le nœud ; la réponse du nœud est
   renvoyée telle quelle en `application/json`. Vérifié en E2E sur la VM QEMU
   (`tests/test_api.sh` host 9/9, E2E : POST /run → run_id 1, POST /shard → sortie
   identique au forward local).
5. **E5 — Observabilité** ✅ livré (`{"command": "metrics"}` sur /orchestrate + `GET /metrics` sur gnuai-api)
   Compteurs Prometheus (`text/plain; version=0.0.4`) issus du stockage (mem et /db) :
   `gnuai_runs_total`, `gnuai_run_instances_total`, `gnuai_incidents_total`,
   `gnuai_learned_weights_total`, `gnuai_training_records_total`, `gnuai_models_total`,
   `gnuai_current_run_id`, `gnuai_instances_online`. Vérifié en E2E VM QEMU.
   Reste : charge continue en cron VM avec alerte de régression > 20 % (D3).
6. **E6 — Fuzz + robustesse** ✅ fuzz livré (reprise sur crash = descripteurs persistés + `replay`, couvert par A3/test_pg.sh)
   - neuron-translator `tests/fuzz.sh` + drivers `fuzz_nn`/`fuzz_cmd` : mutation de `.nn` v2/v3/v4
     et des commandes ; 2000 mutations x 4 drivers, **0 crash** (host + VM Hurd), rejets EINVAL propres.
   - orchestrator-translator `tests/fuzz.sh` + `fuzz_orc` : 300+ mutations de commandes JSON,
     0 crash, rejets `invalid` propres. `ITERS=100000` pour un soak long.
   - **File d'attente busy** (debug E5/E6) : un run soumis pendant un run actif n'est plus
     rejeté `{"busy": true}` — il est persisté dans `/db` et enfilé (FIFO bornée, 16),
     démarré à la fin du run courant ; réponse `{"state": "queued", "position": N}`.
     Vérifié host (test_shard) et VM via `POST /run` ×3 → submitted/queued/queued,
     `gnuai_runs_total 3`, `gnuai_runs_rejected_busy_total 0`.
   - Reprise sur crash : chaque run est persisté dans `/db` à la soumission (A3) et `replay`
     le rejoue après redémarrage du translator (couvert par test_pg.sh contre PostgreSQL).
7. **E7 — Documentation vivante** : BENCHMARKS.md régénéré à chaque
   release, SYNTHESE.md à jour, changelog par version (0.1.3…).

## Compte rendu — où en est le projet (2026-11-30, release 0.1.2)

| Couche | État | Preuve |
|---|---|---|
| neuron-translator | v1.0 + phase 5 sparsique 10^12 (`.nn` v3) + **v4 brain-inspired** (leaky, rec, mod, énergie, rate, vote) | `make check` 3/3 hôte+VM ; 1 001 002 000 000 params logiques, 31 Mio sur disque |
| data-base-translator | contrat gelé + A3 select + B3 ingest_jobs + A4 aggregator_state + B4 feedback/models | `make check` 4/4 hôte+VM |
| orchestrator-translator | netfs, A3 replay/history, A4 scores/auto/watch, autolearn, **conversation 32 /llm** | `make check` 5/5 hôte+VM ; run 32/32 done, `conversation://run-18` archivé |
| inference-translator | B3 `--from`, B4 `/good` `/bad` `--from-feedback`, `/stats` flotte 32 | `make check` 6/6 hôte+VM |
| benchmarks | `benchmarks/unit-tests.sh` 26/26 Linux, 23/23 Hurd ; charge 117 runs/min à 32 instances | `docs/BENCHMARKS.md`, `/root/benchmarks/` |

Boucle d'apprentissage complète : run → score (A4) → autolearn archive
les runs confiants → `--from-feedback` ré-ingère → modèle versionné
(B4) ; les 32 instances conversent (`conversation`) et tout est stocké
dans `/db`. Prochaine marche la plus utile : **E1** (CI verte), puis
**E2** (vrai entraînement).

---

## Compte rendu — mise à jour 2026-12-03 (phases 7 et 8 livrées)

La feuille de route Vsora (`feuille-de-route-vsora-datacenter.md`) est
la source de vérité à jour ; ce fichier reste l'historique. État courant :

| Phase | État | Preuve |
|---|---|---|
| 7.1–7.5 auto-entraînement | ✅ | `test_autolearn_e2e` (VM), `test_curate_e2e` (VM), `test_train(_e2e)`, `test_eval(_e2e)`, `test_promote(_e2e)` — hôte 19/19 make check inference, 0 skip |
| 8.1 releases signées | ✅ | `test_release.sh` : checksum + signature vérifiés à l'ingestion, tampered rejeté (rc=4) |
| 8.2 canary nœud | ✅ | `test_deploy_canary.sh` : checks+fuzz+security sur le nœud, bench > 20 % rejette |
| 8.3 rollout flotte | ✅ | `test_promote_fleet.sh` : 3/3 nœuds, étapes tracées dans `/db` |
| 8.4 rollback auto | ✅ | `test_rollback_fleet.sh` : rollback < 60 s, nœuds restaurés |
| 8.5 auto-amélioration | ✅ | `test_proposals.sh` : aucune fusion sans revue humaine + tests verts |

**Reste** : phase 9 (data center souverain) — 9.2 multi-tenant, 9.3
chiffrement, 9.4 métriques/alerting, 9.5 build reproductible sont
codables ; 9.1 (réseau 400 GbE) et phase 0 (silicium Vsora) bloqués
sans le chip.
