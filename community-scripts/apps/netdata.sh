#!/bin/sh
# PA-200 Community Script: Netdata Real-Time Performance Monitor
set -eu
opkg update
opkg install netdata || {
	sleep 3
	opkg update
	opkg install netdata
}

mkdir -p /etc/netdata
if [ -f /etc/netdata/netdata.conf ]; then
	sed -i 's/bind socket to IP = .*/bind socket to IP = 0.0.0.0/' /etc/netdata/netdata.conf 2>/dev/null || true
fi

# Stop post-install instance cleanly before starting so the web listener (:19999) finishes binding
/etc/init.d/netdata stop >/dev/null 2>&1 || true
for _i in $(seq 1 15); do
	pidof netdata >/dev/null 2>&1 || break
	sleep 1
done

/etc/init.d/netdata enable
/etc/init.d/netdata start

for _i in $(seq 1 25); do
	netstat -tln 2>/dev/null | grep -q ":19999" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Netdata Real-Time Monitor ===
Web UI : http://<container-ip>:19999/
Config : /etc/netdata/netdata.conf
INFO
cat /root/PA200_APP_INFO.txt
