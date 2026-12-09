#!/bin/sh
# PA-200 Community Script: ZeroTier One L2 Mesh / SD-WAN VPN
set -eu
opkg update
opkg install zerotier ca-bundle || {
	sleep 3
	opkg update
	opkg install zerotier ca-bundle
}

if [ -f /etc/config/zerotier ]; then
	uci -q set zerotier.global.enabled='1'
	uci -q set zerotier.global.port='9993'
	# Remove upstream sample public 'earth' network so user only joins intended networks
	uci -q delete zerotier.earth || true
	uci -q commit zerotier
fi

/etc/init.d/zerotier enable
/etc/init.d/zerotier restart

for _i in $(seq 1 15); do
	pidof zerotier-one >/dev/null 2>&1 && [ -f /var/lib/zerotier-one/identity.public ] && break
	sleep 1
done

NODE_ID="$(cut -d: -f1 /var/lib/zerotier-one/identity.public 2>/dev/null || echo pending)"

cat > /root/PA200_APP_INFO.txt <<INFO
=== ZeroTier One Mesh Node ===
Node ID  : ${NODE_ID}
CLI Info : zerotier-cli info
Join Net : zerotier-cli join <16-HEX-NETWORK-ID>
UCI Join : uci add zerotier network && uci set zerotier.@network[-1].id='<NET_ID>' && uci commit zerotier
Device   : /dev/net/tun pass-through enabled automatically
INFO
cat /root/PA200_APP_INFO.txt
