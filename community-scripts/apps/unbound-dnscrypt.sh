#!/bin/sh
# PA-200 Community Script: Unbound + DNSCrypt-Proxy2
set -eu
opkg update
opkg install unbound-daemon dnscrypt-proxy2 ca-bundle

if [ -x /etc/init.d/dnsmasq ]; then
	/etc/init.d/dnsmasq stop 2>/dev/null || true
	/etc/init.d/dnsmasq disable 2>/dev/null || true
fi

if [ -f /etc/config/unbound ]; then
	uci -q set unbound.ub_main.enabled='1'
	uci -q set unbound.ub_main.listen_port='53'
	uci -q set unbound.ub_main.validator='1'
	uci -q commit unbound
fi

/etc/init.d/dnscrypt-proxy enable 2>/dev/null || true
/etc/init.d/dnscrypt-proxy restart 2>/dev/null || true
/etc/init.d/unbound enable
/etc/init.d/unbound restart

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Unbound + DNSCrypt-Proxy2 ===
DNS Port : 53 (UDP/TCP)
Config   : /etc/config/unbound & /etc/dnscrypt-proxy2/dnscrypt-proxy.toml
INFO
cat /root/PA200_APP_INFO.txt
