#!/bin/sh
# PA-200 Community Script: MiniDLNA Media Streaming Server (DLNA/UPnP)
set -eu
mkdir -p /var/etc
opkg update
opkg install minidlna || {
	sleep 3
	opkg update
	opkg install minidlna
}

if ! grep -q 'mkdir -p /var/etc' /etc/init.d/minidlna; then
	awk '{if ($0 ~ /minidlna_create_config config/) print "\tmkdir -p /var/etc"; print}' /etc/init.d/minidlna > /etc/init.d/minidlna.tmp
	mv /etc/init.d/minidlna.tmp /etc/init.d/minidlna
	chmod 755 /etc/init.d/minidlna
fi

mkdir -p /srv/media/videos /srv/media/music /srv/media/pictures /srv/minidlna
if grep -q '^minidlna:' /etc/passwd 2>/dev/null; then
	chown -R minidlna:minidlna /srv/media /srv/minidlna
fi

if [ -f /etc/config/minidlna ]; then
	uci -q set minidlna.config.enabled='1'
	uci -q set minidlna.config.interface='eth0'
	uci -q set minidlna.config.port='8200'
	uci -q set minidlna.config.friendly_name='PA-200 Media Server'
	uci -q set minidlna.config.db_dir='/srv/minidlna'
	uci -q delete minidlna.config.media_dir || true
	uci -q add_list minidlna.config.media_dir='/srv/media'
	uci -q commit minidlna
fi

/etc/init.d/minidlna stop >/dev/null 2>&1 || true
/etc/init.d/minidlna enable
/etc/init.d/minidlna start

for _i in 1 2 3 4 5 6 7 8; do
	netstat -tln 2>/dev/null | grep -q ":8200" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== MiniDLNA Media Server ===
Status UI : http://<container-ip>:8200/
Media Dir : /srv/media (videos, music, pictures)
Config    : /etc/config/minidlna
INFO
cat /root/PA200_APP_INFO.txt
