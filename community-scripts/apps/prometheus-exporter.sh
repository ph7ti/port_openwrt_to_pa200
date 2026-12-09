#!/bin/sh
# PA-200 Community Script: Prometheus Node Exporter (Lua/uhttpd)
set -eu
opkg update
opkg install prometheus-node-exporter-lua \
	prometheus-node-exporter-lua-openwrt \
	prometheus-node-exporter-lua-netstat \
	prometheus-node-exporter-lua-hwmon

if [ -x /etc/init.d/uhttpd ]; then
	/etc/init.d/uhttpd stop || true
	/etc/init.d/uhttpd disable || true
fi

uci -q set prometheus-node-exporter-lua.main.listen_interface='*'
uci -q set prometheus-node-exporter-lua.main.listen_port='9100'
uci -q commit prometheus-node-exporter-lua

/etc/init.d/prometheus-node-exporter-lua enable
/etc/init.d/prometheus-node-exporter-lua restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":9100" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Prometheus Node Exporter ===
Metrics URL : http://<container-ip>:9100/metrics
UCI Config  : /etc/config/prometheus-node-exporter-lua
INFO
cat /root/PA200_APP_INFO.txt
