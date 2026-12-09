#!/bin/sh
# PA-200 Community Script: PowerDNS Recursor Recursive DNS Server
set -eu
opkg update
opkg install pdns-recursor ca-bundle || {
	sleep 3
	opkg update
	opkg install pdns-recursor ca-bundle
}

mkdir -p /etc/powerdns /var/run/pdns-recursor
cat > /etc/powerdns/recursor.conf <<'CONF'
local-address=0.0.0.0
local-port=53
allow-from=127.0.0.0/8, 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16
webserver=yes
webserver-address=0.0.0.0
webserver-port=8082
webserver-allow-from=127.0.0.0/8, 10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16
api-key=pa200-recursor-api
dnssec=process-no-validate
quiet=yes
CONF

/etc/init.d/pdns-recursor enable
/etc/init.d/pdns-recursor restart

for _i in $(seq 1 10); do
	netstat -tln 2>/dev/null | grep -q ":8082" && netstat -uln 2>/dev/null | grep -q ":53" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== PowerDNS Recursor ===
DNS Port : 53/udp & 53/tcp
Web/API  : http://<container-ip>:8082/
API Key  : pa200-recursor-api
Config   : /etc/powerdns/recursor.conf
CLI      : rec_control ping
INFO
cat /root/PA200_APP_INFO.txt
