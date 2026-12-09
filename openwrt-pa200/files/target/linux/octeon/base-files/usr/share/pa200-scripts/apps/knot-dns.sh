#!/bin/sh
# PA-200 Community Script: Knot DNS Authoritative Server
set -eu
opkg update
opkg install knot knot-dig

mkdir -p /etc/knot /var/lib/knot /var/run/knot

cat > /etc/knot/knot.conf <<'CONF'
server:
    rundir: "/var/run/knot"
    user: knot:knot
    automatic-acl: on
    listen: [ 0.0.0.0@53, ::@53 ]

log:
  - target: syslog
    any: info

database:
    storage: "/var/lib/knot"
    journal-db-max-size: 20M
    timer-db-max-size: 5M

template:
  - id: default
    storage: "/var/lib/knot"
    file: "%s.zone"

zone:
  - domain: pa200.local
CONF

cat > /var/lib/knot/pa200.local.zone <<'ZONE'
$ORIGIN pa200.local.
$TTL 3600
@       IN SOA  ns1.pa200.local. hostmaster.pa200.local. (
                2026120901 ; serial
                3600       ; refresh
                900        ; retry
                604800     ; expire
                300 )      ; minimum
        IN NS   ns1.pa200.local.
ns1     IN A    127.0.0.1
gateway IN A    192.168.1.1
ZONE

knotc conf-check
/etc/init.d/knotd enable
/etc/init.d/knotd restart

for _i in 1 2 3 4 5 6; do
	netstat -uln 2>/dev/null | grep -q ":53" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Knot DNS Authoritative Server ===
Port   : 53/udp, 53/tcp
Config : /etc/knot/knot.conf
Zones  : /var/lib/knot/ (sample zone: pa200.local)
CLI    : knotc status | knotc zone-reload
Test   : kdig @127.0.0.1 gateway.pa200.local A
INFO
cat /root/PA200_APP_INFO.txt
