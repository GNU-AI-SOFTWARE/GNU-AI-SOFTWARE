# Tests — Counting Entropy Attacker (équipe offensive-team)

Agent source : `.opencode/agents/offensive-team/counting-entropy-attacker.md`

## Cas de test

1. **Analyse d'entropie** : source faible détectée (test du khi²)
2. **Contre-mesure** : entropie par bit > 0.99 après correction

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
