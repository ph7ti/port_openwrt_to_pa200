#!/bin/sh
# PA-200 Community Script: ISC BIND 9 DNS Server
set -eu
opkg update
opkg install bind-server bind-tools ca-bundle || {
	sleep 3
	opkg update
	opkg install bind-server bind-tools ca-bundle
}

mkdir -p /etc/bind /var/cache/bind /var/lib/bind /var/log/named
cat > /etc/bind/named.conf <<'CONF'
options {
    directory "/tmp/bind";
    listen-on { any; };
    listen-on-v6 { any; };
    allow-query { localhost; 10.0.0.0/8; 172.16.0.0/12; 192.168.0.0/16; };
    allow-recursion { localhost; 10.0.0.0/8; 172.16.0.0/12; 192.168.0.0/16; };
    recursion yes;
    dnssec-validation auto;
    pid-file "/var/run/named/named.pid";
};

include "/etc/bind/named-rndc.conf";
CONF

/etc/init.d/named enable
/etc/init.d/named restart

for _i in $(seq 1 12); do
	netstat -uln 2>/dev/null | grep -q ":53" && pidof named >/dev/null 2>&1 && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== ISC BIND 9 DNS Server ===
DNS Port : 53/udp & 53/tcp
Config   : /etc/bind/named.conf
CLI      : rndc status ; dig @127.0.0.1 openwrt.org
INFO
cat /root/PA200_APP_INFO.txt
