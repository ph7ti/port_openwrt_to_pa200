# PA-200 Firewall Enterprise & Edição NGFW/SOC (Projeto v3.0 / v3.1)

> **Languages / Idiomas:** [English](../ENTERPRISE_FIREWALL_V3.md) | **Português** | [Español](../es/ENTERPRISE_FIREWALL_V3.md)
>
> [Voltar ao README](../../README.md) | [Detalhes Técnicos](../TECHNICAL_DETAILS.md) | [Achados de Hardware](../HARDWARE_FINDINGS.md)

O **Projeto v3.1 ("PA-200 NGFW / SOC Edition")** expande a edição **v3.0 Enterprise Firewall** no OpenWrt 24.10 (Linux 6.6.159, MIPS64 big-endian) com recursos de **Firewall de Próxima Geração (NGFW) & SOC** — verificados ao vivo em hardware PA-200 físico (2× 800 MHz CN6320, 4 GB / 8 GB DDR3 ECC, SSD SATA).

---

## Stack de Segurança Enterprise, NGFW & SOC (Pré-instalado)

| Capacidade | Pacotes Incluídos | Menu LuCI / CLI | Estado Padrão |
| :--- | :--- | :--- | :--- |
| **IDS / IPS (Prevenção de Ameaças)** | `snort3` (`3.13.2.0`), `kmod-nft-queue`, `libdaq3` (`afpacket`/`nfq`/`pcap`), `luajit` | `/etc/config/snort` / `snort` | `standby` |
| **IPS Comportamental + Threat Intel** | `crowdsec` (`1.6.2`), `crowdsec-firewall-bouncer`, `luci-app-crowdsec-firewall-bouncer` | **Serviços → CrowdSec** / `cscli` | `standby` |
| **L7 DPI / Visibilidade App-ID** | `netifyd` (`4.4.7` / `nDPI 4.6.0`) | `netifyd --status` *(~0,1% CPU, ~19 MB RAM)* | **RUNNING** |
| **Anti-ARP Spoofing & Descoberta LAN** | `addrwatch`, `addrwatch-syslog`, `arp-scan`, `arp-scan-database` | `/etc/config/addrwatch` / `arp-scan -I br-lan -l` | `standby` |
| **Firewall Stateful & NAT** | `firewall4` (`nftables`), `conntrack` | **Rede → Firewall** / `conntrack -L` | **RUNNING** |
| **Listas de Bloqueio IP / GeoIP** | `banip`, `luci-app-banip` | **Serviços → banIP** | `standby` |
| **Segurança DNS, DoH & DNSSEC Recursivo** | `adblock`, `https-dns-proxy`, `unbound-daemon`, `luci-app-unbound` | **Serviços → Adblock / HTTPS DNS Proxy / Recursive DNS** *(Unbound na porta `5353`)* | DoH **RUNNING**, Adblock/Unbound `standby` |
| **Policy-Based Routing (PBR) & Multi-WAN** | `pbr`, `luci-app-pbr`, `mwan3`, `luci-app-mwan3` | **Serviços → Policy Routing** & **Rede → MultiWAN Manager** | Conforme perfil `pa200-profile` |
| **Proxy Reverso & TLS Automático** | `haproxy` (`3.0 LTS`), `acme`, `acme-acmesh`, `luci-app-acme` | **Serviços → ACME certs** / `/etc/haproxy.cfg` | `standby` |
| **Roteamento Dinâmico (BGP / OSPF)** | `frr` (`10.2.1`), `frr-watchfrr`, `frr-zebra`, `frr-bgpd`, `frr-ospfd` | `vtysh` (CLI estilo Cisco/Palo Alto) | Conforme perfil `pa200-profile` |
| **VPN Site-to-Site & Acesso Remoto** | **WireGuard**, **OpenVPN**, **IPsec IKEv2** (`strongswan` + `swanctl`), **Tailscale** (+ UI LuCI) | **VPN → IPsec / OpenVPN**, **Appliance PA-200 → Tailscale VPN** | `tailscale` pronto |
| **Alta Disponibilidade (HA VRRP)** | `keepalived`, `keepalived-sync`, `luci-app-keepalived` | **Serviços → Keepalived** | `standby` |
| **SIEM, NetFlow & Telemetria NOC** | `rsyslog`, `softflowd`, `snmpd-ssl` + LuCI, `vnstat2` + LuCI, `watchcat` + LuCI | **Serviços → SNMPD / vnStat / Watchcat** / `/etc/rsyslog.conf` | vnStat2 **RUNNING** |
| **QoS / Controle de Bufferbloat** | `kmod-sched-cake`, `sqm-scripts`, `luci-app-sqm` | **Rede → SQM QoS** | `standby` |
| **Tráfego por IP & Gráficos de Hardware** | `nlbwmon` + LuCI, `luci-app-statistics`, `collectd` + `lm-sensors` | **Estatísticas → Gráficos** & **Serviços → Monitor de Banda** | **RUNNING** |
| **Painel CLI de Saúde do Appliance** | `/usr/bin/pa200-status` | `pa200-status` | Sempre pronto |
| **Gerenciamento HTTPS & Ferramentas Admin** | `luci-ssl`, `MaterialDark`, `ddns`, `wol`, `openssh-sftp-server`, `tcpdump`, `iperf3`, `mtr`, `htop`, `nano`, `curl` | **`https://192.168.1.1`** / SSH & SFTP | **RUNNING** |
| **Containers, USB & Wi-Fi Mini-PCIe** | LXC cgroups/namespaces, USB `ext4`/`FAT32`/`exFAT`/`NTFS3`/4G/5G/GbE/Serial, Wi-Fi Mini-PCIe (`iwlwifi`, `ath9k`, `ath10k`, `mt76x2`) | **Rede → Wireless** / [Guia LXC](LXC_CONTAINERS.md) | **RUNNING** |

---

## Habilitando Módulos NGFW / SOC

Todos os serviços pesados ou sensíveis a portas vêm em `standby` para que o primeiro boot nunca conflite com `dnsmasq` (porta 53) ou LuCI HTTPS (porta 443):

1. **CrowdSec + Firewall Bouncer (Recomendado — Baixo uso de CPU, Alta Segurança):**
   ```sh
   cscli hub update
   cscli collections install crowdsecurity/linux crowdsecurity/sshd
   cscli machines add -a -f /etc/crowdsec/local_api_credentials.yaml --force
   /etc/init.d/crowdsec enable && /etc/init.d/crowdsec start
   cscli lapi status
   ```
   Em seguida, crie uma chave de API para o bouncer (`cscli bouncers add pa200-fw`) e configure-a em **Serviços → CrowdSec Firewall Bouncer**.
2. **Snort 3 (IDS ou IPS Inline via `nfq`):**
   - Verificado em MIPS64 com módulos DAQ3 (`afpacket`, `nfq` com `fail_open`, `pcap`) e LuaJIT 2.1.
   - Configure `/etc/config/snort` (`mode 'ids'` para alertas passivos sem latência, ou `mode 'ips'` para bloqueio inline via `NFQUEUE`) e execute `/etc/init.d/snort enable && /etc/init.d/snort start`.
3. **Unbound DNSSEC Recursivo (Pré-configurado na Porta `5353`):**
   - Abra **Serviços → Recursive DNS** no LuCI, confirme `listen_port=5353`, habilite o Unbound e opcionalmente encaminhe o `dnsmasq` para `127.0.0.1#5353`.
4. **Netifyd (L7 DPI / App-ID) e `arp-scan`:**
   - `netifyd` monitora automaticamente `br-lan` e `lan0` (~0,1% CPU, ~19 MB RAM). Consulte os fluxos com `netifyd --status`.
   - Mapeie dispositivos na LAN com `arp-scan -I br-lan -l`.
5. **Painel LuCI Nativo (`luci-app-pa200`):** Veja [Painel LuCI Nativo PA-200](PA200_LUCI_V4.md) para controle gráfico unificado de hardware e telemetria NGFW/SOC.

---

## Painel CLI de Saúde (`pa200-status`)

Acesse via SSH ou console serial (`9600 8-N-1`) e execute:
```sh
pa200-status
```
Exibe em tela única: **CPU & SMP**, **Memória ECC (EDAC `CE`/`UE`)**, **Térmica e Ventoinhas (`FAN1`/`FAN2`)**, **LEDs CPLD**, **Interfaces & Wi-Fi Mini-PCIe** e estado ao vivo de todos os serviços de firewall, NGFW e LXC.

---

## Configuração Rápida Recomendada Pós-Instalação

1. **Acesse o LuCI via HTTPS:** Abra **`https://192.168.1.1`** e defina uma senha forte para `root` imediatamente.
2. **Escolha seu Perfil de Operação (`v5.4.0`):** Acesse **Appliance PA-200 → Operation Profiles** (ou execute `pa200-profile apply home|homelab|corporate-smb|corporate-edge`) para ativar apenas os módulos necessários ao seu cenário.
3. **Ative o Bloqueio de Ameaças (`banIP`):** Em **Serviços → banIP**, revise a interface WAN (`lan0`), adicione sub-redes locais na **Allowlist**, escolha as listas de ameaças (`firehol1`, `spamhaus`, `cinsscore`, GeoIP) e clique em **Salvar e Aplicar**.
4. **Ative a Segurança DNS (`Adblock` + `HTTPS DNS Proxy`):** Criptografe o DNS via DoH e bloqueie domínios maliciosos/anúncios no nível DNS.
5. **Acompanhe Gráficos de Hardware e Banda:** Em **Estatísticas → Gráficos → Sensores**, acompanhe temperatura da CPU, DIMMs DDR3, tensões e RPM de `FAN1`/`FAN2`.
