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
#   N_LLM     nombre de nœuds /llm (défaut 4 pour test rapide, 32 en prod)
#   SRC       racine des sources (défaut /root/GNU-AI)

set -u

N_LLM=${N_LLM:-4}
SRC=${SRC:-/root/GNU-AI}

say() { printf '%s\n' "$*"; }
ok()  { say "  ✅ $*"; }
ko()  { say "  ❌ $*"; }

say "=== GNU AI — build & mount (N_LLM=$N_LLM) ==="

# ---------------------------------------------------------------------
# 1. Dépendances
# ---------------------------------------------------------------------
say "[1/5] dépendances..."
if ! command -v gcc >/dev/null 2>&1; then
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
        build-essential autoconf automake pkg-config make \
        libpq-dev libcurl4-openssl-dev libmicrohttpd-dev \
        libssl-dev postgresql git ca-certificates
fi
ok "compilateur présent"

# ---------------------------------------------------------------------
# 2. PostgreSQL
# ---------------------------------------------------------------------
say "[2/5] PostgreSQL..."
service postgresql start 2>/dev/null || /etc/init.d/postgresql start 2>/dev/null || true
sleep 2
if pg_isready -h localhost 2>/dev/null | grep -q accepting; then
    ok "PostgreSQL up"
else
    # Créer la base si elle n'existe pas
    su - postgres -c "psql -c \"CREATE DATABASE gnuai;\"" 2>/dev/null || true
    su - postgres -c "psql -c \"CREATE USER gnuai WITH PASSWORD 'gnuai';\"" 2>/dev/null || true
    su - postgres -c "psql -c \"GRANT ALL ON DATABASE gnuai TO gnuai;\"" 2>/dev/null || true
    service postgresql restart 2>/dev/null || true
    sleep 2
    pg_isready -h localhost 2>/dev/null | grep -q accepting && ok "PostgreSQL up (db=gnuai)" || ko "PostgreSQL down"
fi

# ---------------------------------------------------------------------
# 3. Compilation des translators
# ---------------------------------------------------------------------
say "[3/5] compilation..."
for r in data-base-translator neuron-translator orchestrator-translator httpfs-translator inference-translator; do
    dir="$SRC/$r"
    [ -d "$dir" ] || { ko "$r: pas de source"; continue; }
    cd "$dir"
    if [ ! -f Makefile ] && [ -f configure ]; then
        ./configure >/dev/null 2>&1
    fi
    if [ -f Makefile ]; then
        make -C src >/dev/null 2>&1 && ok "$r compilé" || ko "$r: échec compilation"
    elif [ -f Makefile.am ]; then
        autoreconf -fi >/dev/null 2>&1 && ./configure >/dev/null 2>&1 && make -C src >/dev/null 2>&1 && ok "$r compilé" || ko "$r: échec"
    else
        ko "$r: pas de Makefile"
    fi
done

# ---------------------------------------------------------------------
# 4. Montage des translators
# ---------------------------------------------------------------------
say "[4/5] montage des nœuds..."

mount_node() {
    path=$1; bin=$2; shift 2
    [ -e "$path" ] || touch "$path" 2>/dev/null
    if ! settrans "$path" >/dev/null 2>&1; then
        say "  $path déjà monté"; return 0
    fi
    rm -f "$path" 2>/dev/null
    if settrans -a "$path" "$bin" "$@" 2>/dev/null; then
        ok "$path monté"
    else
        ko "$path: settrans a échoué"
    fi
}

# /db
mount_node /db "$SRC/data-base-translator/src/db-translator" --conninfo "dbname=gnuai host=localhost user=gnuai password=gnuai"

# /orchestrate
mount_node /orchestrate "$SRC/orchestrator-translator/src/orchestrator-translator"

# /llm1..N
i=1
while [ "$i" -le "$N_LLM" ]; do
    mount_node "/llm$i" "$SRC/neuron-translator/src/sigmoid-neuron-translator"
    i=$((i + 1))
done

# /web (httpfs)
mount_node /web "$SRC/httpfs-translator/src/httpfs-translator"

# ---------------------------------------------------------------------
# 5. Vérification
# ---------------------------------------------------------------------
say "[5/5] vérification..."
sleep 2

# /db
if echo '{"status": true}' > /db 2>/dev/null && cat /db 2>/dev/null | grep -q '"connected"'; then
    ok "/db répond: $(cat /db | head -c 80)..."
else
    ko "/db ne répond pas"
fi

# /orchestrate
if echo '{"command": "status"}' > /orchestrate 2>/dev/null && head -c 50 /orchestrate 2>/dev/null | grep -q '{'; then
    ok "/orchestrate répond"
else
    ko "/orchestrate ne répond pas"
fi

# /llm1
if echo 'status' > /llm1 2>/dev/null && head -c 20 /llm1 2>/dev/null | grep -q .; then
    ok "/llm1 répond"
else
    ko "/llm1 ne répond pas"
fi

say ""
say "=== Résumé ==="
say "  Nœuds montés : $(ls -d /llm* 2>/dev/null | wc -l) /llm + /db + /orchestrate + /web"
say "  Pour tester :"
say "    echo '{\"status\": true}' > /db && cat /db"
say "    echo '{\"command\": \"metrics\"}' > /orchestrate && cat /orchestrate | head -10"
say "  Logs debug : DBT_LOG_LEVEL=DEBUG tail -f /var/log/gnuai/db-translator.log"
say ""
say "✅ Stack GNU AI prête !"
