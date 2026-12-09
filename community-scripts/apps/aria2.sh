#!/bin/sh
# PA-200 Community Script: Aria2 Download Manager + AriaNg Web UI
set -eu
opkg update
PKGS="aria2 aria2-openssl nginx-ssl curl unzip ca-bundle"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

mkdir -p /srv/downloads /srv/ariang /etc/nginx/conf.d /var/log/nginx

uci -q set aria2.main.enabled='1'
uci -q set aria2.main.user='root'
uci -q set aria2.main.dir='/srv/downloads'
uci -q set aria2.main.rpc_listen_port='6800'
uci -q set aria2.main.rpc_auth_method='token'
uci -q set aria2.main.rpc_secret='pa200aria2'
uci -q commit aria2

TAG="$(curl -fsSL -H 'User-Agent: pa200-lxc' "https://api.github.com/repos/mayswind/AriaNg/releases/latest" \
	| grep -oE '"tag_name":[[:space:]]*"[^"]+"' | head -n 1 | cut -d'"' -f4 || true)"
TAG="${TAG:-1.3.15}"
ZIP_URL="https://github.com/mayswind/AriaNg/releases/download/${TAG}/AriaNg-${TAG}-AllInOne.zip"
curl -fsSL "$ZIP_URL" -o /tmp/ariang.zip
unzip -qo /tmp/ariang.zip -d /srv/ariang
rm -f /tmp/ariang.zip
chown -R nobody:nogroup /srv/ariang

cat > /etc/nginx/conf.d/pa200-ariang.conf <<'NGINX'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;
    root /srv/ariang;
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

if [ -x /etc/init.d/uhttpd ]; then
	/etc/init.d/uhttpd stop || true
	/etc/init.d/uhttpd disable || true
fi

/etc/init.d/aria2 enable
/etc/init.d/aria2 restart
/etc/init.d/nginx enable
/etc/init.d/nginx restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":6800" && netstat -tln 2>/dev/null | grep -q ":80" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<INFO
=== Aria2 + AriaNg (${TAG}) ===
Web UI     : http://<container-ip>/
JSON-RPC   : http://<container-ip>:6800/jsonrpc
RPC Secret : pa200aria2
Downloads  : /srv/downloads
INFO
cat /root/PA200_APP_INFO.txt
