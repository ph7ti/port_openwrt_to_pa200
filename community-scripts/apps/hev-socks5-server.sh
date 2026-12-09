#!/bin/sh
# PA-200 Community Script: hev-socks5-server Lightweight SOCKS5 Proxy
set -eu
opkg update
opkg install hev-socks5-server || {
	sleep 3
	opkg update
	opkg install hev-socks5-server
}

mkdir -p /etc/hev-socks5-server
cat > /etc/hev-socks5-server/main.yml <<'YAML'
main:
  workers: 2
  port: 1080
  listen-address: '0.0.0.0'
  listen-ipv6-only: false
YAML

if [ -f /etc/config/hev-socks5-server ]; then
	uci -q set hev-socks5-server.config.enabled='1'
	uci -q set hev-socks5-server.config.conffile='/etc/hev-socks5-server/main.yml'
	uci -q commit hev-socks5-server
fi

/etc/init.d/hev-socks5-server enable
/etc/init.d/hev-socks5-server restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":1080" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== hev-socks5-server SOCKS5 Proxy ===
SOCKS5 : socks5://<container-ip>:1080
Config : /etc/hev-socks5-server/main.yml
INFO
cat /root/PA200_APP_INFO.txt
