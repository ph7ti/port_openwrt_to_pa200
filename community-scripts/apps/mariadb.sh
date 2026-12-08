#!/bin/sh
# PA-200 Community Script: MariaDB 11.4 LTS Server
set -eu
opkg update
opkg install mariadb-server mariadb-client

mkdir -p /srv/mysql /var/run/mysqld
chown -R mariadb:mariadb /srv/mysql /var/run/mysqld 2>/dev/null || chown -R mysql:mysql /srv/mysql /var/run/mysqld 2>/dev/null || true

if [ -f /etc/mysql/conf.d/50-server.cnf ]; then
	sed -i 's|^datadir.*|datadir = /srv/mysql|' /etc/mysql/conf.d/50-server.cnf || true
	sed -i 's|^bind-address.*|bind-address = 0.0.0.0|' /etc/mysql/conf.d/50-server.cnf || true
fi

if [ ! -d /srv/mysql/mysql ]; then
	mariadb-install-db --datadir=/srv/mysql --force 2>/dev/null || mysql_install_db --datadir=/srv/mysql --force
fi

if [ -f /etc/config/mysqld ]; then
	uci -q set mysqld.general.enabled='1'
	uci -q commit mysqld
fi

/etc/init.d/mysqld enable
/etc/init.d/mysqld restart

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== MariaDB 11.4 LTS ===
Port     : 3306 (listening on 0.0.0.0)
Data Dir : /srv/mysql
CLI      : mariadb (or mysql)
INFO
cat /root/PA200_APP_INFO.txt
