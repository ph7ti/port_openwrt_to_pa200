#!/bin/sh
# PA-200 Community Script: Tor Snowflake WebRTC Anti-Censorship Relay
set -eu
opkg update
opkg install snowflake-proxy ca-bundle || {
	sleep 3
	opkg update
	opkg install snowflake-proxy ca-bundle
}

/etc/init.d/snowflake-proxy enable
/etc/init.d/snowflake-proxy restart

for _i in $(seq 1 10); do
	(pidof snowflake-proxy >/dev/null 2>&1 || ps w | grep -q "[s]nowflake-proxy") && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Tor Snowflake Relay ===
Mode   : Volunteer WebRTC proxy helping censored users reach Tor
Logs   : logread | grep snowflake
Config : /etc/init.d/snowflake-proxy
INFO
cat /root/PA200_APP_INFO.txt
