#!/bin/sh
# PA-200 Community Script: Memcached Distributed In-Memory Cache
set -eu
opkg update
opkg install memcached || {
	sleep 3
	opkg update
	opkg install memcached
}

if [ -f /etc/config/memcached ]; then
	uci -q set memcached.@memcached[0].listen='0.0.0.0'
	uci -q set memcached.@memcached[0].port='11211'
	uci -q set memcached.@memcached[0].memory='128'
	uci -q commit memcached
fi

/etc/init.d/memcached enable
/etc/init.d/memcached restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":11211" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Memcached In-Memory Object Cache ===
Listen : <container-ip>:11211 (TCP & UDP)
Memory : 128 MB default (/etc/config/memcached)
Test   : printf "stats\r\nquit\r\n" | nc <container-ip> 11211
INFO
cat /root/PA200_APP_INFO.txt
