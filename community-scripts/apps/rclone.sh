#!/bin/sh
# PA-200 Community Script: Rclone Multi-Cloud Sync & React Web UI
set -eu
opkg update
opkg install rclone rclone-webui-react ca-bundle || {
	sleep 3
	opkg update
	opkg install rclone rclone-webui-react ca-bundle
}

mkdir -p /srv/rclone /etc/rclone
touch /etc/rclone/rclone.conf

if [ -f /etc/config/rclone ]; then
	uci -q set rclone.global.enabled='1'
	uci -q set rclone.config.config_path='/etc/rclone/rclone.conf'
	uci -q set rclone.config.addr_type='all'
	uci -q set rclone.config.port='5572'
	uci -q set rclone.config.username='admin'
	uci -q set rclone.config.password='pa200rclone'
	uci -q commit rclone
fi

if [ -x /etc/init.d/rclone ]; then
	if [ -d /www/rclone-webui-react ] && ! grep -q -- '--rc-files=' /etc/init.d/rclone; then
		sed -i 's|--rc-allow-origin=\*"|--rc-allow-origin=*"\n\tprocd_append_param command "--rc-files=/www/rclone-webui-react"|' /etc/init.d/rclone
	fi
	/etc/init.d/rclone enable
	/etc/init.d/rclone restart
else
	cat > /etc/init.d/rclone <<'INIT'
#!/bin/sh /etc/rc.common
START=95
STOP=10
USE_PROCD=1

start_service() {
	mkdir -p /srv/rclone /etc/rclone
	procd_open_instance
	procd_set_param command /usr/bin/rclone rcd \
		--config /etc/rclone/rclone.conf \
		--rc-web-gui \
		--rc-web-gui-no-open-browser \
		--rc-addr 0.0.0.0:5572 \
		--rc-user admin \
		--rc-pass pa200rclone
	procd_set_param respawn
	procd_close_instance
}
INIT
	chmod 755 /etc/init.d/rclone
	/etc/init.d/rclone enable
	/etc/init.d/rclone restart
fi

for _i in $(seq 1 12); do
	netstat -tln 2>/dev/null | grep -q ":5572" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Rclone Multi-Cloud Sync + Web UI ===
Web UI   : http://<container-ip>:5572/
Login    : admin / pa200rclone  (change in /etc/config/rclone or /etc/init.d/rclone)
Config   : /etc/rclone/rclone.conf
CLI Setup: rclone config --config /etc/rclone/rclone.conf
INFO
cat /root/PA200_APP_INFO.txt
