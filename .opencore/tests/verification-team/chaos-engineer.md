# Tests — Chaos Engineer (équipe verification-team)

Agent source : `.opencode/agents/verification-team/chaos-engineer.md`

## Cas de test

1. **Chaos** : tuer 30% des processus/VM aléatoirement, système se rétablit
2. **Test de résilience** : MTTR < 5 min après panne injectée

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
