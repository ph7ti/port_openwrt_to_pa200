#!/bin/sh
# PA-200 Community Script: Syncthing P2P File Synchronization
set -eu
opkg update
opkg install syncthing ca-bundle

mkdir -p /srv/syncthing
if [ -f /etc/config/syncthing ]; then
	uci -q set syncthing.syncthing.enabled='1'
	uci -q set syncthing.syncthing.gui_address='http://0.0.0.0:8384'
	uci -q set syncthing.syncthing.home='/srv/syncthing'
	uci -q commit syncthing
fi

/etc/init.d/syncthing enable
/etc/init.d/syncthing restart

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Syncthing File Sync ===
Web UI   : http://<container-ip>:8384/
Sync Dir : /srv/syncthing
Ports    : 8384 (GUI), 22000 (TCP/UDP Sync)
INFO
cat /root/PA200_APP_INFO.txt
