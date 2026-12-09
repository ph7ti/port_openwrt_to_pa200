#!/bin/sh
# PA-200 Community Script: Nginx SSL + PHP 8.3 FPM (LEMP Stack)
set -eu
opkg update
opkg install nginx-ssl php8-fpm php8-cli php8-mod-curl php8-mod-mbstring php8-mod-opcache php8-mod-pdo php8-mod-pdo-sqlite php8-mod-session || {
	sleep 3
	opkg update
	opkg install nginx-ssl php8-fpm php8-cli php8-mod-curl php8-mod-mbstring php8-mod-opcache php8-mod-pdo php8-mod-pdo-sqlite php8-mod-session
}

mkdir -p /srv/www /etc/nginx/conf.d /var/log/nginx
cat > /srv/www/index.php <<'PHP'
<?php
header('Content-Type: text/html; charset=utf-8');
echo "<!doctype html><html><body style='font-family:sans-serif;background:#0d1117;color:#e6edf3;padding:2rem;'>";
echo "<h1>PA-200 LXC — Nginx + PHP " . htmlspecialchars(phpversion()) . "</h1>";
echo "<p>Architecture: <code>" . htmlspecialchars(php_uname()) . "</code></p>";
echo "<p>Web root: <code>/srv/www</code></p>";
echo "</body></html>";
PHP

cat > /etc/nginx/conf.d/pa200-lemp.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/www;
    index index.php index.html;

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

# Build standalone /etc/nginx/nginx.conf cleanly when disabling OpenWrt UCI nginx management
if [ ! -f /etc/nginx/nginx.conf ] && [ -f /etc/nginx/uci.conf.template ]; then
	sed 's|#UCI_HTTP_CONFIG||' /etc/nginx/uci.conf.template > /etc/nginx/nginx.conf
fi
# Prevent auto-generated UCI _lan.conf from grabbing default_server on port 80
rm -f /etc/nginx/conf.d/_lan.conf /etc/nginx/conf.d/luci.locations 2>/dev/null || true

sed -i 's|^listen = .*|listen = 127.0.0.1:9000|' /etc/php8-fpm.d/www.conf 2>/dev/null || true
sed -i 's|^doc_root[[:space:]]*=.*|doc_root =|' /etc/php.ini 2>/dev/null || true
if [ -f /etc/config/nginx ]; then
	uci -q set nginx.global.uci_enable='false'
	uci -q commit nginx
fi

# Free ports 80/443 from base OpenWrt uhttpd so nginx can bind cleanly
if [ -x /etc/init.d/uhttpd ]; then
	/etc/init.d/uhttpd stop || true
	/etc/init.d/uhttpd disable || true
fi

/etc/init.d/php8-fpm enable
/etc/init.d/php8-fpm restart
/etc/init.d/nginx enable
/etc/init.d/nginx restart

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Nginx + PHP 8.3 (LEMP Stack) ===
Web URL  : http://<container-ip>/
Web Root : /srv/www/
Nginx    : /etc/nginx/conf.d/pa200-lemp.conf
PHP-FPM  : /etc/php8-fpm.d/www.conf (127.0.0.1:9000)
INFO
cat /root/PA200_APP_INFO.txt
