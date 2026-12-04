# PA-200 Enterprise Firewall Edition (Project v3.0)

> [Back to README](../README.md) | [Technical Details](TECHNICAL_DETAILS.md) | [Hardware Findings](HARDWARE_FINDINGS.md)

**Project v3.0 ("PA-200 Enterprise Firewall Edition")** builds on our hardware-complete **v2.0** OpenWrt 24.10 (Linux 6.6.159) PA-200 platform and turns the retired Palo Alto Networks PA-200 into a turnkey **enterprise-grade Linux Firewall & VPN Appliance** with HTTPS Web UI, Threat Intelligence IP/GeoIP blocking, DNS Security (Adblock + DoH), Multi-WAN Failover, Dynamic Routing (BGP/OSPF), IPsec/WireGuard/OpenVPN/Tailscale VPNs, Per-IP Traffic Accounting, and Real-Time Hardware Telemetry.

---

## Enterprise Security & Networking Stack (Preinstalled in v3.0)

| Capability | Packages Included | LuCI Menu / CLI |
| :--- | :--- | :--- |
| **Stateful Firewall & NAT** | `firewall4` (`nftables`), `conntrack` | **Network → Firewall** / `conntrack -L` |
| **Threat Intel & GeoIP Blocking (EDL-style)** | `banip`, `luci-app-banip` | **Services → banIP** *(standby by default)* |
| **DNS Security & Encrypted DNS (DoH)** | `adblock`, `luci-app-adblock`, `https-dns-proxy`, `luci-app-https-dns-proxy` | **Services → Adblock** & **HTTPS DNS Proxy** |
| **Multi-WAN Load Balancing & Failover** | `mwan3`, `luci-app-mwan3` (+ USB 4G/5G/Gigabit failover drivers) | **Network → MultiWAN Manager** |
| **Dynamic Routing (BGP / OSPF / Static)** | `frr`, `frr-zebra`, `frr-bgpd`, `frr-ospfd` | `vtysh` (Cisco/Palo Alto-style CLI) |
| **Site-to-Site & Remote Access VPN** | **WireGuard** (`luci-proto-wireguard`), **OpenVPN** (`luci-app-openvpn`), **IPsec IKEv2** (`strongswan-default`), **Tailscale-ready** (`kmod-tun` + `ca-bundle`) | **Network → Interfaces**, **VPN → OpenVPN**, `swanctl`, `wg` |
| **QoS / Bufferbloat Control** | `kmod-sched-cake`, `sqm-scripts`, `luci-app-sqm` | **Network → SQM QoS** |
| **Per-IP Traffic Accounting (ACC-style)** | `nlbwmon`, `luci-app-nlbwmon` | **Services → Bandwidth Monitor** |
| **Hardware & System Graphs** | `luci-app-statistics`, `collectd-mod-{cpu,memory,interface,load,conntrack,sensors}`, `lm-sensors` | **Statistics → Graphs** / `sensors` |
| **Appliance Health CLI Dashboard** | `/usr/bin/pa200-status` | `pa200-status` |
| **HTTPS Management & Admin Tools** | `luci-ssl`, `luci-theme-material`, `luci-app-ddns`, `luci-app-wol`, `openssh-sftp-server`, `tcpdump`, `iperf3`, `mtr`, `htop`, `nano`, `curl` | **`https://192.168.1.1`** / SSH & SFTP |
| **Containers & Storage** | Full LXC cgroups/namespaces (`veth`/`macvlan`/`br-netfilter`), USB `ext4`/`FAT32`/`exFAT`/`NTFS3` (`block-mount`) | `opkg update && opkg install lxc` |
| **Internal Mini-PCIe Wi-Fi** | `wpad-basic-mbedtls`, `iw`, `iwlwifi` (`iwl6000g2a`), `ath9k`, `ath10k` (`qca988x`), `mt76x2` | **Network → Wireless** |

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
