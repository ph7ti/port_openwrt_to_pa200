#!/bin/sh
# PA-200 Community Script: Tor + Privoxy Privacy Gateway
set -eu
opkg update
opkg install tor privoxy ca-bundle

mkdir -p /etc/tor
cat > /etc/tor/torrc <<'TORRC'
DataDirectory /var/lib/tor
SocksPort 0.0.0.0:9050
SocksPolicy accept 192.168.0.0/16
SocksPolicy accept 10.0.0.0/8
SocksPolicy accept 172.16.0.0/12
SocksPolicy accept 127.0.0.0/8
SocksPolicy reject *
TORRC

if [ -f /etc/config/privoxy ]; then
	uci -q set privoxy.privoxy.listen_address='0.0.0.0:8118'
	uci -q set privoxy.privoxy.forward_socks5t='/ 127.0.0.1:9050 .'
	uci -q commit privoxy
fi

/etc/init.d/tor enable
/etc/init.d/tor restart
/etc/init.d/privoxy enable
/etc/init.d/privoxy restart

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Tor + Privoxy Privacy Gateway ===
HTTP Proxy   : http://<container-ip>:8118
SOCKS5 Proxy : socks5://<container-ip>:9050
INFO
cat /root/PA200_APP_INFO.txt
