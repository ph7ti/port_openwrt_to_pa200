#!/bin/sh
# PA-200 Community Script: CyberChef Offline Crypto & Network Toolkit (GCHQ)
set -eu
opkg update
opkg install nginx-ssl curl unzip ca-bundle || {
	sleep 3
	opkg update
	opkg install nginx-ssl curl unzip ca-bundle
}

mkdir -p /srv/www /etc/nginx/conf.d /var/log/nginx

ZIP_URL="$(curl -fsSL -H 'User-Agent: pa200-lxc' "https://api.github.com/repos/gchq/CyberChef/releases/latest" \
	| grep -oE 'https://github\.com/gchq/CyberChef/releases/download/[^"]+\.zip' | head -n 1 || true)"
if [ -z "$ZIP_URL" ]; then
	ZIP_URL="https://github.com/gchq/CyberChef/releases/download/v11.7.0/CyberChef_2380912b8dc8bff57db7bee5826f03ce1ea9cbba.zip"
fi

echo "Downloading CyberChef archive: $ZIP_URL"
curl -fsSL "$ZIP_URL" -o /srv/cyberchef.zip
unzip -qo /srv/cyberchef.zip -d /srv/www
rm -f /srv/cyberchef.zip

MAIN_HTML="$(ls -1 /srv/www/CyberChef*.html 2>/dev/null | head -n 1 || true)"
if [ -n "$MAIN_HTML" ] && [ ! -f /srv/www/index.html ]; then
	ln -sf "$(basename "$MAIN_HTML")" /srv/www/index.html
fi

cat > /etc/nginx/conf.d/pa200-cyberchef.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/www;
    index index.html;

    location / {
        try_files $uri $uri/ =404;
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

if [ -x /etc/init.d/uhttpd ]; then
	/etc/init.d/uhttpd stop || true
	/etc/init.d/uhttpd disable || true
fi

/etc/init.d/nginx enable
/etc/init.d/nginx restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":80" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== CyberChef (GCHQ Offline Toolkit) ===
Web UI : http://<container-ip>/
WebRoot: /srv/www/
Note   : Runs 100% client-side in your browser — zero server CPU load.
INFO
cat /root/PA200_APP_INFO.txt
