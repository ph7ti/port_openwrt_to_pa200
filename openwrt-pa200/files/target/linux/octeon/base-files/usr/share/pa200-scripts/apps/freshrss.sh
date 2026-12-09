#!/bin/sh
# PA-200 Community Script: FreshRSS Self-Hosted RSS Aggregator (PHP 8.3 + SQLite)
set -eu
opkg update
PKGS="nginx-ssl curl tar gzip ca-bundle php8-fpm php8-cli php8-mod-curl php8-mod-ctype php8-mod-dom php8-mod-fileinfo php8-mod-gmp php8-mod-iconv php8-mod-intl php8-mod-mbstring php8-mod-opcache php8-mod-openssl php8-mod-pdo php8-mod-pdo-sqlite php8-mod-session php8-mod-simplexml php8-mod-xml php8-mod-xmlreader php8-mod-xmlwriter php8-mod-zip"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /srv/freshrss /etc/nginx/conf.d /var/log/nginx

TAG="$(curl -fsSL -H 'User-Agent: pa200-lxc' "https://api.github.com/repos/FreshRSS/FreshRSS/releases/latest" \
	| grep -oE '"tag_name":[[:space:]]*"[^"]+"' | head -n 1 | cut -d'"' -f4 || true)"
TAG="${TAG:-1.31.0}"

curl -fsSL "https://github.com/FreshRSS/FreshRSS/archive/refs/tags/${TAG}.tar.gz" -o /srv/freshrss.tar.gz
tar -xzf /srv/freshrss.tar.gz -C /srv/freshrss --strip-components=1
rm -f /srv/freshrss.tar.gz

chown -R nobody:nogroup /srv/freshrss/data

cat > /etc/nginx/conf.d/pa200-freshrss.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/freshrss/p;
    index index.php index.html;

    location ~ ^.+?\.php(/.*)?$ {
        fastcgi_pass 127.0.0.1:9000;
        fastcgi_split_path_info ^(.+\.php)(/.*)$;
        set $path_info $fastcgi_path_info;
        fastcgi_param PATH_INFO $path_info;
        include fastcgi_params;
        fastcgi_param SCRIPT_FILENAME $document_root$fastcgi_script_name;
    }

    location / {
        try_files $uri $uri/ /index.php?$args;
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
=== FreshRSS (${TAG}) ===
Web UI : http://<container-ip>/
Root   : /srv/freshrss/p
Data   : /srv/freshrss/data (SQLite ready)
INFO
cat /root/PA200_APP_INFO.txt
