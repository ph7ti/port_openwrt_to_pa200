#!/bin/sh
# PA-200 Community Script: Grocy Household & Inventory ERP (PHP 8.3 + SQLite)
set -eu
opkg update
PKGS="nginx-ssl curl unzip ca-bundle php8-fpm php8-mod-ctype php8-mod-fileinfo php8-mod-gd php8-mod-iconv php8-mod-intl php8-mod-mbstring php8-mod-opcache php8-mod-openssl php8-mod-pdo php8-mod-pdo-sqlite php8-mod-session php8-mod-simplexml php8-mod-sqlite3 php8-mod-tokenizer php8-mod-xml"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /srv/grocy /etc/nginx/conf.d /var/log/nginx
# Grocy 4.6.0+ requires PHP 8.5; pin v4.5.0 for OpenWrt 24.10 PHP 8.3 compatibility
ZIP_URL="https://github.com/grocy/grocy/releases/download/v4.5.0/grocy_4.5.0.zip"

curl -fsSL "$ZIP_URL" -o /srv/grocy.zip
unzip -qo /srv/grocy.zip -d /srv/grocy
rm -f /srv/grocy.zip

if [ ! -f /srv/grocy/data/config.php ] && [ -f /srv/grocy/config-dist.php ]; then
	cp /srv/grocy/config-dist.php /srv/grocy/data/config.php
fi
mkdir -p /srv/grocy/data/viewcache /srv/grocy/data/storage /srv/grocy/data/plugins
chown -R nobody:nogroup /srv/grocy/data

cat > /etc/nginx/conf.d/pa200-grocy.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/grocy/public;
    index index.php;

    try_files $uri /index.php;

    location ~ \.php$ {
        try_files $uri =404;
        include fastcgi_params;
        fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
        fastcgi_pass 127.0.0.1:9000;
    }
}
NGINX

if [ ! -f /etc/nginx/nginx.conf ] && [ -f /etc/nginx/uci.conf.template ]; then
	sed 's|#UCI_HTTP_CONFIG||' /etc/nginx/uci.conf.template > /etc/nginx/nginx.conf
fi
rm -f /etc/nginx/conf.d/_lan.conf /etc/nginx/conf.d/luci.locations 2>/dev/null || true

sed -i 's|^listen = .*|listen = 127.0.0.1:9000|' /etc/php8-fpm.d/www.conf 2>/dev/null || true
sed -i 's|^doc_root[[:space:]]*=.*|doc_root =|' /etc/php.ini 2>/dev/null || true
if [ -f /etc/config/nginx ]; then
	uci -q set nginx.global.uci_enable='false'
	uci -q commit nginx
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
=== Grocy Household & Inventory ERP ===
Web UI : http://<container-ip>/
Login  : admin / admin  (change immediately after login!)
Data   : /srv/grocy/data
INFO
cat /root/PA200_APP_INFO.txt
