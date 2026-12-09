#!/bin/sh
# PA-200 Community Script: Domoticz Smart Home Automation Server
set -eu
opkg update
opkg install domoticz

uci -q set domoticz.@domoticz[0].disabled='0'
uci -q set domoticz.@domoticz[0].sslwww='0'
uci -q set domoticz.@domoticz[0].userdata='/var/lib/domoticz/'
uci -q commit domoticz

mkdir -p /var/lib/domoticz
chown -R domoticz:domoticz /var/lib/domoticz 2>/dev/null || true

/etc/init.d/domoticz enable
/etc/init.d/domoticz restart

for _i in $(seq 1 15); do
	netstat -tln 2>/dev/null | grep -q ":8080" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Domoticz Home Automation ===
Web UI   : http://<container-ip>:8080/
Data Dir : /var/lib/domoticz/
Plugins  : /etc/domoticz/plugins
Scripts  : /etc/domoticz/scripts (Lua / dzVents / Python)
INFO
cat /root/PA200_APP_INFO.txt
