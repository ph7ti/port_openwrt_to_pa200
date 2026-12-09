#!/bin/sh
# PA-200 Community Script: apcupsd APC UPS Network Daemon
set -eu
opkg update
opkg install apcupsd

mkdir -p /var/lock /var/log /var/run

sed -i 's|^UPSCABLE .*|UPSCABLE simple|' /etc/apcupsd/apcupsd.conf
sed -i 's|^UPSTYPE .*|UPSTYPE dumb|' /etc/apcupsd/apcupsd.conf
sed -i 's|^DEVICE .*|DEVICE /dev/null|' /etc/apcupsd/apcupsd.conf
sed -i 's|^NISIP .*|NISIP 0.0.0.0|' /etc/apcupsd/apcupsd.conf
sed -i 's|^NISPORT .*|NISPORT 3551|' /etc/apcupsd/apcupsd.conf

/etc/init.d/apcupsd enable
/etc/init.d/apcupsd restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":3551" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== apcupsd APC UPS Server ===
NIS Port : 3551/tcp (0.0.0.0)
Config   : /etc/apcupsd/apcupsd.conf (preconfigured in 'dumb' mode; switch UPSTYPE to 'usb' or 'pcnet' for hardware UPS)
Status   : apcaccess status 127.0.0.1:3551
INFO
cat /root/PA200_APP_INFO.txt
