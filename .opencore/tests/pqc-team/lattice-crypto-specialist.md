# Tests — Lattice Crypto Specialist (équipe pqc-team)

Agent source : `.opencode/agents/pqc-team/lattice-crypto-specialist.md`

## Cas de test

1. **Lattice** : tests de vecteurs connus (NIST) Kyber/Dilithium/Falcon
2. **Sizes** : clés/signatures conformes aux spec (octets exacts)

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
