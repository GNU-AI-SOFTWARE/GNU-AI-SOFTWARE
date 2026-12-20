# Tests — Libc Free Refactorer (équipe pqc-team)

Agent source : `.opencode/agents/pqc-team/libc-free-refactorer.md`

## Cas de test

1. **Sans libc** : build freestanding OK, syscalls directs testés
2. **Test** : binaire statique sans dépendance libc (ldd vide)

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
