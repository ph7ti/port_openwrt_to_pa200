#!/bin/sh
# PA-200 Community Script: Fail2Ban Intrusion Prevention Daemon
set -eu
opkg update
opkg install fail2ban || {
	sleep 3
	opkg update
	opkg install fail2ban
}

mkdir -p /var/log /var/lib/fail2ban /etc/fail2ban/jail.d
touch /var/log/auth.log

cat > /etc/fail2ban/jail.d/pa200.local <<'INI'
[DEFAULT]
backend = polling
bantime = 1h
findtime = 10m
maxretry = 5

[dropbear]
enabled = true
port = ssh
filter = dropbear
logpath = /var/log/auth.log
INI

/etc/init.d/fail2ban enable
/etc/init.d/fail2ban restart

for _i in $(seq 1 10); do
	fail2ban-client ping >/dev/null 2>&1 && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Fail2Ban Intrusion Prevention ===
Status : fail2ban-client status ; fail2ban-client ping
Jails  : /etc/fail2ban/jail.d/pa200.local
Log In : /var/log/auth.log (mount or forward syslog to inspect remote hosts)
INFO
cat /root/PA200_APP_INFO.txt
