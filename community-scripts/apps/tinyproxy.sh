#!/bin/sh
# PA-200 Community Script: Tinyproxy Minimal HTTP/HTTPS Proxy
set -eu
opkg update
opkg install tinyproxy || {
	sleep 3
	opkg update
	opkg install tinyproxy
}

if [ -f /etc/config/tinyproxy ]; then
	uci -q set tinyproxy.@tinyproxy[0].enabled='1'
	uci -q set tinyproxy.@tinyproxy[0].Port='8888'
	uci -q delete tinyproxy.@tinyproxy[0].Listen || true
	uci -q delete tinyproxy.@tinyproxy[0].Allow || true
	uci -q add_list tinyproxy.@tinyproxy[0].Allow='127.0.0.1'
	uci -q add_list tinyproxy.@tinyproxy[0].Allow='10.0.0.0/8'
	uci -q add_list tinyproxy.@tinyproxy[0].Allow='172.16.0.0/12'
	uci -q add_list tinyproxy.@tinyproxy[0].Allow='192.168.0.0/16'
	uci -q commit tinyproxy
fi

/etc/init.d/tinyproxy enable
/etc/init.d/tinyproxy restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":8888" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Tinyproxy HTTP/HTTPS Proxy ===
Proxy URL : http://<container-ip>:8888
Allowed   : RFC1918 LAN subnets
Config    : /etc/config/tinyproxy
INFO
cat /root/PA200_APP_INFO.txt
