# Tests — Formal Verification Engineer (équipe verification-team)

Agent source : `.opencode/agents/verification-team/formal-verification-engineer.md`

## Cas de test

1. **Vérification** : matrice exigence->test couvrant 100% des exigences
2. **Rapport de couverture** : aucun chemin critique non testé

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
