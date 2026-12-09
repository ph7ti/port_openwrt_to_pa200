#!/bin/sh
# PA-200 Community Script: BorgBackup Deduplicated SSH Backup Server
set -eu
opkg update
opkg install borgbackup openssh-server ca-bundle curl tar gzip || {
	sleep 3
	opkg update
	opkg install borgbackup openssh-server ca-bundle curl tar gzip
}

# OpenWrt 24.10 feeds ship msgpack 1.1.0 which Borg 1.2.8 rejects; use compatible PyPI msgpack 1.0.8
curl -fsSL "https://files.pythonhosted.org/packages/08/4c/17adf86a8fbb02c144c7569dc4919483c01a2ac270307e2d59e1ce394087/msgpack-1.0.8.tar.gz" -o /tmp/msgpack-1.0.8.tar.gz
mkdir -p /tmp/mp-extract
tar -xzf /tmp/msgpack-1.0.8.tar.gz -C /tmp/mp-extract --strip-components=1
rm -rf /usr/lib/python3.11/site-packages/msgpack /usr/lib/python3.11/site-packages/msgpack-* /tmp/msgpack-1.0.8.tar.gz
cp -a /tmp/mp-extract/msgpack /usr/lib/python3.11/site-packages/
rm -rf /tmp/mp-extract

mkdir -p /srv/borg /root/.ssh
chmod 700 /root/.ssh
touch /root/.ssh/authorized_keys
chmod 600 /root/.ssh/authorized_keys

if [ -f /etc/ssh/sshd_config ]; then
	sed -i 's|^#\?PermitRootLogin .*|PermitRootLogin yes|' /etc/ssh/sshd_config
	sed -i 's|^#\?PasswordAuthentication .*|PasswordAuthentication yes|' /etc/ssh/sshd_config
fi

/etc/init.d/dropbear stop >/dev/null 2>&1 || true
/etc/init.d/dropbear disable >/dev/null 2>&1 || true
/etc/init.d/sshd enable
/etc/init.d/sshd restart

if [ ! -f /srv/borg/sample/config ]; then
	borg init --encryption=none /srv/borg/sample
fi

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":22" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<INFO
=== BorgBackup SSH Server ($(borg --version)) ===
SSH Port : 22/tcp (OpenSSH)
Repo Base: /srv/borg
Sample   : ssh://root@<container-ip>/srv/borg/sample
AuthKeys : /root/.ssh/authorized_keys
Set Pass : Run 'passwd' in Console if using password SSH
INFO
cat /root/PA200_APP_INFO.txt
