# Tests — Side Channel Mitigator (équipe offensive-team)

Agent source : `.opencode/agents/offensive-team/side-channel-mitigator.md`

## Cas de test

1. **Mitigation** : canal auxiliaire ramené sous le bruit de fond (SNR < 1)
2. **Test** : validation constant-time (ct-verif) sur tous les chemins sensibles

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
