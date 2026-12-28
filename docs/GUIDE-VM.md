# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>

# 🚀 Quick guide — Test GNU AI on your Hurd VM

## 1. Prerequisites (on your host machine)

```bash
# Install QEMU + tools
sudo apt install qemu-system-x86 e2fsprogs python3

# Check KVM (hardware acceleration)
ls /dev/kvm && echo "✅ KVM available" || echo "⚠️ no KVM (slower)"
```

## 2. Start the VM (one command)

```bash
cd ~/GNU-AI/mistral-vm-debian-hurd

# Simple boot (root login, no password)
python3 hurd_vm.py debian-hurd-ci.img

# Boot + automatic script inside the VM
python3 hurd_vm.py debian-hurd-ci.img scripts/guest-boot-translators.sh

# Boot + keep the VM running to connect via SSH
python3 hurd_vm.py debian-hurd-ci.img --keep
# then in another terminal:
ssh -p 2222 root@127.0.0.1
```

## 3. Inside the VM: mount the whole GNU AI stack

```bash
# Once connected (serial or SSH), inside the VM :
sh /root/scripts/guest-boot-translators.sh

# It automatically mounts :
#   /db          → data-base-translator (PostgreSQL)
#   /llm1..32    → neuron-translator × 32
#   /orchestrate → orchestrator-translator
#   /api         → gnuai-api (HTTP/JSON)
#   /web         → httpfs-translator
```

## 4. Test the commands

```bash
# Check that everything is mounted
echo '{"status": true}' > /db && cat /db

# Submit a run
cat /orchestrate <<'EOF'
{"command": "run", "descriptor": {"instances": 4, "topology": "10,20,5"}}
EOF

# View Prometheus metrics
cat /orchestrate <<'EOF'
{"command": "metrics"}
EOF

# HTTP API (from the host)
curl http://127.0.0.1:18080/health
curl http://127.0.0.1:18080/metrics

# Test multi-tenancy (phase 9.2)
DB_CONNINFO="dbname=gnuai host=localhost" sh /root/GNU-AI/data-base-translator/tests/test_tenant_isolation.sh

# Test encryption (phase 9.3)
DB_CONNINFO="dbname=gnuai host=localhost" sh /root/GNU-AI/data-base-translator/tests/test_encryption.sh

# Test metrics + logs (phase 9.4)
sh /root/GNU-AI/data-base-translator/tests/test_metrics_debug.sh

# Test sovereignty (phase 9.5)
sh /root/GNU-AI/GNU-AI-SOFTWARE/scripts/test_license.sh /root/GNU-AI/data-base-translator
sh /root/GNU-AI/GNU-AI-SOFTWARE/scripts/test_reproducible.sh /root/GNU-AI/data-base-translator
```

## 5. Sync sources from the host

```bash
# From the HOST (not the VM) :
cd ~/GNU-AI/mistral-vm-debian-hurd
scripts/sync-to-vm.sh --build        # sends the sources + rebuilds inside the VM
scripts/run-vm-check.sh              # runs ALL the tests on the VM
```

## 6. Useful VM commands

| Command | Action |
|----------|--------|
| `python3 hurd_vm.py debian-hurd-ci.img` | Interactive boot |
| `python3 hurd_vm.py debian-hurd-ci.img --keep` | Boot + SSH on port 2222 |
| `--ram 4G` | Allocate 4 GB of RAM |
| `--fresh` | Recreate the CI image from scratch |
| `HURD_VM_SSH_PORT=2223` | Change the SSH port |

## 7. Full test architecture

```bash
# On the host, run the whole VM suite :
cd ~/GNU-AI/mistral-vm-debian-hurd
scripts/run-vm-check.sh

# It does :
# 1. sync-to-vm.sh --build  → copy sources + compile in the VM
# 2. mount /db /llm1..32 /orchestrate /api /web
# 3. make check in each repo with GNUAI_VM_TEST=1
# 4. display the results
```

## 8. View debug logs (phase 9.4)

```bash
# Inside the VM :
tail -f /var/log/gnuai/db-translator.log
# or
DBT_LOG_LEVEL=DEBUG DBT_LOG_FILE=/tmp/debug.log /root/src/data-base-translator/src/db-translator
```

## 9. Shut down cleanly

```bash
# Inside the VM :
shutdown -h now
# or from the host: Ctrl+C on the QEMU terminal
```
