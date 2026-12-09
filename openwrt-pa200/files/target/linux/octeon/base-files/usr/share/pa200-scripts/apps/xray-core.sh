#!/bin/sh
# PA-200 Community Script: Xray-core Multiprotocol Proxy Platform
set -eu
opkg update
opkg install xray-core ca-bundle || {
	sleep 3
	opkg update
	opkg install xray-core ca-bundle
}

mkdir -p /etc/xray /usr/share/xray
rm -f /etc/xray/*.json
cat > /etc/xray/config.json <<'JSON'
{
  "log": {
    "loglevel": "warning"
  },
  "inbounds": [
    {
      "tag": "socks-in",
      "listen": "0.0.0.0",
      "port": 1080,
      "protocol": "socks",
      "settings": {
        "auth": "noauth",
        "udp": true
      }
    },
    {
      "tag": "http-in",
      "listen": "0.0.0.0",
      "port": 1081,
      "protocol": "http"
    }
  ],
  "outbounds": [
    {
      "protocol": "freedom",
      "tag": "direct"
    }
  ]
}
JSON

if [ -f /etc/config/xray ]; then
	uci -q set xray.enabled.enabled='1'
	uci -q delete xray.config.conffiles || true
	uci -q add_list xray.config.conffiles='/etc/xray/config.json'
	uci -q commit xray
fi

/etc/init.d/xray enable
/etc/init.d/xray restart

for _i in $(seq 1 10); do
	netstat -tln 2>/dev/null | grep -q ":1080" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Xray-core Proxy ===
SOCKS5 : socks5://<container-ip>:1080
HTTP   : http://<container-ip>:1081
Config : /etc/xray/config.json (add VLESS/REALITY/VMess inbounds/outbounds)
INFO
cat /root/PA200_APP_INFO.txt
