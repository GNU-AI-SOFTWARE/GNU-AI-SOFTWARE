# Tests — Bsp Engineer (équipe kernel-team)

Agent source : `.opencode/agents/kernel-team/bsp-engineer.md`

## Cas de test

1. **Boot QEMU x86_64 + i686** : le noyau démarre en < 30 s
2. **PCI/ACPI** : énumération des périphériques (lspci dans la VM)

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
