#!/bin/sh
# PA-200 Community Script: AdGuard Home (Native OpenWrt 24.10 mips64)
set -eu
echo "[AdGuard Home] Updating opkg package lists..."
opkg update
echo "[AdGuard Home] Installing adguardhome + ca-bundle..."
opkg install adguardhome ca-bundle

# Disable dnsmasq on port 53 if present so AdGuard Home can bind :53 cleanly
if [ -x /etc/init.d/dnsmasq ]; then
	/etc/init.d/dnsmasq stop 2>/dev/null || true
	/etc/init.d/dnsmasq disable 2>/dev/null || true
fi

/etc/init.d/adguardhome enable
/etc/init.d/adguardhome restart || /etc/init.d/adguardhome start

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== AdGuard Home ===
Setup Web UI : http://<container-ip>:3000  (moves to :80 after wizard)
DNS Port     : 53 (UDP/TCP)
Config File  : /etc/adguardhome.yaml
Service      : /etc/init.d/adguardhome {start|stop|restart}
INFO
cat /root/PA200_APP_INFO.txt
