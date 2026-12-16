# Cenários de Configuração Inicial — Palo Alto PA-200 (OpenWrt 24.10)

> **Languages / Idiomas:** [English](../INITIAL_CONFIG_SCENARIOS.md) | **Português** | [Español](../es/INITIAL_CONFIG_SCENARIOS.md)
>
> [Voltar ao README](../../README.md) | [Guia de Uso (Português)](GUIA.md) | [User Guide (English)](../en/GUIDE.md)

Este guia traz **7 cenários prontos de configuração inicial** via CLI (`uci`) para novas instalações do OpenWrt no **Palo Alto Networks PA-200**, cobrindo desde roteador doméstico/escritório com ou sem Wi-Fi até **Redundância de WAN (`mwan3`)** e **Alta Disponibilidade (`Keepalived` / VRRP)** entre dois PA-200.

---

## Mapeamento das Portas Físicas do PA-200

| Porta no Painel Frontal | Interface Linux (OpenWrt) | Chip / Velocidade |
| :--- | :--- | :--- |
| **MGT** | `mgmt0` | Broadcom BCM5241 (10/100 Mbps) |
| **Porta 1** | `lan0` | Marvell 88E1240 (10/100/1000 Mbps) |
| **Porta 2** | `lan1` | Marvell 88E1240 (10/100/1000 Mbps) |
| **Porta 3** | `lan2` | Marvell 88E1240 (10/100/1000 Mbps) |
| **Porta 4** | `lan3` | Marvell 88E1240 (10/100/1000 Mbps) |
| **Mini-PCIe Interna** | `radio0` (Wi-Fi opcional) | Slot interno `PCIe Port 0` (`ath9k` / `ath10k` / `mt76x2` / `iwlwifi`) |

---

## Resumo dos Cenários

| # | Cenário | WAN | HA | LAN (`192.168.10.0/24`) | Wi-Fi | Perfil Recomendado |
| :-: | :--- | :--- | :--- | :--- | :-: | :--- |
| **1** | Roteador normal com Wi-Fi (WAN Estática) | `lan0` (Estático) | — | `lan1`, `lan2`, `lan3`, `mgmt0`, `radio0` | Sim | `home` / `homelab` |
| **2** | Roteador normal com Wi-Fi (WAN DHCP) | `lan0` (DHCP) | — | `lan1`, `lan2`, `lan3`, `mgmt0`, `radio0` | Sim | `home` / `homelab` |
| **3** | Roteador normal sem Wi-Fi (WAN Estática) | `lan0` (Estático) | — | `lan1`, `lan2`, `lan3`, `mgmt0` | Não | `home` / `homelab` |
| **4** | Roteador normal sem Wi-Fi (WAN DHCP) | `lan0` (DHCP) | — | `lan1`, `lan2`, `lan3`, `mgmt0` | Não | `home` / `homelab` |
| **5** | Roteador com HA (2× PA-200) | `lan0` (Estático + VIP)* | `mgmt0` (MGT) | `lan1`, `lan2`, `lan3` (VIP `.1`) | Não | `corporate-edge` |
| **6** | Roteador com Redundância de WAN (Multi-WAN) | `lan0` + `lan1` (Estático ou DHCP) | — | `lan2`, `lan3`, `mgmt0` | Não | `corporate-smb` |
| **7** | Roteador com HA + Redundância de WAN | `lan0` + `lan1` (Estático + VIPs)* | `mgmt0` (MGT) | `lan2`, `lan3` (VIP `.1`) | Não | `corporate-edge` |

> **Observações Técnicas Importantes:**
> - **Acesso Web na porta 80 (`br-lan`):** Todos os cenários mantêm o acesso à interface LuCI liberado **apenas na `br-lan`** (porta `80` HTTP e `443` HTTPS) e **bloqueado na WAN**. O parâmetro `uhttpd.main.redirect_https='0'` é aplicado para que `http://192.168.10.1` responda diretamente na porta `80` sem forçar redirecionamento para `443`.
> - **Alteração de IP da LAN (`192.168.1.1` → `192.168.10.1`):** Ao executar o comando pela rede, sua sessão SSH atual será desconectada quando a rede reiniciar. Reconecte usando **`http://192.168.10.1`** ou **`ssh root@192.168.10.1`** (ou configure via console serial `9600 8-N-1`).
> - **Wi-Fi (Cenários 1 e 2):** O PA-200 não possui placa Wi-Fi de fábrica; é necessário ter uma placa Mini-PCIe compatível instalada. Placas Intel (`iwlwifi`, ex.: Centrino 6205) operam como Access Point em **2.4 GHz** (`band='2g'`). **Altere a senha padrão `ph7ti@change-me` imediatamente após o primeiro acesso.**
> - **HA / VRRP (Cenários 5 e 7):** Em Alta Disponibilidade, **IP estático na WAN** (com bloco `/29` ou rede dedicada entre modem/roteador de borda e os dois PA-200) é obrigatório para failover transparente via VIP VRRP — DHCP puro de ISP residencial não permite compartilhar o mesmo lease entre dois firewalls. Da mesma forma, na LAN `192.168.10.0/24` é obrigatório usar **IPs físicos distintos** (`.2` no Primário e `.3` no Secundário), **VIP `.1`** como gateway e **DHCP split-scope** para evitar colisão de IPs.

---

## Cenário 1: Roteador Normal com Wi-Fi — IP Estático na WAN

- **WAN:** `lan0` (IP estático, acesso Web bloqueado)
- **LAN (`br-lan`):** `lan1`, `lan2`, `lan3`, `mgmt0` + Wi-Fi (`PA-200`) — `192.168.10.1/24` (DHCP Server + gateway para WAN + HTTP porta 80)

> Edite as 4 variáveis de WAN no topo antes de colar no terminal:

```sh
# === AJUSTE OS DADOS DA SUA WAN ESTÁTICA ===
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

# 2) Interface LAN (192.168.10.0/24)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr='192.168.10.1'
uci set network.lan.netmask='255.255.255.0'

# 3) Interface WAN (lan0 - IP Estático)
uci set network.wan=interface
uci set network.wan.device='lan0'
uci set network.wan.proto='static'
uci set network.wan.ipaddr="$WAN_IP"
uci set network.wan.netmask="$WAN_MASK"
uci set network.wan.gateway="$WAN_GW"
uci -q delete network.wan.dns
for d in $WAN_DNS; do uci add_list network.wan.dns="$d"; done

# 4) DHCP Server na LAN (192.168.10.100 - 192.168.10.249)
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start='100'
uci set dhcp.lan.limit='150'
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option

# 5) Wi-Fi na br-lan (SSID: PA-200 — detecta Dual-Band / prioriza 5 GHz quando suportado em AP e usa 2.4 GHz como secundário/fallback)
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
  uci set wireless.${rad}.country='BR'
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
  # Seleciona o primeiro canal 5 GHz que permite modo AP (sem 'no IR' e sem 'disabled')
  ch5="$(iw "$phy" info 2>/dev/null | awk '/\* 5[0-9]{3}(\.[0-9]+)? MHz \[[0-9]+\]/ && !/no IR/ && !/disabled/ { match($0, /\[[0-9]+\]/); print substr($0, RSTART+1, RLENGTH-2); exit }')"
  ch2="$(iw "$phy" info 2>/dev/null | awk '/\* 24[0-9]{2}(\.[0-9]+)? MHz \[[0-9]+\]/ && !/no IR/ && !/disabled/ { match($0, /\[[0-9]+\]/); print substr($0, RSTART+1, RLENGTH-2); exit }')"
  if [ -n "$ch5" ]; then
    # Prioriza 5 GHz (usa VHT80 se suportado, senão HT40)
    ht5="HT40"
    iw "$phy" info 2>/dev/null | grep -q "VHT Capabilities" && ht5="VHT80"
    configure_radio "$rad" "5g" "$ch5" "$ht5"
  elif [ -n "$ch2" ]; then
    # Usa 2.4 GHz (NOHT para estabilidade AP em Intel iwlwifi, HT20 para Atheros/MediaTek)
    ht2="HT20"
    [ "$IS_IWL" = "1" ] && ht2="NOHT"
    configure_radio "$rad" "2g" "6" "$ht2"
  fi
done

# 6) Firewall: LAN -> WAN com NAT, bloqueio total de entrada na WAN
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

# Liberar SSH (porta 22) apenas na br-lan (interface lan)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 7) Salvar e aplicar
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

## Cenário 2: Roteador Normal com Wi-Fi — IP Dinâmico (DHCP) na WAN

- **WAN:** `lan0` (DHCP, acesso Web bloqueado)
- **LAN (`br-lan`):** `lan1`, `lan2`, `lan3`, `mgmt0` + Wi-Fi (`PA-200`) — `192.168.10.1/24` (DHCP Server + gateway para WAN + HTTP porta 80)

```sh
# 1) Bridge br-lan: lan1, lan2, lan3, mgmt0
BR_IDX="$(uci show network | sed -n "s/^network\.\(@device\[[0-9]*\]\)\.name='br-lan'$/\1/p" | head -n 1)"
[ -n "$BR_IDX" ] || { uci add network device >/dev/null; BR_IDX="@device[-1]"; uci set network.${BR_IDX}.name='br-lan'; uci set network.${BR_IDX}.type='bridge'; }
uci -q delete network.${BR_IDX}.ports
for p in lan1 lan2 lan3 mgmt0; do uci add_list network.${BR_IDX}.ports="$p"; done
uci -q delete network.mgmt
uci -q delete network.wan2
uci -q delete network.ha

# 2) Interface LAN (192.168.10.0/24)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr='192.168.10.1'
uci set network.lan.netmask='255.255.255.0'

# 3) Interface WAN (lan0 - DHCP)
uci -q delete network.wan
uci set network.wan=interface
uci set network.wan.device='lan0'
uci set network.wan.proto='dhcp'

# 4) DHCP Server na LAN (192.168.10.100 - 192.168.10.249)
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start='100'
uci set dhcp.lan.limit='150'
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option

# 5) Wi-Fi na br-lan (SSID: PA-200 — detecta Dual-Band / prioriza 5 GHz quando suportado em AP e usa 2.4 GHz como secundário/fallback)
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
  uci set wireless.${rad}.country='BR'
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
  # Seleciona o primeiro canal 5 GHz que permite modo AP (sem 'no IR' e sem 'disabled')
  ch5="$(iw "$phy" info 2>/dev/null | awk '/\* 5[0-9]{3}(\.[0-9]+)? MHz \[[0-9]+\]/ && !/no IR/ && !/disabled/ { match($0, /\[[0-9]+\]/); print substr($0, RSTART+1, RLENGTH-2); exit }')"
  ch2="$(iw "$phy" info 2>/dev/null | awk '/\* 24[0-9]{2}(\.[0-9]+)? MHz \[[0-9]+\]/ && !/no IR/ && !/disabled/ { match($0, /\[[0-9]+\]/); print substr($0, RSTART+1, RLENGTH-2); exit }')"
  if [ -n "$ch5" ]; then
    # Prioriza 5 GHz (usa VHT80 se suportado, senão HT40)
    ht5="HT40"
    iw "$phy" info 2>/dev/null | grep -q "VHT Capabilities" && ht5="VHT80"
    configure_radio "$rad" "5g" "$ch5" "$ht5"
  elif [ -n "$ch2" ]; then
    # Usa 2.4 GHz (NOHT para estabilidade AP em Intel iwlwifi, HT20 para Atheros/MediaTek)
    ht2="HT20"
    [ "$IS_IWL" = "1" ] && ht2="NOHT"
    configure_radio "$rad" "2g" "6" "$ht2"
  fi
done

# 6) Firewall: LAN -> WAN com NAT, bloqueio total de entrada na WAN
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

# Liberar SSH (porta 22) apenas na br-lan (interface lan)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 7) Salvar e aplicar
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

## Cenário 3: Roteador Normal sem Wi-Fi — IP Estático na WAN

- **WAN:** `lan0` (IP estático, acesso Web bloqueado)
- **LAN (`br-lan`):** `lan1`, `lan2`, `lan3`, `mgmt0` — `192.168.10.1/24` (DHCP Server + gateway para WAN + HTTP porta 80)
- **Wi-Fi:** desabilitado (se houver placa instalada)

```sh
# === AJUSTE OS DADOS DA SUA WAN ESTÁTICA ===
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

# 2) Interface LAN (192.168.10.0/24)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr='192.168.10.1'
uci set network.lan.netmask='255.255.255.0'

# 3) Interface WAN (lan0 - IP Estático)
uci set network.wan=interface
uci set network.wan.device='lan0'
uci set network.wan.proto='static'
uci set network.wan.ipaddr="$WAN_IP"
uci set network.wan.netmask="$WAN_MASK"
uci set network.wan.gateway="$WAN_GW"
uci -q delete network.wan.dns
for d in $WAN_DNS; do uci add_list network.wan.dns="$d"; done

# 4) DHCP Server na LAN (192.168.10.100 - 192.168.10.249)
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start='100'
uci set dhcp.lan.limit='150'
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option

# 5) Desabilitar Wi-Fi (caso exista placa instalada)
if uci -q get wireless.radio0 >/dev/null; then
  uci set wireless.radio0.disabled='1'
  uci commit wireless
fi

# 6) Firewall: LAN -> WAN com NAT, bloqueio total de entrada na WAN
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

# Liberar SSH (porta 22) apenas na br-lan (interface lan)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 7) Salvar e aplicar
uci commit network && uci commit dhcp && uci commit firewall && uci commit uhttpd && uci commit dropbear
/etc/init.d/network restart
/etc/init.d/dnsmasq restart
/etc/init.d/firewall restart
/etc/init.d/uhttpd restart
/etc/init.d/dropbear enable
/etc/init.d/dropbear restart
```

---

## Cenário 4: Roteador Normal sem Wi-Fi — IP Dinâmico (DHCP) na WAN

- **WAN:** `lan0` (DHCP, acesso Web bloqueado)
- **LAN (`br-lan`):** `lan1`, `lan2`, `lan3`, `mgmt0` — `192.168.10.1/24` (DHCP Server + gateway para WAN + HTTP porta 80)
- **Wi-Fi:** desabilitado

```sh
# 1) Bridge br-lan: lan1, lan2, lan3, mgmt0
BR_IDX="$(uci show network | sed -n "s/^network\.\(@device\[[0-9]*\]\)\.name='br-lan'$/\1/p" | head -n 1)"
[ -n "$BR_IDX" ] || { uci add network device >/dev/null; BR_IDX="@device[-1]"; uci set network.${BR_IDX}.name='br-lan'; uci set network.${BR_IDX}.type='bridge'; }
uci -q delete network.${BR_IDX}.ports
for p in lan1 lan2 lan3 mgmt0; do uci add_list network.${BR_IDX}.ports="$p"; done
uci -q delete network.mgmt
uci -q delete network.wan2
uci -q delete network.ha

# 2) Interface LAN (192.168.10.0/24)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr='192.168.10.1'
uci set network.lan.netmask='255.255.255.0'

# 3) Interface WAN (lan0 - DHCP)
uci -q delete network.wan
uci set network.wan=interface
uci set network.wan.device='lan0'
uci set network.wan.proto='dhcp'

# 4) DHCP Server na LAN (192.168.10.100 - 192.168.10.249)
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start='100'
uci set dhcp.lan.limit='150'
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option

# 5) Desabilitar Wi-Fi (caso exista placa instalada)
if uci -q get wireless.radio0 >/dev/null; then
  uci set wireless.radio0.disabled='1'
  uci commit wireless
fi

# 6) Firewall: LAN -> WAN com NAT, bloqueio total de entrada na WAN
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

# Liberar SSH (porta 22) apenas na br-lan (interface lan)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 7) Salvar e aplicar
uci commit network && uci commit dhcp && uci commit firewall && uci commit uhttpd && uci commit dropbear
/etc/init.d/network restart
/etc/init.d/dnsmasq restart
/etc/init.d/firewall restart
/etc/init.d/uhttpd restart
/etc/init.d/dropbear enable
/etc/init.d/dropbear restart
```

---

## Cenário 5: Roteador com Alta Disponibilidade (HA / VRRP) — IP Estático na WAN

> **Nota sobre WAN Estática vs Dinâmica:** Em HA com dois PA-200 (`Keepalived` / VRRP), **IP estático na WAN** (com bloco `/29` ou sub-rede dedicada com VIP VRRP) é o padrão recomendado para failover sem queda de sessão. Na LAN, ambos os nós compartilham o **VIP `192.168.10.1`** como gateway e usam **DHCP split-scope** (Primário `.100–.169`, Secundário `.170–.239`).

- **WAN:** `lan0` (IP estático por nó + VIP VRRP `203.0.113.10/29`, acesso Web bloqueado)
- **Porta de HA dedicada:** `mgmt0` (porta **MGT**, 100 Mbps — ideal para heartbeats VRRP de ~2 Kbps, liberando todas as portas Gigabit para produção: `10.255.255.1/30` ↔ `10.255.255.2/30`)
- **LAN (`br-lan`):** `lan1`, `lan2`, `lan3` (3× portas Gigabit) — VIP `192.168.10.1/24` (IP físico `.2` no Primário, `.3` no Secundário)

> Defina `NODE_ROLE="MASTER"` no **PA-200 Primário** e `NODE_ROLE="BACKUP"` no **PA-200 Secundário**:

```sh
# === SELECIONE O PAPEL DESTE PA-200: "MASTER" (Primário) ou "BACKUP" (Secundário) ===
NODE_ROLE="MASTER"

# === AJUSTE OS DADOS DA SUA WAN ESTÁTICA (bloco /29 de exemplo) ===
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

# 1) Bridge br-lan: lan1, lan2, lan3 (3x portas Gigabit)
BR_IDX="$(uci show network | sed -n "s/^network\.\(@device\[[0-9]*\]\)\.name='br-lan'$/\1/p" | head -n 1)"
[ -n "$BR_IDX" ] || { uci add network device >/dev/null; BR_IDX="@device[-1]"; uci set network.${BR_IDX}.name='br-lan'; uci set network.${BR_IDX}.type='bridge'; }
uci -q delete network.${BR_IDX}.ports
for p in lan1 lan2 lan3; do uci add_list network.${BR_IDX}.ports="$p"; done
uci -q delete network.mgmt
uci -q delete network.wan2

# 2) Interface LAN (IP físico do nó; gateway dos clientes será o VIP 192.168.10.1)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr="$LAN_IP"
uci set network.lan.netmask='255.255.255.0'

# 3) Interface WAN (lan0 - IP Estático do nó)
uci set network.wan=interface
uci set network.wan.device='lan0'
uci set network.wan.proto='static'
uci set network.wan.ipaddr="$WAN_IP"
uci set network.wan.netmask="$WAN_MASK"
uci set network.wan.gateway="$WAN_GW"
uci -q delete network.wan.dns
for d in $WAN_DNS; do uci add_list network.wan.dns="$d"; done

# 4) Porta dedicada de HA (mgmt0 / porta MGT)
uci set network.ha=interface
uci set network.ha.device='mgmt0'
uci set network.ha.proto='static'
uci set network.ha.ipaddr="$HA_IP"
uci set network.ha.netmask='255.255.255.252'

# 5) DHCP Server Split-Scope anunciando VIP 192.168.10.1 como Gateway e DNS
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start="$DHCP_START"
uci set dhcp.lan.limit="$DHCP_LIMIT"
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option
uci add_list dhcp.lan.dhcp_option='3,192.168.10.1'
uci add_list dhcp.lan.dhcp_option='6,192.168.10.1'

# 6) Firewall: LAN -> WAN, Zona HA dedicada e protocolo VRRP (IP proto 112)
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

# Liberar SSH (porta 22) apenas na br-lan (interface lan)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 7) Keepalived (VRRP sincronizado entre LAN e WAN sobre a porta dedicada mgmt0 MGT)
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

# 8) Salvar, habilitar Keepalived e aplicar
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

## Cenário 6: Roteador com Redundância de WAN (Multi-WAN `mwan3`)

- **WAN Primária:** `lan0` (`wan`, métrica `10`, acesso Web bloqueado)
- **WAN Secundária:** `lan1` (`wan2`, métrica `20`, acesso Web bloqueado)
- **LAN (`br-lan`):** `lan2`, `lan3`, `mgmt0` — `192.168.10.1/24` (DHCP Server + gateway Multi-WAN + HTTP porta 80)

> Suporta **IP estático** (`WAN_MODE="static"`) ou **DHCP** (`WAN_MODE="dhcp"`). Basta ajustar `WAN_MODE` na primeira linha!

```sh
# === ESCOLHA O MODO DAS WANS: "static" ou "dhcp" ===
WAN_MODE="static"

# Preencha apenas se WAN_MODE="static"
WAN1_IP="203.0.113.10"; WAN1_MASK="255.255.255.248"; WAN1_GW="203.0.113.9";  WAN1_DNS="1.1.1.1"
WAN2_IP="198.51.100.10"; WAN2_MASK="255.255.255.248"; WAN2_GW="198.51.100.9"; WAN2_DNS="8.8.8.8"

# 1) Bridge br-lan: lan2, lan3, mgmt0
BR_IDX="$(uci show network | sed -n "s/^network\.\(@device\[[0-9]*\]\)\.name='br-lan'$/\1/p" | head -n 1)"
[ -n "$BR_IDX" ] || { uci add network device >/dev/null; BR_IDX="@device[-1]"; uci set network.${BR_IDX}.name='br-lan'; uci set network.${BR_IDX}.type='bridge'; }
uci -q delete network.${BR_IDX}.ports
for p in lan2 lan3 mgmt0; do uci add_list network.${BR_IDX}.ports="$p"; done
uci -q delete network.mgmt
uci -q delete network.ha

# 2) Interface LAN (192.168.10.0/24)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr='192.168.10.1'
uci set network.lan.netmask='255.255.255.0'

# 3) WAN1 (lan0, métrica 10) e WAN2 (lan1, métrica 20)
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

# 4) DHCP Server na LAN (192.168.10.100 - 192.168.10.249)
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start='100'
uci set dhcp.lan.limit='150'
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option

# 5) Firewall: wan + wan2 na zona wan com NAT, entrada bloqueada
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

# Liberar SSH (porta 22) apenas na br-lan (interface lan)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 6) Configurar mwan3 (Failover: wan primária -> wan2 backup; desabilita pbr para evitar conflito)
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

# 7) Salvar e aplicar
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

> **Dica:** Para trocar de **Failover** para **Balanceamento de Carga (50/50)**, altere apenas `mwan3.wan2_m2_w3.metric='1'` (ou use a interface visual em **Appliance PA-200 → Balanceador de Carga**).

---

## Cenário 7: Roteador com HA + Redundância de WAN (`Keepalived` + `mwan3`)

- **WAN Primária:** `lan0` (`wan`, métrica `10`, IP estático por nó + VIP VRRP)
- **WAN Secundária:** `lan1` (`wan2`, métrica `20`, IP estático por nó + VIP VRRP)
- **Porta de HA dedicada:** `mgmt0` (porta **MGT**, 100 Mbps — libera `lan2` e `lan3` Gigabit para a LAN: `10.255.255.1/30` ↔ `10.255.255.2/30`)
- **LAN (`br-lan`):** `lan2`, `lan3` (2× portas Gigabit) — VIP `192.168.10.1/24` (IP físico `.2` no Primário, `.3` no Secundário, DHCP split-scope)

> Defina `NODE_ROLE="MASTER"` no **PA-200 Primário** e `NODE_ROLE="BACKUP"` no **PA-200 Secundário**:

```sh
# === SELECIONE O PAPEL DESTE PA-200: "MASTER" (Primário) ou "BACKUP" (Secundário) ===
NODE_ROLE="MASTER"

# === AJUSTE OS DADOS DAS DUAS WANS ESTÁTICAS (blocos /29 de exemplo) ===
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

# 1) Bridge br-lan: lan2, lan3 (2x portas Gigabit)
BR_IDX="$(uci show network | sed -n "s/^network\.\(@device\[[0-9]*\]\)\.name='br-lan'$/\1/p" | head -n 1)"
[ -n "$BR_IDX" ] || { uci add network device >/dev/null; BR_IDX="@device[-1]"; uci set network.${BR_IDX}.name='br-lan'; uci set network.${BR_IDX}.type='bridge'; }
uci -q delete network.${BR_IDX}.ports
for p in lan2 lan3; do uci add_list network.${BR_IDX}.ports="$p"; done
uci -q delete network.mgmt

# 2) Interface LAN (IP físico do nó; clientes usam VIP 192.168.10.1)
uci set network.lan=interface
uci set network.lan.device='br-lan'
uci set network.lan.proto='static'
uci set network.lan.ipaddr="$LAN_IP"
uci set network.lan.netmask='255.255.255.0'

# 3) WAN1 (lan0, métrica 10) e WAN2 (lan1, métrica 20)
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

# 4) Porta dedicada de HA (mgmt0 / porta MGT)
uci set network.ha=interface
uci set network.ha.device='mgmt0'
uci set network.ha.proto='static'
uci set network.ha.ipaddr="$HA_IP"
uci set network.ha.netmask='255.255.255.252'

# 5) DHCP Server Split-Scope anunciando VIP 192.168.10.1 como Gateway e DNS
uci set dhcp.lan=dhcp
uci set dhcp.lan.interface='lan'
uci set dhcp.lan.start="$DHCP_START"
uci set dhcp.lan.limit="$DHCP_LIMIT"
uci set dhcp.lan.leasetime='12h'
uci set dhcp.lan.ignore='0'
uci -q delete dhcp.lan.dhcp_option
uci add_list dhcp.lan.dhcp_option='3,192.168.10.1'
uci add_list dhcp.lan.dhcp_option='6,192.168.10.1'

# 6) Firewall: LAN -> WAN (wan + wan2), Zona HA e VRRP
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

# Liberar SSH (porta 22) apenas na br-lan (interface lan)
uci set dropbear.@dropbear[0].enable='1'
uci -q delete dropbear.@dropbear[0].Interface
uci set dropbear.@dropbear[0].Port='22'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci set dropbear.@dropbear[0].RootPasswordAuth='on'

# 7) mwan3 (Failover wan -> wan2; desabilita pbr para evitar conflito)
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

# 8) Keepalived (VRRP sincronizado entre LAN, WAN1 e WAN2 sobre a porta dedicada mgmt0 MGT)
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

# 9) Salvar, habilitar serviços e aplicar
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

## Verificação Pós-Configuração

```sh
# Conferir IPs, bridges e rotas
ip -br addr
ip route

# Conferir Multi-WAN (Cenários 6 e 7)
mwan3 status

# Conferir HA / VRRP (Cenários 5 e 7)
ip addr show dev br-lan | grep 192.168.10.1
logread | grep -i keepalived | tail -n 20
```
