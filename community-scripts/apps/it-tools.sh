#!/bin/sh
# PA-200 Community Script: IT-Tools Developer & Network Engineer Toolkit
set -eu
opkg update
opkg install nginx-ssl curl unzip ca-bundle || {
	sleep 3
	opkg update
	opkg install nginx-ssl curl unzip ca-bundle
}

mkdir -p /srv/www /srv/it_tmp /etc/nginx/conf.d /var/log/nginx
ZIP_URL="$(curl -fsSL -H 'User-Agent: pa200-lxc' "https://api.github.com/repos/CorentinTh/it-tools/releases/latest" \
	| grep -oE 'https://github\.com/CorentinTh/it-tools/releases/download/[^"]+\.zip' | head -n 1 || true)"
ZIP_URL="${ZIP_URL:-https://github.com/CorentinTh/it-tools/releases/download/v2024.10.22-7ca5933/it-tools-2024.10.22-7ca5933.zip}"

curl -fsSL "$ZIP_URL" -o /srv/it-tools.zip
unzip -qo /srv/it-tools.zip -d /srv/it_tmp
cp -a /srv/it_tmp/dist/. /srv/www/
rm -rf /srv/it_tmp /srv/it-tools.zip

cat > /etc/nginx/conf.d/pa200-it-tools.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/www;
    index index.html;

    location / {
        try_files $uri $uri/ /index.html;
    }
}
NGINX

if [ ! -f /etc/nginx/nginx.conf ] && [ -f /etc/nginx/uci.conf.template ]; then
	sed 's|#UCI_HTTP_CONFIG||' /etc/nginx/uci.conf.template > /etc/nginx/nginx.conf
fi
rm -f /etc/nginx/conf.d/_lan.conf /etc/nginx/conf.d/luci.locations 2>/dev/null || true

if [ -f /etc/config/nginx ]; then
	uci -q set nginx.global.uci_enable='false'
	uci -q commit nginx
fi

/etc/init.d/nginx enable
/etc/init.d/nginx restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":80" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== IT-Tools (80+ Offline Network & Dev Utilities) ===
Web UI : http://<container-ip>/
Tools  : IPv4/IPv6 CIDR subnetting, MAC lookup, JWT, TLS cert parser, Cron, UUID, Base64
Note   : 100% static client-side SPA served via Nginx.
INFO
cat /root/PA200_APP_INFO.txt
