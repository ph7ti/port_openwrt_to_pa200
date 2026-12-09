#!/bin/sh
# PA-200 Community Script: Network UPS Tools (NUT) Server + Dummy Simulator
set -eu
opkg update
opkg install nut-server nut-driver-dummy-ups nut-upsc nut-upscmd

mkdir -p /etc/nut /var/run/nut /var/etc/nut
cat > /etc/nut/dummy.dev <<'DEV'
ups.status: OL
battery.charge: 100
battery.runtime: 3600
input.voltage: 127.0
output.voltage: 127.0
ups.load: 18
DEV
chmod 644 /etc/nut/dummy.dev
chown -R nut:nut /etc/nut /var/run/nut 2>/dev/null || true

cat > /etc/config/nut_server <<'UCI'
config driver_global 'driver_global'
	option user 'nut'

config driver 'ups1'
	option driver 'dummy-ups'
	option port '/etc/nut/dummy.dev'
	option desc 'PA-200 UPS Monitor (switch driver to usbhid-ups for USB UPS)'

config user 'monuser'
	option username 'monuser'
	option password 'pa200ups'
	option upsmon 'master'

config listen_address 'lan'
	option address '0.0.0.0'
	option port '3493'

config upsd 'upsd'
	option maxage '15'
	option statepath '/var/run/nut'
	option maxconn '128'
	option runas 'nut'
UCI

/etc/init.d/nut-server enable
/etc/init.d/nut-server restart

for _i in $(seq 1 12); do
	upsc ups1@127.0.0.1 >/dev/null 2>&1 && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Network UPS Tools (NUT) ===
Port     : 3493/tcp
UPS Name : ups1@<container-ip>
Monitor  : monuser / pa200ups
Test CLI : upsc ups1@127.0.0.1
USB UPS  : Edit /etc/config/nut_server (driver 'usbhid-ups', port 'auto')
INFO
cat /root/PA200_APP_INFO.txt
