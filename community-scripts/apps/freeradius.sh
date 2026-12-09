#!/bin/sh
# PA-200 Community Script: FreeRADIUS 3 AAA Server (802.1X / VPN)
set -eu
opkg update
PKGS="libopenssl-legacy freeradius3 freeradius3-default freeradius3-democerts freeradius3-utils freeradius3-mod-files freeradius3-mod-eap freeradius3-mod-eap-md5 freeradius3-mod-eap-tls freeradius3-mod-eap-ttls freeradius3-mod-eap-peap freeradius3-mod-eap-mschapv2 freeradius3-mod-mschap freeradius3-mod-pap freeradius3-mod-chap"
opkg install $PKGS || {
	sleep 3
	opkg update
	opkg install $PKGS
}

/etc/init.d/radiusd enable
/etc/init.d/radiusd restart

for _i in $(seq 1 15); do
	netstat -uln 2>/dev/null | grep -q ":1812" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== FreeRADIUS 3 Server ===
Ports   : 1812/udp (Auth), 1813/udp (Accounting)
Clients : /etc/freeradius3/clients.conf
Users   : /etc/freeradius3/mods-config/files/authorize
Test    : radtest testing password 127.0.0.1 0 testing123
INFO
cat /root/PA200_APP_INFO.txt
