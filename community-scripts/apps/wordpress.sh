#!/bin/sh
# PA-200 Community Script: WordPress CMS (Nginx + PHP 8.3 + MariaDB 11.4)
set -eu
opkg update
PKGS="mariadb-server mariadb-client openssl-util nginx-ssl curl tar gzip ca-bundle php8-fpm php8-cli php8-mod-ctype php8-mod-curl php8-mod-dom php8-mod-exif php8-mod-fileinfo php8-mod-filter php8-mod-gd php8-mod-iconv php8-mod-intl php8-mod-mbstring php8-mod-mysqli php8-mod-mysqlnd php8-mod-opcache php8-mod-openssl php8-mod-pdo php8-mod-pdo-mysql php8-mod-session php8-mod-simplexml php8-mod-xml php8-mod-xmlreader php8-mod-xmlwriter php8-mod-zip"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /srv/mysql /var/run/mysql /var/log/mysql /etc/mysql/ssl
if [ ! -f /etc/mysql/ssl/server-cert.pem ] || [ ! -f /etc/mysql/ssl/server-key.pem ]; then
	openssl req -x509 -nodes -newkey rsa:2048 -days 3650 \
		-subj "/CN=mariadb-pa200" \
		-keyout /etc/mysql/ssl/server-key.pem \
		-out /etc/mysql/ssl/server-cert.pem
	chmod 640 /etc/mysql/ssl/server-key.pem
fi

if [ -f /etc/mysql/conf.d/50-server.cnf ]; then
	sed -i 's|^[#[:space:]]*datadir[[:space:]]*=.*|datadir = /srv/mysql|' /etc/mysql/conf.d/50-server.cnf
	sed -i 's|^[#[:space:]]*bind-address[[:space:]]*=.*|bind-address = 127.0.0.1|' /etc/mysql/conf.d/50-server.cnf
	sed -i 's|^[#[:space:]]*ssl-cert[[:space:]]*=.*|ssl-cert = /etc/mysql/ssl/server-cert.pem|' /etc/mysql/conf.d/50-server.cnf
	sed -i 's|^[#[:space:]]*ssl-key[[:space:]]*=.*|ssl-key = /etc/mysql/ssl/server-key.pem|' /etc/mysql/conf.d/50-server.cnf
	grep -qE '^[[:space:]]*datadir[[:space:]]*=' /etc/mysql/conf.d/50-server.cnf || printf '\ndatadir = /srv/mysql\n' >> /etc/mysql/conf.d/50-server.cnf
	grep -qE '^[[:space:]]*bind-address[[:space:]]*=' /etc/mysql/conf.d/50-server.cnf || printf 'bind-address = 127.0.0.1\n' >> /etc/mysql/conf.d/50-server.cnf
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

mariadb -e "CREATE DATABASE IF NOT EXISTS wordpress CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS 'wordpress'@'127.0.0.1' IDENTIFIED BY 'pa200wp';
CREATE USER IF NOT EXISTS 'wordpress'@'localhost' IDENTIFIED BY 'pa200wp';
GRANT ALL PRIVILEGES ON wordpress.* TO 'wordpress'@'127.0.0.1';
GRANT ALL PRIVILEGES ON wordpress.* TO 'wordpress'@'localhost';
FLUSH PRIVILEGES;"

mkdir -p /srv/wordpress /etc/nginx/conf.d /var/log/nginx
curl -fsSL "https://wordpress.org/latest.tar.gz" -o /srv/wordpress.tar.gz
tar -xzf /srv/wordpress.tar.gz -C /srv/wordpress --strip-components=1
rm -f /srv/wordpress.tar.gz

if [ ! -f /srv/wordpress/wp-config.php ] && [ -f /srv/wordpress/wp-config-sample.php ]; then
	cp /srv/wordpress/wp-config-sample.php /srv/wordpress/wp-config.php
	sed -i "s|'database_name_here'|'wordpress'|" /srv/wordpress/wp-config.php
	sed -i "s|'username_here'|'wordpress'|" /srv/wordpress/wp-config.php
	sed -i "s|'password_here'|'pa200wp'|" /srv/wordpress/wp-config.php
	sed -i "s|'localhost'|'127.0.0.1'|" /srv/wordpress/wp-config.php
fi

chown -R nobody:nogroup /srv/wordpress

cat > /etc/nginx/conf.d/pa200-wordpress.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/wordpress;
    index index.php index.html;
    client_max_body_size 64M;

    location / {
        try_files $uri $uri/ /index.php?$args;
    }

    location ~ \.php$ {
        try_files $uri =404;
        fastcgi_pass 127.0.0.1:9000;
        fastcgi_index index.php;
        include fastcgi_params;
        fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
    }
}
NGINX

if [ ! -f /etc/nginx/nginx.conf ] && [ -f /etc/nginx/uci.conf.template ]; then
	sed 's|#UCI_HTTP_CONFIG||' /etc/nginx/uci.conf.template > /etc/nginx/nginx.conf
fi
rm -f /etc/nginx/conf.d/_lan.conf /etc/nginx/conf.d/luci.locations 2>/dev/null || true

sed -i 's|^listen = .*|listen = 127.0.0.1:9000|' /etc/php8-fpm.d/www.conf 2>/dev/null || true
sed -i 's|^doc_root[[:space:]]*=.*|doc_root =|' /etc/php.ini 2>/dev/null || true
sed -i 's|^upload_max_filesize[[:space:]]*=.*|upload_max_filesize = 64M|' /etc/php.ini 2>/dev/null || true
sed -i 's|^post_max_size[[:space:]]*=.*|post_max_size = 64M|' /etc/php.ini 2>/dev/null || true
if [ -f /etc/config/nginx ]; then
	uci -q set nginx.global.uci_enable='false'
	uci -q commit nginx
fi

if [ -x /etc/init.d/uhttpd ]; then
	/etc/init.d/uhttpd stop || true
	/etc/init.d/uhttpd disable || true
fi

/etc/init.d/php8-fpm enable
/etc/init.d/php8-fpm restart
/etc/init.d/nginx enable
/etc/init.d/nginx restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":80" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== WordPress CMS ===
Web UI   : http://<container-ip>/
Installer: http://<container-ip>/wp-admin/install.php
DB Name  : wordpress
DB User  : wordpress / pa200wp (127.0.0.1)
Web Root : /srv/wordpress
INFO
cat /root/PA200_APP_INFO.txt
