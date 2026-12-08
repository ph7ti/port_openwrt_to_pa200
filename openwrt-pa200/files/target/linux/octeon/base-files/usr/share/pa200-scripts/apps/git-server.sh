#!/bin/sh
# PA-200 Community Script: Self-Hosted Git Server over OpenSSH
set -eu
opkg update
opkg install git git-http openssh-server

mkdir -p /srv/git
git init --bare /srv/git/sample.git

sed -i 's/^#PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config 2>/dev/null || true
/etc/init.d/dropbear stop 2>/dev/null || true
/etc/init.d/dropbear disable 2>/dev/null || true
/etc/init.d/sshd enable
/etc/init.d/sshd restart

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Self-Hosted Git Server ===
Repos Directory : /srv/git/
Sample Repo     : git clone ssh://root@<container-ip>/srv/git/sample.git
Create New Repo : git init --bare /srv/git/myproject.git
NOTE: Set a root password ('passwd') or add your SSH key to /root/.ssh/authorized_keys.
INFO
cat /root/PA200_APP_INFO.txt
