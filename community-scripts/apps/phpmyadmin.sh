#!/bin/sh
# PA-200 Community Script: phpMyAdmin Web UI for MariaDB / MySQL
set -eu
opkg update
PKGS="nginx-ssl curl tar gzip ca-bundle php8-fpm php8-mod-ctype php8-mod-filter php8-mod-gd php8-mod-iconv php8-mod-mbstring php8-mod-mysqli php8-mod-opcache php8-mod-openssl php8-mod-session php8-mod-xml php8-mod-zip"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /srv/phpmyadmin /etc/nginx/conf.d /var/log/nginx
curl -fsSL "https://files.phpmyadmin.net/phpMyAdmin/5.2.3/phpMyAdmin-5.2.3-all-languages.tar.gz" -o /srv/pma.tar.gz
tar -xzf /srv/pma.tar.gz -C /srv/phpmyadmin --strip-components=1
rm -f /srv/pma.tar.gz

SECRET="$(tr -dc 'a-zA-Z0-9' </dev/urandom 2>/dev/null | head -c 32 || echo 'pa200pmaBlowfishSecretKey12345678')"
mkdir -p /srv/phpmyadmin/tmp
chown -R nobody:nogroup /srv/phpmyadmin/tmp

cat > /srv/phpmyadmin/config.inc.php <<PHP
<?php
\$cfg['blowfish_secret'] = '${SECRET}';
\$i = 0;
\$i++;
\$cfg['Servers'][\$i]['auth_type'] = 'cookie';
\$cfg['Servers'][\$i]['host'] = '127.0.0.1';
\$cfg['Servers'][\$i]['AllowNoPassword'] = false;
\$cfg['AllowArbitraryServer'] = true;
\$cfg['TempDir'] = '/srv/phpmyadmin/tmp';
PHP

cat > /etc/nginx/conf.d/pa200-phpmyadmin.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/phpmyadmin;
    index index.php;

    client_max_body_size 128M;

    location ~ ^/(tmp|libraries|templates)/ {
        deny all;
    }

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
=== phpMyAdmin 5.2 (MariaDB/MySQL Manager) ===
Web UI : http://<container-ip>/
Server : Enter any remote MariaDB container IP in the Server field (AllowArbitraryServer enabled)
Config : /srv/phpmyadmin/config.inc.php
INFO
cat /root/PA200_APP_INFO.txt
