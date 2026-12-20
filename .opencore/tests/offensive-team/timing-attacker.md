# Tests — Timing Attacker (équipe offensive-team)

Agent source : `.opencode/agents/offensive-team/timing-attacker.md`

## Cas de test

1. **Attaque temporelle** : variance des temps de réponse mesurée (n=10000)
2. **Contre-mesure** : temps constant (écart-type < seuil)

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
