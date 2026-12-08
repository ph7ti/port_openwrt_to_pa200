#!/bin/sh
# PA-200 Community Script: Python 3.11 Automation & Bot Box
set -eu
opkg update
opkg install python3 python3-pip openssh-server curl ca-bundle nano

mkdir -p /srv/apps
/etc/init.d/dropbear stop 2>/dev/null || true
/etc/init.d/dropbear disable 2>/dev/null || true
/etc/init.d/sshd enable
/etc/init.d/sshd restart

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Python 3.11 Automation Box ===
Python   : $(python3 --version)
Pip      : $(pip3 --version 2>/dev/null || echo pip3 ready)
App Dir  : /srv/apps/
SSH      : ssh root@<container-ip> (set password with 'passwd')
INFO
cat /root/PA200_APP_INFO.txt
