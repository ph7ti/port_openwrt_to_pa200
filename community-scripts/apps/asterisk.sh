#!/bin/sh
# PA-200 Community Script: Asterisk IP-PBX VoIP Server
set -eu
opkg update
opkg install asterisk asterisk-pjsip asterisk-res-rtp-asterisk asterisk-util-astdb2sqlite3

mkdir -p /var/lib/asterisk/astdb /var/log/asterisk/cdr-csv /var/run/asterisk /var/spool/asterisk
chown -R asterisk:asterisk /var/lib/asterisk /var/log/asterisk /var/run/asterisk /var/spool/asterisk

if [ -f /etc/asterisk/pjsip.conf ] && ! grep -q '^\[transport-udp\]' /etc/asterisk/pjsip.conf; then
	cat >> /etc/asterisk/pjsip.conf <<'PJSIP'

[transport-udp]
type=transport
protocol=udp
bind=0.0.0.0:5060
PJSIP
fi

uci -q set asterisk.general.enabled='1'
uci -q commit asterisk

/etc/init.d/asterisk enable
/etc/init.d/asterisk restart

for _i in 1 2 3 4 5 6; do
	[ -S /var/run/asterisk/asterisk.ctl ] && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Asterisk 20 IP-PBX ===
SIP Port : 5060/udp, 5060/tcp
RTP Ports: 10000-20000/udp
Config   : /etc/asterisk/ (pjsip.conf, extensions.conf)
CLI      : asterisk -rvvv
INFO
cat /root/PA200_APP_INFO.txt
