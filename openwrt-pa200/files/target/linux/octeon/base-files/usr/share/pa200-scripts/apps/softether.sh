#!/bin/sh
# PA-200 Community Script: SoftEther VPN 5 Multi-Protocol Server
set -eu
opkg update
opkg install softethervpn5-server ca-bundle || {
	sleep 3
	opkg update
	opkg install softethervpn5-server ca-bundle
}

/etc/init.d/softethervpnserver enable
/etc/init.d/softethervpnserver restart

for _i in $(seq 1 15); do
	netstat -tln 2>/dev/null | grep -qE ":443|:5555" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== SoftEther VPN 5 Server ===
Ports  : 443/tcp (SSL-VPN), 992/tcp, 1194/udp (OpenVPN), 5555/tcp (Admin)
CLI    : /usr/bin/vpncmd localhost:5555 /SERVER /CMD ServerPasswordSet <PASS>
Config : /var/softethervpn/vpn_server.config
Device : /dev/net/tun pass-through enabled automatically
INFO
cat /root/PA200_APP_INFO.txt
