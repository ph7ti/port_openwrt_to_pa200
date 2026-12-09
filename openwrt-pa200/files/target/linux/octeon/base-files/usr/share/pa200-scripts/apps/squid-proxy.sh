#!/bin/sh
# PA-200 Community Script: Squid Caching Proxy
set -eu
opkg update
opkg install squid || {
	sleep 3
	opkg update
	opkg install squid
}

# Stop post-install auto-started squid and clear any leftover /dev/shm segments
/etc/init.d/squid stop >/dev/null 2>&1 || true
sleep 1
rm -f /dev/shm/squid* /tmp/shm/squid* 2>/dev/null || true

mkdir -p /var/cache/squid /var/log/squid
chown -R squid:squid /var/cache/squid /var/log/squid

# OpenWrt init.d/squid injects http_port 3128, coredump_dir, visible_hostname, and mime_table
cat > /etc/squid/squid.conf <<'CONF'
acl localnet src 10.0.0.0/8
acl localnet src 172.16.0.0/12
acl localnet src 192.168.0.0/16
acl localnet src fc00::/7
acl SSL_ports port 443
acl Safe_ports port 80 443 21 70 210 1025-65535
acl CONNECT method CONNECT
http_access deny !Safe_ports
http_access deny CONNECT !SSL_ports
http_access allow localnet
http_access allow localhost
http_access deny all
cache_mem 64 MB
maximum_object_size 32 MB
cache_effective_user squid
access_log stdio:/var/log/squid/access.log
cache_log /var/log/squid/cache.log
CONF

/etc/init.d/squid enable
/etc/init.d/squid start

for _i in 1 2 3 4 5 6 7 8 9 10; do
	netstat -tln 2>/dev/null | grep -q ":3128" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Squid Caching Proxy ===
Proxy URL : http://<container-ip>:3128
Allowed   : RFC1918 LAN subnets (10/8, 172.16/12, 192.168/16)
Config    : /etc/squid/squid.conf
INFO
cat /root/PA200_APP_INFO.txt
