#!/bin/sh
# pg-setup.sh — robust PostgreSQL setup on Debian GNU/Hurd
set -u
export PATH=/usr/lib/postgresql/19/bin:$PATH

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
    f.write("local all all trust\n")
    f.write("host all all 127.0.0.1/32 trust\n")
    f.write("host all all ::1/128 trust\n")
PYEOF
chown postgres "$CONF" "$HBA" 2>/dev/null || true

# 4. Stop if running, then start
mkdir -p /var/run/postgresql
chown postgres /var/run/postgresql
su -s /bin/sh postgres -c "cd /tmp && pg_ctl -D /var/lib/postgresql/19/main stop -m fast" 2>/dev/null || true
sleep 1
su -s /bin/sh postgres -c "cd /tmp && pg_ctl -D /var/lib/postgresql/19/main -l /tmp/pg.log start" 2>&1
sleep 4

# 5. Create gnuai user + db
psql -h 127.0.0.1 -U postgres -tAc "SELECT 1" 2>&1 | head -1
psql -h 127.0.0.1 -U postgres -c "CREATE USER gnuai WITH PASSWORD 'gnuai' SUPERUSER;" 2>&1 | grep -v NOTICE || true
psql -h 127.0.0.1 -U postgres -c "CREATE DATABASE gnuai OWNER gnuai;" 2>&1 | grep -v NOTICE || true

# 6. Test
PGPASSWORD=gnuai psql -h 127.0.0.1 -U gnuai -d gnuai -tAc "SELECT 'PG_OK', count(*) FROM pg_tables" 2>&1
echo "PG_SETUP_DONE"
