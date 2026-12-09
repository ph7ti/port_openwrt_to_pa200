#!/bin/sh
# PA-200 Community Script: Tvheadend IPTV & Streaming Server
set -eu
opkg update
opkg install tvheadend

mkdir -p /srv/recordings
chown tvheadend:dvb /srv/recordings 2>/dev/null || true

uci -q set tvheadend.server.ipv6='1'
uci -q set tvheadend.server.bindaddr='0.0.0.0'
uci -q set tvheadend.server.http_port='9981'
uci -q set tvheadend.server.htsp_port='9982'
uci -q set tvheadend.server.noacl='1'
uci -q commit tvheadend

/etc/init.d/tvheadend enable
/etc/init.d/tvheadend restart

# First run generates /etc/tvheadend for ~10s before spawning daemon
for _i in $(seq 1 25); do
	netstat -tln 2>/dev/null | grep -q ":9981" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Tvheadend IPTV / Streaming Server ===
Web UI     : http://<container-ip>:9981/
HTSP Port  : 9982/tcp (Kodi client)
Config Dir : /etc/tvheadend
Recordings : /srv/recordings
NOTE: Initially started with --noacl for easy first setup; create admin users in Web UI -> Configuration -> Users.
INFO
cat /root/PA200_APP_INFO.txt
