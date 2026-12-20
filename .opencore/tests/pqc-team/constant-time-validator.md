# Tests — Constant Time Validator (équipe pqc-team)

Agent source : `.opencode/agents/pqc-team/constant-time-validator.md`

## Cas de test

1. **Validation constant-time** : pas de branche dépendant du secret (dudect/ct-grind)
2. **Tous les algorithmes PQC passent la validation** :

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
