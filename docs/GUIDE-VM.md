# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>

# 🚀 Guide rapide — Tester GNU AI sur ta VM Hurd

## 1. Prérequis (sur ta machine hôte)

```bash
# Installer QEMU + outils
sudo apt install qemu-system-x86 e2fsprogs python3

# Vérifier KVM (accélération matérielle)
ls /dev/kvm && echo "✅ KVM disponible" || echo "⚠️ pas de KVM (plus lent)"
```

## 2. Démarrer la VM (une seule commande)

```bash
cd ~/GNU-AI/mistral-vm-debian-hurd

# Boot simple (login root, pas de mot de passe)
python3 hurd_vm.py debian-hurd-ci.img

# Boot + script automatique dans la VM
python3 hurd_vm.py debian-hurd-ci.img scripts/guest-boot-translators.sh

# Boot + garder la VM allumée pour se connecter en SSH
python3 hurd_vm.py debian-hurd-ci.img --keep
# puis dans un autre terminal:
ssh -p 2222 root@127.0.0.1
```

## 3. Dans la VM : monter toute la stack GNU AI

```bash
# Une fois connecté (serial ou SSH), dans la VM :
sh /root/scripts/guest-boot-translators.sh

# Ça monte automatiquement :
#   /db          → data-base-translator (PostgreSQL)
#   /llm1..32    → neuron-translator × 32
#   /orchestrate → orchestrator-translator
#   /api         → gnuai-api (HTTP/JSON)
#   /web         → httpfs-translator
```

## 4. Tester les commandes

```bash
# Vérifier que tout est monté
echo '{"status": true}' > /db && cat /db

# Soumettre un run
cat /orchestrate <<'EOF'
{"command": "run", "descriptor": {"instances": 4, "topology": "10,20,5"}}
EOF

# Voir les métriques Prometheus
cat /orchestrate <<'EOF'
{"command": "metrics"}
EOF

# API HTTP (depuis l'hôte)
curl http://127.0.0.1:18080/health
curl http://127.0.0.1:18080/metrics

# Tester le multi-tenant (phase 9.2)
DB_CONNINFO="dbname=gnuai host=localhost" sh /root/GNU-AI/data-base-translator/tests/test_tenant_isolation.sh

# Tester le chiffrement (phase 9.3)
DB_CONNINFO="dbname=gnuai host=localhost" sh /root/GNU-AI/data-base-translator/tests/test_encryption.sh

# Tester métriques + logs (phase 9.4)
sh /root/GNU-AI/data-base-translator/tests/test_metrics_debug.sh

# Tester la souveraineté (phase 9.5)
sh /root/GNU-AI/GNU-AI-SOFTWARE/scripts/test_license.sh /root/GNU-AI/data-base-translator
sh /root/GNU-AI/GNU-AI-SOFTWARE/scripts/test_reproducible.sh /root/GNU-AI/data-base-translator
```

## 5. Synchroniser les sources depuis l'hôte

```bash
# Depuis l'HÔTE (pas la VM) :
cd ~/GNU-AI/mistral-vm-debian-hurd
scripts/sync-to-vm.sh --build        # envoie les sources + rebuild dans la VM
scripts/run-vm-check.sh              # lance TOUS les tests sur la VM
```

## 6. Commandes utiles VM

| Commande | Action |
|----------|--------|
| `python3 hurd_vm.py debian-hurd-ci.img` | Boot interactif |
| `python3 hurd_vm.py debian-hurd-ci.img --keep` | Boot + SSH sur port 2222 |
| `--ram 4G` | Allouer 4 Go de RAM |
| `--fresh` | Recréer l'image CI from scratch |
| `HURD_VM_SSH_PORT=2223` | Changer le port SSH |

## 7. Architecture de test complète

```bash
# Sur l'hôte, lancer toute la suite VM :
cd ~/GNU-AI/mistral-vm-debian-hurd
scripts/run-vm-check.sh

# Ça fait :
# 1. sync-to-vm.sh --build  → copie sources + compile dans VM
# 2. monte /db /llm1..32 /orchestrate /api /web
# 3. make check dans chaque repo avec GNUAI_VM_TEST=1
# 4. affiche les résultats
```

## 8. Voir les logs de debug (phase 9.4)

```bash
# Dans la VM :
tail -f /var/log/gnuai/db-translator.log
# ou
DBT_LOG_LEVEL=DEBUG DBT_LOG_FILE=/tmp/debug.log /root/src/data-base-translator/src/db-translator
```

## 9. Arrêter proprement

```bash
# Dans la VM :
shutdown -h now
# ou depuis l'hôte : Ctrl+C sur le terminal QEMU
```
