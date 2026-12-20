# Tests — Reviewer Engineer (équipe kernel-team)

Agent source : `.opencode/agents/kernel-team/reviewer-engineer.md`

## Cas de test

1. **Revue de code** : chaque PR a une checklist signée (lisibilité, C23, -Werror)
2. **Audit** : aucun secret/credential dans les commits récents

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
