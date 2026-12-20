# Tests — Fault Injection Attacker (équipe offensive-team)

Agent source : `.opencode/agents/offensive-team/fault-injection-attacker.md`

## Cas de test

1. **Injection de fautes** : 10000 campagnes de bit-flip, crash reproductibles
2. **Robustesse** : le système résiste à N fautes injectées sans corruption

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
