#!/bin/sh
# PA-200 Community Script: ClamAV Antivirus Daemon + Scanner
set -eu
opkg update
opkg install clamav ca-bundle

mkdir -p /usr/share/clamav /etc/clamav /var/run/clamav
chown -R nobody:nogroup /usr/share/clamav /var/run/clamav 2>/dev/null || true

uci -q set clamav.clamav.TCPAddr='0.0.0.0'
uci -q set clamav.clamav.TCPSocket='3310'
uci -q set clamav.clamav.ExitOnOOM='yes'
uci -q set clamav.clamav.DatabaseDirectory='/usr/share/clamav'
uci -q commit clamav

if [ ! -f /etc/clamav/freshclam.conf ]; then
	cat > /etc/clamav/freshclam.conf <<'FC'
DatabaseDirectory /usr/share/clamav
DatabaseMirror database.clamav.net
DatabaseOwner nobody
FC
fi

# Download official virus definitions cleanly (can take ~60s on first run)
freshclam --config-file=/etc/clamav/freshclam.conf || true

/etc/init.d/clamav enable
/etc/init.d/clamav restart

for _i in $(seq 1 25); do
	netstat -tln 2>/dev/null | grep -q ":3310" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== ClamAV Antivirus Server ===
TCP Port : 3310/tcp (clamd)
DB Dir   : /usr/share/clamav
Update   : freshclam --config-file=/etc/clamav/freshclam.conf
Scan CLI : clamscan /path/to/dir
INFO
cat /root/PA200_APP_INFO.txt
