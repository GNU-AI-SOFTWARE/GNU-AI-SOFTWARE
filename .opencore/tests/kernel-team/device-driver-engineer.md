# Tests — Device Driver Engineer (équipe kernel-team)

Agent source : `.opencode/agents/kernel-team/device-driver-engineer.md`

## Cas de test

1. **Pilote** : test à blanc (mock) des chemins d'erreur EIO
2. **Trivfs** : io_seek/io_stat conformes au contrat POSIX
3. **Test sous QEMU (hurd-vm)** : montage, lecture, écriture, démontage

## Critères de succès

- Tous les cas passent en CI (exit 0).
- Aucun avertissement à la compilation (`-Wall -Wextra -Wpedantic -Wconversion -Werror`, C23).
- Résultats reproductibles (seed fixe pour les tests aléatoires).

## Test de charge associé

Voir `.opencore/loadtest/` — scénario « grand nombre d'utilisateurs » (30+ utilisateurs
concurrents sur `launch_inference.py` + écritures `/db` concurrentes).
