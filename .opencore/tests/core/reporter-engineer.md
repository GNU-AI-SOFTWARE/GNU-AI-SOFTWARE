# Tests — Reporter Engineer (équipe core)

Agent source : `.opencode/agents/reporter-engineer.md`

## Cas de test

1. **Rapport** : changelog à jour, matrice de conformité complète
2. **Traçabilité** : chaque exigence reliée à un test ou une vulnérabilité

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
