#!/bin/sh
# PA-200 Community Script: NetBird Zero-Trust WireGuard Mesh VPN
set -eu
opkg update
opkg install netbird ca-bundle || {
	sleep 3
	opkg update
	opkg install netbird ca-bundle
}

mkdir -p /etc/netbird /var/lib/netbird /var/log/netbird

if [ ! -x /etc/init.d/netbird ]; then
	cat > /etc/init.d/netbird <<'INIT'
#!/bin/sh /etc/rc.common
START=95
STOP=10
USE_PROCD=1

start_service() {
	mkdir -p /etc/netbird /var/lib/netbird /var/log/netbird
	procd_open_instance
	procd_set_param command /usr/bin/netbird service run --config /etc/netbird/config.json --log-level info --log-file /var/log/netbird/client.log
	procd_set_param respawn
	procd_close_instance
}
INIT
	chmod 755 /etc/init.d/netbird
fi

/etc/init.d/netbird enable
/etc/init.d/netbird restart

for _i in 1 2 3 4 5 6; do
	pidof netbird >/dev/null 2>&1 && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== NetBird Zero-Trust VPN Node ===
Status : netbird status
Enroll : netbird up --setup-key <YOUR-SETUP-KEY>
Self-Hosted Management:
         netbird up --management-url https://your-netbird-server --setup-key <KEY>
Device : /dev/net/tun pass-through enabled automatically
INFO
cat /root/PA200_APP_INFO.txt
