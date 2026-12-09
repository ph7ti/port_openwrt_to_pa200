#!/bin/sh
# PA-200 Community Script: Samba 4 SMB/CIFS File Server
set -eu
opkg update
opkg install samba4-server samba4-utils

mkdir -p /srv/share
chmod 0777 /srv/share

uci -q set samba4.@samba[0].workgroup='WORKGROUP'
uci -q set samba4.@samba[0].description='PA-200 File Server'
uci -q set samba4.@samba[0].interface='lan'

if ! uci -q get samba4.pa200share >/dev/null 2>&1; then
	uci set samba4.pa200share=sambashare
fi
uci -q set samba4.pa200share.name='share'
uci -q set samba4.pa200share.path='/srv/share'
uci -q set samba4.pa200share.read_only='no'
uci -q set samba4.pa200share.guest_ok='yes'
uci -q set samba4.pa200share.force_root='1'
uci -q set samba4.pa200share.create_mask='0664'
uci -q set samba4.pa200share.dir_mask='0775'
uci -q commit samba4

/etc/init.d/samba4 enable
/etc/init.d/samba4 restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":445" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Samba 4 SMB/CIFS File Server ===
Ports      : 445/tcp, 139/tcp
Share URL  : \\<container-ip>\share  (or smb://<container-ip>/share)
Share Path : /srv/share (Guest read/write enabled)
Config     : /etc/config/samba4
Add User   : smbpasswd -a <username>
INFO
cat /root/PA200_APP_INFO.txt
