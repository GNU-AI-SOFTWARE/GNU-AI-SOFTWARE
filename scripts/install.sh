#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# install.sh — build and mount the WHOLE GNU AI stack
# in the Hurd VM.  Run as root inside the VM :
#
#   sh /root/GNU-AI/GNU-AI-SOFTWARE/scripts/install.sh
#
# Environment :
#   N_LLM     number of /llm nodes (default 4)
#   SRC       sources root (default /root/GNU-AI)
#   GNUAI_DB_PASS       DB password (env; never pass it on a command
#                       line — argv is world-readable in /proc)
#   GNUAI_DB_PASS_FILE  0600 file holding the DB password; created with
#                       a strong random value on first run if neither
#                       is set (default /root/.gnuai-db-pass)

set -u

N_LLM=${N_LLM:-4}
SRC=${SRC:-/root/GNU-AI}
DB_NAME=gnuai
DB_USER=gnuai

# --- DB password: env var or 0600 file, else generate a strong random
# one; never hardcoded, never on a command line -----------------------
DB_PASS_FILE=${GNUAI_DB_PASS_FILE:-/root/.gnuai-db-pass}
if [ -n "${GNUAI_DB_PASS:-}" ]; then
    DB_PASS=$GNUAI_DB_PASS
elif [ -f "$DB_PASS_FILE" ]; then
    DB_PASS=$(cat "$DB_PASS_FILE")
else
    umask 077
    DB_PASS=$(openssl rand -hex 24 2>/dev/null || head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n')
    printf '%s\n' "$DB_PASS" > "$DB_PASS_FILE"
    chmod 600 "$DB_PASS_FILE"
fi
[ -n "$DB_PASS" ] || { echo "install: could not obtain a DB password" >&2; exit 1; }

# --- private scratch dir for temp files (SQL with the password hash,
# build/settrans logs): mktemp 0700, removed on exit ------------------
WORK=$(mktemp -d /tmp/gnuai-install.XXXXXX) || exit 1
trap 'rm -rf "$WORK"' EXIT
chmod 700 "$WORK"

say() { printf '%s\n' "$*"; }
ok()  { say "  ✅ $*"; }
ko()  { say "  ❌ $*"; }
info() { say "  ℹ️  $*"; }

say "=== GNU AI — build & mount Hurd (N_LLM=$N_LLM) ==="
say "    $(uname -a)"

# ---------------------------------------------------------------------
# 0. Fix apt sources for Debian Hurd ports
# ---------------------------------------------------------------------
say "[0/6] sources APT (Hurd ports)..."
# Always rewrite sources.list cleanly — the stock Hurd image has both
# "debian-ports/" and "debian-ports" variants that apt sees as duplicate
# targets, plus deb-src lines it warns about.
cat > /etc/apt/sources.list <<'EOF'
deb http://deb.debian.org/debian-ports sid main
deb http://deb.debian.org/debian-ports unreleased main
EOF
info "sources.list nettoyé (sid + unreleased, sans deb-src, sans doublons)"
apt-get update -qq 2>&1 | tail -2 || true

# ---------------------------------------------------------------------
# 1. System dependencies (Hurd packages)
# ---------------------------------------------------------------------
say "[1/6] dépendances..."

# Repair dpkg if interrupted
dpkg --force-confold --configure -a 2>/dev/null || true

# Packages available on Hurd (no libmachuser-dev, the
# Hurd headers come with the system)
PKGS="build-essential gcc make autoconf automake pkg-config libtool \
      libpq-dev postgresql postgresql-client \
      libcurl4-openssl-dev libmicrohttpd-dev libssl-dev \
      git ca-certificates mig bison flex curl wget"

DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
    --no-install-recommends \
    -o Dpkg::Options::="--force-confdef" \
    -o Dpkg::Options::="--force-confold" \
    $PKGS 2>&1 | tail -3 || true

command -v gcc >/dev/null 2>&1 && ok "gcc $(gcc -dumpversion)" || ko "gcc manquant"
command -v pg_config >/dev/null 2>&1 && ok "libpq $(pg_config --version)" || ko "libpq-dev manquant"
command -v psql >/dev/null 2>&1 && ok "postgresql client" || ko "postgresql manquant"

# ---------------------------------------------------------------------
# 2. PostgreSQL — config + start + create DB
# ---------------------------------------------------------------------
say "[2/6] PostgreSQL..."

# D'abord essayer le script robuste pg-setup.sh (Hurd: pas de cluster auto)
if [ -x "$(dirname "$0")/pg-setup.sh" ]; then
    sh "$(dirname "$0")/pg-setup.sh" 2>&1 | tail -2
fi

# Find the installed version
PGVER=$(ls /etc/postgresql/ 2>/dev/null | head -1)
if [ -z "$PGVER" ]; then
    # Create the cluster
    PGVER=$(ls /usr/lib/postgresql/ 2>/dev/null | head -1)
    [ -n "$PGVER" ] && pg_createcluster "$PGVER" main --start 2>/dev/null || true
    PGVER=$(ls /etc/postgresql/ 2>/dev/null | head -1)
fi

if [ -n "$PGVER" ]; then
    info "PostgreSQL $PGVER détecté"
    # Start
    pg_ctlcluster "$PGVER" main start 2>/dev/null || service postgresql start 2>/dev/null || true
    sleep 3

    # pg_hba.conf: scram-sha-256 on every TCP (host) line, trust ONLY
    # on the local maintenance socket (local lines).  Never trust on
    # TCP — that would let any local process connect as any user.
    HBA="/etc/postgresql/$PGVER/main/pg_hba.conf"
    if [ -f "$HBA" ]; then
        cp "$HBA" "$HBA.bak"
        sed -i -e '/^host[[:space:]]/ s/\(scram-sha-256\|md5\|trust\|ident\|peer\)[[:space:]]*$/scram-sha-256/' \
               -e '/^local[[:space:]]/ s/\(scram-sha-256\|md5\|trust\|ident\|peer\)[[:space:]]*$/trust/' \
               "$HBA"
        pg_ctlcluster "$PGVER" main reload 2>/dev/null || pg_ctlcluster "$PGVER" main restart 2>/dev/null || true
        sleep 1
    fi

    # --- Create DB + user via an SQL file (avoids quoting issues) ---
    # On Hurd, the postgres user has /sbin/nologin → need su -s /bin/sh
    # and cd /tmp because getcwd() fails from /root.  The SQL contains
    # the password: keep it in the private mktemp dir, mode 0600.
    # A single quote in DB_PASS would break out of the SQL string
    # literal: escape it the SQL way, by doubling it.
    DB_PASS_SQL=$(printf '%s' "$DB_PASS" | sed "s/'/''/g")
    PGSQL="$WORK/gnuai-pg-setup.sql"
    cat > "$PGSQL" <<SQLEOF
CREATE DATABASE $DB_NAME;
DO \$do\$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = '$DB_USER') THEN
        CREATE ROLE $DB_USER LOGIN PASSWORD '$DB_PASS_SQL' SUPERUSER;
    ELSE
        ALTER ROLE $DB_USER WITH PASSWORD '$DB_PASS_SQL' SUPERUSER;
    END IF;
END
\$do\$;
GRANT ALL ON DATABASE $DB_NAME TO $DB_USER;
SQLEOF
    su -s /bin/sh postgres -c "cd /tmp && psql -f $PGSQL" 2>/dev/null || true
    su -s /bin/sh postgres -c "cd /tmp && psql -d $DB_NAME -c 'GRANT ALL ON SCHEMA public TO $DB_USER; GRANT ALL ON SCHEMA public TO public;'" 2>/dev/null || true
    rm -f "$PGSQL"

    # Reload the config just in case
    pg_ctlcluster "$PGVER" main reload 2>/dev/null || true
    sleep 1

    # --- Tests de connexion ---
    # 1. Socket local (en tant que postgres)
    if su -s /bin/sh postgres -c "cd /tmp && psql -d $DB_NAME -c 'SELECT 1;'" >/dev/null 2>&1; then
        ok "socket local: db $DB_NAME OK"
    else
        ko "socket local: db $DB_NAME KO"
    fi

    # 2. TCP 127.0.0.1 (scram-sha-256; trust is only on the local socket)
    if PGPASSWORD=$DB_PASS psql -h 127.0.0.1 -U $DB_USER -d $DB_NAME -c "SELECT 1;" >/dev/null 2>&1; then
        ok "TCP 127.0.0.1: $DB_USER@$DB_NAME OK (scram-sha-256)"
    else
        ko "TCP 127.0.0.1 échoue — vérifier $HBA (scram-sha-256 attendu, PAS trust)"
    fi
else
    ko "PostgreSQL non installé"
fi

# ---------------------------------------------------------------------
# 3. Compilation des translators
# ---------------------------------------------------------------------
say "[3/6] compilation..."

build_repo() {
    name=$1
    dir="$SRC/$name"
    [ -d "$dir" ] || { ko "$name: sources absentes ($dir)"; return 1; }
    cd "$dir" || return 1

    # Clean a previous broken build
    make distclean >/dev/null 2>&1 || true

    # autogen if configure does not exist
    if [ ! -f configure ]; then
        if [ -f autogen.sh ]; then
            sh autogen.sh >/dev/null 2>&1 || { ko "$name: autogen.sh a échoué"; return 1; }
        elif [ -f configure.ac ]; then
            autoreconf -fi >/dev/null 2>&1 || { ko "$name: autoreconf a échoué"; return 1; }
        fi
    fi

    # configure
    if [ -f configure ]; then
        ./configure >"$WORK/configure-$name.log" 2>&1 || {
            ko "$name: configure a échoué (voir $WORK/configure-$name.log)"
            tail -10 "$WORK/configure-$name.log"
            return 1
        }
    fi

    # make
    if [ -f Makefile ]; then
        make -j2 >"$WORK/make-$name.log" 2>&1 && ok "$name compilé" || {
            ko "$name: make a échoué (voir $WORK/make-$name.log)"
            tail -10 "$WORK/make-$name.log"
            return 1
        }
    else
        ko "$name: pas de Makefile"
        return 1
    fi
}

build_repo data-base-translator
build_repo neuron-translator
build_repo orchestrator-translator
build_repo httpfs-translator
build_repo inference-translator
build_repo agent-translator

# ---------------------------------------------------------------------
# 4. Montage
# ---------------------------------------------------------------------
say "[4/6] montage..."

# No password in the conninfo: it would land in the translator's argv
# (world-readable in /proc).  The password goes through the PGPASSWORD
# env var of the settrans child instead.
CONNINFO="dbname=$DB_NAME host=127.0.0.1 user=$DB_USER"
DB_BIN="$SRC/data-base-translator/src/db-translator"
ORCH_BIN="$SRC/orchestrator-translator/src/orchestrator-translator"
NEURON_BIN="$SRC/neuron-translator/src/sigmoid-neuron-translator"
HTTPFS_BIN="$SRC/httpfs-translator/src/httpfs"
API_BIN="$SRC/httpfs-translator/src/gnuai-api"
AGENT_BIN="$SRC/agent-translator/src/agent-translator"

mount_node() {
    path=$1; bin=$2; shift 2
    [ -x "$bin" ] || { ko "$path: binaire $bin non exécutable"; return 1; }
    # Clean any existing translator (even a ghost one)
    settrans -g "$path" 2>/dev/null || true
    sleep 0.3
    # If the file still exists, delete it and recreate it
    if [ -e "$path" ]; then
        rm -f "$path" 2>/dev/null || true
    fi
    touch "$path" 2>/dev/null || { ko "$path: impossible de créer le nœud"; return 1; }
    if settrans -a "$path" "$bin" "$@" 2>"$WORK/settrans-$(basename "$path").log"; then
        ok "$path monté"
    else
        ko "$path: settrans a échoué (voir $WORK/settrans-$(basename "$path").log)"
        return 1
    fi
}

# PGPASSWORD is inherited by the translator started by settrans; the
# password never appears in any argv.
PGPASSWORD="$DB_PASS" mount_node /db "$DB_BIN" --conninfo "$CONNINFO"
# The orchestrator mounts the /llm<N> itself (scalable, phase 4.3) :
# pass it --instances node:/llm --neuron <bin> and --min-instances N_LLM
mount_node /orchestrate "$ORCH_BIN" --storage "db:/db" --instances "node:/llm" --neuron "$NEURON_BIN" --min-instances "$N_LLM"

# /agent — holistic node : user prompt → orchestrator (agent loop)
mount_node /agent "$AGENT_BIN" --orchestrate /orchestrate --db /db

mount_node /web "$HTTPFS_BIN" "http://127.0.0.1:18080/"

# ---------------------------------------------------------------------
# 5. API HTTP
# ---------------------------------------------------------------------
say "[5/6] API HTTP..."
if [ -x "$API_BIN" ]; then
    pkill -f gnuai-api 2>/dev/null; sleep 1
    setsid nohup "$API_BIN" --port 18080 --orchestrate /orchestrate --db /db >"$WORK/gnuai-api.log" 2>&1 &
    sleep 2
    if command -v curl >/dev/null 2>&1; then
        curl -s --max-time 3 http://127.0.0.1:18080/health 2>/dev/null | grep -q 'ok\|status' && ok "API :18080/health" || ko "API down (voir $WORK/gnuai-api.log)"
    elif command -v wget >/dev/null 2>&1; then
        wget -q -O- --timeout=3 http://127.0.0.1:18080/health 2>/dev/null | grep -q 'ok\|status' && ok "API :18080/health" || ko "API down"
    else
        # Fallback: bash /dev/tcp
        exec 3<>/dev/tcp/127.0.0.1/18080 2>/dev/null && { echo -e "GET /health HTTP/1.0\r\n\r" >&3; head -c 200 <&3 | grep -q '200\|ok\|status' && ok "API :18080 répond" || ko "API down"; exec 3>&-; } || ko "API down (pas de client HTTP)"
    fi
fi

# ---------------------------------------------------------------------
# 6. Verification
# ---------------------------------------------------------------------
say "[6/6] vérification..."
sleep 2
R=0

echo '{"status": true}' > /db 2>/dev/null
DB_RESP=$(cat /db 2>/dev/null | head -c 200)
echo "$DB_RESP" | grep -q '"connected"[[:space:]]*:[[:space:]]*true' && ok "/db connecté: $DB_RESP" || { echo "$DB_RESP" | grep -q '"' && ok "/db: $DB_RESP" || { ko "/db: $DB_RESP"; R=1; }; }

# For /orchestrate, the translator is active so echo may fail — test by read only
ORCH_RESP=$(cat /orchestrate 2>/dev/null | head -c 200)
[ -n "$ORCH_RESP" ] && ok "/orchestrate répond: $ORCH_RESP" || ko "/orchestrate vide"; 

echo 'status' > /llm1 2>/dev/null
LLM_RESP=$(cat /llm1 2>/dev/null | head -c 100)
[ -n "$LLM_RESP" ] && ok "/llm1: $LLM_RESP" || { ko "/llm1 vide"; R=1; }

# Load the trained model on all /llm nodes (if it exists)
MODEL=""
for m in "$SRC/model-hf-fr.nn" "$SRC/model-hf.nn" /root/gnuai-model.nn; do
    [ -f "$m" ] && MODEL="$m" && break
done
if [ -n "$MODEL" ]; then
    i=1
    while [ "$i" -le "$N_LLM" ]; do
        printf "load %s\n" "$MODEL" > "/llm$i" 2>/dev/null
        i=$((i + 1))
    done
    ok "modèle chargé sur /llm1..$N_LLM: $MODEL"
fi

# /web via httpfs — check the translator is active (settrans lists it) or the node has content
if settrans /web >/dev/null 2>&1 || [ -n "$(ls /web/ 2>/dev/null)" ]; then
    ok "/web monté (httpfs): $(ls /web/ 2>/dev/null | tr '\n' ' ')"
else
    ko "/web non monté"
fi

# /agent — holistic node
if [ -d /agent ] && [ -e /agent/status ]; then
    ok "/agent monté: $(cat /agent/status 2>/dev/null | head -c 120)"
else
    ko "/agent non monté"
fi

say ""
say "=== Résumé ==="
say "  /llm: $(ls -d /llm* 2>/dev/null | wc -l)/$N_LLM  |  /db /orchestrate /web  |  API :18080"
say ""
say "  Commandes de test :"
say "    echo '{\"status\":true}' > /db && cat /db"
say "    curl -s http://127.0.0.1:18080/health"
say "    echo '{\"command\":\"metrics\"}' > /orchestrate && cat /orchestrate | grep gnuai_ | head -5"
say "    cd $SRC/data-base-translator && DB_CONNINFO=\"$CONNINFO\" sh tests/test_tenant_isolation.sh"
say ""
[ "$R" = 0 ] && say "✅ Stack GNU AI prête !" || say "⚠️  Partiel — voir ❌ ci-dessus"
exit $R
