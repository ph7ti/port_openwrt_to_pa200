#!/bin/sh
# PA-200 Community Script: acme.sh TLS Certificate Authority Client
set -eu
opkg update
opkg install acme acme-acmesh acme-acmesh-dnsapi ca-bundle openssl-util

mkdir -p /etc/ssl/acme
/etc/init.d/cron enable
/etc/init.d/cron start || true

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== acme.sh Automated TLS Client ===
ACME Binary : /usr/lib/acme/client/acme.sh (or UCI /etc/config/acme)
Cert Output : /etc/ssl/acme/
DNS Plugins : /usr/lib/acme/client/dnsapi/
Cron Auto   : Enabled (/etc/init.d/cron)
Example DNS : acme.sh --issue --dns dns_cf -d gw.example.com
UCI Service : Configure domains in /etc/config/acme, then run: /etc/init.d/acme restart
INFO
cat /root/PA200_APP_INFO.txt
