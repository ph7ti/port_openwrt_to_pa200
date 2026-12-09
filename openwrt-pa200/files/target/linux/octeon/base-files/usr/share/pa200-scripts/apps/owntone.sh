#!/bin/sh
# PA-200 Community Script: OwnTone DAAP/AirPlay/Chromecast Media Server
set -eu
opkg update
opkg install owntone dbus avahi-daemon

mkdir -p /srv/media /var/cache/owntone /var/log
chown -R nobody:nogroup /srv/media /var/cache/owntone
if [ -f /etc/owntone.conf ]; then
	sed -i 's|^[#[:space:]]*uid[[:space:]]*=.*|\tuid = "nobody"|' /etc/owntone.conf 2>/dev/null || true
	sed -i 's|^[#[:space:]]*directories[[:space:]]*=.*|\tdirectories = { "/srv/media" }|' /etc/owntone.conf 2>/dev/null || true
	sed -i 's|^[#[:space:]]*db_path[[:space:]]*=.*|\tdb_path = "/var/cache/owntone/songs3.db"|' /etc/owntone.conf 2>/dev/null || true
fi

/etc/init.d/dbus enable
/etc/init.d/dbus restart
/etc/init.d/avahi-daemon enable
/etc/init.d/avahi-daemon restart
/etc/init.d/owntone enable
/etc/init.d/owntone restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":3689" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== OwnTone Media Server ===
Web UI    : http://<container-ip>:3689/
Media Dir : /srv/media
Config    : /etc/owntone.conf
INFO
cat /root/PA200_APP_INFO.txt
