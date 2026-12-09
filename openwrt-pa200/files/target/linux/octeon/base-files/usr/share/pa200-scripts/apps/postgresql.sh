#!/bin/sh
# PA-200 Community Script: PostgreSQL 15 Server
set -eu
opkg update
opkg install pgsql-server pgsql-cli pgsql-cli-extra sudo

PGDATA="/srv/pgsql/data"
mkdir -p "$PGDATA" /var/run/postgresql
chown -R postgres:postgres /srv/pgsql /var/run/postgresql
cd /

if [ ! -f "$PGDATA/PG_VERSION" ]; then
	sudo -u postgres /usr/bin/initdb -D "$PGDATA" --encoding=UTF8
fi

sed -i "s|^[#[:space:]]*listen_addresses[[:space:]]*=.*|listen_addresses = '*'|" "$PGDATA/postgresql.conf" 2>/dev/null || true
grep -qE "^[[:space:]]*listen_addresses[[:space:]]*=" "$PGDATA/postgresql.conf" || echo "listen_addresses = '*'" >> "$PGDATA/postgresql.conf"
grep -q "192.168.0.0/16" "$PGDATA/pg_hba.conf" || echo "host all all 192.168.0.0/16 scram-sha-256" >> "$PGDATA/pg_hba.conf"

if [ -f /etc/config/postgresql ]; then
	uci -q set postgresql.config.PGDATA="$PGDATA"
	uci -q commit postgresql
fi

/etc/init.d/postgresql enable
/etc/init.d/postgresql restart

# Wait up to 30s for PostgreSQL Unix socket /var/run/postgresql/.s.PGSQL.5432
i=0
while [ "$i" -lt 30 ]; do
	if sudo -u postgres psql -h /var/run/postgresql -tAc "SELECT 1;" >/dev/null 2>&1; then
		break
	fi
	sleep 1
	i=$((i + 1))
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== PostgreSQL 15 ===
Port     : 5432 (listening on 0.0.0.0)
Data Dir : /srv/pgsql/data
Socket   : /var/run/postgresql
CLI      : cd / && sudo -u postgres psql -h /var/run/postgresql
NOTE: Set a password for 'postgres' to log in from LAN: ALTER USER postgres WITH PASSWORD 'yourpass';
INFO
cat /root/PA200_APP_INFO.txt
