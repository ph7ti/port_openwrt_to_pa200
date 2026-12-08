#!/bin/sh
# PA-200 Community Script: Eclipse Mosquitto MQTT Broker
set -eu
opkg update
opkg install mosquitto-ssl mosquitto-client-ssl

mkdir -p /etc/mosquitto/conf.d /srv/mosquitto
chown -R mosquitto:mosquitto /srv/mosquitto 2>/dev/null || true
cat > /etc/mosquitto/mosquitto.conf <<'CONF'
persistence true
persistence_location /srv/mosquitto/
listener 1883 0.0.0.0
allow_anonymous true
include_dir /etc/mosquitto/conf.d
CONF

if [ -f /etc/config/mosquitto ]; then
	uci -q set mosquitto.owrt.use_uci='0'
	uci -q commit mosquitto
fi

/etc/init.d/mosquitto enable
/etc/init.d/mosquitto restart

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Eclipse Mosquitto MQTT Broker ===
Broker Port : 1883 (TCP, LAN)
Config      : /etc/mosquitto/mosquitto.conf
Data Dir    : /srv/mosquitto/
Test Pub    : mosquitto_pub -h 127.0.0.1 -t test/pa200 -m "hello"
INFO
cat /root/PA200_APP_INFO.txt
