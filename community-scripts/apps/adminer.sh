#!/bin/sh
# PA-200 Community Script: Adminer Multi-Database Web Manager (MariaDB / PostgreSQL / SQLite)
set -eu
opkg update
PKGS="nginx-ssl curl ca-bundle php8-fpm php8-mod-ctype php8-mod-filter php8-mod-iconv php8-mod-mbstring php8-mod-mysqli php8-mod-opcache php8-mod-openssl php8-mod-pdo php8-mod-pdo-mysql php8-mod-pdo-pgsql php8-mod-pdo-sqlite php8-mod-pgsql php8-mod-session php8-mod-sqlite3"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /srv/www /etc/nginx/conf.d /var/log/nginx
ADM_URL="$(curl -fsSL -H 'User-Agent: pa200-lxc' "https://api.github.com/repos/vrana/adminer/releases/latest" \
	| grep -oE 'https://github\.com/vrana/adminer/releases/download/[^"]+/adminer-[0-9.]+-en\.php' | head -n 1 || true)"
ADM_URL="${ADM_URL:-https://github.com/vrana/adminer/releases/download/v6.3.2/adminer-6.3.2-en.php}"
curl -fsSL "$ADM_URL" -o /srv/www/index.php

cat > /etc/nginx/conf.d/pa200-adminer.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/www;
    index index.php;

    client_max_body_size 128M;

    location / {
        try_files $uri $uri/ =404;
    }

    location ~ \.php$ {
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
sed -i 's|^memory_limit[[:space:]]*=.*|memory_limit = 64M|' /etc/php.ini 2>/dev/null || true
grep -qE '^[[:space:]]*memory_limit[[:space:]]*=' /etc/php.ini 2>/dev/null || printf 'memory_limit = 64M\n' >> /etc/php.ini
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
=== Adminer Multi-DB Web Manager ===
Web UI   : http://<container-ip>/
Supports : MySQL/MariaDB, PostgreSQL, SQLite3
Note     : Point Server field to your MariaDB or PostgreSQL container IP!
INFO
cat /root/PA200_APP_INFO.txt
