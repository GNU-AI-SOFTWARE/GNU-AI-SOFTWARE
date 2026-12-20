# Revue des tests et CI — équipe verification-team

Date : 2026-12-20
Périmètre : répertoires `tests/`, `ci/` et `.github/workflows` de chaque dépôt sous `/home/claire/GNU-AI/`, plus `.opencore/tests/` et `.opencore/loadtest/` de `GNU-AI-SOFTWARE`.

Critères évalués : couverture nominal / erreur, tests de charge, idempotence, reproductibilité, présence de CI.

## Matrice dépôt → tests trouvés → gaps

| Dépôt | Tests trouvés | CI trouvée | Gaps |
|---|---|---|---|
| `agent-translator` | 1 test shell nominal (`test_agent.sh`, stub orchestrateur) | aucune (pas de `.github/`, pas de `ci/`) | G1 pas de CI GitHub ; G2 un seul test, aucun cas d'erreur ; G3 pas de fuzz ; G4 pas de test de charge ; G5 pas de test d'idempotence ; G6 pas d'e2e |
| `data-base-translator` | 10 tests (`make check`) : contrat C, curate C, CLI, protocole, PG, sécurité (injection/malformé), e2e curate, isolation tenant, chiffrement, métriques | `ci/guest-hurd.sh` + `guest-serial.sh` ; `.github/workflows/hurd.yml` (QEMU Hurd réel) | G7 pas de test de charge (concurrence/écritures parallèles) ; G8 idempotence partielle (seul le checksum dupliqué est testé) |
| `GNU-AI-SOFTWARE` | `.opencore/tests/` = 30 fiches markdown d'agents (définitions, **non exécutables**) ; `.opencore/loadtest/loadtest-multi-users.sh` (30 users + 20 écritures /db concurrentes, résultats 2026-12-20) | `.github/workflows/check.yml` (build + `make check` uniquement) | G9 les fiches `.opencore/tests` ne sont pas des tests automatisés exécutés en CI ; G10 le scénario de charge n'est pas câblé dans un workflow CI |
| `httpfs-translator` | 8 binaires C (url, json, html, csv, full_stream, range, ranged_reads, helpers) + scripts (smoke, api, api_node, api_e2e, cli, security_api) | `ci/guest-hurd.sh`, `guest-serial.sh` ; `.github/workflows/hurd.yml` | G11 pas de fuzz des parsers (json/html/csv) ; G12 pas de test de charge |
| `inference-translator` | 19 tests (`make check`) : contrat/fs/client C, CLI, posix, train/eval/promote/release + e2e, canary, flotte, rollback, propositions, sécurité, dc_cli | `.github/workflows/check.yml` + `hurd-vm.yml` (VM Hurd) | G13 pas de test de charge |
| `neuron-translator` | 4 binaires C (model, regressions, slice, llm) + 3 drivers de fuzz (`fuzz_nn`, `fuzz_cmd`, `fuzz_llm`, seed fixe, ITERS=300/soak 100000) + `test_cli.sh` | aucune (pas de `.github/`, pas de `ci/`) | G14 pas de CI GitHub ; G15 pas de test de charge (le soak fuzz n'est pas un test de charge fonctionnelle) |
| `orchestrator-translator` | 17 tests (`make check`) : contrat/engine/shard C, fuzz_orc, CLI, orchestrate, PG, agent + e2e, scriptable, sécurité, shard big/llm, multinode, queue, autoscale, canary, autolearn | `ci/guest-hurd.sh`, `guest-serial.sh` ; `.github/workflows/hurd.yml` | G16 pas de test de charge |
| `hurd` | aucun répertoire `tests/`, `ci/`, `.github/` trouvé | aucune | G17 absence totale de tests et de CI dans ce dépôt |
| `mistral-vm-debian-hurd` | aucun répertoire `tests/`, `ci/`, `.github/` (scripts guest + `hurd_vm.py` seulement) | aucune | G18 absence totale de tests automatisés du driver VM et de CI |

## Évaluation par critère

- **Couverture nominal / erreur** : bonne dans `data-base-translator` (test_security : injection SQL, JSON malformé, nesting profond 5000, garbage binaire), `httpfs-translator` (parsers + security_api), `inference-translator` (19 tests), `orchestrator-translator` (17 tests). Faible dans `agent-translator` (1 test nominal seul).
- **Tests de charge** : un seul scénario existe (`GNU-AI-SOFTWARE/.opencore/loadtest/`, 30 utilisateurs / 20 écritures concurrentes, exécuté manuellement le 2026-12-20) ; aucun test de charge dans les 7 translators ni dans `hurd` / `mistral-vm-debian-hurd`, et aucun n'est intégré à une CI.
- **Idempotence** : testée seulement via le checksum dupliqué (`data-base-translator`) et la commande `replay` (`orchestrator-translator`) ; aucun test de ré-exécution complète d'une suite ou d'un déploiement rejoué.
- **Reproductibilité** : bonne — seeds fixés dans les fuzz (`random.seed(20261130)`), harness maison déterministe, images Hurd épinglées (`debian-hurd-amd64-20260314.img`, cache CI à clé fixe).
- **CI** : workflows Hurd QEMU présents pour `data-base-translator`, `httpfs-translator`, `orchestrator-translator`, `inference-translator` (+ `check.yml` pour ce dernier et `GNU-AI-SOFTWARE`) ; absents pour `agent-translator`, `neuron-translator`, `hurd`, `mistral-vm-debian-hurd`.

## Synthèse

18 gaps au total (G1–G18). Prioritaires : CI manquante pour `agent-translator` et `neuron-translator` (G1, G14), tests de charge absent des translators et non câblé en CI (G4, G7, G10, G12–G13, G15–G16), fuzz absent des parsers httpfs (G11), absence totale de tests pour `hurd` et `mistral-vm-debian-hurd` (G17, G18).
