#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Claire Marie Coralie Énée <claire@gnu-ai.org>
#
# guest-build-and-mount.sh — compile et monte TOUTE la stack GNU AI
# dans la VM Hurd.  À lancer en root dans la VM :
#
#   sh /root/GNU-AI/GNU-AI-SOFTWARE/scripts/guest-build-and-mount.sh
#
# Environnement :
#   N_LLM     nombre de nœuds /llm (défaut 4)
#   SRC       racine des sources (défaut /root/GNU-AI)
#   DB_NAME   nom de la base (défaut gnuai)
#   DB_USER   user PostgreSQL (défaut gnuai)
#   DB_PASS   mot de passe (défaut gnuai)

set -u

N_LLM=${N_LLM:-4}
SRC=${SRC:-/root/GNU-AI}
DB_NAME=${DB_NAME:-gnuai}
DB_USER=${DB_USER:-gnuai}
DB_PASS=${DB_PASS:-gnuai}

say() { printf '%s\n' "$*"; }
ok()  { say "  ✅ $*"; }
ko()  { say "  ❌ $*"; }
info() { say "  ℹ️  $*"; }

say "=== GNU AI — build & mount (N_LLM=$N_LLM, db=$DB_NAME) ==="

# ---------------------------------------------------------------------
# 1. Dépendances système
# ---------------------------------------------------------------------
say "[1/6] dépendances système..."

need_pkg() {
    dpkg -s "$1" >/dev/null 2>&1 || echo "$1"
}

PKGS=""
for p in build-essential gcc make autoconf automake pkg-config \
         libpq-dev libcurl4-openssl-dev libmicrohttpd-dev libssl-dev \
         postgresql postgresql-client git ca-certificates e2fsprogs \
         libc0.3-dev libmachuser-dev hurd-dev gnumach-dev; do
    [ -n "$(need_pkg $p)" ] && PKGS="$PKGS $p"
done

if [ -n "$PKGS" ]; then
    info "installation:$PKGS"
    apt-get update -qq 2>&1 | tail -1
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq $PKGS 2>&1 | tail -3
fi

command -v gcc >/dev/null 2>&1 && ok "gcc présent" || ko "gcc manquant"
command -v pg_config >/dev/null 2>&1 && ok "libpq-dev présent" || ko "libpq-dev manquant"

# ---------------------------------------------------------------------
# 2. PostgreSQL — install, config, start, create DB
# ---------------------------------------------------------------------
say "[2/6] PostgreSQL..."

# S'assurer que le cluster existe
if [ ! -d /var/lib/postgresql/*/main ] && [ -x /usr/bin/pg_createcluster ]; then
    ver=$(ls /etc/postgresql/ 2>/dev/null | head -1)
    [ -n "$ver" ] && pg_createcluster "$ver" main 2>/dev/null || true
fi

# Démarrer PostgreSQL
service postgresql start 2>/dev/null || pg_ctlcluster $(ls /etc/postgresql/ | head -1) main start 2>/dev/null || true
sleep 3

if pg_isready -h localhost 2>/dev/null | grep -q accepting; then
    ok "PostgreSQL démarré"
else
    # Essayer de démarrer manuellement
    su - postgres -c "/usr/lib/postgresql/*/bin/pg_ctl -D /var/lib/postgresql/*/main -l /tmp/pg.log start" 2>/dev/null || true
    sleep 3
    pg_isready -h localhost 2>/dev/null | grep -q accepting && ok "PostgreSQL démarré (manuel)" || ko "PostgreSQL toujours down — voir /tmp/pg.log"
fi

# Configurer pg_hba.conf pour accepter les connexions localhost en md5/trust
HBA=$(find /etc/postgresql -name pg_hba.conf 2>/dev/null | head -1)
if [ -n "$HBA" ]; then
    cp "$HBA" "$HBA.bak" 2>/dev/null
    # Remplacer les lignes host par trust pour localhost
    sed -i 's/^\(host.*\)scram-sha-256/\1trust/; s/^\(host.*\)md5/\1trust/; s/^\(local.*\)peer/\1trust/' "$HBA" 2>/dev/null
    service postgresql reload 2>/dev/null || service postgresql restart 2>/dev/null || true
    sleep 2
fi

# Créer la base et l'utilisateur
if pg_isready -h localhost >/dev/null 2>&1; then
    su - postgres -c "psql -tc \"SELECT 1 FROM pg_database WHERE datname='$DB_NAME'\"" 2>/dev/null | grep -q 1 \
        || su - postgres -c "psql -c \"CREATE DATABASE $DB_NAME;\"" 2>/dev/null
    su - postgres -c "psql -tc \"SELECT 1 FROM pg_roles WHERE rolname='$DB_USER'\"" 2>/dev/null | grep -q 1 \
        || su - postgres -c "psql -c \"CREATE USER $DB_USER WITH PASSWORD '$DB_PASS' SUPERUSER;\"" 2>/dev/null
    su - postgres -c "psql -c \"GRANT ALL PRIVILEGES ON DATABASE $DB_NAME TO $DB_USER;\"" 2>/dev/null
    ok "base $DB_NAME + user $DB_USER créés"

    # Tester la connexion
    PGPASSWORD=$DB_PASS psql -h localhost -U $DB_USER -d $DB_NAME -c "SELECT 1;" >/dev/null 2>&1 \
        && ok "connexion $DB_USER@$DB_NAME OK" \
        || ko "connexion $DB_USER@$DB_NAME échoue"
fi

# ---------------------------------------------------------------------
# 3. Compilation des translators
# ---------------------------------------------------------------------
say "[3/6] compilation..."

build_repo() {
    name=$1
    dir="$SRC/$name"
    [ -d "$dir" ] || { ko "$name: pas de source dans $dir"; return 1; }
    cd "$dir" || return 1

    # autogen si nécessaire
    if [ ! -f configure ] && [ -f autogen.sh ]; then
        sh autogen.sh >/dev/null 2>&1
    fi
    if [ ! -f Makefile ] && [ -f configure ]; then
        ./configure >/dev/null 2>&1 || { ko "$name: configure a échoué"; return 1; }
    fi
    if [ -f Makefile ]; then
        make -j2 >/dev/null 2>&1 && ok "$name compilé" || { ko "$name: make a échoué"; make 2>&1 | tail -5; return 1; }
    else
        ko "$name: pas de Makefile après configure"
        return 1
    fi
}

build_repo data-base-translator
build_repo neuron-translator
build_repo orchestrator-translator
build_repo httpfs-translator
build_repo inference-translator

# ---------------------------------------------------------------------
# 4. Montage des translators
# ---------------------------------------------------------------------
say "[4/6] montage des nœuds..."

CONNINFO="dbname=$DB_NAME host=localhost user=$DB_USER password=$DB_PASS"

mount_node() {
    path=$1; bin=$2; shift 2
    [ -e "$path" ] || touch "$path" 2>/dev/null
    # Query: EBUSY = déjà monté
    if settrans "$path" >/dev/null 2>&1; then
        info "$path déjà monté (query OK = pas de translator)"
    else
        say "  $path déjà actif (EBUSY)"; return 0
    fi
    rm -f "$path" 2>/dev/null
    if [ ! -x "$bin" ]; then
        ko "$path: binaire $bin non exécutable"
        return 1
    fi
    if settrans -a "$path" "$bin" "$@" 2>/dev/null; then
        ok "$path monté"
    else
        ko "$path: settrans a échoué (binaire: $bin)"
    fi
}

DB_BIN="$SRC/data-base-translator/src/db-translator"
ORCH_BIN="$SRC/orchestrator-translator/src/orchestrator-translator"
NEURON_BIN="$SRC/neuron-translator/src/sigmoid-neuron-translator"
HTTPFS_BIN="$SRC/httpfs-translator/src/httpfs-translator"
API_BIN="$SRC/httpfs-translator/src/gnuai-api"

# Vérifier que les binaires existent
for b in "$DB_BIN" "$ORCH_BIN" "$NEURON_BIN" "$HTTPFS_BIN"; do
    [ -x "$b" ] || ko "binaire manquant: $b"
done

mount_node /db "$DB_BIN" --conninfo "$CONNINFO"
mount_node /orchestrate "$ORCH_BIN"

i=1
while [ "$i" -le "$N_LLM" ]; do
    mount_node "/llm$i" "$NEURON_BIN"
    i=$((i + 1))
done

mount_node /web "$HTTPFS_BIN"

# ---------------------------------------------------------------------
# 5. API HTTP (gnuai-api sur port 18080)
# ---------------------------------------------------------------------
say "[5/6] API HTTP..."
if [ -x "$API_BIN" ]; then
    pkill -f gnuai-api 2>/dev/null || true
    sleep 1
    nohup "$API_BIN" --port 18080 --orchestrate /orchestrate --db /db >/tmp/gnuai-api.log 2>&1 &
    sleep 2
    curl -s http://127.0.0.1:18080/health 2>/dev/null | grep -q ok && ok "API HTTP sur :18080" || ko "API HTTP down (voir /tmp/gnuai-api.log)"
else
    ko "gnuai-api non compilé"
fi

# ---------------------------------------------------------------------
# 6. Vérification finale
# ---------------------------------------------------------------------
say "[6/6] vérification..."
sleep 2

R=0
if echo '{"status": true}' > /db 2>/dev/null && cat /db 2>/dev/null | grep -q '"connected"'; then
    ok "/db répond: $(cat /db 2>/dev/null | head -c 100)"
else
    ko "/db ne répond pas"; R=1
fi

if echo '{"command": "status"}' > /orchestrate 2>/dev/null && head -c 50 /orchestrate 2>/dev/null | grep -q '{'; then
    ok "/orchestrate répond"
else
    ko "/orchestrate ne répond pas"; R=1
fi

if echo 'status' > /llm1 2>/dev/null && head -c 20 /llm1 2>/dev/null | grep -q .; then
    ok "/llm1 répond"
else
    ko "/llm1 ne répond pas"; R=1
fi

say ""
say "=== Résumé ==="
say "  Nœuds /llm montés : $(ls -d /llm* 2>/dev/null | wc -l)/$N_LLM"
say "  /db, /orchestrate, /web : $(ls -d /db /orchestrate /web 2>/dev/null | tr '\n' ' ')"
say "  API HTTP : http://127.0.0.1:18080/health"
say ""
say "  Tests rapides :"
say "    echo '{\"status\": true}' > /db && cat /db"
say "    echo '{\"command\": \"metrics\"}' > /orchestrate && cat /orchestrate | grep gnuai_ | head -5"
say "    curl -s http://127.0.0.1:18080/health"
say ""
say "  Tests phase 9.x :"
say "    cd /root/GNU-AI/data-base-translator"
say "    DB_CONNINFO=\"$CONNINFO\" sh tests/test_tenant_isolation.sh"
say "    DB_CONNINFO=\"$CONNINFO\" sh tests/test_encryption.sh"
say "    sh tests/test_metrics_debug.sh"
say ""
if [ "$R" = 0 ]; then
    say "✅ Stack GNU AI prête !"
else
    say "⚠️  Stack partiellement montée — voir les ❌ ci-dessus"
fi
exit $R
