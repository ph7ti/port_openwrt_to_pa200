#!/bin/sh
# PA-200 Community Script: Redis 6 Server
set -eu
opkg update
opkg install redis-server redis-cli

mkdir -p /srv/redis
sed -i 's/^bind .*/bind 0.0.0.0/' /etc/redis.conf 2>/dev/null || true
sed -i 's/^protected-mode yes/protected-mode no/' /etc/redis.conf 2>/dev/null || true
sed -i 's|^dir .*|dir /srv/redis|' /etc/redis.conf 2>/dev/null || true

/etc/init.d/redis enable
/etc/init.d/redis restart

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Redis 6 ===
Port     : 6379
Data Dir : /srv/redis
Test     : redis-cli ping
NOTE: Set 'requirepass' in /etc/redis.conf if exposed beyond a trusted LAN.
INFO
cat /root/PA200_APP_INFO.txt
