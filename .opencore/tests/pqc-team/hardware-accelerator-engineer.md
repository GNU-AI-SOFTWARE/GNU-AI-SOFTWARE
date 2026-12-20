# Tests — Hardware Accelerator Engineer (équipe pqc-team)

Agent source : `.opencode/agents/pqc-team/hardware-accelerator-engineer.md`

## Cas de test

1. **Accélérateur** : test HW/SW co-simulation, débit mesuré vs cible
2. **Régression** : bench avant/après chaque commit

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
