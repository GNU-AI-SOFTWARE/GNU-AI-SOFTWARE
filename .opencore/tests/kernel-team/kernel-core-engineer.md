# Tests — Kernel Core Engineer (équipe kernel-team)

Agent source : `.opencode/agents/kernel-team/kernel-core-engineer.md`

## Cas de test

1. **Ordonnanceur** : non-famine sous 1000 threads concurrents
2. **Appel système nouveau** : test unitaire + test de régression E/S
3. **IPC** : test de contention (1000 producteurs/1000 consommateurs)

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
