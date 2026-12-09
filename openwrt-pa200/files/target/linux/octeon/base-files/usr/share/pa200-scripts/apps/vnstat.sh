#!/bin/sh
# PA-200 Community Script: vnStat 2 Network Traffic Monitor
set -eu
opkg update
opkg install vnstat2

mkdir -p /var/lib/vnstat
if ! uci -q get vnstat.@vnstat[0].interface 2>/dev/null | grep -qw "eth0"; then
	uci -q add_list vnstat.@vnstat[0].interface='eth0'
	uci -q commit vnstat
fi

/etc/init.d/vnstat enable
/etc/init.d/vnstat restart

for _i in 1 2 3 4 5; do
	pidof vnstatd >/dev/null 2>&1 && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== vnStat 2 Network Traffic Monitor ===
Monitored : eth0 (configurable in /etc/config/vnstat)
Database  : /var/lib/vnstat/
CLI Stats : vnstat -i eth0        (summary)
            vnstat -h             (hourly)
            vnstat -d             (daily)
            vnstat --json         (JSON export)
INFO
cat /root/PA200_APP_INFO.txt
