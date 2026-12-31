#!/bin/sh
# pg-setup.sh — robust PostgreSQL setup on Debian GNU/Hurd
#
# The gnuai role gets a STRONG RANDOM password (openssl rand -hex),
# stored in a 0600 file (GNUAI_DB_PASS_FILE, default /root/.gnuai-db-pass)
# or taken from the GNUAI_DB_PASS env var — never a hardcoded one and
# never on a command line.  pg_hba.conf keeps scram-sha-256 on TCP
# and uses peer (not trust) on the local maintenance socket.  The
# gnuai application role is a plain LOGIN role — NOT superuser.
set -u
export PATH=/usr/lib/postgresql/19/bin:$PATH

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
[ -n "$DB_PASS" ] || { echo "pg-setup: could not obtain a DB password" >&2; exit 1; }

# 1. Ensure postgres user exists
id postgres 2>/dev/null || useradd -r -m -d /var/lib/postgresql -s /bin/sh postgres

# 2. Init DB if needed
if [ ! -f /var/lib/postgresql/19/main/PG_VERSION ]; then
    rm -rf /var/lib/postgresql/19/main
    mkdir -p /var/lib/postgresql/19/main
    chown -R postgres /var/lib/postgresql
    su -s /bin/sh postgres -c "cd /tmp && initdb -D /var/lib/postgresql/19/main --locale=C -E UTF8" 2>&1 | tail -2
fi

# 3. Write config with python (avoids shell quoting hell)
CONF=/var/lib/postgresql/19/main/postgresql.conf
HBA=/var/lib/postgresql/19/main/pg_hba.conf
python3 << 'PYEOF'
conf = "/var/lib/postgresql/19/main/postgresql.conf"
hba = "/var/lib/postgresql/19/main/pg_hba.conf"
with open(conf, "w") as f:
    f.write("listen_addresses = '127.0.0.1'\nport = 5432\n")
with open(hba, "w") as f:
    # peer on the local maintenance socket (the OS user must match the
    # DB role — no password, no trust); scram-sha-256 on TCP
    f.write("local all all peer\n")
    f.write("host all all 127.0.0.1/32 scram-sha-256\n")
    f.write("host all all ::1/128 scram-sha-256\n")
PYEOF
chown postgres "$CONF" "$HBA" 2>/dev/null || true

# 4. Stop if running, then start
mkdir -p /var/run/postgresql
chown postgres /var/run/postgresql
su -s /bin/sh postgres -c "cd /tmp && pg_ctl -D /var/lib/postgresql/19/main stop -m fast" 2>/dev/null || true
sleep 1
su -s /bin/sh postgres -c "cd /tmp && pg_ctl -D /var/lib/postgresql/19/main -l /tmp/pg.log start" 2>&1
sleep 4

# 5. Create gnuai user + db.  The password travels on psql's STDIN
# (SQL text) or in the PGPASSWORD env var — never in argv (/proc/<pid>/
# cmdline is world-readable).
PW_SQL=$(printf '%s' "$DB_PASS" | sed "s/'/''/g")
PGPASSWORD=$DB_PASS psql -h 127.0.0.1 -U postgres -tAc "SELECT 1" 2>&1 | head -1
PGPASSWORD=$DB_PASS psql -h 127.0.0.1 -U postgres 2>&1 <<SQL | grep -v NOTICE || true
DO \$do\$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'gnuai') THEN
        CREATE ROLE gnuai LOGIN PASSWORD '$PW_SQL';
    ELSE
        ALTER ROLE gnuai WITH PASSWORD '$PW_SQL';
    END IF;
END
\$do\$;
SQL
psql -h 127.0.0.1 -U postgres -c "CREATE DATABASE gnuai OWNER gnuai;" 2>&1 | grep -v NOTICE || true

# 6. Test (TCP, scram-sha-256)
PGPASSWORD=$DB_PASS psql -h 127.0.0.1 -U gnuai -d gnuai -tAc "SELECT 'PG_OK', count(*) FROM pg_tables" 2>&1
echo "PG_SETUP_DONE"
