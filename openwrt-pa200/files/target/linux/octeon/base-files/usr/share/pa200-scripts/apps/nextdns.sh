#!/bin/sh
# PA-200 Community Script: NextDNS CLI Encrypted DNS Client
set -eu
opkg update
opkg install nextdns

uci -q set nextdns.main.enabled='1'
uci -q set nextdns.main.setup_router='1'
uci -q set nextdns.main.report_client_info='1'
uci -q commit nextdns

/etc/init.d/nextdns enable
/etc/init.d/nextdns restart

for _i in 1 2 3 4 5 6; do
	netstat -uln 2>/dev/null | grep -q ":53" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== NextDNS CLI (DNS-over-HTTPS) ===
DNS Port : 53/udp, 53/tcp (listening on router/container interfaces)
Control  : /var/run/nextdns.sock
Configure Profile ID:
  uci set nextdns.main.config='YOUR_PROFILE_ID'
  uci commit nextdns && /etc/init.d/nextdns restart
INFO
cat /root/PA200_APP_INFO.txt
