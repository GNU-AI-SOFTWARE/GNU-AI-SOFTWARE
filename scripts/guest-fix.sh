#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# guest-fix.sh — diagnostique et répare les problèmes courants dans la VM :
#   1. PostgreSQL auth (crée user/db, fixe pg_hba.conf)
#   2. settrans qui échoue (vérifie que les binaires sont des ELF Hurd)
#   3. Remonte proprement /db /orchestrate /llm1..N
#
#   sh /root/GNU-AI/GNU-AI-SOFTWARE/scripts/guest-fix.sh

set -u
SRC=${SRC:-/root/GNU-AI}

say() { printf '%s\n' "$*"; }
ok() { say "  ✅ $*"; }
ko() { say "  ❌ $*"; }

say "=== guest-fix: diagnostic ==="

# --- 1. PostgreSQL -------------------------------------------------------
say "[1/3] PostgreSQL..."

# Vérifier que le service tourne
pg_isready 2>/dev/null | grep -q accepting && ok "PG tourne (socket local)" || {
    pg_ctlcluster $(ls /etc/postgresql/ | head -1) main start 2>/dev/null || service postgresql start
    sleep 2
}

# Créer user/db via socket (peer auth en tant que postgres)
su - postgres -c "psql -c \"DO \\\$\\\$ BEGIN IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='gnuai') THEN CREATE ROLE gnuai LOGIN PASSWORD 'gnuai' SUPERUSER; END IF; END \\\$\\\$;\"" 2>/dev/null
su - postgres -c "psql -c \"SELECT 1 FROM pg_database WHERE datname='gnuai'\"" | grep -q 1 || su - postgres -c "createdb gnuai" 2>/dev/null
su - postgres -c "psql -c \"GRANT ALL ON DATABASE gnuai TO gnuai;\"" 2>/dev/null
su - postgres -c "psql -d gnuai -c 'GRANT ALL ON SCHEMA public TO gnuai;'" 2>/dev/null

# Tester connexion socket (peer)
su - postgres -c "psql -d gnuai -c 'SELECT 1;'" >/dev/null 2>&1 && ok "db gnuai accessible (peer)" || ko "db gnuai inaccessible"

# Tester connexion TCP
PGPASSWORD=gnuai psql -h 127.0.0.1 -U gnuai -d gnuai -c "SELECT 1;" >/dev/null 2>&1 && ok "connexion TCP gnuai@gnuai OK" || {
    ko "connexion TCP échoue — pg_hba.conf:"
    HBA=$(find /etc/postgresql -name pg_hba.conf | head -1)
    grep -v "^#" "$HBA" | grep -v "^$" | head -5
    # Forcer trust sur toutes les lignes host
    sed -i -e 's/scram-sha-256/trust/g' -e 's/md5/trust/g' "$HBA"
    pg_ctlcluster $(ls /etc/postgresql/ | head -1) main reload 2>/dev/null
    sleep 1
    PGPASSWORD=gnuai psql -h 127.0.0.1 -U gnuai -d gnuai -c "SELECT 1;" >/dev/null 2>&1 && ok "TCP OK après fix pg_hba" || ko "TCP toujours KO"
}

# --- 2. Binaires Hurd ----------------------------------------------------
say "[2/3] binaires..."
for b in "$SRC/data-base-translator/src/db-translator" \
         "$SRC/orchestrator-translator/src/orchestrator-translator" \
         "$SRC/neuron-translator/src/sigmoid-neuron-translator" \
         "$SRC/httpfs-translator/src/httpfs-translator" \
         "$SRC/httpfs-translator/src/gnuai-api"; do
    if [ -x "$b" ]; then
        type=$(file "$b" 2>/dev/null | head -c 80)
        say "  $b: $type"
    else
        ko "$b non exécutable"
    fi
done

# --- 3. Montage manuel avec diagnostic -----------------------------------
say "[3/3] montage..."

mount_node() {
    path=$1; bin=$2; shift 2
    [ -x "$bin" ] || { ko "$path: $bin non exécutable"; return 1; }

    # Démonter si déjà monté
    settrans -g "$path" 2>/dev/null || true

    # Créer le nœud s'il n'existe pas
    [ -e "$path" ] || touch "$path"

    # Essayer le montage avec stderr visible
    if settrans -a "$path" "$bin" "$@" 2>/tmp/settrans-err.log; then
        ok "$path monté"
    else
        ko "$path: settrans a échoué:"
        cat /tmp/settrans-err.log | head -3
    fi
}

CONNINFO="dbname=gnuai host=127.0.0.1 user=gnuai password=gnuai"

# Monter /db avec socket local aussi
mount_node /db "$SRC/data-base-translator/src/db-translator" --conninfo "dbname=gnuai host=127.0.0.1 user=gnuai password=gnuai"
mount_node /orchestrate "$SRC/orchestrator-translator/src/orchestrator-translator"

N_LLM=${N_LLM:-4}
i=1
while [ "$i" -le "$N_LLM" ]; do
    mount_node "/llm$i" "$SRC/neuron-translator/src/sigmoid-neuron-translator"
    i=$((i + 1))
done

mount_node /web "$SRC/httpfs-translator/src/httpfs-translator"

# Vérification
say ""
say "=== Test ==="
sleep 2
echo '{"status": true}' > /db 2>/dev/null && cat /db 2>/dev/null | head -c 150; echo
