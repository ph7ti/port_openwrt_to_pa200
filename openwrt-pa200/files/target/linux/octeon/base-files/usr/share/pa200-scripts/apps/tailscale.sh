#!/bin/sh
# PA-200 Community Script: Tailscale Isolated Mesh / Subnet Router
set -eu
opkg update
opkg install tailscale ca-bundle

/etc/init.d/tailscale enable
/etc/init.d/tailscale restart || /etc/init.d/tailscale start

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Tailscale Isolated Mesh Node ===
Authenticate : Open Console and run:
  tailscale up --advertise-routes=192.168.1.0/24
Status       : tailscale status
INFO
cat /root/PA200_APP_INFO.txt
