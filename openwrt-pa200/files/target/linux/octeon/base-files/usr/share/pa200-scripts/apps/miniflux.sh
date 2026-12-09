#!/bin/sh
# PA-200 Community Script: Miniflux RSS Reader (PostgreSQL 15)
set -eu
opkg update
opkg install miniflux pgsql-server pgsql-cli pgsql-cli-extra sudo

PGDATA="/srv/pgsql/data"
mkdir -p "$PGDATA" /var/run/postgresql
chown -R postgres:postgres /srv/pgsql /var/run/postgresql
cd /

if [ ! -f "$PGDATA/PG_VERSION" ]; then
	sudo -u postgres /usr/bin/initdb -D "$PGDATA" --encoding=UTF8
fi

sed -i "s|^[#[:space:]]*listen_addresses[[:space:]]*=.*|listen_addresses = '127.0.0.1'|" "$PGDATA/postgresql.conf" 2>/dev/null || true
grep -qE "^[[:space:]]*listen_addresses[[:space:]]*=" "$PGDATA/postgresql.conf" || echo "listen_addresses = '127.0.0.1'" >> "$PGDATA/postgresql.conf"
grep -q "127.0.0.1/32" "$PGDATA/pg_hba.conf" || echo "host all all 127.0.0.1/32 scram-sha-256" >> "$PGDATA/pg_hba.conf"

if [ -f /etc/config/postgresql ]; then
	uci -q set postgresql.config.PGDATA="$PGDATA"
	uci -q commit postgresql
fi

/etc/init.d/postgresql enable
/etc/init.d/postgresql restart

i=0
while [ "$i" -lt 30 ]; do
	if sudo -u postgres psql -h /var/run/postgresql -tAc "SELECT 1;" >/dev/null 2>&1; then
		break
	fi
	sleep 1
	i=$((i + 1))
done

sudo -u postgres psql -h /var/run/postgresql -tc "SELECT 1 FROM pg_roles WHERE rolname='miniflux'" | grep -q 1 || \
	sudo -u postgres psql -h /var/run/postgresql -c "CREATE USER miniflux WITH PASSWORD 'pa200mini';"
sudo -u postgres psql -h /var/run/postgresql -tc "SELECT 1 FROM pg_database WHERE datname='miniflux'" | grep -q 1 || \
	sudo -u postgres psql -h /var/run/postgresql -c "CREATE DATABASE miniflux OWNER miniflux;"

cat > /etc/miniflux.conf <<'CONF'
LISTEN_ADDR=0.0.0.0:8080
DATABASE_URL=postgres://miniflux:pa200mini@127.0.0.1/miniflux?sslmode=disable
RUN_MIGRATIONS=1
CREATE_ADMIN=1
ADMIN_USERNAME=admin
ADMIN_PASSWORD=pa200miniflux
CONF

uci -q set miniflux.main.config_file='/etc/miniflux.conf'
uci -q commit miniflux

/etc/init.d/miniflux enable
/etc/init.d/miniflux restart

for _i in 1 2 3 4 5 6 7 8; do
	netstat -tln 2>/dev/null | grep -q ":8080" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Miniflux Minimalist RSS Reader ===
Web UI   : http://<container-ip>:8080/
Login    : admin / pa200miniflux
Database : PostgreSQL (miniflux / pa200mini)
Config   : /etc/miniflux.conf
INFO
cat /root/PA200_APP_INFO.txt
