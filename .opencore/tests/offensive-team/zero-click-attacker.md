# Tests — Zero Click Attacker (équipe offensive-team)

Agent source : `.opencode/agents/offensive-team/zero-click-attacker.md`

## Cas de test

1. **Zero-click** : PoC sans interaction utilisateur, patché ensuite
2. **Surface d'attaque** : audit des vecteurs réseau entrants

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
