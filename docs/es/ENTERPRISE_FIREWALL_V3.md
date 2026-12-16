# PA-200 Firewall Enterprise y Edición NGFW/SOC (Proyecto v3.0 / v3.1)

> **Languages / Idiomas:** [English](../ENTERPRISE_FIREWALL_V3.md) | [Português](../pt/ENTERPRISE_FIREWALL_V3.md) | **Español**
>
> [Volver al README](../../README.md) | [Detalles Técnicos](../TECHNICAL_DETAILS.md) | [Hallazgos de Hardware](../HARDWARE_FINDINGS.md)

El **Proyecto v3.1 ("PA-200 NGFW / SOC Edition")** amplía la edición **v3.0 Enterprise Firewall** en OpenWrt 24.10 (Linux 6.6.159, MIPS64 big-endian) con capacidades de **Firewall de Próxima Generación (NGFW) y SOC**, verificadas en hardware físico PA-200 (2× 800 MHz CN6320, 4 GB / 8 GB DDR3 ECC, SSD SATA).

---

## Stack de Seguridad Enterprise, NGFW y SOC (Preinstalado)

| Capacidad | Paquetes Incluidos | Menú LuCI / CLI | Estado Predeterminado |
| :--- | :--- | :--- | :--- |
| **IDS / IPS (Prevención de Amenazas)** | `snort3` (`3.13.2.0`), `kmod-nft-queue`, `libdaq3` (`afpacket`/`nfq`/`pcap`), `luajit` | `/etc/config/snort` / `snort` | `standby` |
| **IPS Comportamental + Threat Intel** | `crowdsec` (`1.6.2`), `crowdsec-firewall-bouncer`, `luci-app-crowdsec-firewall-bouncer` | **Servicios → CrowdSec** / `cscli` | `standby` |
| **L7 DPI / Visibilidad App-ID** | `netifyd` (`4.4.7` / `nDPI 4.6.0`) | `netifyd --status` *(~0,1% CPU, ~19 MB RAM)* | **RUNNING** |
| **Anti-ARP Spoofing y Descubrimiento LAN** | `addrwatch`, `addrwatch-syslog`, `arp-scan`, `arp-scan-database` | `/etc/config/addrwatch` / `arp-scan -I br-lan -l` | `standby` |
| **Firewall Stateful y NAT** | `firewall4` (`nftables`), `conntrack` | **Red → Firewall** / `conntrack -L` | **RUNNING** |
| **Listas de Bloqueo IP / GeoIP** | `banip`, `luci-app-banip` | **Servicios → banIP** | `standby` |
| **Seguridad DNS, DoH y DNSSEC Recursivo** | `adblock`, `https-dns-proxy`, `unbound-daemon`, `luci-app-unbound` | **Servicios → Adblock / HTTPS DNS Proxy / Recursive DNS** *(Unbound en puerto `5353`)* | DoH **RUNNING**, Adblock/Unbound `standby` |
| **Policy-Based Routing (PBR) y Multi-WAN** | `pbr`, `luci-app-pbr`, `mwan3`, `luci-app-mwan3` | **Servicios → Policy Routing** y **Red → MultiWAN Manager** | Según perfil `pa200-profile` |
| **Proxy Inverso y TLS Automático** | `haproxy` (`3.0 LTS`), `acme`, `acme-acmesh`, `luci-app-acme` | **Servicios → ACME certs** / `/etc/haproxy.cfg` | `standby` |
| **Enrutamiento Dinámico (BGP / OSPF)** | `frr` (`10.2.1`), `frr-watchfrr`, `frr-zebra`, `frr-bgpd`, `frr-ospfd` | `vtysh` (CLI estilo Cisco/Palo Alto) | Según perfil `pa200-profile` |
| **VPN Site-to-Site y Acceso Remoto** | **WireGuard**, **OpenVPN**, **IPsec IKEv2** (`strongswan` + `swanctl`), **Tailscale** (+ UI LuCI) | **VPN → IPsec / OpenVPN**, **Appliance PA-200 → Tailscale VPN** | `tailscale` listo |
| **Alta Disponibilidad (HA VRRP)** | `keepalived`, `keepalived-sync`, `luci-app-keepalived` | **Servicios → Keepalived** | `standby` |
| **SIEM, NetFlow y Telemetría NOC** | `rsyslog`, `softflowd`, `snmpd-ssl` + LuCI, `vnstat2` + LuCI, `watchcat` + LuCI | **Servicios → SNMPD / vnStat / Watchcat** / `/etc/rsyslog.conf` | vnStat2 **RUNNING** |
| **QoS / Control de Bufferbloat** | `kmod-sched-cake`, `sqm-scripts`, `luci-app-sqm` | **Red → SQM QoS** | `standby` |
| **Tráfico por IP y Gráficos de Hardware** | `nlbwmon` + LuCI, `luci-app-statistics`, `collectd` + `lm-sensors` | **Estadísticas → Gráficos** y **Servicios → Monitor de Banda** | **RUNNING** |
| **Panel CLI de Salud del Appliance** | `/usr/bin/pa200-status` | `pa200-status` | Siempre listo |
| **Gestión HTTPS y Herramientas Admin** | `luci-ssl`, `MaterialDark`, `ddns`, `wol`, `openssh-sftp-server`, `tcpdump`, `iperf3`, `mtr`, `htop`, `nano`, `curl` | **`https://192.168.1.1`** / SSH y SFTP | **RUNNING** |
| **Contenedores, USB y Wi-Fi Mini-PCIe** | LXC cgroups/namespaces, USB `ext4`/`FAT32`/`exFAT`/`NTFS3`/4G/5G/GbE/Serial, Wi-Fi Mini-PCIe (`iwlwifi`, `ath9k`, `ath10k`, `mt76x2`) | **Red → Wireless** / [Guía LXC](LXC_CONTAINERS.md) | **RUNNING** |

---

## Habilitar Módulos NGFW / SOC

Los servicios pesados o sensibles a puertos vienen en `standby` para que el primer arranque nunca entre en conflicto con `dnsmasq` (puerto 53) o LuCI HTTPS (puerto 443):

1. **CrowdSec + Firewall Bouncer (Recomendado — Bajo CPU, Alta Seguridad):**
   ```sh
   cscli hub update
   cscli collections install crowdsecurity/linux crowdsecurity/sshd
   cscli machines add -a -f /etc/crowdsec/local_api_credentials.yaml --force
   /etc/init.d/crowdsec enable && /etc/init.d/crowdsec start
   cscli lapi status
   ```
   Luego crea una clave API para el bouncer (`cscli bouncers add pa200-fw`) y configúrala en **Servicios → CrowdSec Firewall Bouncer**.
2. **Snort 3 (IDS o IPS Inline vía `nfq`):**
   - Verificado en MIPS64 con módulos DAQ3 (`afpacket`, `nfq` con `fail_open`, `pcap`) y LuaJIT 2.1.
   - Configura `/etc/config/snort` (`mode 'ids'` para alertas pasivas o `mode 'ips'` para bloqueo inline `NFQUEUE`) y ejecuta `/etc/init.d/snort enable && /etc/init.d/snort start`.
3. **Unbound DNSSEC Recursivo (Preconfigurado en el Puerto `5353`):**
   - Abre **Servicios → Recursive DNS** en LuCI, verifica `listen_port=5353`, habilita Unbound y opcionalmente reenvía `dnsmasq` a `127.0.0.1#5353`.
4. **Netifyd (L7 DPI / App-ID) y `arp-scan`:**
   - `netifyd` corre automáticamente en `br-lan` y `lan0` (~0,1% CPU, ~19 MB RAM). Consulta flujos con `netifyd --status`.
   - Escanea dispositivos en la LAN con `arp-scan -I br-lan -l`.
5. **Panel LuCI Nativo (`luci-app-pa200`):** Consulta [Panel LuCI Nativo PA-200](PA200_LUCI_V4.md) para gestión gráfica unificada del hardware y telemetría NGFW/SOC.

---

## Panel CLI de Salud (`pa200-status`)

Conéctate por SSH o consola serial (`9600 8-N-1`) y ejecuta:
```sh
pa200-status
```
Muestra en una sola pantalla: **CPU y SMP**, **Memoria ECC (EDAC `CE`/`UE`)**, **Térmica y Ventiladores (`FAN1`/`FAN2`)**, **LEDs CPLD**, **Interfaces y Wi-Fi Mini-PCIe** y el estado en vivo de los servicios de firewall, NGFW y LXC.

---

## Configuración Rápida Recomendada Post-Instalación

1. **Accede a LuCI por HTTPS:** Abre **`https://192.168.1.1`** y configura una contraseña segura para `root` de inmediato.
2. **Elige tu Perfil de Operación (`v5.4.0`):** Abre **Appliance PA-200 → Operation Profiles** (o ejecuta `pa200-profile apply home|homelab|corporate-smb|corporate-edge`) para activar solo los módulos que necesitas.
3. **Activa el Bloqueo de Amenazas (`banIP`):** En **Servicios → banIP**, revisa tu interfaz WAN (`lan0`), añade subredes locales a la **Allowlist**, selecciona listas de amenazas (`firehol1`, `spamhaus`, `cinsscore`, GeoIP) y guarda.
4. **Activa Seguridad DNS (`Adblock` + `HTTPS DNS Proxy`):** Cifra las consultas DNS con DoH y bloquea dominios maliciosos/anuncios a nivel DNS.
5. **Consulta Gráficos de Hardware y Ancho de Banda:** En **Estadísticas → Gráficos → Sensores** verás temperatura de CPU, DIMMs DDR3, voltajes y RPM de `FAN1`/`FAN2`.
