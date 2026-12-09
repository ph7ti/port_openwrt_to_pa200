#!/bin/sh
# PA-200 Community Script: Syncthing P2P File Synchronization
set -eu
opkg update
opkg install syncthing ca-bundle || {
	sleep 3
	opkg update
	opkg install syncthing ca-bundle
}

mkdir -p /srv/syncthing /var/run/syncthing
chown -R syncthing:syncthing /srv/syncthing /var/run/syncthing 2>/dev/null || true

# Go os.UserHomeDir() needs HOME set under procd when running as non-root user 'syncthing'
if [ -f /etc/init.d/syncthing ] && ! grep -q 'HOME=' /etc/init.d/syncthing; then
	sed -i 's|STNOUPGRADE=1|STNOUPGRADE=1 HOME="$home"|' /etc/init.d/syncthing
fi

if [ -f /etc/config/syncthing ]; then
	uci -q set syncthing.syncthing.enabled='1'
	uci -q set syncthing.syncthing.gui_address='http://0.0.0.0:8384'
	uci -q set syncthing.syncthing.home='/srv/syncthing'
	uci -q set syncthing.syncthing.logfile='/srv/syncthing/syncthing.log'
	uci -q commit syncthing
fi

/etc/init.d/syncthing enable
/etc/init.d/syncthing restart

for _i in $(seq 1 25); do
	netstat -tln 2>/dev/null | grep -q ":8384" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Syncthing File Sync ===
Web UI   : http://<container-ip>:8384/
Sync Dir : /srv/syncthing
Ports    : 8384 (GUI), 22000 (TCP/UDP Sync)
INFO
cat /root/PA200_APP_INFO.txt
