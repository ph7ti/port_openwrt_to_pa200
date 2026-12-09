#!/bin/sh
# PA-200 Community Script: Roundcube Webmail (PHP 8.3 + SQLite)
set -eu
opkg update
PKGS="nginx-ssl curl tar gzip ca-bundle php8-cli php8-fpm php8-mod-ctype php8-mod-curl php8-mod-dom php8-mod-exif php8-mod-fileinfo php8-mod-filter php8-mod-gd php8-mod-iconv php8-mod-imap php8-mod-intl php8-mod-mbstring php8-mod-opcache php8-mod-openssl php8-mod-pdo php8-mod-pdo-sqlite php8-mod-session php8-mod-sockets php8-mod-sqlite3 php8-mod-xml php8-mod-zip"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /srv/roundcube/db /etc/nginx/conf.d /var/log/nginx
TGZ_URL="$(curl -fsSL -H 'User-Agent: pa200-lxc' "https://api.github.com/repos/roundcube/roundcubemail/releases/latest" \
	| grep -oE 'https://github\.com/roundcube/roundcubemail/releases/download/[^"]+complete\.tar\.gz' | head -n 1 || true)"
TGZ_URL="${TGZ_URL:-https://github.com/roundcube/roundcubemail/releases/download/1.7.7/roundcubemail-1.7.7-complete.tar.gz}"

curl -fsSL "$TGZ_URL" -o /srv/roundcube.tar.gz
tar -xzf /srv/roundcube.tar.gz -C /srv/roundcube --strip-components=1
rm -f /srv/roundcube.tar.gz

DES_KEY="$(tr -dc 'a-zA-Z0-9' </dev/urandom 2>/dev/null | head -c 24 || echo 'pa200RoundcubeDesKey1234')"
cat > /srv/roundcube/config/config.inc.php <<PHP
<?php
\$config['db_dsnw'] = 'sqlite:////srv/roundcube/db/sqlite.db?mode=0646';
\$config['imap_host'] = 'ssl://localhost:993';
\$config['smtp_host'] = 'tls://localhost:587';
\$config['support_url'] = '';
\$config['product_name'] = 'PA-200 Roundcube Webmail';
\$config['des_key'] = '${DES_KEY}';
\$config['plugins'] = ['archive', 'zipdownload'];
\$config['enable_installer'] = true;
PHP

chown -R nobody:nogroup /srv/roundcube/temp /srv/roundcube/logs /srv/roundcube/db
php-cli /srv/roundcube/bin/initdb.sh --dir=/srv/roundcube/SQL >/dev/null 2>&1 || true
chown -R nobody:nogroup /srv/roundcube/db

cat > /etc/nginx/conf.d/pa200-roundcube.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/roundcube/public_html;
    index index.php;

    client_max_body_size 32M;

    location / {
        try_files $uri $uri/ /index.php?$args;
    }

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
=== Roundcube Webmail (SQLite) ===
Installer : http://<container-ip>/installer/ (initialize DB & test IMAP/SMTP)
Webmail   : http://<container-ip>/
Config    : /srv/roundcube/config/config.inc.php
Security  : Set enable_installer=false and remove /srv/roundcube/installer after setup!
INFO
cat /root/PA200_APP_INFO.txt
