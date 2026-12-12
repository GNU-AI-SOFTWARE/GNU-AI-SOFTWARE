<!--
SPDX-License-Identifier: GPL-3.0-or-later
SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
-->

# Benchmarks et tests de charge — GNU AI (0.1.2)

Harnais dans `GNU-AI-SOFTWARE/benchmarks/` :

| Script | Rôle | Où le lancer |
|---|---|---|
| `unit-tests.sh` | `make check` des 5 translators + total | hôte Linux **ou** VM Hurd |
| `neuron-microbench.c` | latence forward dense vs sparsique 10^12, taille `.nn` | hôte Linux (build gcc, voir commentaire du fichier) |
| `loadtest-hurd.sh` | charge de la pile complète : latence 1→32 instances, débit 20×32 runs, 5 conversations 4×32 | **dans la VM Hurd**, /db + /llm1..32 + /orchestrate montés |

## Résultats de référence (2026-11-30, release 0.1.2)

### Tests unitaires
- Hôte Linux : **26/26 PASS** (db 4/4, httpfs 8/8, neuron 3/3, orchestrator 5/5, inference 6/6).
- VM Hurd : **23/23 PASS, 0 FAIL** (httpfs 5/5, 3 tests conditionnels non comptés).
- Cœurs C (neuron, orchestrator, db-contract) rejoués sous **ASan+UBSan** : 0 rapport.

### Micro-benchmark neurone (hôte Linux, -O2)
- forward dense 10,20,5 : **0,5 µs/passe**
- forward sparsique 1000,1000000,1000000 : **40,5 ms/passe**, 1 001 002 000 000 paramètres logiques, `.nn` v3 = 32 781 370 o

### Charge sous Hurd (VM QEMU 2 vCPU / 2 Gio, 32 /llm)
- latence run : **0,51 s** constant de 1 à 32 instances
- débit : 20 runs × 32 instances → 20/20 OK, **117,6 runs/min**
- 5 conversations (4 rounds × 32) : 5/5 OK en 8,0 s
- transcripts archivés dans `/db` (`conversation://`, `autolearn://`)

## Rejouer
```sh
cd GNU-AI
sh GNU-AI-SOFTWARE/benchmarks/unit-tests.sh            # hôte ou VM
# micro-bench neurone :
cd neuron-translator && gcc -std=c23 -D_GNU_SOURCE -O2 -I include \
  -o /tmp/nb ../GNU-AI-SOFTWARE/benchmarks/neuron-microbench.c \
  src/neuron.c src/commands.c -lm && /tmp/nb
# charge (dans la VM, stack montée) :
sh /root/src/GNU-AI-SOFTWARE/benchmarks/loadtest-hurd.sh
```
