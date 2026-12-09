#!/bin/sh
# PA-200 Community Script: RSS-Bridge (PHP 8.3 Feed Generator)
set -eu
opkg update
PKGS="nginx-ssl curl tar gzip ca-bundle php8-fpm php8-cli php8-mod-ctype php8-mod-curl php8-mod-dom php8-mod-fileinfo php8-mod-filter php8-mod-iconv php8-mod-mbstring php8-mod-opcache php8-mod-openssl php8-mod-session php8-mod-simplexml php8-mod-xml php8-mod-xmlreader php8-mod-xmlwriter php8-mod-zip"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

TAG="$(curl -fsSL -H 'User-Agent: pa200-lxc' "https://api.github.com/repos/RSS-Bridge/rss-bridge/releases/latest" \
	| grep -oE '"tag_name":[[:space:]]*"[^"]+"' | head -n 1 | cut -d'"' -f4 || true)"
TAG="${TAG:-2025-08-05}"

mkdir -p /srv/rss-bridge /etc/nginx/conf.d /var/log/nginx
curl -fsSL "https://github.com/RSS-Bridge/rss-bridge/archive/refs/tags/${TAG}.tar.gz" -o /srv/rss-bridge.tar.gz
tar -xzf /srv/rss-bridge.tar.gz -C /srv/rss-bridge --strip-components=1
rm -f /srv/rss-bridge.tar.gz

chown -R nobody:nogroup /srv/rss-bridge

cat > /etc/nginx/conf.d/pa200-rss-bridge.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/rss-bridge;
    index index.php index.html;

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
=== RSS-Bridge (${TAG}) ===
Web UI : http://<container-ip>/
Root   : /srv/rss-bridge
INFO
cat /root/PA200_APP_INFO.txt
