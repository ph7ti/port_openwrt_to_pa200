#!/bin/sh
# PA-200 Community Script: OpenList Unified File & Cloud Storage Portal (AList Fork)
set -eu
opkg update
opkg install openlist ca-bundle || {
	sleep 3
	opkg update
	opkg install openlist ca-bundle
}

mkdir -p /srv/openlist

if [ -f /etc/config/openlist ]; then
	uci -q set openlist.@openlist[0].enabled='1'
	uci -q set openlist.@openlist[0].data_dir='/srv/openlist'
	uci -q set openlist.@openlist[0].port='5244'
	uci -q commit openlist
fi

if [ ! -x /etc/init.d/openlist ]; then
	cat > /etc/init.d/openlist <<'INIT'
#!/bin/sh /etc/rc.common
START=95
STOP=10
USE_PROCD=1

start_service() {
	mkdir -p /srv/openlist
	procd_open_instance
	procd_set_param command /usr/bin/openlist server --data /srv/openlist
	procd_set_param respawn
	procd_close_instance
}
INIT
	chmod 755 /etc/init.d/openlist
fi

/etc/init.d/openlist enable
/etc/init.d/openlist restart

for _i in $(seq 1 15); do
	netstat -tln 2>/dev/null | grep -q ":5244" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== OpenList File & Cloud Portal ===
Web UI   : http://<container-ip>:5244/
Data Dir : /etc/openlist
Admin PW : Run inside container -> openlist admin set <NEW_PASSWORD> --data /etc/openlist
INFO
cat /root/PA200_APP_INFO.txt
