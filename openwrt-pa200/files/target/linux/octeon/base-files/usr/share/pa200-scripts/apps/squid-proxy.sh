#!/bin/sh
# PA-200 Community Script: Squid Caching Proxy
set -eu
opkg update
opkg install squid

mkdir -p /var/cache/squid /var/log/squid
cat > /etc/squid/squid.conf <<'CONF'
http_port 3128
acl localnet src 10.0.0.0/8
acl localnet src 172.16.0.0/12
acl localnet src 192.168.0.0/16
acl SSL_ports port 443
acl Safe_ports port 80 443 21 70 210 1025-65535
http_access deny !Safe_ports
http_access allow localnet
http_access allow localhost
http_access deny all
cache_mem 64 MB
maximum_object_size 32 MB
access_log /var/log/squid/access.log
coredump_dir /tmp
CONF

/etc/init.d/squid enable
/etc/init.d/squid restart

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Squid Caching Proxy ===
Proxy URL : http://<container-ip>:3128
Allowed   : RFC1918 LAN subnets (10/8, 172.16/12, 192.168/16)
Config    : /etc/squid/squid.conf
INFO
cat /root/PA200_APP_INFO.txt
