# Tests — Pqc Network Stack Engineer (équipe kernel-team)

Agent source : `.opencode/agents/kernel-team/pqc-network-stack-engineer.md`

## Cas de test

1. **Pile réseau PQC** : handshake Kyber/Dilithium sous 100 clients
2. **Rejeu de paquets** : aucune régression de débit vs pile classique

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
