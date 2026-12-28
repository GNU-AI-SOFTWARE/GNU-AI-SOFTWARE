#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# guest-fix.sh — diagnose and repair the common problems in the VM :
#   1. PostgreSQL auth (create user/db, fix pg_hba.conf)
#   2. settrans failing (check the binaries are Hurd ELF)
#   3. Cleanly remount /db /orchestrate /llm1..N
#
#   sh /root/GNU-AI/GNU-AI-SOFTWARE/scripts/guest-fix.sh

set -u
SRC=${SRC:-/root/GNU-AI}

# DB password: env var or the 0600 file written by install.sh/pg-setup.sh
# (default /root/.gnuai-db-pass) — never hardcoded, never in argv.
DB_PASS_FILE=${GNUAI_DB_PASS_FILE:-/root/.gnuai-db-pass}
DB_PASS=${GNUAI_DB_PASS:-$(cat "$DB_PASS_FILE" 2>/dev/null || true)}
[ -n "$DB_PASS" ] || { echo "guest-fix: no DB password (set GNUAI_DB_PASS or $DB_PASS_FILE)" >&2; exit 1; }
# private scratch for the settrans error log
WORK=$(mktemp -d /tmp/gnuai-guestfix.XXXXXX) || exit 1
trap 'rm -rf "$WORK"' EXIT
chmod 700 "$WORK"

say() { printf '%s\n' "$*"; }
ok() { say "  ✅ $*"; }
ko() { say "  ❌ $*"; }

say "=== guest-fix: diagnostic ==="

# --- 1. PostgreSQL -------------------------------------------------------
say "[1/3] PostgreSQL..."

# Check that the service is running
pg_isready 2>/dev/null | grep -q accepting && ok "PG tourne (socket local)" || {
    pg_ctlcluster $(ls /etc/postgresql/ | head -1) main start 2>/dev/null || service postgresql start
    sleep 2
}

# Create user/db via the local socket (trust on the maintenance socket
# only).  The password goes on psql's stdin, never in argv.
PW_SQL=$(printf '%s' "$DB_PASS" | sed "s/'/''/g")
su - postgres -c "psql" 2>/dev/null <<SQL
DO \$do\$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='gnuai') THEN
        CREATE ROLE gnuai LOGIN PASSWORD '$PW_SQL' SUPERUSER;
    ELSE
        ALTER ROLE gnuai WITH PASSWORD '$PW_SQL' SUPERUSER;
    END IF;
END
\$do\$;
SQL
su - postgres -c "psql -c \"SELECT 1 FROM pg_database WHERE datname='gnuai'\"" | grep -q 1 || su - postgres -c "createdb gnuai" 2>/dev/null
su - postgres -c "psql -c \"GRANT ALL ON DATABASE gnuai TO gnuai;\"" 2>/dev/null
su - postgres -c "psql -d gnuai -c 'GRANT ALL ON SCHEMA public TO gnuai;'" 2>/dev/null

# Tester connexion socket (local maintenance socket = trust)
su - postgres -c "psql -d gnuai -c 'SELECT 1;'" >/dev/null 2>&1 && ok "db gnuai accessible (socket local)" || ko "db gnuai inaccessible"

# Tester connexion TCP (scram-sha-256; never downgrade pg_hba to trust)
PGPASSWORD=$DB_PASS psql -h 127.0.0.1 -U gnuai -d gnuai -c "SELECT 1;" >/dev/null 2>&1 && ok "connexion TCP gnuai@gnuai OK (scram-sha-256)" || {
    ko "connexion TCP échoue — pg_hba.conf:"
    HBA=$(find /etc/postgresql -name pg_hba.conf | head -1)
    grep -v "^#" "$HBA" | grep -v "^$" | head -5
    ko "TCP KO — ne PAS passer pg_hba en trust: vérifier que les lignes 'host' sont en scram-sha-256 et le mot de passe de $DB_PASS_FILE"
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

# --- 3. Manual mounting with diagnostics ----------------------------------
say "[3/3] montage..."

mount_node() {
    path=$1; bin=$2; shift 2
    [ -x "$bin" ] || { ko "$path: $bin non exécutable"; return 1; }

    # Unmount if already mounted
    settrans -g "$path" 2>/dev/null || true

    # Create the node if it does not exist
    [ -e "$path" ] || touch "$path"

    # Try the mount with stderr visible (private scratch file)
    if settrans -a "$path" "$bin" "$@" 2>"$WORK/settrans-err.log"; then
        ok "$path monté"
    else
        ko "$path: settrans a échoué:"
        cat "$WORK/settrans-err.log" | head -3
    fi
}

# No password in the conninfo argv: it would be world-readable in
# /proc/<pid>/cmdline of the translator.  PGPASSWORD is inherited by
# the settrans child instead.
CONNINFO="dbname=gnuai host=127.0.0.1 user=gnuai"

# Mount /db with the local socket too
PGPASSWORD="$DB_PASS" mount_node /db "$SRC/data-base-translator/src/db-translator" --conninfo "$CONNINFO"
mount_node /orchestrate "$SRC/orchestrator-translator/src/orchestrator-translator"

N_LLM=${N_LLM:-4}
i=1
while [ "$i" -le "$N_LLM" ]; do
    mount_node "/llm$i" "$SRC/neuron-translator/src/sigmoid-neuron-translator"
    i=$((i + 1))
done

mount_node /web "$SRC/httpfs-translator/src/httpfs-translator"

# Verification
say ""
say "=== Test ==="
sleep 2
echo '{"status": true}' > /db 2>/dev/null && cat /db 2>/dev/null | head -c 150; echo
