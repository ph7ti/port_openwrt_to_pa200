#!/bin/sh
# PA-200 Community Script: Transmission Headless BitTorrent + Web UI
set -eu
opkg update
opkg install transmission-daemon transmission-web ca-bundle || {
	sleep 3
	opkg update
	opkg install transmission-daemon transmission-web ca-bundle
}

mkdir -p /srv/downloads/complete /srv/downloads/incomplete
chown -R transmission:transmission /srv/downloads 2>/dev/null || true
# Let init.d/transmission initialize /srv/transmission/{resume,torrents,blocklists,stats.json}
# with proper transmission:transmission ownership so ujail bind-mounts succeed.
rm -rf /srv/transmission
# OpenWrt's mips64 seccomp filter kills transmission-daemon with SIGSYS (exit 12) inside LXC
if [ -f /etc/seccomp/transmission-daemon.json ]; then
	mv /etc/seccomp/transmission-daemon.json /etc/seccomp/transmission-daemon.json.disabled
fi

if [ -f /etc/config/transmission ]; then
	uci -q set transmission.@transmission[0].enabled='1'
	uci -q set transmission.@transmission[0].config_dir='/srv/transmission'
	uci -q set transmission.@transmission[0].download_dir='/srv/downloads/complete'
	uci -q set transmission.@transmission[0].incomplete_dir='/srv/downloads/incomplete'
	uci -q set transmission.@transmission[0].incomplete_dir_enabled='true'
	uci -q set transmission.@transmission[0].mem_percentage='20'
	uci -q set transmission.@transmission[0].rpc_bind_address='0.0.0.0'
	uci -q set transmission.@transmission[0].rpc_whitelist_enabled='false'
	uci -q set transmission.@transmission[0].rpc_host_whitelist_enabled='false'
	uci -q commit transmission
fi

/etc/init.d/transmission enable
/etc/init.d/transmission restart

for _i in $(seq 1 15); do
	netstat -tln 2>/dev/null | grep -q ":9091" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Transmission Web ===
Web UI    : http://<container-ip>:9091/transmission/web/
Downloads : /srv/downloads/complete
Config    : /etc/config/transmission
INFO
cat /root/PA200_APP_INFO.txt
