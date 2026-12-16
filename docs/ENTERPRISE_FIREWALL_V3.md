# PA-200 Enterprise Firewall & NGFW/SOC Edition (Project v3.0 / v3.1)

> **Languages / Idiomas:** **English** | [Português](pt/ENTERPRISE_FIREWALL_V3.md) | [Español](es/ENTERPRISE_FIREWALL_V3.md)
>
> [Back to README](../README.md) | [Technical Details](TECHNICAL_DETAILS.md) | [Hardware Findings](HARDWARE_FINDINGS.md)

**Project v3.1 ("PA-200 NGFW / SOC Edition")** expands our **v3.0 Enterprise Firewall** release on OpenWrt 24.10 (Linux 6.6.159, MIPS64 big-endian) with **Next-Generation Firewall (NGFW) & SOC** capabilities — verified live on physical PA-200 hardware (2× 800 MHz CN6320, 4 GB / 8 GB ECC DDR3, SATA SSD).

---

## Enterprise Security, NGFW & SOC Stack (Preinstalled in v3.1)

| Capability | Packages Included | LuCI Menu / CLI | Default State |
| :--- | :--- | :--- | :--- |
| **IDS / IPS (Threat Prevention)** | `snort3` (`3.13.2.0`), `kmod-nft-queue`, `libdaq3` (`afpacket`/`nfq`/`pcap`), `luajit` | `/etc/config/snort` / `snort` | `standby` |
| **Behavioral IPS + Threat Intel** | `crowdsec` (`1.6.2`), `crowdsec-firewall-bouncer` (`0.0.31`), `luci-app-crowdsec-firewall-bouncer` | **Services → CrowdSec** / `cscli` | `standby` |
| **L7 DPI / App-ID Visibility** | `netifyd` (`4.4.7` / `nDPI 4.6.0`) | `netifyd --status` *(0.1% CPU, 19 MB RAM live)* | **RUNNING** |
| **Anti-ARP Spoofing & LAN Discovery** | `addrwatch`, `addrwatch-syslog`, `arp-scan`, `arp-scan-database` | `/etc/config/addrwatch` / `arp-scan -I br-lan -l` | `standby` |
| **Stateful Firewall & NAT** | `firewall4` (`nftables`), `conntrack` | **Network → Firewall** / `conntrack -L` | **RUNNING** |
| **IP / GeoIP Threat Blocklists** | `banip`, `luci-app-banip` | **Services → banIP** | `standby` |
| **DNS Security, DoH & Recursive DNSSEC** | `adblock`, `luci-app-adblock`, `https-dns-proxy`, `luci-app-https-dns-proxy`, `unbound-daemon`, `unbound-control`, `luci-app-unbound` | **Services → Adblock / HTTPS DNS Proxy / Recursive DNS** *(Unbound pre-set on port `5353`)* | DoH **RUNNING**, Adblock/Unbound `standby` |
| **Policy-Based Routing (PBR) & Multi-WAN** | `pbr`, `luci-app-pbr`, `mwan3`, `luci-app-mwan3` | **Services → Policy Routing** & **Network → MultiWAN Manager** | MWAN3 **RUNNING**, PBR `standby` |
| **Reverse Proxy & Automatic TLS** | `haproxy` (`3.0.25 LTS`), `acme`, `acme-acmesh`, `luci-app-acme` | **Services → ACME certs** / `/etc/haproxy.cfg` | `standby` |
| **Dynamic Routing (BGP / OSPF / Static)** | `frr` (`10.2.1`), `frr-watchfrr`, `frr-zebra`, `frr-bgpd`, `frr-ospfd` | `vtysh` (Cisco/Palo Alto-style CLI) | **RUNNING** |
| **Site-to-Site & Remote Access VPN** | **WireGuard** (`luci-proto-wireguard`), **OpenVPN** (`luci-app-openvpn`), **IPsec IKEv2** (`strongswan` + `strongswan-minimal` + `strongswan-swanctl` + **`luci-app-strongswan-swanctl`** + `kmod-ipt-ipsec`), **Tailscale-ready** (`kmod-tun`) | **VPN → IPsec / OpenVPN**, **Network → Interfaces**, `swanctl`, `wg` | strongSwan **RUNNING** |
| **High Availability (HA VRRP)** | `keepalived`, `keepalived-sync`, `luci-app-keepalived` | **Services → Keepalived** | `standby` |
| **SIEM, NetFlow & NOC Telemetry** | `rsyslog` (`8.2408`), `softflowd` (`1.1.0`), `snmpd-ssl` (`5.9.4`) + `luci-app-snmpd`, `vnstat2` + `luci-app-vnstat2`, `watchcat` + `luci-app-watchcat` | **Services → SNMPD / vnStat / Watchcat** / `/etc/rsyslog.conf` | vnStat2 **RUNNING**, SIEM/NetFlow/SNMP `standby` |
| **QoS / Bufferbloat Control** | `kmod-sched-cake`, `sqm-scripts`, `luci-app-sqm` | **Network → SQM QoS** | `standby` |
| **Per-IP Traffic & Hardware Graphs** | `nlbwmon` + `luci-app-nlbwmon`, `luci-app-statistics`, `collectd-mod-{cpu,memory,interface,load,conntrack,sensors}`, `lm-sensors` | **Statistics → Graphs** & **Services → Bandwidth Monitor** | **RUNNING** |
| **Appliance Health CLI Dashboard** | `/usr/bin/pa200-status` | `pa200-status` | Always ready |
| **HTTPS Management & Admin Tools** | `luci-ssl`, `luci-theme-material`, `luci-app-ddns`, `luci-app-wol`, `openssh-sftp-server`, `tcpdump`, `iperf3`, `mtr`, `htop`, `nano`, `curl` | **`https://192.168.1.1`** / SSH & SFTP | **RUNNING** |
| **Containers, USB & Mini-PCIe Wi-Fi** | LXC cgroups/namespaces (`veth`/`macvlan`/`br-netfilter`), USB `ext4`/`FAT32`/`exFAT`/`NTFS3`/4G/5G/GbE/Serial, Mini-PCIe Wi-Fi (`iwlwifi`, `ath9k`, `ath10k`, `mt76x2`) | **Network → Wireless** / [LXC Guide](LXC_CONTAINERS.md) | **RUNNING** |

---

## Enabling v3.1 NGFW / SOC Modules

All heavy or port-sensitive services ship cleanly in `standby` so first boot never conflicts with `dnsmasq` (port 53) or LuCI HTTPS (port 443):

1. **CrowdSec + Firewall Bouncer (Recommended — Low CPU, High Security):**
   ```sh
   cscli hub update
   cscli collections install crowdsecurity/linux crowdsecurity/sshd
   cscli machines add -a -f /etc/crowdsec/local_api_credentials.yaml --force
   /etc/init.d/crowdsec enable && /etc/init.d/crowdsec start
   cscli lapi status
   ```
   Then create a bouncer API key (`cscli bouncers add pa200-fw`) and configure it in LuCI under **Services → CrowdSec Firewall Bouncer**.
2. **Snort 3 (IDS or Inline IPS via `nfq`):**
   - Verified on MIPS64 with DAQ3 modules (`afpacket`, `nfq` with `fail_open`, `pcap`) and LuaJIT 2.1.
   - Configure `/etc/config/snort` (`mode 'ids'` for zero-latency passive alerting, or `mode 'ips'` for inline `NFQUEUE` blocking) and run `/etc/init.d/snort enable && /etc/init.d/snort start`.
3. **Unbound Recursive DNSSEC (Pre-staged on Port `5353`):**
   - Open **Services → Recursive DNS** in LuCI, verify `listen_port=5353`, enable Unbound, and optionally forward `dnsmasq` to `127.0.0.1#5353` for full recursive DNSSEC validation without breaking local LAN DHCP names.
4. **Netifyd (L7 DPI / App-ID) & `arp-scan`:**
   - `netifyd` runs automatically across `br-lan` and `lan0` (~0.1% CPU, ~19 MB RAM). Check live flow stats anytime with `netifyd --status`.
   - Scan LAN devices & vendors with `arp-scan -I br-lan -l`.
5. **Project v4.0 (`luci-app-pa200`) Now Included:** See [PA-200 Native LuCI Dashboard v4.0](PA200_LUCI_V4.md) for the unified browser dashboard (**PA-200 Appliance**) managing PA-200 hardware (dual-fan control, ECC EDAC, CPLD LEDs) and NGFW/SOC live telemetry (`Snort 3`, `CrowdSec`, `Netifyd`, `addrwatch`, `FRR`, `strongSwan`).

---

## Appliance Health Dashboard (`pa200-status`)

Log in over SSH or serial console (`9600 8-N-1`) and run:
```sh
pa200-status
```
It displays a live single-screen overview of:
- **CPU & SMP:** Dual-core `0-1` status, kernel version, load average, uptime.
- **ECC Memory:** Available/total RAM (4 GB or 8 GB) plus live hardware **EDAC `CE` / `UE`** counters.
- **Thermal & Dual-Fan Cooling:** CPU temp (`W83792G`), DIMM0/DIMM1 temps (`jc42`), `FAN2` primary PWM RPM, and `FAN1` auxiliary DC RPM.
- **CPLD Front-Panel LEDs:** Currently lit LEDs (`PWR`, `STATUS`, `FAN`, `TEMP`, `ALARM`, `HA`).
- **Interfaces & Mini-PCIe Wi-Fi:** Link status, negotiated speed, IPv4 addresses, and `phy0` radio status.
- **Firewall & Services:** Live conntrack session count plus running/standby state of `banip`, `adblock`, `mwan3`, `sqm`, `https-dns-proxy`, `nlbwmon`, `frr`, `strongswan`, `openvpn`, `tailscale`, `collectd`, and `pa200-fancontrol`.

---

## Recommended Post-Install Quick Setup

1. **Access LuCI over HTTPS:** Open **`https://192.168.1.1`** (accept the self-signed certificate on first visit) and set a strong `root` password immediately.
2. **Switch Theme (Optional):** Go to **System → System → Language and Style** and pick **Material** (or keep **Bootstrap**).
3. **Enable Threat Blocking (`banIP`):**
   - Go to **Services → banIP** — review your WAN interface (`lan0`), add any local/lab subnets you never want blocked to the **Allowlist**, select threat feeds (e.g., `firehol1`, `spamhaus`, `cinsscore`, `doh`, country GeoIP lists), and tick **Enabled → Save & Apply**.
4. **Enable DNS Security (`Adblock` + `HTTPS DNS Proxy`):**
   - **Services → HTTPS DNS Proxy** encrypts upstream DNS queries over DoH (Cloudflare / Quad9 / Google).
   - **Services → Adblock** enables DNS-level malware/tracker/ad sinkholing.
5. **View Live Hardware & Bandwidth Graphs:**
   - **Statistics → Graphs → Sensors** shows live historical graphs of the PA-200's **CPU temperature, DDR3 DIMM temperatures, voltages, and FAN1/FAN2 RPM**!
   - **Services → Bandwidth Monitor** (`nlbwmon`) breaks down traffic per LAN host and protocol.
6. **Optional One-Command Extras (pure userspace via `opkg`):**
   ```sh
   opkg update
   opkg install tailscale      # Zero-config WireGuard mesh VPN (kmod-tun already preinstalled!)
   opkg install lxc            # Linux Containers (all cgroups/veth/macvlan already preinstalled!)
   opkg install adguardhome    # Full AdGuard Home DNS UI (optional alternative to Adblock)
   ```
