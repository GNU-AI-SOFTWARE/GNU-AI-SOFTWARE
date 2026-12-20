# Tests — Secure Boot Engineer (équipe offensive-team)

Agent source : `.opencode/agents/offensive-team/secure-boot-engineer.md`

## Cas de test

1. **Secure boot** : chaîne de confiance vérifiée (signature invalide = refus)
2. **Test** : boot avec signature altérée échoue proprement

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
