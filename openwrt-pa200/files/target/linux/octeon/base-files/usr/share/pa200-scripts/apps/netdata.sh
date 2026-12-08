#!/bin/sh
# PA-200 Community Script: Netdata Real-Time Performance Monitor
set -eu
opkg update
opkg install netdata

mkdir -p /etc/netdata
if [ -f /etc/netdata/netdata.conf ]; then
	sed -i 's/bind socket to IP = .*/bind socket to IP = 0.0.0.0/' /etc/netdata/netdata.conf 2>/dev/null || true
fi

/etc/init.d/netdata enable
/etc/init.d/netdata restart

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Netdata Real-Time Monitor ===
Web UI : http://<container-ip>:19999/
Config : /etc/netdata/netdata.conf
INFO
cat /root/PA200_APP_INFO.txt
