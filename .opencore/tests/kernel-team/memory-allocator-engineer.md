# Tests — Memory Allocator Engineer (équipe kernel-team)

Agent source : `.opencode/agents/kernel-team/memory-allocator-engineer.md`

## Cas de test

1. **Allocateur** : test de fuite (valgrind/ASan) sur 1M alloc/free
2. **Fragmentation** : benchmark avant/après libération aléatoire
3. **ckd_*** : test des débordements d'arithmétique (static_assert + runtime)

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
