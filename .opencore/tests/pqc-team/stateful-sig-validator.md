# Tests — Stateful Sig Validator (équipe pqc-team)

Agent source : `.opencode/agents/pqc-team/stateful-sig-validator.md`

## Cas de test

1. **Signatures stateful (XMSS/LMS)** : test de non-répudiation et d'état
2. **Épuisement d'état** : refus propre après N signatures

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
