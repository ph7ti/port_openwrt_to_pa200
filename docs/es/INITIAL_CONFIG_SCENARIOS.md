# Escenarios de Configuración Inicial — Palo Alto PA-200 (OpenWrt 24.10)

> **Languages / Idiomas:** [English](../INITIAL_CONFIG_SCENARIOS.md) | [Português](../pt/INITIAL_CONFIG_SCENARIOS.md) | **Español**
>
> [Volver al README](../../README.md) | [Guía de Uso (Español)](GUIA.md) | [User Guide (English)](../en/GUIDE.md)

Esta guía ofrece **7 escenarios listos de configuración inicial** por CLI (`uci`) para nuevas instalaciones de OpenWrt en el **Palo Alto Networks PA-200**, abarcando desde un router doméstico/oficina con o sin Wi-Fi hasta **Redundancia de WAN (`mwan3`)** y **Alta Disponibilidad (`Keepalived` / VRRP)** entre dos PA-200.

---

## Mapeo de Puertos Físicos del PA-200

| Puerto del Panel Frontal | Interfaz Linux (OpenWrt) | Chip / Velocidad |
| :--- | :--- | :--- |
| **MGT** | `mgmt0` | Broadcom BCM5241 (10/100 Mbps) |
| **Puerto 1** | `lan0` | Marvell 88E1240 (10/100/1000 Mbps) |
| **Puerto 2** | `lan1` | Marvell 88E1240 (10/100/1000 Mbps) |
| **Puerto 3** | `lan2` | Marvell 88E1240 (10/100/1000 Mbps) |
| **Puerto 4** | `lan3` | Marvell 88E1240 (10/100/1000 Mbps) |
| **Mini-PCIe Interna** | `radio0` (Wi-Fi opcional) | Ranura interna `PCIe Port 0` (`ath9k` / `ath10k` / `mt76x2` / `iwlwifi`) |

---

## Resumen de Escenarios

| # | Escenario | WAN | HA | LAN (`192.168.10.0/24`) | Wi-Fi | Perfil Recomendado |
| :-: | :--- | :--- | :--- | :--- | :-: | :--- |
| **1** | Router normal con Wi-Fi (IP Estática en WAN) | `lan0` (Estática) | — | `lan1`, `lan2`, `lan3`, `mgmt0`, `radio0` | Sí | `home` / `homelab` |
| **2** | Router normal con Wi-Fi (IP Dinámica DHCP en WAN) | `lan0` (DHCP) | — | `lan1`, `lan2`, `lan3`, `mgmt0`, `radio0` | Sí | `home` / `homelab` |
| **3** | Router normal sin Wi-Fi (IP Estática en WAN) | `lan0` (Estática) | — | `lan1`, `lan2`, `lan3`, `mgmt0` | No | `home` / `homelab` |
| **4** | Router normal sin Wi-Fi (IP Dinámica DHCP en WAN) | `lan0` (DHCP) | — | `lan1`, `lan2`, `lan3`, `mgmt0` | No | `home` / `homelab` |
| **5** | Router con Alta Disponibilidad (2× PA-200 HA / VRRP) | `lan0` (Estática + VIP)* | `mgmt0` (MGT) | `lan1`, `lan2`, `lan3` (VIP `.1`) | No | `corporate-edge` |
| **6** | Router con Redundancia de WAN (Multi-WAN `mwan3`) | `lan0` + `lan1` (Estática o DHCP) | — | `lan2`, `lan3`, `mgmt0` | No | `corporate-smb` |
| **7** | Router con HA + Redundancia de WAN (`Keepalived` + `mwan3`) | `lan0` + `lan1` (Estática + VIPs)* | `mgmt0` (MGT) | `lan2`, `lan3` (VIP `.1`) | No | `corporate-edge` |

> **Notas Técnicas Importantes:**
> - **Acceso Web en el puerto 80 (`br-lan`):** Todos los escenarios permiten acceso a LuCI **solo desde `br-lan`** (HTTP puerto `80` y HTTPS puerto `443`) y **bloquean el acceso entrante desde la WAN**. El parámetro `uhttpd.main.redirect_https='0'` garantiza que `http://192.168.10.1` responda directamente en el puerto `80` sin forzar redirección al `443`.
> - **Cambio de subred LAN (`192.168.1.1` → `192.168.10.1`):** Al ejecutar los comandos por SSH, tu sesión se desconectará al reiniciar la red. Vuelve a conectarte en **`http://192.168.10.1`** o **`ssh root@192.168.10.1`** (o aplícalo por consola serial `9600 8-N-1`).
> - **Wi-Fi (Escenarios 1 y 2):** El PA-200 no incluye tarjeta Wi-Fi de fábrica; requiere instalar una tarjeta Mini-PCIe compatible. Las tarjetas Intel (`iwlwifi`, ej. Centrino 6205) operan como Access Point en **2.4 GHz** (`band='2g'`). **Cambia la contraseña predeterminada `ph7ti@change-me` inmediatamente después del primer acceso.**
> - **HA / VRRP (Escenarios 5 y 7):** Para Alta Disponibilidad con 2 nodos, se recomienda **IP estática en la WAN** (ej. un bloque `/29` o subred dedicada con VIP VRRP) para lograr failover transparente — el DHCP residencial puro no permite compartir un mismo lease entre dos firewalls. En la LAN `192.168.10.0/24`, cada nodo usa una IP física distinta (`.2` Primario, `.3` Secundario), comparten el **VIP `.1`** como gateway y utilizan **DHCP split-scope** para evitar colisiones de IP.

---

## Escenario 1: Router Normal con Wi-Fi — IP Estática en la WAN

- **WAN:** `lan0` (IP estática, interfaz Web bloqueada)
- **LAN (`br-lan`):** `lan1`, `lan2`, `lan3`, `mgmt0` + Wi-Fi (`PA-200`) — `192.168.10.1/24` (Servidor DHCP + gateway hacia WAN + HTTP puerto 80)

> Ajusta las 4 variables de WAN al inicio antes de pegar en la terminal:

```sh
# === AJUSTA LOS DATOS DE TU WAN ESTÁTICA ===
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

# 2) Interfaz LAN (192.168.10.0/24)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr='192.168.10.1'
uci set network.lan.netmask='255.255.255.0'

# 3) Interfaz WAN (lan0 - IP Estática)
uci set network.wan=interface
uci set network.wan.device='lan0'
uci set network.wan.proto='static'
uci set network.wan.ipaddr="$WAN_IP"
uci set network.wan.netmask="$WAN_MASK"
uci set network.wan.gateway="$WAN_GW"
uci -q delete network.wan.dns
for d in $WAN_DNS; do uci add_list network.wan.dns="$d"; done

# 4) Servidor DHCP en LAN (192.168.10.100 - 192.168.10.249)
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start='100'
uci set dhcp.lan.limit='150'
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option

# 5) Wi-Fi en br-lan (SSID: PA-200 — detecta Dual-Band / prioriza 5 GHz si soporta modo AP y usa 2.4 GHz como secundario/respaldo)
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
  uci set wireless.${rad}.country='ES'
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
  # Selecciona el primer canal 5 GHz que permite modo AP (sin 'no IR' ni 'disabled')
  ch5="$(iw "$phy" info 2>/dev/null | awk '/\* 5[0-9]{3}(\.[0-9]+)? MHz \[[0-9]+\]/ && !/no IR/ && !/disabled/ { match($0, /\[[0-9]+\]/); print substr($0, RSTART+1, RLENGTH-2); exit }')"
  ch2="$(iw "$phy" info 2>/dev/null | awk '/\* 24[0-9]{2}(\.[0-9]+)? MHz \[[0-9]+\]/ && !/no IR/ && !/disabled/ { match($0, /\[[0-9]+\]/); print substr($0, RSTART+1, RLENGTH-2); exit }')"
  if [ -n "$ch5" ]; then
    # Prioriza 5 GHz (usa VHT80 si es soportado, si no HT40)
    ht5="HT40"
    iw "$phy" info 2>/dev/null | grep -q "VHT Capabilities" && ht5="VHT80"
    configure_radio "$rad" "5g" "$ch5" "$ht5"
  elif [ -n "$ch2" ]; then
    # Usa 2.4 GHz (NOHT para estabilidad AP en Intel iwlwifi, HT20 para Atheros/MediaTek)
    ht2="HT20"
    [ "$IS_IWL" = "1" ] && ht2="NOHT"
    configure_radio "$rad" "2g" "6" "$ht2"
  fi
done

# 6) Firewall: NAT LAN -> WAN, entrada WAN bloqueada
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

# Habilitar SSH (puerto 22) solo en br-lan (interfaz lan)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 7) Guardar y aplicar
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

## Escenario 2: Router Normal con Wi-Fi — IP Dinámica (DHCP) en la WAN

- **WAN:** `lan0` (DHCP, interfaz Web bloqueada)
- **LAN (`br-lan`):** `lan1`, `lan2`, `lan3`, `mgmt0` + Wi-Fi (`PA-200`) — `192.168.10.1/24` (Servidor DHCP + gateway hacia WAN + HTTP puerto 80)

```sh
# 1) Bridge br-lan: lan1, lan2, lan3, mgmt0
BR_IDX="$(uci show network | sed -n "s/^network\.\(@device\[[0-9]*\]\)\.name='br-lan'$/\1/p" | head -n 1)"
[ -n "$BR_IDX" ] || { uci add network device >/dev/null; BR_IDX="@device[-1]"; uci set network.${BR_IDX}.name='br-lan'; uci set network.${BR_IDX}.type='bridge'; }
uci -q delete network.${BR_IDX}.ports
for p in lan1 lan2 lan3 mgmt0; do uci add_list network.${BR_IDX}.ports="$p"; done
uci -q delete network.mgmt
uci -q delete network.wan2
uci -q delete network.ha

# 2) Interfaz LAN (192.168.10.0/24)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr='192.168.10.1'
uci set network.lan.netmask='255.255.255.0'

# 3) Interfaz WAN (lan0 - DHCP)
uci -q delete network.wan
uci set network.wan=interface
uci set network.wan.device='lan0'
uci set network.wan.proto='dhcp'

# 4) Servidor DHCP en LAN (192.168.10.100 - 192.168.10.249)
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start='100'
uci set dhcp.lan.limit='150'
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option

# 5) Wi-Fi en br-lan (SSID: PA-200 — detecta Dual-Band / prioriza 5 GHz si soporta modo AP y usa 2.4 GHz como secundario/respaldo)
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
  uci set wireless.${rad}.country='ES'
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
  # Selecciona el primer canal 5 GHz que permite modo AP (sin 'no IR' ni 'disabled')
  ch5="$(iw "$phy" info 2>/dev/null | awk '/\* 5[0-9]{3}(\.[0-9]+)? MHz \[[0-9]+\]/ && !/no IR/ && !/disabled/ { match($0, /\[[0-9]+\]/); print substr($0, RSTART+1, RLENGTH-2); exit }')"
  ch2="$(iw "$phy" info 2>/dev/null | awk '/\* 24[0-9]{2}(\.[0-9]+)? MHz \[[0-9]+\]/ && !/no IR/ && !/disabled/ { match($0, /\[[0-9]+\]/); print substr($0, RSTART+1, RLENGTH-2); exit }')"
  if [ -n "$ch5" ]; then
    # Prioriza 5 GHz (usa VHT80 si es soportado, si no HT40)
    ht5="HT40"
    iw "$phy" info 2>/dev/null | grep -q "VHT Capabilities" && ht5="VHT80"
    configure_radio "$rad" "5g" "$ch5" "$ht5"
  elif [ -n "$ch2" ]; then
    # Usa 2.4 GHz (NOHT para estabilidad AP en Intel iwlwifi, HT20 para Atheros/MediaTek)
    ht2="HT20"
    [ "$IS_IWL" = "1" ] && ht2="NOHT"
    configure_radio "$rad" "2g" "6" "$ht2"
  fi
done

# 6) Firewall: NAT LAN -> WAN, entrada WAN bloqueada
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

# Habilitar SSH (puerto 22) solo en br-lan (interfaz lan)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 7) Guardar y aplicar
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

## Escenario 3: Router Normal sin Wi-Fi — IP Estática en la WAN

- **WAN:** `lan0` (IP estática, interfaz Web bloqueada)
- **LAN (`br-lan`):** `lan1`, `lan2`, `lan3`, `mgmt0` — `192.168.10.1/24` (Servidor DHCP + gateway hacia WAN + HTTP puerto 80)
- **Wi-Fi:** deshabilitado (si existe tarjeta instalada)

```sh
# === AJUSTA LOS DATOS DE TU WAN ESTÁTICA ===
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

# 2) Interfaz LAN (192.168.10.0/24)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr='192.168.10.1'
uci set network.lan.netmask='255.255.255.0'

# 3) Interfaz WAN (lan0 - IP Estática)
uci set network.wan=interface
uci set network.wan.device='lan0'
uci set network.wan.proto='static'
uci set network.wan.ipaddr="$WAN_IP"
uci set network.wan.netmask="$WAN_MASK"
uci set network.wan.gateway="$WAN_GW"
uci -q delete network.wan.dns
for d in $WAN_DNS; do uci add_list network.wan.dns="$d"; done

# 4) Servidor DHCP en LAN (192.168.10.100 - 192.168.10.249)
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start='100'
uci set dhcp.lan.limit='150'
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option

# 5) Deshabilitar Wi-Fi (si existe tarjeta instalada)
if uci -q get wireless.radio0 >/dev/null; then
  uci set wireless.radio0.disabled='1'
  uci commit wireless
fi

# 6) Firewall: NAT LAN -> WAN, entrada WAN bloqueada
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

# Habilitar SSH (puerto 22) solo en br-lan (interfaz lan)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 7) Guardar y aplicar
uci commit network && uci commit dhcp && uci commit firewall && uci commit uhttpd && uci commit dropbear
/etc/init.d/network restart
/etc/init.d/dnsmasq restart
/etc/init.d/firewall restart
/etc/init.d/uhttpd restart
/etc/init.d/dropbear enable
/etc/init.d/dropbear restart
```

---

## Escenario 4: Router Normal sin Wi-Fi — IP Dinámica (DHCP) en la WAN

- **WAN:** `lan0` (DHCP, interfaz Web bloqueada)
- **LAN (`br-lan`):** `lan1`, `lan2`, `lan3`, `mgmt0` — `192.168.10.1/24` (Servidor DHCP + gateway hacia WAN + HTTP puerto 80)
- **Wi-Fi:** deshabilitado

```sh
# 1) Bridge br-lan: lan1, lan2, lan3, mgmt0
BR_IDX="$(uci show network | sed -n "s/^network\.\(@device\[[0-9]*\]\)\.name='br-lan'$/\1/p" | head -n 1)"
[ -n "$BR_IDX" ] || { uci add network device >/dev/null; BR_IDX="@device[-1]"; uci set network.${BR_IDX}.name='br-lan'; uci set network.${BR_IDX}.type='bridge'; }
uci -q delete network.${BR_IDX}.ports
for p in lan1 lan2 lan3 mgmt0; do uci add_list network.${BR_IDX}.ports="$p"; done
uci -q delete network.mgmt
uci -q delete network.wan2
uci -q delete network.ha

# 2) Interfaz LAN (192.168.10.0/24)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr='192.168.10.1'
uci set network.lan.netmask='255.255.255.0'

# 3) Interfaz WAN (lan0 - DHCP)
uci -q delete network.wan
uci set network.wan=interface
uci set network.wan.device='lan0'
uci set network.wan.proto='dhcp'

# 4) Servidor DHCP en LAN (192.168.10.100 - 192.168.10.249)
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start='100'
uci set dhcp.lan.limit='150'
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option

# 5) Deshabilitar Wi-Fi (si existe tarjeta instalada)
if uci -q get wireless.radio0 >/dev/null; then
  uci set wireless.radio0.disabled='1'
  uci commit wireless
fi

# 6) Firewall: NAT LAN -> WAN, entrada WAN bloqueada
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

# Habilitar SSH (puerto 22) solo en br-lan (interfaz lan)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 7) Guardar y aplicar
uci commit network && uci commit dhcp && uci commit firewall && uci commit uhttpd && uci commit dropbear
/etc/init.d/network restart
/etc/init.d/dnsmasq restart
/etc/init.d/firewall restart
/etc/init.d/uhttpd restart
/etc/init.d/dropbear enable
/etc/init.d/dropbear restart
```

---

## Escenario 5: Router con Alta Disponibilidad (2× PA-200 HA / VRRP) — IP Estática en la WAN

> **Nota sobre WAN Estática vs. Dinámica:** En HA con 2 nodos (`Keepalived`/VRRP), el estándar recomendado es **IP estática en la WAN** (ej. un bloque `/29` con VIP VRRP compartido) para conmutación limpia. En la LAN, ambos nodos comparten el **VIP `192.168.10.1`** como gateway y usan **DHCP split-scope** (Primario `.100–.169`, Secundario `.170–.239`).

- **WAN:** `lan0` (IP estática por nodo + VIP VRRP `203.0.113.10/29`, interfaz Web bloqueada)
- **Enlace HA dedicado:** `mgmt0` (puerto **MGT**, 100 Mbps — ideal para heartbeats VRRP de ~2 Kbps, liberando todos los puertos Gigabit para producción: `10.255.255.1/30` ↔ `10.255.255.2/30`)
- **LAN (`br-lan`):** `lan1`, `lan2`, `lan3` (3× puertos Gigabit) — VIP `192.168.10.1/24` (IP física `.2` en el Primario, `.3` en el Secundario)

> Define `NODE_ROLE="MASTER"` en el **PA-200 Primario** y `NODE_ROLE="BACKUP"` en el **PA-200 Secundario**:

```sh
# === SELECCIONA EL ROL DE ESTE PA-200: "MASTER" (Primario) o "BACKUP" (Secundario) ===
NODE_ROLE="MASTER"

# === AJUSTA LOS DATOS DE TU WAN ESTÁTICA (ejemplo bloque /29) ===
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

# 1) Bridge br-lan: lan1, lan2, lan3 (3x puertos Gigabit)
BR_IDX="$(uci show network | sed -n "s/^network\.\(@device\[[0-9]*\]\)\.name='br-lan'$/\1/p" | head -n 1)"
[ -n "$BR_IDX" ] || { uci add network device >/dev/null; BR_IDX="@device[-1]"; uci set network.${BR_IDX}.name='br-lan'; uci set network.${BR_IDX}.type='bridge'; }
uci -q delete network.${BR_IDX}.ports
for p in lan1 lan2 lan3; do uci add_list network.${BR_IDX}.ports="$p"; done
uci -q delete network.mgmt
uci -q delete network.wan2

# 2) Interfaz LAN (IP física del nodo; los clientes usan VIP 192.168.10.1)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr="$LAN_IP"
uci set network.lan.netmask='255.255.255.0'

# 3) Interfaz WAN (lan0 - IP Estática del nodo)
uci set network.wan=interface
uci set network.wan.device='lan0'
uci set network.wan.proto='static'
uci set network.wan.ipaddr="$WAN_IP"
uci set network.wan.netmask="$WAN_MASK"
uci set network.wan.gateway="$WAN_GW"
uci -q delete network.wan.dns
for d in $WAN_DNS; do uci add_list network.wan.dns="$d"; done

# 4) Puerto dedicado de HA (mgmt0 / puerto MGT)
uci set network.ha=interface
uci set network.ha.device='mgmt0'
uci set network.ha.proto='static'
uci set network.ha.ipaddr="$HA_IP"
uci set network.ha.netmask='255.255.255.252'

# 5) Servidor DHCP Split-Scope anunciando VIP 192.168.10.1 como Gateway y DNS
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start="$DHCP_START"
uci set dhcp.lan.limit="$DHCP_LIMIT"
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option
uci add_list dhcp.lan.dhcp_option='3,192.168.10.1'
uci add_list dhcp.lan.dhcp_option='6,192.168.10.1'

# 6) Firewall: LAN -> WAN, Zona HA dedicada y protocolo VRRP (IP proto 112)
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

# Habilitar SSH (puerto 22) solo en br-lan (interfaz lan)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 7) Keepalived (VRRP sincronizado entre LAN y WAN sobre el enlace dedicado mgmt0 MGT)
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

# 8) Guardar, habilitar Keepalived y aplicar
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

## Escenario 6: Router con Redundancia de WAN (Multi-WAN `mwan3`)

- **WAN Primaria:** `lan0` (`wan`, métrica `10`, interfaz Web bloqueada)
- **WAN Secundaria:** `lan1` (`wan2`, métrica `20`, interfaz Web bloqueada)
- **LAN (`br-lan`):** `lan2`, `lan3`, `mgmt0` — `192.168.10.1/24` (Servidor DHCP + gateway Multi-WAN + HTTP puerto 80)

> Soporta **IP estática** (`WAN_MODE="static"`) o **DHCP** (`WAN_MODE="dhcp"`). Cambia `WAN_MODE` en la primera línea según necesites.

```sh
# === ELIGE EL MODO DE LAS WANS: "static" o "dhcp" ===
WAN_MODE="static"

# Completa solo si WAN_MODE="static"
WAN1_IP="203.0.113.10"; WAN1_MASK="255.255.255.248"; WAN1_GW="203.0.113.9";  WAN1_DNS="1.1.1.1"
WAN2_IP="198.51.100.10"; WAN2_MASK="255.255.255.248"; WAN2_GW="198.51.100.9"; WAN2_DNS="8.8.8.8"

# 1) Bridge br-lan: lan2, lan3, mgmt0
BR_IDX="$(uci show network | sed -n "s/^network\.\(@device\[[0-9]*\]\)\.name='br-lan'$/\1/p" | head -n 1)"
[ -n "$BR_IDX" ] || { uci add network device >/dev/null; BR_IDX="@device[-1]"; uci set network.${BR_IDX}.name='br-lan'; uci set network.${BR_IDX}.type='bridge'; }
uci -q delete network.${BR_IDX}.ports
for p in lan2 lan3 mgmt0; do uci add_list network.${BR_IDX}.ports="$p"; done
uci -q delete network.mgmt
uci -q delete network.ha

# 2) Interfaz LAN (192.168.10.0/24)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr='192.168.10.1'
uci set network.lan.netmask='255.255.255.0'

# 3) WAN1 (lan0, métrica 10) y WAN2 (lan1, métrica 20)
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

# 4) Servidor DHCP en LAN (192.168.10.100 - 192.168.10.249)
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start='100'
uci set dhcp.lan.limit='150'
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option

# 5) Firewall: wan + wan2 en zona wan con NAT, entrada bloqueada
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

# Habilitar SSH (puerto 22) solo en br-lan (interfaz lan)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 6) Configurar mwan3 (Failover: wan primaria -> wan2 respaldo; deshabilitar pbr para evitar conflictos)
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

# 7) Guardar y aplicar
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

> **Consejo:** Para cambiar de **Failover** a **Balanceo de Carga (50/50)**, cambia solo `mwan3.wan2_m2_w3.metric='1'` (o usa la interfaz visual en **Appliance PA-200 → Balanceador de Carga**).

---

## Escenario 7: Router con HA + Redundancia de WAN (`Keepalived` + `mwan3`)

- **WAN Primaria:** `lan0` (`wan`, métrica `10`, IP estática por nodo + VIP VRRP)
- **WAN Secundaria:** `lan1` (`wan2`, métrica `20`, IP estática por nodo + VIP VRRP)
- **Enlace HA dedicado:** `mgmt0` (puerto **MGT**, 100 Mbps — libera `lan2` y `lan3` Gigabit para la LAN: `10.255.255.1/30` ↔ `10.255.255.2/30`)
- **LAN (`br-lan`):** `lan2`, `lan3` (2× puertos Gigabit) — VIP `192.168.10.1/24` (IP física `.2` en Primario, `.3` en Secundario, DHCP split-scope)

> Define `NODE_ROLE="MASTER"` en el **PA-200 Primario** y `NODE_ROLE="BACKUP"` en el **PA-200 Secundario**:

```sh
# === SELECCIONA EL ROL DE ESTE PA-200: "MASTER" (Primario) o "BACKUP" (Secundario) ===
NODE_ROLE="MASTER"

# === AJUSTA LOS DATOS DE AMBAS WANS ESTÁTICAS (ejemplo bloques /29) ===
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

# 1) Bridge br-lan: lan2, lan3 (2x puertos Gigabit)
BR_IDX="$(uci show network | sed -n "s/^network\.\(@device\[[0-9]*\]\)\.name='br-lan'$/\1/p" | head -n 1)"
[ -n "$BR_IDX" ] || { uci add network device >/dev/null; BR_IDX="@device[-1]"; uci set network.${BR_IDX}.name='br-lan'; uci set network.${BR_IDX}.type='bridge'; }
uci -q delete network.${BR_IDX}.ports
for p in lan2 lan3; do uci add_list network.${BR_IDX}.ports="$p"; done
uci -q delete network.mgmt

# 2) Interfaz LAN (IP física del nodo; los clientes usan VIP 192.168.10.1)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr="$LAN_IP"
uci set network.lan.netmask='255.255.255.0'

# 3) WAN1 (lan0, métrica 10) y WAN2 (lan1, métrica 20)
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

# 4) Puerto dedicado de HA (mgmt0 / puerto MGT)
uci set network.ha=interface
uci set network.ha.device='mgmt0'
uci set network.ha.proto='static'
uci set network.ha.ipaddr="$HA_IP"
uci set network.ha.netmask='255.255.255.252'

# 5) Servidor DHCP Split-Scope anunciando VIP 192.168.10.1 como Gateway y DNS
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start="$DHCP_START"
uci set dhcp.lan.limit="$DHCP_LIMIT"
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option
uci add_list dhcp.lan.dhcp_option='3,192.168.10.1'
uci add_list dhcp.lan.dhcp_option='6,192.168.10.1'

# 6) Firewall: LAN -> WAN (wan + wan2), Zona HA y VRRP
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

# Habilitar SSH (puerto 22) solo en br-lan (interfaz lan)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 7) mwan3 (Failover wan -> wan2; deshabilitar pbr para evitar conflictos)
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

# 8) Keepalived (VRRP sincronizado entre LAN, WAN1 y WAN2 sobre el enlace dedicado mgmt0 MGT)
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

# 9) Guardar, habilitar servicios y aplicar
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

## Verificación Post-Configuración

```sh
# Verificar IPs, bridges y rutas
ip -br addr
ip route

# Verificar Multi-WAN (Escenarios 6 y 7)
mwan3 status

# Verificar HA / VRRP (Escenarios 5 y 7)
ip addr show dev br-lan | grep 192.168.10.1
logread | grep -i keepalived | tail -n 20
```
