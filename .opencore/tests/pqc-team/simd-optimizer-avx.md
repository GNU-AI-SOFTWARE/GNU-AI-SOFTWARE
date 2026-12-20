# Tests — Simd Optimizer Avx (équipe pqc-team)

Agent source : `.opencode/agents/pqc-team/simd-optimizer-avx.md`

## Cas de test

1. **SIMD** : accélération mesurée (AVX2/AVX-512/NEON) vs scalaire (speedup > 4x)
2. **Correction** : résultats SIMD == scalaire (bit-exact) sur 1M vecteurs

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
