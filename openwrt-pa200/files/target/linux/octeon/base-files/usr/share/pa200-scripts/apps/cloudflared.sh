#!/bin/sh
# PA-200 Community Script: Cloudflare Zero-Trust Tunnel
set -eu
opkg update
opkg install cloudflared ca-bundle

/etc/init.d/cloudflared enable 2>/dev/null || true

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Cloudflare Tunnel (cloudflared) ===
Quick Start (with Zero-Trust token from Cloudflare Dashboard):
  uci set cloudflared.config.enabled='1'
  uci set cloudflared.config.token='<YOUR_TUNNEL_TOKEN>'
  uci commit cloudflared
  /etc/init.d/cloudflared restart
Or test ephemeral tunnel:
  cloudflared tunnel --url http://192.168.1.1:80
INFO
cat /root/PA200_APP_INFO.txt
