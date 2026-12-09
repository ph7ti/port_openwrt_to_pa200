#!/bin/sh
# PA-200 Community Script: uMurmur (Mumble VoIP Server)
set -eu
opkg update
opkg install umurmur-openssl openssl-util

mkdir -p /etc/umurmur
if [ ! -f /etc/umurmur/cert.crt ] || [ ! -f /etc/umurmur/key.key ]; then
	openssl req -x509 -nodes -newkey rsa:2048 -days 3650 \
		-subj "/CN=mumble.pa200.local" \
		-keyout /etc/umurmur/key.key \
		-out /etc/umurmur/cert.crt
	chmod 600 /etc/umurmur/key.key
fi

/etc/init.d/umurmur enable
/etc/init.d/umurmur restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":64738" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== uMurmur (Mumble VoIP Server) ===
Port    : 64738/tcp & 64738/udp
Config  : /etc/umurmur/umurmur.conf
TLS Cert: /etc/umurmur/cert.crt
INFO
cat /root/PA200_APP_INFO.txt
