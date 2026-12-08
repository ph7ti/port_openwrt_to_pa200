#!/bin/sh
# PA-200 Community Script: PostgreSQL 15 Server
set -eu
opkg update
opkg install pgsql-server pgsql-cli

PGDATA="/srv/pgsql/data"
mkdir -p "$PGDATA"
chown -R postgres:postgres /srv/pgsql
if [ ! -f "$PGDATA/PG_VERSION" ]; then
	su -s /bin/sh postgres -c "initdb -D '$PGDATA' --encoding=UTF8"
fi

sed -i "s/^#listen_addresses = 'localhost'/listen_addresses = '*'/" "$PGDATA/postgresql.conf" 2>/dev/null || true
grep -q "192.168.0.0/16" "$PGDATA/pg_hba.conf" || echo "host all all 192.168.0.0/16 scram-sha-256" >> "$PGDATA/pg_hba.conf"

if [ -f /etc/config/postgresql ]; then
	uci -q set postgresql.config.PGDATA="$PGDATA"
	uci -q commit postgresql
fi

/etc/init.d/postgresql enable
/etc/init.d/postgresql restart

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== PostgreSQL 15 ===
Port     : 5432 (listening on LAN)
Data Dir : /srv/pgsql/data
CLI      : su -s /bin/sh postgres -c psql
NOTE: Set a password for user 'postgres': ALTER USER postgres WITH PASSWORD 'yourpass';
INFO
cat /root/PA200_APP_INFO.txt
