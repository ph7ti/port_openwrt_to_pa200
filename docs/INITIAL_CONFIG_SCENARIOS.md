# Initial Configuration Scenarios — Palo Alto PA-200 (OpenWrt 24.10)

> **Languages / Idiomas:** **English** | [Português](pt/INITIAL_CONFIG_SCENARIOS.md) | [Español](es/INITIAL_CONFIG_SCENARIOS.md)
>
> [Back to README](../README.md) | [User Guide (English)](en/GUIDE.md) | [Guia de Uso (Português)](pt/GUIA.md)

This guide provides **7 ready-to-use initial configuration scenarios** via CLI (`uci`) for fresh OpenWrt installations on the **Palo Alto Networks PA-200**, covering everything from a home/office router with or without Wi-Fi up to **WAN Redundancy (`mwan3`)** and **High Availability (`Keepalived` / VRRP)** across two PA-200 units.

---

## PA-200 Physical Port Mapping

| Front-Panel Port | Linux Interface (OpenWrt) | Chip / Speed |
| :--- | :--- | :--- |
| **MGT** | `mgmt0` | Broadcom BCM5241 (10/100 Mbps) |
| **Port 1** | `lan0` | Marvell 88E1240 (10/100/1000 Mbps) |
| **Port 2** | `lan1` | Marvell 88E1240 (10/100/1000 Mbps) |
| **Port 3** | `lan2` | Marvell 88E1240 (10/100/1000 Mbps) |
| **Port 4** | `lan3` | Marvell 88E1240 (10/100/1000 Mbps) |
| **Internal Mini-PCIe** | `radio0` (optional Wi-Fi) | Internal `PCIe Port 0` slot (`ath9k` / `ath10k` / `mt76x2` / `iwlwifi`) |

---

## Scenarios Overview

| # | Scenario | WAN | HA | LAN (`192.168.10.0/24`) | Wi-Fi | Recommended Profile |
| :-: | :--- | :--- | :--- | :--- | :-: | :--- |
| **1** | Standard Router with Wi-Fi (Static WAN IP) | `lan0` (Static) | — | `lan1`, `lan2`, `lan3`, `mgmt0`, `radio0` | Yes | `home` / `homelab` |
| **2** | Standard Router with Wi-Fi (Dynamic DHCP WAN) | `lan0` (DHCP) | — | `lan1`, `lan2`, `lan3`, `mgmt0`, `radio0` | Yes | `home` / `homelab` |
| **3** | Standard Router without Wi-Fi (Static WAN IP) | `lan0` (Static) | — | `lan1`, `lan2`, `lan3`, `mgmt0` | No | `home` / `homelab` |
| **4** | Standard Router without Wi-Fi (Dynamic DHCP WAN) | `lan0` (DHCP) | — | `lan1`, `lan2`, `lan3`, `mgmt0` | No | `home` / `homelab` |
| **5** | High Availability Router (2× PA-200 HA / VRRP) | `lan0` (Static + VIP)* | `mgmt0` (MGT) | `lan1`, `lan2`, `lan3` (VIP `.1`) | No | `corporate-edge` |
| **6** | WAN Redundancy Router (Multi-WAN `mwan3`) | `lan0` + `lan1` (Static or DHCP) | — | `lan2`, `lan3`, `mgmt0` | No | `corporate-smb` |
| **7** | HA + WAN Redundancy Router (`Keepalived` + `mwan3`) | `lan0` + `lan1` (Static + VIPs)* | `mgmt0` (MGT) | `lan2`, `lan3` (VIP `.1`) | No | `corporate-edge` |

> **Important Technical Notes:**
> - **Web Access on Port 80 (`br-lan`):** All scenarios allow LuCI access **only from `br-lan`** (HTTP port `80` and HTTPS port `443`) and **block inbound WAN access**. Setting `uhttpd.main.redirect_https='0'` ensures `http://192.168.10.1` responds directly on port `80` without forcing a redirect to `443`.
> - **LAN Subnet Change (`192.168.1.1` → `192.168.10.1`):** When running over SSH, your session will disconnect as the network restarts. Reconnect via **`http://192.168.10.1`** or **`ssh root@192.168.10.1`** (or apply via the `9600 8-N-1` serial console).
> - **Wi-Fi (Scenarios 1 & 2):** The PA-200 does not ship with a stock Wi-Fi card; a compatible Mini-PCIe card must be installed internally. Intel cards (`iwlwifi`, e.g., Centrino 6205) operate as an Access Point on **2.4 GHz** (`band='2g'`). **Change the default password `ph7ti@change-me` immediately after initial setup.**
> - **HA / VRRP (Scenarios 5 & 7):** For High Availability, a **Static WAN IP** (such as a `/29` block or dedicated edge subnet with a shared VRRP VIP) is required for seamless failover — raw residential ISP DHCP cannot share a single lease across two firewalls. On the `192.168.10.0/24` LAN, each node uses its own physical IP (`.2` Primary, `.3` Secondary), shares **VIP `.1`** as the gateway, and runs **split-scope DHCP** to prevent IP collisions.

---

## Scenario 1: Standard Router with Wi-Fi — Static WAN IP

- **WAN:** `lan0` (Static IP, Web UI blocked)
- **LAN (`br-lan`):** `lan1`, `lan2`, `lan3`, `mgmt0` + Wi-Fi (`PA-200`) — `192.168.10.1/24` (DHCP Server + WAN gateway + HTTP port 80)

> Adjust the 4 WAN variables at the top before pasting into the terminal:

```sh
# === SET YOUR STATIC WAN PARAMETERS ===
WAN_IP="203.0.113.10"
WAN_MASK="255.255.255.248"
WAN_GW="203.0.113.9"
WAN_DNS="1.1.1.1 8.8.8.8"

# 1) Bridge br-lan: lan1, lan2, lan3, mgmt0
BR_IDX="$(uci show network | sed -n "s/^network\.\(@device\[[0-9]*\]\)\.name='br-lan'$/\1/p" | head -n 1)"
[ -n "$BR_IDX" ] || { uci add network device >/dev/null; BR_IDX="@device[-1]"; uci set network.${BR_IDX}.name='br-lan'; uci set network.${BR_IDX}.type='bridge'; }
uci -q delete network.${BR_IDX}.ports
for p in lan1 lan2 lan3 mgmt0; do uci add_list network.${BR_IDX}.ports="$p"; done
uci -q delete network.mgmt
uci -q delete network.wan2
uci -q delete network.ha

# 2) LAN Interface (192.168.10.0/24)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr='192.168.10.1'
uci set network.lan.netmask='255.255.255.0'

# 3) WAN Interface (lan0 - Static IP)
uci set network.wan=interface
uci set network.wan.device='lan0'
uci set network.wan.proto='static'
uci set network.wan.ipaddr="$WAN_IP"
uci set network.wan.netmask="$WAN_MASK"
uci set network.wan.gateway="$WAN_GW"
uci -q delete network.wan.dns
for d in $WAN_DNS; do uci add_list network.wan.dns="$d"; done

# 4) LAN DHCP Server (192.168.10.100 - 192.168.10.249)
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start='100'
uci set dhcp.lan.limit='150'
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option

# 5) Wi-Fi on br-lan (SSID: PA-200 — auto-detects Dual-Band / 5 GHz AP capability vs 2.4 GHz fallback)
if [ -f /etc/modules.d/iwlwifi ]; then
  printf 'iwlwifi bt_coex_active=0 swcrypto=1\niwldvm\niwlmvm\n' > /etc/modules.d/iwlwifi
fi
[ -f /etc/config/wireless ] || wifi config

IS_IWL=0
lsmod | grep -q '^iwldvm' && IS_IWL=1

configure_radio() {
  local rad="$1" band="$2" chan="$3" ht="$4"
  uci set wireless.${rad}.disabled='0'
  uci set wireless.${rad}.band="$band"
  uci set wireless.${rad}.channel="$chan"
  uci set wireless.${rad}.htmode="$ht"
  uci set wireless.${rad}.country='US'
  [ "$IS_IWL" = "1" ] && uci set wireless.${rad}.legacy_rates='1'

  local iface="default_${rad}"
  uci set wireless.${iface}=wifi-iface
  uci set wireless.${iface}.device="$rad"
  uci set wireless.${iface}.network='lan'
  uci set wireless.${iface}.mode='ap'
  uci set wireless.${iface}.ssid='PA-200'
  uci set wireless.${iface}.encryption='psk2'
  uci set wireless.${iface}.key='ph7ti@change-me'
  uci set wireless.${iface}.isolate='0'
  uci set wireless.${iface}.wpa_disable_eapol_key_retries='0'
  uci set wireless.${iface}.ieee80211r='1'
  uci set wireless.${iface}.mobility_domain='pa20'
  uci set wireless.${iface}.ft_over_ds='0'
  uci set wireless.${iface}.ft_psk_generate_local='1'
  uci set wireless.${iface}.disabled='0'
}

for rad in $(uci show wireless | sed -n 's/^wireless\.\(radio[0-9]*\)=wifi-device$/\1/p'); do
  phy="phy${rad#radio}"
  # Pick first 5 GHz channel that allows AP mode (not 'no IR', not 'disabled')
  ch5="$(iw "$phy" info 2>/dev/null | awk '/\* 5[0-9]{3}(\.[0-9]+)? MHz \[[0-9]+\]/ && !/no IR/ && !/disabled/ { match($0, /\[[0-9]+\]/); print substr($0, RSTART+1, RLENGTH-2); exit }')"
  ch2="$(iw "$phy" info 2>/dev/null | awk '/\* 24[0-9]{2}(\.[0-9]+)? MHz \[[0-9]+\]/ && !/no IR/ && !/disabled/ { match($0, /\[[0-9]+\]/); print substr($0, RSTART+1, RLENGTH-2); exit }')"
  if [ -n "$ch5" ]; then
    # Prioritize 5 GHz (uses VHT80 if supported, else HT40)
    ht5="HT40"
    iw "$phy" info 2>/dev/null | grep -q "VHT Capabilities" && ht5="VHT80"
    configure_radio "$rad" "5g" "$ch5" "$ht5"
  elif [ -n "$ch2" ]; then
    # Fallback to 2.4 GHz (NOHT for Intel iwlwifi AP stability, HT20 for Atheros/MediaTek)
    ht2="HT20"
    [ "$IS_IWL" = "1" ] && ht2="NOHT"
    configure_radio "$rad" "2g" "6" "$ht2"
  fi
done

# 6) Firewall: LAN -> WAN NAT, block inbound WAN access
LAN_Z="$(uci show firewall | sed -n "s/^firewall\.\(@zone\[[0-9]*\]\)\.name='lan'$/\1/p" | head -n 1)"
WAN_Z="$(uci show firewall | sed -n "s/^firewall\.\(@zone\[[0-9]*\]\)\.name='wan'$/\1/p" | head -n 1)"
uci set firewall.${LAN_Z}.input='ACCEPT'
uci set firewall.${LAN_Z}.output='ACCEPT'
uci set firewall.${LAN_Z}.forward='ACCEPT'
uci -q delete firewall.${WAN_Z}.network
uci add_list firewall.${WAN_Z}.network='wan'
uci add_list firewall.${WAN_Z}.network='wan6'
uci set firewall.${WAN_Z}.input='REJECT'
uci set firewall.${WAN_Z}.masq='1'
uci set firewall.${WAN_Z}.mtu_fix='1'
uci set firewall.lan_to_wan=forwarding
uci set firewall.lan_to_wan.src='lan'
uci set firewall.lan_to_wan.dest='wan'
uci -q delete firewall.allow_wan_http
uci set uhttpd.main.redirect_https='0'

# Allow SSH (port 22) on br-lan only (lan interface)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 7) Save and apply
uci commit network && uci commit dhcp && uci commit wireless && uci commit firewall && uci commit uhttpd && uci commit dropbear
/etc/init.d/network restart
/etc/init.d/dnsmasq restart
/etc/init.d/firewall restart
/etc/init.d/uhttpd restart
/etc/init.d/dropbear enable
/etc/init.d/dropbear restart
wifi reload
```

---

## Scenario 2: Standard Router with Wi-Fi — Dynamic (DHCP) WAN IP

- **WAN:** `lan0` (DHCP, Web UI blocked)
- **LAN (`br-lan`):** `lan1`, `lan2`, `lan3`, `mgmt0` + Wi-Fi (`PA-200`) — `192.168.10.1/24` (DHCP Server + WAN gateway + HTTP port 80)

```sh
# 1) Bridge br-lan: lan1, lan2, lan3, mgmt0
BR_IDX="$(uci show network | sed -n "s/^network\.\(@device\[[0-9]*\]\)\.name='br-lan'$/\1/p" | head -n 1)"
[ -n "$BR_IDX" ] || { uci add network device >/dev/null; BR_IDX="@device[-1]"; uci set network.${BR_IDX}.name='br-lan'; uci set network.${BR_IDX}.type='bridge'; }
uci -q delete network.${BR_IDX}.ports
for p in lan1 lan2 lan3 mgmt0; do uci add_list network.${BR_IDX}.ports="$p"; done
uci -q delete network.mgmt
uci -q delete network.wan2
uci -q delete network.ha

# 2) LAN Interface (192.168.10.0/24)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr='192.168.10.1'
uci set network.lan.netmask='255.255.255.0'

# 3) WAN Interface (lan0 - DHCP)
uci -q delete network.wan
uci set network.wan=interface
uci set network.wan.device='lan0'
uci set network.wan.proto='dhcp'

# 4) LAN DHCP Server (192.168.10.100 - 192.168.10.249)
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start='100'
uci set dhcp.lan.limit='150'
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option

# 5) Wi-Fi on br-lan (SSID: PA-200 — auto-detects Dual-Band / 5 GHz AP capability vs 2.4 GHz fallback)
if [ -f /etc/modules.d/iwlwifi ]; then
  printf 'iwlwifi bt_coex_active=0 swcrypto=1\niwldvm\niwlmvm\n' > /etc/modules.d/iwlwifi
fi
[ -f /etc/config/wireless ] || wifi config

IS_IWL=0
lsmod | grep -q '^iwldvm' && IS_IWL=1

configure_radio() {
  local rad="$1" band="$2" chan="$3" ht="$4"
  uci set wireless.${rad}.disabled='0'
  uci set wireless.${rad}.band="$band"
  uci set wireless.${rad}.channel="$chan"
  uci set wireless.${rad}.htmode="$ht"
  uci set wireless.${rad}.country='US'
  [ "$IS_IWL" = "1" ] && uci set wireless.${rad}.legacy_rates='1'

  local iface="default_${rad}"
  uci set wireless.${iface}=wifi-iface
  uci set wireless.${iface}.device="$rad"
  uci set wireless.${iface}.network='lan'
  uci set wireless.${iface}.mode='ap'
  uci set wireless.${iface}.ssid='PA-200'
  uci set wireless.${iface}.encryption='psk2'
  uci set wireless.${iface}.key='ph7ti@change-me'
  uci set wireless.${iface}.isolate='0'
  uci set wireless.${iface}.wpa_disable_eapol_key_retries='0'
  uci set wireless.${iface}.ieee80211r='1'
  uci set wireless.${iface}.mobility_domain='pa20'
  uci set wireless.${iface}.ft_over_ds='0'
  uci set wireless.${iface}.ft_psk_generate_local='1'
  uci set wireless.${iface}.disabled='0'
}

for rad in $(uci show wireless | sed -n 's/^wireless\.\(radio[0-9]*\)=wifi-device$/\1/p'); do
  phy="phy${rad#radio}"
  # Pick first 5 GHz channel that allows AP mode (not 'no IR', not 'disabled')
  ch5="$(iw "$phy" info 2>/dev/null | awk '/\* 5[0-9]{3}(\.[0-9]+)? MHz \[[0-9]+\]/ && !/no IR/ && !/disabled/ { match($0, /\[[0-9]+\]/); print substr($0, RSTART+1, RLENGTH-2); exit }')"
  ch2="$(iw "$phy" info 2>/dev/null | awk '/\* 24[0-9]{2}(\.[0-9]+)? MHz \[[0-9]+\]/ && !/no IR/ && !/disabled/ { match($0, /\[[0-9]+\]/); print substr($0, RSTART+1, RLENGTH-2); exit }')"
  if [ -n "$ch5" ]; then
    # Prioritize 5 GHz (uses VHT80 if supported, else HT40)
    ht5="HT40"
    iw "$phy" info 2>/dev/null | grep -q "VHT Capabilities" && ht5="VHT80"
    configure_radio "$rad" "5g" "$ch5" "$ht5"
  elif [ -n "$ch2" ]; then
    # Fallback to 2.4 GHz (NOHT for Intel iwlwifi AP stability, HT20 for Atheros/MediaTek)
    ht2="HT20"
    [ "$IS_IWL" = "1" ] && ht2="NOHT"
    configure_radio "$rad" "2g" "6" "$ht2"
  fi
done

# 6) Firewall: LAN -> WAN NAT, block inbound WAN access
LAN_Z="$(uci show firewall | sed -n "s/^firewall\.\(@zone\[[0-9]*\]\)\.name='lan'$/\1/p" | head -n 1)"
WAN_Z="$(uci show firewall | sed -n "s/^firewall\.\(@zone\[[0-9]*\]\)\.name='wan'$/\1/p" | head -n 1)"
uci set firewall.${LAN_Z}.input='ACCEPT'
uci set firewall.${LAN_Z}.output='ACCEPT'
uci set firewall.${LAN_Z}.forward='ACCEPT'
uci -q delete firewall.${WAN_Z}.network
uci add_list firewall.${WAN_Z}.network='wan'
uci add_list firewall.${WAN_Z}.network='wan6'
uci set firewall.${WAN_Z}.input='REJECT'
uci set firewall.${WAN_Z}.masq='1'
uci set firewall.${WAN_Z}.mtu_fix='1'
uci set firewall.lan_to_wan=forwarding
uci set firewall.lan_to_wan.src='lan'
uci set firewall.lan_to_wan.dest='wan'
uci -q delete firewall.allow_wan_http
uci set uhttpd.main.redirect_https='0'

# Allow SSH (port 22) on br-lan only (lan interface)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 7) Save and apply
uci commit network && uci commit dhcp && uci commit wireless && uci commit firewall && uci commit uhttpd && uci commit dropbear
/etc/init.d/network restart
/etc/init.d/dnsmasq restart
/etc/init.d/firewall restart
/etc/init.d/uhttpd restart
/etc/init.d/dropbear enable
/etc/init.d/dropbear restart
wifi reload
```

---

## Scenario 3: Standard Router without Wi-Fi — Static WAN IP

- **WAN:** `lan0` (Static IP, Web UI blocked)
- **LAN (`br-lan`):** `lan1`, `lan2`, `lan3`, `mgmt0` — `192.168.10.1/24` (DHCP Server + WAN gateway + HTTP port 80)
- **Wi-Fi:** disabled (if a card is installed)

```sh
# === SET YOUR STATIC WAN PARAMETERS ===
WAN_IP="203.0.113.10"
WAN_MASK="255.255.255.248"
WAN_GW="203.0.113.9"
WAN_DNS="1.1.1.1 8.8.8.8"

# 1) Bridge br-lan: lan1, lan2, lan3, mgmt0
BR_IDX="$(uci show network | sed -n "s/^network\.\(@device\[[0-9]*\]\)\.name='br-lan'$/\1/p" | head -n 1)"
[ -n "$BR_IDX" ] || { uci add network device >/dev/null; BR_IDX="@device[-1]"; uci set network.${BR_IDX}.name='br-lan'; uci set network.${BR_IDX}.type='bridge'; }
uci -q delete network.${BR_IDX}.ports
for p in lan1 lan2 lan3 mgmt0; do uci add_list network.${BR_IDX}.ports="$p"; done
uci -q delete network.mgmt
uci -q delete network.wan2
uci -q delete network.ha

# 2) LAN Interface (192.168.10.0/24)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr='192.168.10.1'
uci set network.lan.netmask='255.255.255.0'

# 3) WAN Interface (lan0 - Static IP)
uci set network.wan=interface
uci set network.wan.device='lan0'
uci set network.wan.proto='static'
uci set network.wan.ipaddr="$WAN_IP"
uci set network.wan.netmask="$WAN_MASK"
uci set network.wan.gateway="$WAN_GW"
uci -q delete network.wan.dns
for d in $WAN_DNS; do uci add_list network.wan.dns="$d"; done

# 4) LAN DHCP Server (192.168.10.100 - 192.168.10.249)
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start='100'
uci set dhcp.lan.limit='150'
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option

# 5) Disable Wi-Fi (if installed)
if uci -q get wireless.radio0 >/dev/null; then
  uci set wireless.radio0.disabled='1'
  uci commit wireless
fi

# 6) Firewall: LAN -> WAN NAT, block inbound WAN access
LAN_Z="$(uci show firewall | sed -n "s/^firewall\.\(@zone\[[0-9]*\]\)\.name='lan'$/\1/p" | head -n 1)"
WAN_Z="$(uci show firewall | sed -n "s/^firewall\.\(@zone\[[0-9]*\]\)\.name='wan'$/\1/p" | head -n 1)"
uci set firewall.${LAN_Z}.input='ACCEPT'
uci set firewall.${LAN_Z}.output='ACCEPT'
uci set firewall.${LAN_Z}.forward='ACCEPT'
uci -q delete firewall.${WAN_Z}.network
uci add_list firewall.${WAN_Z}.network='wan'
uci add_list firewall.${WAN_Z}.network='wan6'
uci set firewall.${WAN_Z}.input='REJECT'
uci set firewall.${WAN_Z}.masq='1'
uci set firewall.${WAN_Z}.mtu_fix='1'
uci set firewall.lan_to_wan=forwarding
uci set firewall.lan_to_wan.src='lan'
uci set firewall.lan_to_wan.dest='wan'
uci -q delete firewall.allow_wan_http
uci set uhttpd.main.redirect_https='0'

# Allow SSH (port 22) on br-lan only (lan interface)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 7) Save and apply
uci commit network && uci commit dhcp && uci commit firewall && uci commit uhttpd && uci commit dropbear
/etc/init.d/network restart
/etc/init.d/dnsmasq restart
/etc/init.d/firewall restart
/etc/init.d/uhttpd restart
/etc/init.d/dropbear enable
/etc/init.d/dropbear restart
```

---

## Scenario 4: Standard Router without Wi-Fi — Dynamic (DHCP) WAN IP

- **WAN:** `lan0` (DHCP, Web UI blocked)
- **LAN (`br-lan`):** `lan1`, `lan2`, `lan3`, `mgmt0` — `192.168.10.1/24` (DHCP Server + WAN gateway + HTTP port 80)
- **Wi-Fi:** disabled

```sh
# 1) Bridge br-lan: lan1, lan2, lan3, mgmt0
BR_IDX="$(uci show network | sed -n "s/^network\.\(@device\[[0-9]*\]\)\.name='br-lan'$/\1/p" | head -n 1)"
[ -n "$BR_IDX" ] || { uci add network device >/dev/null; BR_IDX="@device[-1]"; uci set network.${BR_IDX}.name='br-lan'; uci set network.${BR_IDX}.type='bridge'; }
uci -q delete network.${BR_IDX}.ports
for p in lan1 lan2 lan3 mgmt0; do uci add_list network.${BR_IDX}.ports="$p"; done
uci -q delete network.mgmt
uci -q delete network.wan2
uci -q delete network.ha

# 2) LAN Interface (192.168.10.0/24)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr='192.168.10.1'
uci set network.lan.netmask='255.255.255.0'

# 3) WAN Interface (lan0 - DHCP)
uci -q delete network.wan
uci set network.wan=interface
uci set network.wan.device='lan0'
uci set network.wan.proto='dhcp'

# 4) LAN DHCP Server (192.168.10.100 - 192.168.10.249)
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start='100'
uci set dhcp.lan.limit='150'
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option

# 5) Disable Wi-Fi (if installed)
if uci -q get wireless.radio0 >/dev/null; then
  uci set wireless.radio0.disabled='1'
  uci commit wireless
fi

# 6) Firewall: LAN -> WAN NAT, block inbound WAN access
LAN_Z="$(uci show firewall | sed -n "s/^firewall\.\(@zone\[[0-9]*\]\)\.name='lan'$/\1/p" | head -n 1)"
WAN_Z="$(uci show firewall | sed -n "s/^firewall\.\(@zone\[[0-9]*\]\)\.name='wan'$/\1/p" | head -n 1)"
uci set firewall.${LAN_Z}.input='ACCEPT'
uci set firewall.${LAN_Z}.output='ACCEPT'
uci set firewall.${LAN_Z}.forward='ACCEPT'
uci -q delete firewall.${WAN_Z}.network
uci add_list firewall.${WAN_Z}.network='wan'
uci add_list firewall.${WAN_Z}.network='wan6'
uci set firewall.${WAN_Z}.input='REJECT'
uci set firewall.${WAN_Z}.masq='1'
uci set firewall.${WAN_Z}.mtu_fix='1'
uci set firewall.lan_to_wan=forwarding
uci set firewall.lan_to_wan.src='lan'
uci set firewall.lan_to_wan.dest='wan'
uci -q delete firewall.allow_wan_http
uci set uhttpd.main.redirect_https='0'

# Allow SSH (port 22) on br-lan only (lan interface)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 7) Save and apply
uci commit network && uci commit dhcp && uci commit firewall && uci commit uhttpd && uci commit dropbear
/etc/init.d/network restart
/etc/init.d/dnsmasq restart
/etc/init.d/firewall restart
/etc/init.d/uhttpd restart
/etc/init.d/dropbear enable
/etc/init.d/dropbear restart
```

---

## Scenario 5: High Availability Router (2× PA-200 HA / VRRP) — Static WAN IP

> **Static vs. Dynamic WAN Note:** For 2-node HA with `Keepalived`/VRRP, a **Static WAN IP** (e.g. a `/29` subnet with a shared VRRP VIP) is recommended for clean failover. On the LAN, both nodes share **VIP `192.168.10.1`** as the gateway and run **split-scope DHCP** (Primary `.100–.169`, Secondary `.170–.239`).

- **WAN:** `lan0` (Static per-node IP + VRRP VIP `203.0.113.10/29`, Web UI blocked)
- **Dedicated HA Link:** `mgmt0` (**MGT** port, 100 Mbps — ideal for ~2 Kbps VRRP heartbeats, freeing all Gigabit ports for production: `10.255.255.1/30` ↔ `10.255.255.2/30`)
- **LAN (`br-lan`):** `lan1`, `lan2`, `lan3` (3× Gigabit ports) — VIP `192.168.10.1/24` (physical IP `.2` on Primary, `.3` on Secondary)

> Set `NODE_ROLE="MASTER"` on the **Primary PA-200** and `NODE_ROLE="BACKUP"` on the **Secondary PA-200**:

```sh
# === SELECT THIS NODE'S ROLE: "MASTER" (Primary) or "BACKUP" (Secondary) ===
NODE_ROLE="MASTER"

# === SET YOUR STATIC WAN PARAMETERS (example /29 block) ===
WAN_VIP="203.0.113.10/29"
WAN_MASK="255.255.255.248"
WAN_GW="203.0.113.9"
WAN_DNS="1.1.1.1 8.8.8.8"
VRRP_PASS="pa200ha1"

if [ "$NODE_ROLE" = "MASTER" ]; then
  WAN_IP="203.0.113.11"
  LAN_IP="192.168.10.2"
  HA_IP="10.255.255.1"
  HA_PEER="10.255.255.2"
  VRRP_PRIO="150"
  DHCP_START="100"
  DHCP_LIMIT="70"
else
  WAN_IP="203.0.113.12"
  LAN_IP="192.168.10.3"
  HA_IP="10.255.255.2"
  HA_PEER="10.255.255.1"
  VRRP_PRIO="100"
  DHCP_START="170"
  DHCP_LIMIT="70"
fi

# 1) Bridge br-lan: lan1, lan2, lan3 (3x Gigabit ports)
BR_IDX="$(uci show network | sed -n "s/^network\.\(@device\[[0-9]*\]\)\.name='br-lan'$/\1/p" | head -n 1)"
[ -n "$BR_IDX" ] || { uci add network device >/dev/null; BR_IDX="@device[-1]"; uci set network.${BR_IDX}.name='br-lan'; uci set network.${BR_IDX}.type='bridge'; }
uci -q delete network.${BR_IDX}.ports
for p in lan1 lan2 lan3; do uci add_list network.${BR_IDX}.ports="$p"; done
uci -q delete network.mgmt
uci -q delete network.wan2

# 2) LAN Interface (physical node IP; clients use VIP 192.168.10.1 as gateway)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr="$LAN_IP"
uci set network.lan.netmask='255.255.255.0'

# 3) WAN Interface (lan0 - per-node Static IP)
uci set network.wan=interface
uci set network.wan.device='lan0'
uci set network.wan.proto='static'
uci set network.wan.ipaddr="$WAN_IP"
uci set network.wan.netmask="$WAN_MASK"
uci set network.wan.gateway="$WAN_GW"
uci -q delete network.wan.dns
for d in $WAN_DNS; do uci add_list network.wan.dns="$d"; done

# 4) Dedicated HA Link (mgmt0 / MGT port)
uci set network.ha=interface
uci set network.ha.device='mgmt0'
uci set network.ha.proto='static'
uci set network.ha.ipaddr="$HA_IP"
uci set network.ha.netmask='255.255.255.252'

# 5) Split-Scope DHCP Server advertising VIP 192.168.10.1 as Gateway & DNS
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start="$DHCP_START"
uci set dhcp.lan.limit="$DHCP_LIMIT"
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option
uci add_list dhcp.lan.dhcp_option='3,192.168.10.1'
uci add_list dhcp.lan.dhcp_option='6,192.168.10.1'

# 6) Firewall: LAN -> WAN, dedicated HA zone, and VRRP (IP proto 112)
LAN_Z="$(uci show firewall | sed -n "s/^firewall\.\(@zone\[[0-9]*\]\)\.name='lan'$/\1/p" | head -n 1)"
WAN_Z="$(uci show firewall | sed -n "s/^firewall\.\(@zone\[[0-9]*\]\)\.name='wan'$/\1/p" | head -n 1)"
uci set firewall.${LAN_Z}.input='ACCEPT'
uci set firewall.${LAN_Z}.output='ACCEPT'
uci set firewall.${LAN_Z}.forward='ACCEPT'
uci -q delete firewall.${WAN_Z}.network
uci add_list firewall.${WAN_Z}.network='wan'
uci add_list firewall.${WAN_Z}.network='wan6'
uci set firewall.${WAN_Z}.input='REJECT'
uci set firewall.${WAN_Z}.masq='1'
uci set firewall.${WAN_Z}.mtu_fix='1'
uci set firewall.lan_to_wan=forwarding
uci set firewall.lan_to_wan.src='lan'
uci set firewall.lan_to_wan.dest='wan'
uci -q delete firewall.allow_wan_http

uci set firewall.zone_ha=zone
uci set firewall.zone_ha.name='ha'
uci -q delete firewall.zone_ha.network
uci add_list firewall.zone_ha.network='ha'
uci set firewall.zone_ha.input='ACCEPT'
uci set firewall.zone_ha.output='ACCEPT'
uci set firewall.zone_ha.forward='REJECT'

uci set firewall.allow_vrrp_wan=rule
uci set firewall.allow_vrrp_wan.name='Allow-VRRP-WAN'
uci set firewall.allow_vrrp_wan.src='wan'
uci set firewall.allow_vrrp_wan.proto='112'
uci set firewall.allow_vrrp_wan.target='ACCEPT'

uci set uhttpd.main.redirect_https='0'

# Allow SSH (port 22) on br-lan only (lan interface)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 7) Keepalived (synchronized VRRP across LAN & WAN over dedicated mgmt0 MGT link)
cat > /etc/keepalived/keepalived.conf <<EOF
global_defs {
    router_id PA200_${NODE_ROLE}
}

vrrp_sync_group PA200_HA {
    group {
        VI_LAN
        VI_WAN
    }
}

vrrp_instance VI_LAN {
    state ${NODE_ROLE}
    interface br-lan
    virtual_router_id 10
    priority ${VRRP_PRIO}
    advert_int 1
    authentication {
        auth_type PASS
        auth_pass ${VRRP_PASS}
    }
    virtual_ipaddress {
        192.168.10.1/24 dev br-lan
    }
}

vrrp_instance VI_WAN {
    state ${NODE_ROLE}
    interface mgmt0
    unicast_src_ip ${HA_IP}
    unicast_peer {
        ${HA_PEER}
    }
    virtual_router_id 20
    priority ${VRRP_PRIO}
    advert_int 1
    authentication {
        auth_type PASS
        auth_pass ${VRRP_PASS}
    }
    virtual_ipaddress {
        ${WAN_VIP} dev lan0
    }
}
EOF

# 8) Save, enable Keepalived, and apply
uci commit network && uci commit dhcp && uci commit firewall && uci commit uhttpd && uci commit dropbear
/etc/init.d/keepalived enable
/etc/init.d/network restart
/etc/init.d/dnsmasq restart
/etc/init.d/firewall restart
/etc/init.d/uhttpd restart
/etc/init.d/dropbear enable
/etc/init.d/dropbear restart
/etc/init.d/keepalived restart
```

---

## Scenario 6: WAN Redundancy Router (Multi-WAN `mwan3`)

- **Primary WAN:** `lan0` (`wan`, metric `10`, Web UI blocked)
- **Secondary WAN:** `lan1` (`wan2`, metric `20`, Web UI blocked)
- **LAN (`br-lan`):** `lan2`, `lan3`, `mgmt0` — `192.168.10.1/24` (DHCP Server + Multi-WAN gateway + HTTP port 80)

> Supports both **Static IP** (`WAN_MODE="static"`) and **DHCP** (`WAN_MODE="dhcp"`). Change `WAN_MODE` on the first line as needed.

```sh
# === CHOOSE WAN MODE: "static" or "dhcp" ===
WAN_MODE="static"

# Fill only when WAN_MODE="static"
WAN1_IP="203.0.113.10"; WAN1_MASK="255.255.255.248"; WAN1_GW="203.0.113.9";  WAN1_DNS="1.1.1.1"
WAN2_IP="198.51.100.10"; WAN2_MASK="255.255.255.248"; WAN2_GW="198.51.100.9"; WAN2_DNS="8.8.8.8"

# 1) Bridge br-lan: lan2, lan3, mgmt0
BR_IDX="$(uci show network | sed -n "s/^network\.\(@device\[[0-9]*\]\)\.name='br-lan'$/\1/p" | head -n 1)"
[ -n "$BR_IDX" ] || { uci add network device >/dev/null; BR_IDX="@device[-1]"; uci set network.${BR_IDX}.name='br-lan'; uci set network.${BR_IDX}.type='bridge'; }
uci -q delete network.${BR_IDX}.ports
for p in lan2 lan3 mgmt0; do uci add_list network.${BR_IDX}.ports="$p"; done
uci -q delete network.mgmt
uci -q delete network.ha

# 2) LAN Interface (192.168.10.0/24)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr='192.168.10.1'
uci set network.lan.netmask='255.255.255.0'

# 3) WAN1 (lan0, metric 10) and WAN2 (lan1, metric 20)
uci -q delete network.wan
uci -q delete network.wan2
uci set network.wan=interface
uci set network.wan.device='lan0'
uci set network.wan.metric='10'
uci set network.wan2=interface
uci set network.wan2.device='lan1'
uci set network.wan2.metric='20'

if [ "$WAN_MODE" = "static" ]; then
  uci set network.wan.proto='static'
  uci set network.wan.ipaddr="$WAN1_IP"
  uci set network.wan.netmask="$WAN1_MASK"
  uci set network.wan.gateway="$WAN1_GW"
  uci add_list network.wan.dns="$WAN1_DNS"

  uci set network.wan2.proto='static'
  uci set network.wan2.ipaddr="$WAN2_IP"
  uci set network.wan2.netmask="$WAN2_MASK"
  uci set network.wan2.gateway="$WAN2_GW"
  uci add_list network.wan2.dns="$WAN2_DNS"
else
  uci set network.wan.proto='dhcp'
  uci set network.wan2.proto='dhcp'
fi

# 4) LAN DHCP Server (192.168.10.100 - 192.168.10.249)
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start='100'
uci set dhcp.lan.limit='150'
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option

# 5) Firewall: wan + wan2 in wan zone with NAT, inbound blocked
LAN_Z="$(uci show firewall | sed -n "s/^firewall\.\(@zone\[[0-9]*\]\)\.name='lan'$/\1/p" | head -n 1)"
WAN_Z="$(uci show firewall | sed -n "s/^firewall\.\(@zone\[[0-9]*\]\)\.name='wan'$/\1/p" | head -n 1)"
uci set firewall.${LAN_Z}.input='ACCEPT'
uci set firewall.${LAN_Z}.output='ACCEPT'
uci set firewall.${LAN_Z}.forward='ACCEPT'
uci -q delete firewall.${WAN_Z}.network
uci add_list firewall.${WAN_Z}.network='wan'
uci add_list firewall.${WAN_Z}.network='wan2'
uci add_list firewall.${WAN_Z}.network='wan6'
uci set firewall.${WAN_Z}.input='REJECT'
uci set firewall.${WAN_Z}.masq='1'
uci set firewall.${WAN_Z}.mtu_fix='1'
uci set firewall.lan_to_wan=forwarding
uci set firewall.lan_to_wan.src='lan'
uci set firewall.lan_to_wan.dest='wan'
uci -q delete firewall.allow_wan_http
uci set uhttpd.main.redirect_https='0'

# Allow SSH (port 22) on br-lan only (lan interface)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 6) Configure mwan3 (Failover: wan primary -> wan2 backup; disable conflicting pbr)
/etc/init.d/pbr stop 2>/dev/null || true
/etc/init.d/pbr disable 2>/dev/null || true

uci set mwan3.wan=interface
uci set mwan3.wan.enabled='1'
uci set mwan3.wan.family='ipv4'
uci -q delete mwan3.wan.track_ip
uci add_list mwan3.wan.track_ip='1.1.1.1'
uci add_list mwan3.wan.track_ip='8.8.8.8'

uci set mwan3.wan2=interface
uci set mwan3.wan2.enabled='1'
uci set mwan3.wan2.family='ipv4'
uci -q delete mwan3.wan2.track_ip
uci add_list mwan3.wan2.track_ip='1.1.1.1'
uci add_list mwan3.wan2.track_ip='8.8.8.8'

uci set mwan3.wan_m1_w3=member
uci set mwan3.wan_m1_w3.interface='wan'
uci set mwan3.wan_m1_w3.metric='1'
uci set mwan3.wan_m1_w3.weight='3'

uci set mwan3.wan2_m2_w3=member
uci set mwan3.wan2_m2_w3.interface='wan2'
uci set mwan3.wan2_m2_w3.metric='2'
uci set mwan3.wan2_m2_w3.weight='3'

uci set mwan3.wan_failover=policy
uci -q delete mwan3.wan_failover.use_member
uci add_list mwan3.wan_failover.use_member='wan_m1_w3'
uci add_list mwan3.wan_failover.use_member='wan2_m2_w3'
uci set mwan3.wan_failover.last_resort='default'

uci set mwan3.default_rule_v4=rule
uci set mwan3.default_rule_v4.dest_ip='0.0.0.0/0'
uci set mwan3.default_rule_v4.family='ipv4'
uci set mwan3.default_rule_v4.use_policy='wan_failover'

# 7) Save and apply
uci commit network && uci commit dhcp && uci commit firewall && uci commit mwan3 && uci commit uhttpd && uci commit dropbear
/etc/init.d/mwan3 enable
/etc/init.d/network restart
/etc/init.d/dnsmasq restart
/etc/init.d/firewall restart
/etc/init.d/uhttpd restart
/etc/init.d/dropbear enable
/etc/init.d/dropbear restart
/etc/init.d/mwan3 restart
```

> **Tip:** To switch from **Failover** to **50/50 Load Balancing**, simply change `mwan3.wan2_m2_w3.metric='1'` (or use **PA-200 Appliance → Load Balancer** in LuCI).

---

## Scenario 7: HA + WAN Redundancy Router (`Keepalived` + `mwan3`)

- **Primary WAN:** `lan0` (`wan`, metric `10`, Static per-node IP + VRRP VIP)
- **Secondary WAN:** `lan1` (`wan2`, metric `20`, Static per-node IP + VRRP VIP)
- **Dedicated HA Link:** `mgmt0` (**MGT** port, 100 Mbps — frees `lan2` & `lan3` Gigabit ports for LAN: `10.255.255.1/30` ↔ `10.255.255.2/30`)
- **LAN (`br-lan`):** `lan2`, `lan3` (2× Gigabit ports) — VIP `192.168.10.1/24` (physical IP `.2` on Primary, `.3` on Secondary, split-scope DHCP)

> Set `NODE_ROLE="MASTER"` on the **Primary PA-200** and `NODE_ROLE="BACKUP"` on the **Secondary PA-200**:

```sh
# === SELECT THIS NODE'S ROLE: "MASTER" (Primary) or "BACKUP" (Secondary) ===
NODE_ROLE="MASTER"

# === SET YOUR STATIC WAN PARAMETERS (example /29 blocks) ===
WAN1_VIP="203.0.113.10/29"; WAN1_MASK="255.255.255.248"; WAN1_GW="203.0.113.9";  WAN1_DNS="1.1.1.1"
WAN2_VIP="198.51.100.10/29"; WAN2_MASK="255.255.255.248"; WAN2_GW="198.51.100.9"; WAN2_DNS="8.8.8.8"
VRRP_PASS="pa200ha1"

if [ "$NODE_ROLE" = "MASTER" ]; then
  WAN1_IP="203.0.113.11"
  WAN2_IP="198.51.100.11"
  LAN_IP="192.168.10.2"
  HA_IP="10.255.255.1"
  HA_PEER="10.255.255.2"
  VRRP_PRIO="150"
  DHCP_START="100"
  DHCP_LIMIT="70"
else
  WAN1_IP="203.0.113.12"
  WAN2_IP="198.51.100.12"
  LAN_IP="192.168.10.3"
  HA_IP="10.255.255.2"
  HA_PEER="10.255.255.1"
  VRRP_PRIO="100"
  DHCP_START="170"
  DHCP_LIMIT="70"
fi

# 1) Bridge br-lan: lan2, lan3 (2x Gigabit ports)
BR_IDX="$(uci show network | sed -n "s/^network\.\(@device\[[0-9]*\]\)\.name='br-lan'$/\1/p" | head -n 1)"
[ -n "$BR_IDX" ] || { uci add network device >/dev/null; BR_IDX="@device[-1]"; uci set network.${BR_IDX}.name='br-lan'; uci set network.${BR_IDX}.type='bridge'; }
uci -q delete network.${BR_IDX}.ports
for p in lan2 lan3; do uci add_list network.${BR_IDX}.ports="$p"; done
uci -q delete network.mgmt

# 2) LAN Interface (physical node IP; clients use VIP 192.168.10.1)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr="$LAN_IP"
uci set network.lan.netmask='255.255.255.0'

# 3) WAN1 (lan0, metric 10) and WAN2 (lan1, metric 20)
uci -q delete network.wan
uci -q delete network.wan2
uci set network.wan=interface
uci set network.wan.device='lan0'
uci set network.wan.proto='static'
uci set network.wan.ipaddr="$WAN1_IP"
uci set network.wan.netmask="$WAN1_MASK"
uci set network.wan.gateway="$WAN1_GW"
uci set network.wan.metric='10'
uci add_list network.wan.dns="$WAN1_DNS"

uci set network.wan2=interface
uci set network.wan2.device='lan1'
uci set network.wan2.proto='static'
uci set network.wan2.ipaddr="$WAN2_IP"
uci set network.wan2.netmask="$WAN2_MASK"
uci set network.wan2.gateway="$WAN2_GW"
uci set network.wan2.metric='20'
uci add_list network.wan2.dns="$WAN2_DNS"

# 4) Dedicated HA Link (mgmt0 / MGT port)
uci set network.ha=interface
uci set network.ha.device='mgmt0'
uci set network.ha.proto='static'
uci set network.ha.ipaddr="$HA_IP"
uci set network.ha.netmask='255.255.255.252'

# 5) Split-Scope DHCP Server advertising VIP 192.168.10.1 as Gateway & DNS
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start="$DHCP_START"
uci set dhcp.lan.limit="$DHCP_LIMIT"
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option
uci add_list dhcp.lan.dhcp_option='3,192.168.10.1'
uci add_list dhcp.lan.dhcp_option='6,192.168.10.1'

# 6) Firewall: LAN -> WAN (wan + wan2), HA zone, and VRRP
LAN_Z="$(uci show firewall | sed -n "s/^firewall\.\(@zone\[[0-9]*\]\)\.name='lan'$/\1/p" | head -n 1)"
WAN_Z="$(uci show firewall | sed -n "s/^firewall\.\(@zone\[[0-9]*\]\)\.name='wan'$/\1/p" | head -n 1)"
uci set firewall.${LAN_Z}.input='ACCEPT'
uci set firewall.${LAN_Z}.output='ACCEPT'
uci set firewall.${LAN_Z}.forward='ACCEPT'
uci -q delete firewall.${WAN_Z}.network
uci add_list firewall.${WAN_Z}.network='wan'
uci add_list firewall.${WAN_Z}.network='wan2'
uci add_list firewall.${WAN_Z}.network='wan6'
uci set firewall.${WAN_Z}.input='REJECT'
uci set firewall.${WAN_Z}.masq='1'
uci set firewall.${WAN_Z}.mtu_fix='1'
uci set firewall.lan_to_wan=forwarding
uci set firewall.lan_to_wan.src='lan'
uci set firewall.lan_to_wan.dest='wan'
uci -q delete firewall.allow_wan_http

uci set firewall.zone_ha=zone
uci set firewall.zone_ha.name='ha'
uci -q delete firewall.zone_ha.network
uci add_list firewall.zone_ha.network='ha'
uci set firewall.zone_ha.input='ACCEPT'
uci set firewall.zone_ha.output='ACCEPT'
uci set firewall.zone_ha.forward='REJECT'

uci set firewall.allow_vrrp_wan=rule
uci set firewall.allow_vrrp_wan.name='Allow-VRRP-WAN'
uci set firewall.allow_vrrp_wan.src='wan'
uci set firewall.allow_vrrp_wan.proto='112'
uci set firewall.allow_vrrp_wan.target='ACCEPT'

uci set uhttpd.main.redirect_https='0'

# Allow SSH (port 22) on br-lan only (lan interface)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 7) mwan3 (Failover wan -> wan2; disable conflicting pbr)
/etc/init.d/pbr stop 2>/dev/null || true
/etc/init.d/pbr disable 2>/dev/null || true

uci set mwan3.wan=interface
uci set mwan3.wan.enabled='1'
uci set mwan3.wan.family='ipv4'
uci -q delete mwan3.wan.track_ip
uci add_list mwan3.wan.track_ip='1.1.1.1'
uci add_list mwan3.wan.track_ip='8.8.8.8'

uci set mwan3.wan2=interface
uci set mwan3.wan2.enabled='1'
uci set mwan3.wan2.family='ipv4'
uci -q delete mwan3.wan2.track_ip
uci add_list mwan3.wan2.track_ip='1.1.1.1'
uci add_list mwan3.wan2.track_ip='8.8.8.8'

uci set mwan3.wan_m1_w3=member
uci set mwan3.wan_m1_w3.interface='wan'
uci set mwan3.wan_m1_w3.metric='1'
uci set mwan3.wan_m1_w3.weight='3'

uci set mwan3.wan2_m2_w3=member
uci set mwan3.wan2_m2_w3.interface='wan2'
uci set mwan3.wan2_m2_w3.metric='2'
uci set mwan3.wan2_m2_w3.weight='3'

uci set mwan3.wan_failover=policy
uci -q delete mwan3.wan_failover.use_member
uci add_list mwan3.wan_failover.use_member='wan_m1_w3'
uci add_list mwan3.wan_failover.use_member='wan2_m2_w3'
uci set mwan3.wan_failover.last_resort='default'

uci set mwan3.default_rule_v4=rule
uci set mwan3.default_rule_v4.dest_ip='0.0.0.0/0'
uci set mwan3.default_rule_v4.family='ipv4'
uci set mwan3.default_rule_v4.use_policy='wan_failover'

# 8) Keepalived (synchronized VRRP across LAN, WAN1 & WAN2 over dedicated mgmt0 MGT link)
cat > /etc/keepalived/keepalived.conf <<EOF
global_defs {
    router_id PA200_${NODE_ROLE}
}

vrrp_sync_group PA200_HA_MULTIWAN {
    group {
        VI_LAN
        VI_WAN1
        VI_WAN2
    }
}

vrrp_instance VI_LAN {
    state ${NODE_ROLE}
    interface br-lan
    virtual_router_id 10
    priority ${VRRP_PRIO}
    advert_int 1
    authentication {
        auth_type PASS
        auth_pass ${VRRP_PASS}
    }
    virtual_ipaddress {
        192.168.10.1/24 dev br-lan
    }
}

vrrp_instance VI_WAN1 {
    state ${NODE_ROLE}
    interface mgmt0
    unicast_src_ip ${HA_IP}
    unicast_peer {
        ${HA_PEER}
    }
    virtual_router_id 20
    priority ${VRRP_PRIO}
    advert_int 1
    authentication {
        auth_type PASS
        auth_pass ${VRRP_PASS}
    }
    virtual_ipaddress {
        ${WAN1_VIP} dev lan0
    }
}

vrrp_instance VI_WAN2 {
    state ${NODE_ROLE}
    interface mgmt0
    unicast_src_ip ${HA_IP}
    unicast_peer {
        ${HA_PEER}
    }
    virtual_router_id 30
    priority ${VRRP_PRIO}
    advert_int 1
    authentication {
        auth_type PASS
        auth_pass ${VRRP_PASS}
    }
    virtual_ipaddress {
        ${WAN2_VIP} dev lan1
    }
}
EOF

# 9) Save, enable services, and apply
uci commit network && uci commit dhcp && uci commit firewall && uci commit mwan3 && uci commit uhttpd && uci commit dropbear
/etc/init.d/mwan3 enable
/etc/init.d/keepalived enable
/etc/init.d/network restart
/etc/init.d/dnsmasq restart
/etc/init.d/firewall restart
/etc/init.d/uhttpd restart
/etc/init.d/dropbear enable
/etc/init.d/dropbear restart
/etc/init.d/mwan3 restart
/etc/init.d/keepalived restart
```

---

## Post-Configuration Verification

```sh
# Check IPs, bridges, and routes
ip -br addr
ip route

# Check Multi-WAN (Scenarios 6 & 7)
mwan3 status

# Check HA / VRRP (Scenarios 5 & 7)
ip addr show dev br-lan | grep 192.168.10.1
logread | grep -i keepalived | tail -n 20
```
