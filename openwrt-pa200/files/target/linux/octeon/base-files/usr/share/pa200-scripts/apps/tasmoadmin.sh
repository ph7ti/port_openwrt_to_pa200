#!/bin/sh
# PA-200 Community Script: TasmoAdmin Tasmota IoT Management Dashboard (PHP 8.3)
set -eu
opkg update
PKGS="nginx-ssl curl tar gzip ca-bundle php8-fpm php8-mod-ctype php8-mod-curl php8-mod-dom php8-mod-fileinfo php8-mod-mbstring php8-mod-opcache php8-mod-openssl php8-mod-session php8-mod-xml php8-mod-zip"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /srv /etc/nginx/conf.d /var/log/nginx
TGZ_URL="$(curl -fsSL -H 'User-Agent: pa200-lxc' "https://api.github.com/repos/TasmoAdmin/TasmoAdmin/releases/latest" \
	| grep -oE 'https://github\.com/TasmoAdmin/TasmoAdmin/releases/download/[^"]+/tasmoadmin_[^"]+\.tar\.gz' | head -n 1 || true)"
TGZ_URL="${TGZ_URL:-https://github.com/TasmoAdmin/TasmoAdmin/releases/download/v5.1.2/tasmoadmin_v5.1.2.tar.gz}"

curl -fsSL "$TGZ_URL" -o /srv/tasmoadmin.tar.gz
tar -xzf /srv/tasmoadmin.tar.gz -C /srv
rm -f /srv/tasmoadmin.tar.gz
mkdir -p /srv/tasmoadmin/data /srv/tasmoadmin/tmp/sessions /srv/tasmoadmin/tmp/cache
chown -R nobody:nogroup /srv/tasmoadmin/data /srv/tasmoadmin/tmp

cat > /etc/nginx/conf.d/pa200-tasmoadmin.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/tasmoadmin;
    index index.php;

    location ~ ^/(data|tmp|vendor)/ {
        deny all;
    }

    location / {
        try_files $uri $uri/ /index.php?$args;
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

/etc/init.d/php8-fpm enable
/etc/init.d/php8-fpm restart
/etc/init.d/nginx enable
/etc/init.d/nginx restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":80" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== TasmoAdmin Tasmota IoT Manager ===
Web UI : http://<container-ip>/
Root   : /srv/tasmoadmin
Data   : /srv/tasmoadmin/data
INFO
cat /root/PA200_APP_INFO.txt
