#!/bin/sh
# PA-200 Community Script: Chrony Precision Stratum NTP Server
set -eu
opkg update
opkg install chrony ca-bundle || {
	sleep 3
	opkg update
	opkg install chrony ca-bundle
}

mkdir -p /etc/chrony /var/lib/chrony /var/run/chrony
if [ -f /etc/chrony/chrony.conf ]; then
	if ! grep -q "allow 192.168.0.0/16" /etc/chrony/chrony.conf; then
		cat >> /etc/chrony/chrony.conf <<'CONF'
allow 10.0.0.0/8
allow 172.16.0.0/12
allow 192.168.0.0/16
local stratum 10
CONF
	fi
fi

/etc/init.d/chronyd enable
/etc/init.d/chronyd restart

for _i in $(seq 1 10); do
	pidof chronyd >/dev/null 2>&1 && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Chrony Precision NTP Server ===
NTP Port : 123/udp (allows RFC1918 subnets)
Config   : /etc/chrony/chrony.conf & /etc/config/chrony
CLI      : chronyc tracking ; chronyc sources ; chronyc clients
INFO
cat /root/PA200_APP_INFO.txt
