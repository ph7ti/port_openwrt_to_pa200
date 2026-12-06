#!/bin/sh
# SPDX-License-Identifier: MIT
#
# Palo Alto PA-200 — Dedicated MGT Port (mgmt0) Provisioning Script
#
# Configures the front-panel MGT port (mgmt0, Broadcom BCM5241) as an isolated
# out-of-band management interface receiving a LAN IP (DHCP or static) with
# Web (HTTP/HTTPS LuCI) and SSH access — without interfering with WAN (lan0)
# default routing or causing DHCP conflicts with br-lan (192.168.1.1/24).
#
# Usage (run directly on the PA-200, or pipe over SSH from your PC):
#   ssh root@192.168.1.1 'sh -s' < scripts/configure_pa200_mgmt.sh
#   ssh root@192.168.1.1 'sh -s -- --static 192.168.0.130/24' < scripts/configure_pa200_mgmt.sh
#   ssh root@192.168.1.1 'sh -s -- --revert' < scripts/configure_pa200_mgmt.sh

set -eu

MODE="dhcp"
STATIC_IP=""
STATIC_MASK="255.255.255.0"
STATIC_GW=""
RT_TABLE="200"
METRIC="20"

usage() {
	cat <<'EOF'
Usage: configure_pa200_mgmt.sh [OPTIONS]

Options:
  --dhcp                       Configure mgmt0 as DHCP client (default)
  --static IP[/CIDR]           Configure mgmt0 with a static IPv4 (e.g. 192.168.0.130/24)
  --netmask MASK               Netmask for --static if CIDR is omitted (default: 255.255.255.0)
  --gateway IP                 Optional gateway inside isolated routing table 200
  --table NUM                  Isolated IPv4 routing table ID (default: 200)
  --revert                     Restore mgmt0 back into br-lan and remove mgmt interface/zone
  -h, --help                   Show this help
EOF
}

cidr_to_mask() {
	case "$1" in
		8)  echo "255.0.0.0" ;;
		16) echo "255.255.0.0" ;;
		24) echo "255.255.255.0" ;;
		25) echo "255.255.255.128" ;;
		26) echo "255.255.255.192" ;;
		27) echo "255.255.255.224" ;;
		28) echo "255.255.255.240" ;;
		29) echo "255.255.255.248" ;;
		30) echo "255.255.255.252" ;;
		*)  echo "" ;;
	esac
}

while [ $# -gt 0 ]; do
	case "$1" in
		--dhcp)
			MODE="dhcp"
			shift
			;;
		--static)
			MODE="static"
			[ $# -ge 2 ] || { echo "ERROR: --static requires an IP address." >&2; exit 1; }
			case "$2" in
				*/*)
					STATIC_IP="${2%/*}"
					CIDR="${2#*/}"
					STATIC_MASK="$(cidr_to_mask "$CIDR")"
					[ -n "$STATIC_MASK" ] || { echo "ERROR: Unsupported CIDR /$CIDR — pass --netmask explicitly." >&2; exit 1; }
					;;
				*)
					STATIC_IP="$2"
					;;
			esac
			shift 2
			;;
		--netmask)
			[ $# -ge 2 ] || { echo "ERROR: --netmask requires a value." >&2; exit 1; }
			STATIC_MASK="$2"
			shift 2
			;;
		--gateway)
			[ $# -ge 2 ] || { echo "ERROR: --gateway requires an IP." >&2; exit 1; }
			STATIC_GW="$2"
			shift 2
			;;
		--table)
			[ $# -ge 2 ] || { echo "ERROR: --table requires a table number." >&2; exit 1; }
			RT_TABLE="$2"
			shift 2
			;;
		--revert)
			MODE="revert"
			shift
			;;
		-h|--help)
			usage
			exit 0
			;;
		*)
			echo "ERROR: Unknown argument: $1" >&2
			usage >&2
			exit 1
			;;
	esac
done

command -v uci >/dev/null 2>&1 || {
	echo "ERROR: This script must be run on OpenWrt (PA-200). Pipe it over SSH:" >&2
	echo "  ssh root@192.168.1.1 'sh -s' < scripts/configure_pa200_mgmt.sh" >&2
	exit 1
}

# Find the UCI device section for br-lan
BR_DEV=""
for sec in $(uci show network 2>/dev/null | awk -F. '/\.name='\''br-lan'\''$/ {print $2}'); do
	BR_DEV="$sec"
	break
done

remove_mgmt_fw_zones() {
	for z in $(uci show firewall 2>/dev/null | awk -F. '/\.name='\''mgmt'\''$/ {print $2}'); do
		uci -q delete "firewall.${z}" || true
	done
}

if [ "$MODE" = "revert" ]; then
	echo "[PA-200 MGT] Reverting mgmt0 back to br-lan..."
	uci -q delete network.mgmt || true
	if [ -n "$BR_DEV" ]; then
		if ! uci -q get "network.${BR_DEV}.ports" | grep -qw "mgmt0"; then
			uci add_list "network.${BR_DEV}.ports=mgmt0"
		fi
	fi
	uci commit network
	remove_mgmt_fw_zones
	uci commit firewall
	/etc/init.d/network reload
	sleep 2
	/etc/init.d/firewall reload
	echo "[PA-200 MGT] Done. mgmt0 is back in br-lan (192.168.1.1/24)."
	exit 0
fi

echo "[PA-200 MGT] Configuring dedicated MGT port (mgmt0) in mode=${MODE}..."

# 1. Detach mgmt0 from br-lan (keeps lan1/lan2/lan3 on 192.168.1.1/24)
if [ -n "$BR_DEV" ]; then
	uci -q del_list "network.${BR_DEV}.ports=mgmt0" || true
fi

# 2. Configure dedicated 'mgmt' interface with isolated routing table (no asymmetric routing with lan0)
uci -q delete network.mgmt || true
uci set network.mgmt=interface
uci set network.mgmt.device="mgmt0"
uci set network.mgmt.defaultroute="0"
uci set network.mgmt.peerdns="0"
uci set network.mgmt.metric="${METRIC}"
uci set network.mgmt.ip4table="${RT_TABLE}"

if [ "$MODE" = "dhcp" ]; then
	uci set network.mgmt.proto="dhcp"
else
	uci set network.mgmt.proto="static"
	uci set network.mgmt.ipaddr="${STATIC_IP}"
	uci set network.mgmt.netmask="${STATIC_MASK}"
	[ -n "$STATIC_GW" ] && uci set network.mgmt.gateway="${STATIC_GW}"
fi
uci commit network

# 3. Create dedicated firewall zone 'mgmt' (allows Web HTTP/HTTPS + SSH + Ping; isolates forwarding)
remove_mgmt_fw_zones
ZONE=$(uci add firewall zone)
uci set "firewall.${ZONE}.name=mgmt"
uci add_list "firewall.${ZONE}.network=mgmt"
uci set "firewall.${ZONE}.input=ACCEPT"
uci set "firewall.${ZONE}.output=ACCEPT"
uci set "firewall.${ZONE}.forward=REJECT"
uci commit firewall

# 4. Reload network and firewall
/etc/init.d/network reload
sleep 2
/etc/init.d/firewall reload
sleep 1

# 5. Summary
MGMT_MAC=$(cat /sys/class/net/mgmt0/address 2>/dev/null || echo "unknown")
MGMT_IP=$(ip -4 -o addr show dev mgmt0 2>/dev/null | awk '{print $4}' | head -n 1 || true)
echo "================================================================"
echo "  PA-200 MGT Port (mgmt0) Provisioned Successfully"
echo "================================================================"
echo "  Mode          : ${MODE}"
echo "  MAC Address   : ${MGMT_MAC}"
echo "  Current IPv4  : ${MGMT_IP:-waiting for link/DHCP}"
echo "  Routing Table : ${RT_TABLE} (isolated from WAN lan0)"
echo "  Firewall Zone : mgmt (input=ACCEPT, output=ACCEPT, forward=REJECT)"
echo "  Access URLs   : https://${MGMT_IP%/*}  |  ssh root@${MGMT_IP%/*}"
echo "================================================================"
