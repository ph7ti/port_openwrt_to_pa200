#!/bin/sh
# PA-200 Community Script: OpenConnect SSL-VPN Server (ocserv)
set -eu
opkg update
opkg install ocserv ca-bundle || {
	sleep 3
	opkg update
	opkg install ocserv ca-bundle
}

mkdir -p /etc/ocserv /var/lib/ocserv

# Pre-hash default VPN user password for /etc/config/ocserv plain auth table
PASS_HASH="$(printf 'pa200vpn\npa200vpn\n' | ocpasswd -c /tmp/.ocp_init vpnuser && cut -d: -f3 /tmp/.ocp_init || echo 'pa200vpn')"
rm -f /tmp/.ocp_init

if [ -f /etc/config/ocserv ]; then
	uci -q set ocserv.config.enable='1'
	uci -q set ocserv.config.port='4443'
	uci -q set ocserv.config.udp='1'
	uci -q set ocserv.config.cisco_compat='1'
	uci -q set ocserv.config.auth='plain'
	uci -q set ocserv.config.ipaddr='10.68.68.0'
	uci -q set ocserv.config.netmask='255.255.255.0'
	uci -q set ocserv.config.default_domain='pa200.local'
	if uci -q get ocserv.@ocservusers[0] >/dev/null 2>&1; then
		uci -q set ocserv.@ocservusers[0].name='vpnuser'
		uci -q set ocserv.@ocservusers[0].group='*'
		uci -q set ocserv.@ocservusers[0].password="$PASS_HASH"
	fi
	uci -q commit ocserv
fi

/etc/init.d/ocserv enable
/etc/init.d/ocserv restart

for _i in $(seq 1 25); do
	netstat -tln 2>/dev/null | grep -q ":4443" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== OpenConnect SSL-VPN Server (ocserv) ===
Endpoint  : https://<container-ip>:4443 (TCP + DTLS UDP 4443)
Compatible: AnyConnect / OpenConnect clients
VPN Pool  : 10.68.68.0/24
Test User : vpnuser / pa200vpn  (change via /etc/config/ocserv)
INFO
cat /root/PA200_APP_INFO.txt
