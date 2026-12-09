#!/bin/sh
# PA-200 Community Script: MariaDB 11.4 LTS Server
set -eu
opkg update
opkg install mariadb-server mariadb-client openssl-util

mkdir -p /srv/mysql /var/run/mysql /var/log/mysql /etc/mysql/ssl

# Pre-generate TLS cert/key cleanly via openssl (3s) so MariaDB 11.4 does not stall in auto-keygen on MIPS64
if [ ! -f /etc/mysql/ssl/server-cert.pem ] || [ ! -f /etc/mysql/ssl/server-key.pem ]; then
	openssl req -x509 -nodes -newkey rsa:2048 -days 3650 \
		-subj "/CN=mariadb-pa200" \
		-keyout /etc/mysql/ssl/server-key.pem \
		-out /etc/mysql/ssl/server-cert.pem
	chmod 640 /etc/mysql/ssl/server-key.pem
fi

if [ -f /etc/mysql/conf.d/50-server.cnf ]; then
	sed -i 's|^[#[:space:]]*datadir[[:space:]]*=.*|datadir = /srv/mysql|' /etc/mysql/conf.d/50-server.cnf
	sed -i 's|^[#[:space:]]*bind-address[[:space:]]*=.*|bind-address = 0.0.0.0|' /etc/mysql/conf.d/50-server.cnf
	sed -i 's|^[#[:space:]]*ssl-cert[[:space:]]*=.*|ssl-cert = /etc/mysql/ssl/server-cert.pem|' /etc/mysql/conf.d/50-server.cnf
	sed -i 's|^[#[:space:]]*ssl-key[[:space:]]*=.*|ssl-key = /etc/mysql/ssl/server-key.pem|' /etc/mysql/conf.d/50-server.cnf
	grep -qE '^[[:space:]]*datadir[[:space:]]*=' /etc/mysql/conf.d/50-server.cnf || printf '\ndatadir = /srv/mysql\n' >> /etc/mysql/conf.d/50-server.cnf
	grep -qE '^[[:space:]]*bind-address[[:space:]]*=' /etc/mysql/conf.d/50-server.cnf || printf 'bind-address = 0.0.0.0\n' >> /etc/mysql/conf.d/50-server.cnf
	grep -qE '^[[:space:]]*ssl-cert[[:space:]]*=' /etc/mysql/conf.d/50-server.cnf || printf 'ssl-cert = /etc/mysql/ssl/server-cert.pem\n' >> /etc/mysql/conf.d/50-server.cnf
	grep -qE '^[[:space:]]*ssl-key[[:space:]]*=' /etc/mysql/conf.d/50-server.cnf || printf 'ssl-key = /etc/mysql/ssl/server-key.pem\n' >> /etc/mysql/conf.d/50-server.cnf
fi

if [ ! -f /srv/mysql/mysql/tables_priv.MAD ]; then
	mysql_install_db --force --skip-name-resolve --skip-test-db --basedir=/usr --datadir=/srv/mysql
fi
VER="$(mysqld --version | sed -n 's|.*Ver[[:blank:]]*\([0-9.]*\)-.*|\1|p')"
[ -n "$VER" ] && echo "$VER" > /srv/mysql/.version
chown -Rh mariadb:mariadb /srv/mysql /var/run/mysql /var/log/mysql /etc/mysql/ssl 2>/dev/null || true

if [ -f /etc/config/mysqld ]; then
	uci -q set mysqld.general.enabled='1'
	uci -q set mysqld.general.options='--skip-name-resolve'
	uci -q commit mysqld
fi

/etc/init.d/mysqld enable
/etc/init.d/mysqld restart

i=0
while [ "$i" -lt 25 ]; do
	if mariadb -e "SELECT 1;" >/dev/null 2>&1; then
		break
	fi
	sleep 1
	i=$((i + 1))
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== MariaDB 11.4 LTS ===
Port     : 3306 (listening on 0.0.0.0, TLS enabled)
Data Dir : /srv/mysql
Socket   : /var/run/mysql/mysql.sock
CLI      : mariadb (or mysql)
INFO
cat /root/PA200_APP_INFO.txt
