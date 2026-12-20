# Tests — Tee Enclave Architect (équipe offensive-team)

Agent source : `.opencode/agents/offensive-team/tee-enclave-architect.md`

## Cas de test

1. **Enclave** : scellement/déscellement round-trip OK
2. **Isolation** : code hors enclave ne lit pas la mémoire de l'enclave (test d'intrusion)

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
