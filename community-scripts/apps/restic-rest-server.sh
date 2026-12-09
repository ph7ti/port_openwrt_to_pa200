#!/bin/sh
# PA-200 Community Script: Restic REST Backup Server (Append-Only HTTP/Prometheus)
set -eu
opkg update
opkg install restic restic-rest-server ca-bundle || {
	sleep 3
	opkg update
	opkg install restic restic-rest-server ca-bundle
}

mkdir -p /srv/restic
if [ -f /etc/config/restic-rest-server ]; then
	uci -q set restic-rest-server.@rest-server[0].enabled='1'
	uci -q set restic-rest-server.@rest-server[0].path='/srv/restic'
	uci -q set restic-rest-server.@rest-server[0].listen=':8000'
	uci -q set restic-rest-server.@rest-server[0].no_auth='1'
	uci -q set restic-rest-server.@rest-server[0].prometheus='1'
	uci -q set restic-rest-server.@rest-server[0].prometheus_no_auth='1'
	uci -q commit restic-rest-server
fi

/etc/init.d/restic-rest-server enable
/etc/init.d/restic-rest-server restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":8000" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Restic REST Backup Server ===
Repo URL : rest:http://<container-ip>:8000/
Metrics  : http://<container-ip>:8000/metrics
Data Dir : /srv/restic
Config   : /etc/config/restic-rest-server
Security : Enable auth (.htpasswd) & append_only='1' before production use!
INFO
cat /root/PA200_APP_INFO.txt
