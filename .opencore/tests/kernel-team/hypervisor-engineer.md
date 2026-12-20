# Tests — Hypervisor Engineer (équipe kernel-team)

Agent source : `.opencode/agents/kernel-team/hypervisor-engineer.md`

## Cas de test

1. **VM imbriquée** : 4 invités concurrents, pas de fuite de mémoire hôte
2. **EPT/NPT** : test de traduction d'adresses sous charge

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
