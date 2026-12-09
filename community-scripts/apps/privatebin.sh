#!/bin/sh
# PA-200 Community Script: PrivateBin Zero-Knowledge Encrypted Pastebin (PHP 8.3)
set -eu
opkg update
PKGS="nginx-ssl curl tar gzip ca-bundle php8-fpm php8-mod-ctype php8-mod-fileinfo php8-mod-gd php8-mod-iconv php8-mod-mbstring php8-mod-opcache php8-mod-pdo php8-mod-pdo-sqlite php8-mod-session"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /srv/privatebin /etc/nginx/conf.d /var/log/nginx

TAG="$(curl -fsSL -H 'User-Agent: pa200-lxc' "https://api.github.com/repos/PrivateBin/PrivateBin/releases/latest" \
	| grep -oE '"tag_name":[[:space:]]*"[^"]+"' | head -n 1 | cut -d'"' -f4 || true)"
TAG="${TAG:-2.1.1}"

curl -fsSL "https://github.com/PrivateBin/PrivateBin/archive/refs/tags/${TAG}.tar.gz" -o /srv/privatebin.tar.gz
tar -xzf /srv/privatebin.tar.gz -C /srv/privatebin --strip-components=1
rm -f /srv/privatebin.tar.gz

mkdir -p /srv/privatebin/data
chown -R nobody:nogroup /srv/privatebin/data
if [ ! -f /srv/privatebin/cfg/conf.php ] && [ -f /srv/privatebin/cfg/conf.sample.php ]; then
	cp /srv/privatebin/cfg/conf.sample.php /srv/privatebin/cfg/conf.php
fi

cat > /etc/nginx/conf.d/pa200-privatebin.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/privatebin;
    index index.php index.html;

    location ~ ^/(cfg|data|lib|tpl|tst|vendor)/ {
        deny all;
    }

    location / {
        try_files $uri $uri/ /index.php?$query_string;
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

cat > /root/PA200_APP_INFO.txt <<INFO
=== PrivateBin Zero-Knowledge Pastebin (${TAG}) ===
Web UI : http://<container-ip>/
Config : /srv/privatebin/cfg/conf.php
Data   : /srv/privatebin/data
INFO
cat /root/PA200_APP_INFO.txt
