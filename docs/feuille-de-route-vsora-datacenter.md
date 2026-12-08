<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# Feuille de route — LLM GNU/Hurd moderne sur puces Vsora (data center)

> **Statut** : proposition (2026-12), à valider. Supersède/complète
> `prochaines-phases.md` pour la cible « puce française + data center ».
> Chaque phase a un critère d'acceptation mesurable, comme le reste du projet.

## Vision

Faire de la pile de translators GNU/Hurd un **LLM moderne, novateur et
souverain**, tournant sur un **portage de GNU/Hurd sur les puces
d'inférence françaises Vsora** (architecture AD1028, famille Jotunn),
déployé en **data center**, avec deux boucles fermées :

- **auto-entraînement** : le système collecte, cure et intègre ses
  propres données, réentraîne le modèle et ne promeut une version que si
  elle gagne sur les évaluations ;
- **auto-upgrade** : le système déploie lui-même les nouvelles versions
  de ses translators (canary → flotte) et se rollback tout seul en cas
  d'incident.

```
prompt → /inference → /orchestrate → /llm1..N (Vsora AD1028) → /db (PostgreSQL cluster)
            ↑__________________________↓
   auto-train : /web + feedback → training_data → trainer → models (versionné)
                → évaluation auto → promotion/rollback
   auto-upgrade : nouvelles versions des translators → canary → /db → flotte
                → tests auto (make check + fuzz + sécurité) → rollback si incident
```

## Cible matérielle — Vsora (à valider par benchmark)

- Startup française (Meudon-la-Forêt, fondée en 2015), architecture
  **AD1028** « software-defined hardware », puce **Jotunn8** : gravure
  5 nm (TSMC), ~288 Gio de HBM3e (8 Tio/s), > 3 200 TFLOPS revendiqués,
  consommation réduite revendiquée, cible explicite : **inférence de
  grands modèles en data center**.
- **Prudence** : ce sont des chiffres communiqués par le fabricant. La
  phase 0.3 consiste à les mesurer réellement (tokens/s, p95, conso/W)
  sur silicium vs émulateur, avant tout engagement d'architecture.
- **Datasheet officielle** : demande en cours auprès de VSORA ; à déposer
  dans `docs/vsora/` à réception (voir `docs/vsora/README.md` pour la
  provenance et les conditions de licence).
- **Conséquence de conception** : Vsora vise l'**inférence** ; le
  préentraînement massif reste sur cluster externe (GPU ou ferme dédiée),
  la pile Hurd/Vsora sert le **serving**, l'orchestration et les boucles
  d'auto-entraînement incrémental (fine-tuning, feedback, distillation).

## Principes directeurs (hérités du projet)

1. Un translator = un contrat gelé (SPEC.md), testé sur hôte Linux **et**
   sur la cible (VM/émulateur puis silicium Vsora).
2. Les poids ne changent que via `load` d'un fichier versionné ; tout
   artefact (modèle, release logicielle, config) est versionné dans `/db`.
3. Sécurité et robustesse en continu : fuzz, ASan/UBSan, suite
   `security-tests.sh`, revue des translators à chaque phase.
4. Benchmarks publiés à chaque release (`docs/BENCHMARKS.md`).
5. GPLv3+, C23/POSIX, zéro dépendance externe pour les cœurs.

---

## Phase 0 — Portage de GNU/Hurd sur Vsora (dépôt `hurd`)

| Sous-phase | Livrables | Acceptation |
|---|---|---|
| 0.1 Émulateur/simulateur AD1028 | Cible QEMU-like ou simulateur du jeu d'instructions Vsora + harness CI | `make check` de la pile GNU AI tourne dans l'émulateur |
| 0.2 Boot gnumach | Portage du micro-noyau (SMP, ordonnancement, mémoire) sur l'ISA Vsora | Boot « hello world » + shell Hurd dans l'émulateur |
| 0.3 Pilotes | HBM3e comme mémoire, contrôleur réseau (100/400 GbE), NVMe, IOMMU | `dd`/`iperf` stables ; **bench Vsora réel** (tokens/s, p95, W) vs chiffres revendiqués |
| 0.4 Translators de base | trivfs/netfs stables sur silicium, `settrans` de `/llm1`, `/db`, `/web` | `benchmarks/loadtest-hurd.sh` vert sur nœud Vsora |
| 0.5 Couche calcul | Translator `/dev/vsora` exposant l'accélérateur (files de commandes, DMA, files de travaux) | forward d'un mini-transformer accéléré mesuré, latence p99 publiable |

## Phase 1 — `neuron-translator` : le cœur LLM moderne

| Sous-phase | Livrables | Acceptation |
|---|---|---|
| 1.1 Transformer complet ✅ livré (2026-11-30) | `src/llm.c` : BPE (vocab 8k), KV-cache + décodage streaming (`llm_forward_step`, == forward complet à 1e-5), top-k/top-p (`llm_generate_ex`), contexte 4k ; commandes nœud `bpe` / `genx` ; `.llm` v2 | génération cohérente sur corpus de test (argmax poursuit le pattern), perplexité en baisse (test : loss 9.28 → 0.008 ; VM : 9.88 → 0.022) |
| 1.2 Backend Vsora | backend de calcul via `/dev/vsora` (matmul/attention), repli CPU float32 bit-compatible | même sortie CPU vs Vsora à 1e-4 près ; bench publié |
| 1.3 Quantification | poids int8/int4 pour tenir dans le cache/HBM de la puce | qualité (perplexité) dans 1 % du float32 |
| 1.4 Format `.llm` v3 ✅ livré (2026-11-30) | versionnage immuable, `traininfo` (lr/epochs/loss/date), checksum SHA-256, chargement transactionnel (modèle inchangé si erreur) ; v1/v2 relisables | fuzz `.llm` v1/v2/v3 (300 mutations/driver) : 0 crash, rejets EINVAL/EIO propres — `make check` 6/6 hôte + VM Hurd |
| 1.5 Sharding ✅ livré (2026-11-30, mesuré sur VM Hurd) | `shard` sur `.llm` : pipeline de blocs (`llm slice A:B`) sur /llm1..N, hidden D=32 passé en %.9g, KV-cache par shard, dernier shard sample ; `.nn` : slices chaînées (C3) | forward shardé == forward local : diff 0 (unit + e2e VM bit-identique en argmax) |

## Phase 2 — `httpfs-translator` : ingestion de corpus à l'échelle

| Sous-phase | Livrables | Acceptation |
|---|---|---|
| 2.1 Crawl distribué | `/web` + file de crawl persistée dans `/db`, reprise après crash, politeness (robots, rate-limit) | 1 M de pages ingérées, 0 trou après kill/reboot, doublons = 0 (SHA-256) |
| 2.2 Parsers | htmlfs/jsonfs/csvfs durcis, streaming (fichiers > fenêtre 64 Kio) | `http_status=206` tracé, pas de 200 trompeur |
| 2.3 Curation | filtres qualité/langue/dédup appliqués à la volée, stats dans `/db` | taux de rejet mesurable, reproductible (seed) |

## Phase 3 — `data-base-translator` : `/db` cluster data center

| Sous-phase | Livrables | Acceptation |
|---|---|---|
| 3.1 Cluster PostgreSQL | réplication (primaire + réplicas sur nœuds Vsora), bascule automatique | perte 0 transaction validée en tuant un nœud mid-run |
| 3.2 Partitionnement | `runs`, `training_data`, `models` partitionnés par plage de temps | requête historique < 1 s sur 10^8 lignes |
| 3.3 Snapshots | sauvegarde/restauration incrémentale de `/db` comme fichiers POSIX | restore complet vérifié en VM/émulateur |
| 3.4 Contrats étendus | `select` reichen (filtres, agrégats) pour l'auto-entraînement et l'auto-upgrade | `make check` 4/4 + VM |

## Phase 4 — `orchestrator-translator` : scheduler de data center

| Sous-phase | Livrables | Acceptation |
|---|---|---|
| 4.1 Placement multi-nœuds ✅ livré (2026-11-30, mesuré sur VM Hurd) | `--nodes N --fleet M` sur `/orchestrate`, placement round-robin `node = i % nodes`, statut JSON : `nodes`, `node` par instance, tableau `placement` final | run 32 instances réparti sur 4 nœuds : `placement: [8,8,8,8]`, 32/32 OK (e2e VM `test_multinode_e2e.sh`) |
| 4.2 File d'attente ✅ livré (2026-11-30, mesuré sur VM Hurd) | `priority` dans le descripteur, commandes `queue`/`cancel`, `queue_len` dans le statut, recovery au mount (`orc_engine_recover`) : run sans `run_instances` rejoué, `cancelled` ignoré | kill mid-run → run repris/rejoué, aucun trou (e2e VM `test_queue_e2e.sh` + `test_engine` 98 checks) |
| 4.3 Autoscaling ✅ livré (2026-11-30, mesuré sur VM Hurd) | `scale`/`autoscale` sur `/orchestrate`, `online` dans le statut, jauges `gnuai_fleet_*` (E5), scale-up au submit + scale-down idle | scale 4→32 en < 30 s (mesuré ~1 s), retour à 4 après idle (e2e VM `test_autoscale_e2e.sh`) |
| 4.4 Canary de modèles ✅ livré (2026-12-02, mesuré sur VM Hurd) | commande `canary` (baseline flotte + sonde 1/N, score 1-max\|diff\|, promote/rollback, incidents `canary-promote`/`canary-rollback`) | rollback auto si régression > seuil (e2e VM `test_canary_e2e.sh` : promote à score 1.0, rollback à 0.977 > seuil 0.01) |
| 4.5 World-agent v3 ✅ livré (2026-12-02, mesuré sur VM Hurd) | `agent` avec `fleet` (vote majorité), `web_get` (http:// via /web), `node_write` sandboxé (`/tmp/gnuai-agent/`), **budget de calcul** en octets (défaut 1 MiB, plafond 64 MiB, `state: budget_exceeded`, métrique `gnuai_agent_budget_exceeded_total`) | tests host (`make check` 10/10, `test_agent.sh` budget 200 → exceeded / 65536 → done) + VM QEMU (`test_agent_e2e.sh` OK, 7/7 e2e) ; silicium Vsora : en attente du chip |

## Phase 5 — `inference-translator` : interface opérateur

| Sous-phase | Livrables | Acceptation |
|---|---|---|
| 5.1 CLI data center ✅ livré (2026-12-02, mesuré sur VM Hurd) | `/reply` (existant), **`/conversation [rounds]`** nouveau (soumet `{"command":"conversation"}` à /orchestrate en O_APPEND, affiche run_id + archive `conversation://run-N`), **`/stats`** enrichi d'un bloc **DC** (run, état, nœuds, flotte online, file lus depuis /orchestrate) | host `make check` 9/9 (dont `test_dc_cli.sh` en --batch) + VM QEMU `test_dc_cli.sh` OK contre le vrai /orchestrate |
| 5.2 Feedback ✅ livré (2026-12-02, mesuré sur VM Hurd) | `/good` `/bad` (B4) + **ingestion idempotente** dans `feedback` : lookup `(prompt, response)` avant INSERT dans data-base-translator (schéma gelé inchangé), réponse `{"duplicate": id}` avec l'id existant | doublons = 0 au second passage : `test_pg.sh` (cluster PG jetable hôte) + VM (`test_dc_cli.sh` : 2× `/good` → 1 ligne dans /db) |
| 5.3 API ✅ livré (2026-12-02) | `gnuai-api` : routes ajoutées **`/agent`, `/upgrade`** (→ /orchestrate) et **`/train`** (→ /db), `/run /conversation /feedback /metrics /health` + 404/405/413/502 propres | hôte : `test_api.sh` 11/11 (toutes routes, content-type Prometheus, 404 JSON) ; VM : `test_api_e2e.sh` (python3, pas de curl) — routes OK, métriques `gnuai_runs_total` == count `/db` ; instabilité VM QEMU 2 Go constatée (translators tués par EMIG/OOM en séquence longue) |

## Phase 6 — Image nœud data center (`mistral-vm-debian-hurd` → `vsora-node`)

| Sous-phase | Livrables | Acceptation |
|---|---|---|
| 6.1 Image Vsora ✅ livré (2026-12-02, mesuré sur VM Hurd) | `guest-boot-translators.sh` monte /db, /llm1..32, /orchestrate, /api, /web au boot + **auto-check `guest-boot-check.sh`** écrivant `/root/boot-report.json` ; `build-node-image.sh` assemble `vsora-node.img`, `guest-prep-node.sh` prépare le guest (deps, PostgreSQL+base gnuai, en-têtes mach) | boot 8 s < 60 s, flotte 32/32, db/orchestrate/api/web up — `test-boot-check.sh` OK sur VM ; `CHECK_FULL=1` lance `make check` sur le nœud |
| 6.2 Supervision ✅ livré (2026-12-02) | watchdog `guest-watchdog.sh` (poll 2 s, nœud mort = `settrans` OK/ESTALE) : incident `node-dead:<nœud>` journalisé dans `/db` (spool local de secours), remount idempotent via le boot (recovery 4.2 → runs redirigés), statut `/root/watchdog-status.json` ; gauge **`gnuai_heartbeat_timestamp`** dans `/metrics` (alerte Prometheus `time() - gnuai_heartbeat_timestamp > 10`) | VM : détection < 1 s prouvée (`test-watchdog.sh`) ; instance QEMU courante instable (translators tués sous charge) — à investiguer |
| 6.3 Provisionnement ✅ livré (2026-12-02, mesuré sur VM Hurd) | `node-config.sh` : config nœud versionnée dans `/db` (table `models`, `vsora-node-config`, version max+1) ; `provision-node.sh` : déploiement HTTP (payload + `.sha256` vérifié, unpack, row `provision://<id>` dans `ingest_jobs`) | VM `test-provision.sh` OK : **16 nœuds en 5 s < 10 min**, payload identique (sha256), 16 rows dans /db, config relisible |

## Phase 7 — Auto-entraînement (boucle fermée modèle)

| Sous-phase | Livrables | Acceptation |
|---|---|---|
| 7.1 Collecte continue ✅ livré (2026-12-02) | autolearn à seuil de confiance (existant, `autolearn://run-N` dans `training_data`), `/good` `/bad` → `feedback` (5.2), `conversation://run-N` archivé, fetch `/web` → `training_data` avec checksum | hôte : `test_engine` sections 13–16 (archive + **dédup SHA-256** + seuil) ; VM : `test_autolearn_e2e.sh` — autolearn:// archivé et dédup vérifiés contre le vrai /db PostgreSQL |
| 7.2 Curation auto ✅ livré (2026-12-03, mesuré sur VM Hurd) | commande `/db` `{"command": "curate"}` : filtres qualité (bornes de longueur, forme JSON entraîneur, sorties non constantes, entropie de Shannon), dédup sémantique (forme canonique arrondie à N chiffres, SHA-256, premier id gagne), équilibrage par source (`max_per_source`, plus ancien d'abord) ; manifeste persisté dans `curated_datasets` (params, `dataset_hash`, rows, stats) | hôte : `make check` 6/6 (`test_contract` parsing, `test_curate` unitaire, `test_pg.sh` e2e : manifeste persisté + hash reproductible) ; VM : `test_curate_e2e.sh` OK — hash identique sur 2 passes, `dropped_dup >= 1` sur paire sémantique ; jeu reproductible : `dataset_hash` = SHA-256 de la sélection (id, checksum) ordonnée |
| 7.3 Entraînement incrémental ✅ livré (2026-12-03, mesuré sur VM Hurd) | `train-from-db.py` : `--curated N` (entraîne seulement sur `curated_datasets[N].selection`, nouvelle colonne JSONB de 7.2), `--init file.nn` (reprise incrémentale des poids), optimiseurs SGD / `--momentum` / `--adamw` ; émet `.nn` v5, archive dans `models` (version = max+1) via `--archive` | hôte : `test_train.sh` — mse monotone sur 100 paires fixes, `--init` améliore strictement une run courte, momentum/adamw convergent ; VM : `test_train_e2e.sh` OK — curate → sélection de 74 ids persistée → train `--curated` → archive v1 → resume `--init` (loss décroissante) → version bumpée |
| 7.4 Évaluation auto ✅ livré (2026-12-03, mesuré sur VM Hurd) | `evaluate-model.py` : perplexité held-out (split déterministe 20 % par hash de l'id sur la sélection curatée), mini-benchmark QA fixe (8 paires, cosinus ≥ 0.9), score A4 = cosinus moyen vs le modèle prod (shadow) ; verdict `promote` uniquement si les 3 critères battent le baseline, résultat persisté dans `eval_runs` (`--record`) | hôte : `test_eval.sh` — candidat entraîné promu (ppl 1.45 < 2.03, qa 0.875), baseline aléatoire `hold`, a4 ∈ [0,1] ; VM : `test_eval_e2e.sh` OK — curate → train → archive → eval shadow → ligne `eval_runs` (ppl, qa, a4, verdict) + auto-accord a4=1.0 |
| 7.5 Promotion/rollback ✅ livré (2026-12-03, mesuré sur VM Hurd) | `promote-model.py` : verdict `promote` de `eval_runs` (7.4) → commande `canary` (4.4) sur /orchestrate avec candidat v_max et précédent v_max-1 exportés de `models` ; décision journalisée dans `incidents` (`deploy:*`) ; `--watchdog` scrute `incidents` et rollback auto vers la version précédente sur régression | hôte : `test_promote.sh` (PG jetable) — plan promote (candidat=v_max, previous=v_max-1), hold si verdict hold ou pas d'eval ; VM : `test_promote_e2e.sh` OK — canary promote (score 0.958), incident `deploy` journalisé, watchdog rollback auto en 0.05 s < 60 s |

## Phase 8 — Auto-upgrade (boucle fermée logicielle)

| Sous-phase | Livrables | Acceptation |
|---|---|---|
| 8.1 Source de releases ✅ livré (2026-12-03, hôte + VM Hurd) | `publish-release.sh` (GNU-AI-SOFTWARE) : tag git vX.Y.Z → `releases/<repo>-vX.Y.Z.tar.gz` + `.sha256` + `.sig` (RELEASE_KEY) + `index.json` ; `ingest-release.py` : vérifie sha256 (sidecar ET manifeste) puis la signature (RELEASE_PUBKEY) **avant** d'enregistrer dans `/db` ingest_jobs (`release://repo/vX.Y.Z`, status ok) — mismatch → status error, exit 4, doublon = no-op | hôte : `test_release.sh` PASS (15/15 make check, 0 skip) — publish, ingest vérifié, doublon, artefact tampered rejeté (rc=4), signature ok + mauvaise signature rejetée ; VM : `GNUAI_VM_TEST=1 test_release.sh` PASS contre le vrai /db |
| 8.2 Déploiement canary ✅ livré (2026-12-03, hôte + VM Hurd) | `deploy-canary.sh` : release vérifiée d'abord via `ingest-release.py` (checksum+signature, sinon rejet immédiat), unpack dans `<node>/.canary/`, puis `make check` + `tests/fuzz.sh` + `tests/test_security.sh` **dans l'arbre canary**, bench fixe baseline vs canary (régression > 20 % → rejet), verdict dans `/db` ingest_jobs (`canary-ok` / `canary-failed:*`) | hôte : `test_deploy_canary.sh` PASS (make check 16/16, 0 skip) — release verte acceptée+enregistrée, release crashée rejetée (rc=4), artefact tampered rejeté avant déploiement ; VM : `GNUAI_VM_TEST=1 test_deploy_canary.sh` PASS |
| 8.3 Promotion flotte ✅ livré (2026-12-03, hôte + VM Hurd) | `promote-fleet.sh` : par nœud, gate `deploy-canary.sh` (release vérifiée + checks + bench), install sur le nœud (VERSION précédente sauvée en `.previous-version`), étape tracée dans `/db` (`fleet:<nœud>:ok`), ligne finale `fleet-promoted:<elapsed>s` ; un nœud rejeté stoppe le rollout (rc=4), les nœuds suivants intacts | hôte : `test_promote_fleet.sh` PASS (make check 17/17, 0 skip) — 3/3 nœuds à v0.2.0 + 3 lignes d'étapes + fleet-promoted en 0 s, nœud crashant → arrêt propre ; VM : `GNUAI_VM_TEST=1 test_promote_fleet.sh` PASS |
| 8.4 Rollback auto ✅ livré (2026-12-03, hôte + VM Hurd) | `rollback-fleet.sh` : scrute `/db` incidents (`--since`, modes `--once`/`--watch`) ; sur crash/timeout/restart/regression/error/canary-rollback, restaure chaque nœud depuis `.previous-version` (posé par 8.3), trace `rollback:<nœud>:ok` + `fleet-rolled-back:<elapsed>s` dans `/db`, budget `--max-seconds` 60 s ; sans incident → `stable`, nœuds intacts ; la file 4.2 continue d'accepter pendant le rollback (pas de trou) | hôte : `test_rollback_fleet.sh` PASS (make check 18/18, 0 skip) — stable sans incident, rollback 0 s < 60 s avec restauration 0.1.0 des 2 nœuds + lignes tracées ; VM : `GNUAI_VM_TEST=1 test_rollback_fleet.sh` PASS |
| 8.5 Auto-amélioration du code ✅ livré (2026-12-03, hôte + VM Hurd) | table `/db` `fix_proposals` ; `agent-propose.py` ouvre des propositions depuis les `incidents` groupés par famille de kind (seuil `--min-incidents`, pas de doublon) avec stub de patch ; `review-proposal.sh` = seule sortie de `proposed` (approve/reject + reviewer) ; `merge-proposal.sh` refuse toute fusion non approuvée ou à tests rouges (check sur copie scratch), applique puis marque `merged` | hôte : `test_proposals.sh` PASS (make check 19/19, 0 skip) — ouverture crash x3, pas de doublon, merge refusé sans revue (rc=4), rejeté refusé, approuvé+tests rouges refusé, approuvé+verts mergé ; VM : `GNUAI_VM_TEST=1 test_proposals.sh` PASS |

## Phase 9 — Data center : cluster, réseau, souveraineté

| Sous-phase | Livrables | Acceptation |
|---|---|---|
| 9.1 Réseau | translator réseau (socket ↔ fichiers) ou pilotes NIC Vsora, 400 GbE | iperf stable, latence inter-nœuds p99 publiée |
| 9.2 Multi-tenant | isolation par UID (contrat Hurd existant), quotas par `models`/runs dans `/db` | test d'isolation : un tenant ne lit pas l'autre |
| 9.3 Chiffrement | données au repos (PostgreSQL) et en transit (TLS via `/web`) | audit sécurité externe |
| 9.4 Métriques/alerting | Prometheus (`gnuai_*` + per-nœud Vsora : tokens/s, W, température) | dashboard, alerte régression > 20 % (D3) |
| 9.5 Souveraineté | pile 100 % GPLv3+, build reproductible, miroirs internes | `scripts/release.sh` produit des artefacts bit-identiques |

## Jalons proposés

| Jalon | Contenu | Cible |
|---|---|---|
| V0.2 | phases 0.1–0.2 + 1.1 en émulateur | LLM mini-transformer génératif sur Hurd émulé |
| V0.3 | phase 0.3–0.5 + 1.2 : premier silicium Vsora, bench réel publié | tokens/s et W mesurés |
| V0.4 | phases 2–4 : cluster 4 nœuds, auto-entraînement 7.1–7.3 | modèle v2 promu automatiquement |
| V0.5 | phases 5–6 + 8 : auto-upgrade canary sur flotte | rollback auto démontré |
| V1.0 | phase 9 complète : data center souverain opérationnel | SLA 99,9 %, audit sécurité |

## Risques et inconnues

- **ISA Vsora non documenté publiquement** : la phase 0.1 dépend de la
  divulgation (SDK, simulateur) par le fabricant ; prévoir un contrat
  d'abstraction (`/dev/vsora`) pour garder le cœur portable.
- **Chiffres Vsora revendiqués** : à mesurer (0.3) avant toute décision.
- **Préentraînement massif hors pile** : l'auto-entraînement couvre
  fine-tuning/feedback/distillation, pas le préentraînement initial.
- **Sécurité de l'auto-upgrade** : aucune mise à jour auto sans tests
  verts + revue humaine (8.5) — c'est une règle absolue du projet.
