#!/bin/sh
# PA-200 Community Script: Homer Lightweight Homelab Dashboard
set -eu
opkg update
opkg install nginx-ssl curl unzip ca-bundle || {
	sleep 3
	opkg update
	opkg install nginx-ssl curl unzip ca-bundle
}

mkdir -p /srv/www /etc/nginx/conf.d /var/log/nginx
curl -fsSL "https://github.com/homer-dashboard/homer/releases/latest/download/homer.zip" -o /srv/homer.zip
unzip -qo /srv/homer.zip -d /srv/www
rm -f /srv/homer.zip

if [ ! -f /srv/www/assets/config.yml ]; then
	cat > /srv/www/assets/config.yml <<'YAML'
---
title: "PA-200 Homelab"
subtitle: "OpenWrt LXC Services Dashboard"
header: true
footer: '<p>Powered by <strong>Homer</strong> on Palo Alto PA-200 (OpenWrt 24.10 MIPS64)</p>'
columns: "3"
theme: default
colors:
  light:
    highlight-primary: "#3367d6"
    highlight-secondary: "#4285f4"
    highlight-hover: "#5a95f5"
    background: "#f5f5f5"
    card-background: "#ffffff"
    text: "#363636"
    text-header: "#ffffff"
    text-title: "#303030"
    text-subtitle: "#424242"
    card-shadow: rgba(0, 0, 0, 0.1)
    link: "#3273dc"
    link-hover: "#363636"
  dark:
    highlight-primary: "#3367d6"
    highlight-secondary: "#4285f4"
    highlight-hover: "#5a95f5"
    background: "#131313"
    card-background: "#2b2b2b"
    text: "#eaeaea"
    text-header: "#ffffff"
    text-title: "#fafafa"
    text-subtitle: "#f5f5f5"
    card-shadow: rgba(0, 0, 0, 0.4)
    link: "#3273dc"
    link-hover: "#ffdd57"

services:
  - name: "PA-200 Appliance"
    icon: "fas fa-shield-alt"
    items:
      - name: "LuCI Firewall & NGFW"
        subtitle: "PA-200 Host Management"
        url: "https://192.168.1.1/"
        target: "_blank"
      - name: "LXC App Store"
        subtitle: "Deploy & Manage Containers"
        url: "https://192.168.1.1/cgi-bin/luci/admin/containers/apps"
        target: "_blank"
YAML
fi

cat > /etc/nginx/conf.d/pa200-homer.conf <<'NGINX'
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
=== Homer Dashboard ===
Web UI : http://<container-ip>/
Config : /srv/www/assets/config.yml
WebRoot: /srv/www/
INFO
cat /root/PA200_APP_INFO.txt
