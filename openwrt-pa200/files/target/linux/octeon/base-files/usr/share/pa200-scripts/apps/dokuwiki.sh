#!/bin/sh
# PA-200 Community Script: DokuWiki Zero-Database Technical Wiki (PHP 8.3)
set -eu
opkg update
PKGS="nginx-ssl curl tar gzip ca-bundle php8-fpm php8-mod-ctype php8-mod-dom php8-mod-gd php8-mod-iconv php8-mod-mbstring php8-mod-opcache php8-mod-openssl php8-mod-session php8-mod-xml php8-mod-zip"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /srv/dokuwiki /etc/nginx/conf.d /var/log/nginx

TGZ_URL="$(curl -fsSL -H 'User-Agent: pa200-lxc' "https://api.github.com/repos/dokuwiki/dokuwiki/releases/latest" \
	| grep -oE 'https://github\.com/dokuwiki/dokuwiki/releases/download/[^"]+\.tgz' | head -n 1 || true)"
TGZ_URL="${TGZ_URL:-https://github.com/dokuwiki/dokuwiki/releases/download/release-2026-07-14d/dokuwiki-2026-07-14d.tgz}"

curl -fsSL "$TGZ_URL" -o /srv/dokuwiki.tgz
tar -xzf /srv/dokuwiki.tgz -C /srv/dokuwiki --strip-components=1
rm -f /srv/dokuwiki.tgz

chown -R nobody:nogroup /srv/dokuwiki/data /srv/dokuwiki/conf /srv/dokuwiki/lib/plugins /srv/dokuwiki/lib/tpl

cat > /etc/nginx/conf.d/pa200-dokuwiki.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/dokuwiki;
    index doku.php index.php index.html;

    location ~ /(data|conf|bin|inc|vendor)/ {
        deny all;
    }

    location / {
        try_files $uri $uri/ @dokuwiki;
    }

    location @dokuwiki {
        rewrite ^/_media/(.*) /lib/exe/fetch.php?media=$1 last;
        rewrite ^/_detail/(.*) /lib/exe/detail.php?media=$1 last;
        rewrite ^/_export/([^/]+)/(.*) /doku.php?do=export_$1&id=$2 last;
        rewrite ^/(.*) /doku.php?id=$1&$args last;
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

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== DokuWiki (Zero-DB Technical Wiki) ===
Setup  : http://<container-ip>/install.php
Wiki   : http://<container-ip>/doku.php
Root   : /srv/dokuwiki
Note   : Remove /srv/dokuwiki/install.php after completing initial setup.
INFO
cat /root/PA200_APP_INFO.txt
