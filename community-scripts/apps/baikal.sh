#!/bin/sh
# PA-200 Community Script: Baikal CalDAV & CardDAV Web Server (PHP 8.3 + SQLite)
set -eu
opkg update
PKGS="nginx-ssl curl unzip ca-bundle php8-fpm php8-mod-ctype php8-mod-curl php8-mod-dom php8-mod-mbstring php8-mod-opcache php8-mod-openssl php8-mod-pdo php8-mod-pdo-sqlite php8-mod-session php8-mod-sqlite3 php8-mod-xml php8-mod-xmlreader php8-mod-xmlwriter"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /srv /etc/nginx/conf.d /var/log/nginx
ZIP_URL="$(curl -fsSL -H 'User-Agent: pa200-lxc' "https://api.github.com/repos/sabre-io/Baikal/releases/latest" \
	| grep -oE 'https://github\.com/sabre-io/Baikal/releases/download/[^"]+\.zip' | head -n 1 || true)"
ZIP_URL="${ZIP_URL:-https://github.com/sabre-io/Baikal/releases/download/0.13.1/baikal-0.13.1.zip}"

curl -fsSL "$ZIP_URL" -o /srv/baikal.zip
unzip -qo /srv/baikal.zip -d /srv
rm -f /srv/baikal.zip
mkdir -p /srv/baikal/Specific/db
chown -R nobody:nogroup /srv/baikal/config /srv/baikal/Specific

cat > /etc/nginx/conf.d/pa200-baikal.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/baikal/html;
    index index.php;

    rewrite ^/.well-known/caldav /dav.php redirect;
    rewrite ^/.well-known/carddav /dav.php redirect;

    charset utf-8;

    location ~ /(\.ht|Core|Specific|config) {
        deny all;
    }

    location / {
        try_files $uri $uri/ =404;
    }

    location ~ ^(.+\.php)(.*)$ {
        try_files $fastcgi_script_name =404;
        include fastcgi_params;
        fastcgi_split_path_info ^(.+\.php)(.*)$;
        fastcgi_param PATH_INFO $fastcgi_path_info;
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
=== Baikal CalDAV / CardDAV Server ===
Admin UI : http://<container-ip>/admin/
DAV URL  : http://<container-ip>/dav.php
Data Dir : /srv/baikal/Specific/db
INFO
cat /root/PA200_APP_INFO.txt
