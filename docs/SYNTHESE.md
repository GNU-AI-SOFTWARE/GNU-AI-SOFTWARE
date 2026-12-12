<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# GNU AI — synthèse (2026-12-08, version 0.1.2, phases 7 + 8 livrées + tests e2e host)

Pile de translators GNU/Hurd qui fait tourner un « LLM » sigmoïde :
un orchestrateur répartit les tâches sur des neurones montés en
`/llmN`, persiste tout dans PostgreSQL via `/db`, et s'améliore en
boucle. Tout est testé sur VM Debian GNU/Hurd (QEMU).

```
prompt → /inference → /orchestrate → /llm1..32 (neurones) → /db (PostgreSQL)
              ↑________________________________________↓
                    autolearn (runs confiants → training_data)
                    /good /bad → feedback → --from-feedback → modèle versionné
```

## Les 4 briques

| Brique | Rôle | Contrat clé |
|---|---|---|
| `neuron-translator` | neurone sigmoïde, forward pass, modèles `.nn` | v2 dense, **v3 sparsique 10^12 params** |
| `data-base-translator` | `/db` : persistance PostgreSQL | tables gelées : runs, run_instances, training_data, incidents, ingest_jobs, aggregator_state, feedback, models, curated_datasets, eval_runs, fix_proposals (+ users/access_keys/auth_failures côté /inference) |
| `orchestrator-translator` | `/orchestrate` : runs asynchrones multi-instances | status/result en fichiers, replay, watch, **autolearn** |
| `inference-translator` | client CLI `/inference` | `/reply`, `/entrainement`, `/good /bad`, `/stats` (CPU/MEM/DISK/NET + flotte /llm) |

## Phases livrées

### Tests e2e exécutables partout + robustesse (2026-12-08)

- **Plus de SKIP hors VM** : les 10 tests e2e (8 orchestrator, `curate`,
  `test_api_e2e`) tournent aussi sur un host Linux grâce à
  `orchestrator-translator/tests/e2e-env.sh`, qui émule les nœuds Hurd
  (`/orchestrate`, `/db`, `/llm1..32`) par paires de fichiers `.in`/`.out`
  pompées vers des moteurs stdio persistants, avec un PostgreSQL jetable
  local. `gnuai.sh`, `llm-say.sh` et `gnuai-api` (via `.in`/`.out`) savent
  utiliser cette émulation. Les assertions purement VM (montages
  `settrans`, score canary strict, décodage LLM numérique) restent
  gardées par `ON_VM=1`.
- **Fix wedge /orchestrate** : timeout de 30 s (poll + `O_NONBLOCK`) sur
  les I/O des nœuds `/llm<N>` (`instio.c`) — un neurone mort ne bloque
  plus le thread de commandes indéfiniment (canary bloquait en lecture
  infinie sous QEMU).
- **Fix build Hurd** (httpfs) : déclaration de `processor_name_array_t`
  avant tout header mach.
- Bits `+x` restaurés sur les scripts shebang ; SPDX uniformisé
  « Claire Marie Coralie Énée » sur les 7 dépôts.

### Boucles fermées récentes (2026-12-02 → 2026-12-03, voir feuille de route)

- **Phase 7 — auto-entraînement** : 7.1 collecte (autolearn + feedback) ·
  7.2 curation (`curate` → `curated_datasets` + hash reproductible) ·
  7.3 entraînement incrémental (`train-from-db.py --curated/--init/--adamw`, `.nn` v5 archivé dans `models`) ·
  7.4 évaluation shadow (`evaluate-model.py` : perplexité held-out + QA + A4 → `eval_runs`) ·
  7.5 promotion canary + watchdog rollback < 60 s (`promote-model.py`).
- **Phase 8 — auto-upgrade** : 8.1 releases signées vérifiées à l'ingestion
  (`publish-release.sh` / `ingest-release.py`) · 8.2 canary nœud
  (`deploy-canary.sh`, checks + bench sur le nœud) · 8.3 rollout flotte
  nœud par nœud tracé (`promote-fleet.sh`) · 8.4 rollback auto < 60 s
  (`rollback-fleet.sh`) · 8.5 propositions de fix de l'agent avec
  **revue humaine obligatoire** + tests verts (`agent-propose.py`,
  `review-proposal.sh`, `merge-proposal.sh`, table `fix_proposals`).
- **Tests** : `make check` inference-translator **19/19 hôte, 0 skip** ;
  e2e rejouables hôte (PG jetable) et VM Hurd (`GNUAI_VM_TEST=1`).

### Historiques (2026-11-30)

- **World-agent** (orchestrator) : `{"command": "agent"}` v1 + v2 (`fleet`
  vote sur /llm1..N, `web_get` via /web, `node_write` sandboxé
  /tmp/gnuai-agent/), persistance `agent://run-N`, métriques
  `gnuai_agent_*`, tests host + VM Hurd.
- **C2 — `.nn` v5** : trailer `TRN5` (lr/epochs/loss), `traininfo`,
  trainer v5 + lecture `agent://` + `--archive` dans `models`.
- **Sécurité/robustesse** : injection `system()`/`where_val`/404
  corrigées, race threads orchestrator, stack overflow inference,
  stash stdin, dirent, deadlock `..` et HTTP 414/405 ; suite
  `benchmarks/security-tests.sh` (+ `--asan`) ALL OK host + VM.

A1b netfs · A3 replay/history · B3 ingestion idempotente+cron ·
A4 scores+poids appris+`auto`+watch · B4 feedback+modèles versionnés ·
phase 4 neurone sparsique 10^12 · autolearn 32 /llm.

## Chiffres VM (2026-11-30, release 0.1.2)

Tests : 26/26 sur hôte Linux, 23/23 sur VM Hurd (make check, + ASan/UBSan
propres sur les cœurs C). Charge Hurd (32 /llm) : latence run 0,51 s
(1→32 instances), débit 117 runs/min à 32 instances, 5 conversations
4×32 OK.

forward dense 75,9 µs · forward 10^12 sparsique 200 ms · run 32
instances ~1 s (32/32 OK) · `make check` : 3/3, 4/4, 5/5, 6/6 (hôte+VM).

## Feuille de route long terme

- **Feuille de route Vsora / data center** : `docs/feuille-de-route-vsora-datacenter.md`
  (cible « LLM moderne souverain sur puces Vsora AD1028 », phases 0–9,
  jalons V0.2 → V1.0, boucles d'auto-entraînement et d'auto-upgrade).
  Datasheet Vsora : emplacement réservé `docs/vsora/README.md`.

## Prochaines phases (feuille de route E, post-0.1.2)

E1 CI verte Linux+Hurd ✅ · E2 vrai entraînement (rétropropagation, `.nn` v5, spec détaillée dans `prochaines-phases.md`) ·
E3 sharding sur /llm1..32 ✅ (C3 : flotte 32 au boot + slices chaînées, test e2e VM) · E4 API HTTP/JSON · E5 métriques + charge
continue · E6 fuzz + reprise sur crash · E7 doc vivante.
Détails et critères d'acceptation : `prochaines-phases.md`.
