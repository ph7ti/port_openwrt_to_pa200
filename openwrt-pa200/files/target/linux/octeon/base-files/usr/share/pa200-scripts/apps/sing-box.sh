#!/bin/sh
# PA-200 Community Script: sing-box Universal Proxy & Tunnel Platform
set -eu
opkg update
opkg install sing-box ca-bundle || {
	sleep 3
	opkg update
	opkg install sing-box ca-bundle
}

mkdir -p /etc/sing-box /usr/share/sing-box
cat > /etc/sing-box/config.json <<'JSON'
{
  "log": {
    "level": "info"
  },
  "inbounds": [
    {
      "type": "mixed",
      "tag": "mixed-in",
      "listen": "0.0.0.0",
      "listen_port": 1080
    }
  ],
  "outbounds": [
    {
      "type": "direct",
      "tag": "direct"
    }
  ],
  "experimental": {
    "clash_api": {
      "external_controller": "0.0.0.0:9090"
    }
  }
}
JSON

if [ -f /etc/config/sing-box ]; then
	uci -q set sing-box.main.enabled='1'
	uci -q set sing-box.main.user='root'
	uci -q set sing-box.main.conffile='/etc/sing-box/config.json'
	uci -q commit sing-box
fi

/etc/init.d/sing-box enable
/etc/init.d/sing-box restart

for _i in $(seq 1 10); do
	netstat -tln 2>/dev/null | grep -q ":1080" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== sing-box Universal Proxy ===
Mixed Proxy : http://<container-ip>:1080 & socks5://<container-ip>:1080
Clash API   : http://<container-ip>:9090/
Config      : /etc/sing-box/config.json
Device      : /dev/net/tun enabled for TUN routing rules
INFO
cat /root/PA200_APP_INFO.txt
