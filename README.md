# OpenWrt 24.10 for Palo Alto Networks PA-200 — Enterprise Firewall, NGFW, LuCI & LXC Edition (v5.4.0)

> **Languages / Idiomas:** **English** | [Português (Guia Completo)](docs/pt/GUIA.md) | [Español (Guía Completa)](docs/es/GUIA.md)

[![Project Version](https://img.shields.io/badge/Project-v5.4.0%20Profiles%20%2B%20OTA%20%2B%20Tailscale%20UI%20%2B%20LXC-brightgreen.svg)](https://github.com/ph7ti/port_openwrt_to_pa200/releases/tag/v5.4.0)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![OpenWrt](https://img.shields.io/badge/OpenWrt-24.10%20%2F%20Linux%206.6-00B5E2.svg)](https://openwrt.org/)
[![Target](https://img.shields.io/badge/Target-octeon%20(MIPS64)-orange.svg)](openwrt-pa200/)

Give retired **Palo Alto Networks PA-200** enterprise firewalls a second life with modern **OpenWrt 24.10 (Linux 6.6.159)** — **without modifying the stock U-Boot NOR flash** (zero brick risk, instant revert by swapping back the original SSD).

---

## Highlights

- **Zero U-Boot Flash Modification:** Exploits the stock PanOS U-Boot fallback (`ide 2:1 /boot/vmlinux.oct2-mp`) for automatic 5-second power-on boot. Reinstalling the original Virtium SSD restores stock PAN-OS immediately.
- **Dual-Core SMP & Full ECC RAM Support:** Both **Cavium OCTEON II CN6320 cores (2× 800 MHz)** are online (`0-1`), using the full SATA SSD (~14.4 GiB `ext4` rootfs on stock 16 GB SSD, or larger SATA SSDs) and automatically unlocking **all installed ECC DDR3 RAM** (tested with both **4 GB** stock and **8 GB** upgraded with a second DIMM, plus upstream EDAC `grain=8` warning fix!).
- **Dual-Fan Variable Thermal Control & Sensors:** Winbond `W83792G` (`0-002c`) + dual DDR3 DIMM `jc42` (`0-0018`, `0-0019`) sensors with `pa200-fancontrol` UCI daemon:
  - **Primary Fan (`FAN2` / `Q10`):** low-frequency PWM quirk (`0x82 = 0xff`, ~23 Hz) — quiet **~2,720 RPM** at idle ramping smoothly to **4,115 RPM** under load (2 °C hysteresis + 100% fail-safe).
  - **Auxiliary 2nd Fan Header (`FAN1` / `Q23`, next to DDR3 `J10`):** unlocked via DC mode (`pwm1_mode = 0`, ~4,100–4,300 RPM) — supports `auto` (thermal boost ≥ 55 °C), `always`, or `off` via UCI!
- **Full Front-Panel CPLD LED Support (11 Native Linux LEDs):** Reverse-engineered Lattice `LCMXO640C` CPLD on Bootbus CS2 (`0x1b040000`) exposed as `/sys/class/leds/pa200:*` — `STATUS` glows amber during boot and turns solid green when ready; `FAN`, `TEMP`, and `ALARM` reflect live hardware health; all 11 LEDs are configurable in LuCI.
- **Power-Optimized Kernel:** Eliminated the 1,000 IRQ/s `oct_ilm` wakeups, enabled tickless idle (`CONFIG_NO_HZ_IDLE`), PCIe ASPM `powersave`, dual-core `r4k_wait` idle, and reduced idle fan speed.
- **All 5 RJ-45 Ethernet Ports Working with Factory MACs:**
  - `mgmt0`: **Broadcom BCM5241** (10/100 MII) — LAN (`br-lan`, `192.168.1.1`)
  - `lan0`: **Marvell 88E1240** (10/100/1000 SGMII) — WAN (DHCP)
  - `lan1`, `lan2`, `lan3`: **Marvell 88E1240** (10/100/1000 SGMII) — LAN (`br-lan`, `192.168.1.1`)
- **Operation Profiles / Presets & Smart Conflict Guard (New in v5.4.0):** New **PA-200 Appliance → Operation Profiles** screen + `pa200-profile` CLI lets you switch in 1 click (zero reboot, zero config loss) between **Home / Residential**, **Homelab / Prosumer** (default), **Corporate SMB / NGFW**, and **Corporate Edge / HA** — keeping all packages installed while disabling unused/heavy daemons (`FRR`, `Keepalived`, `Snort`, `SNMP`, `IPsec`, `OpenVPN`) and automatically preventing `mwan3` ↔ `pbr` routing conflicts.
- **Dashboard CPU %, Visual Tailscale UI, Short Stats Intervals & RRD Retention, Crontab Builder, Precise Processes & HTTPS TTY (v5.3.0):**
  - **Live CPU % Card** in **PA-200 Appliance → Dashboard** (with per-core C0/C1 breakdown, User/Sys/I/O stats, and progress bar matching the Memory card).
  - **Preinstalled Tailscale + Visual LuCI UI (`PA-200 Appliance → Tailscale VPN`):** 1-click Login URL or Auth Key authentication, Exit Node, Subnet Router advertising, MagicDNS, SSH toggle, and live Tailnet Peers table.
  - **Statistics (`luci-app-statistics`):** Short graph intervals (**`5min`, `15min`, `30min`, `1hour`**) + **Database Retention & Size Limit** policy (`days`/`weeks`/`months`/`years` + circular pruning when approaching max MB via `pa200-rrd-enforce`).
  - **Visual Scheduled Tasks (`System → Scheduled Tasks`):** Interactive `crontab.guru`-style schedule builder with presets, natural-language preview, next 3 run times, and 1-click insert.
  - **Precise Process Monitor (`Status → Processes`):** Replaces BusyBox `top` integer rounding (`0%` on 8 GB RAM) with direct `/proc` decimal `%CPU` (1 decimal) and `%MEM` + physical RSS MB (2 decimals) + sorting & search.
  - **HTTPS Web Terminal (`ttyd`):** Automatically enables TLS using `/etc/uhttpd.crt` + `/etc/uhttpd.key` on port `7681`, eliminating browser *Mixed Active Content* blocks under HTTPS LuCI.
  - **LXC Persistent Host Data Directory & Storage Notice:** Optional host bind-mount (`--data-dir /srv/lxc-data/<name>` → `/data`) that survives container deletion/reprovisioning, plus clear shared SSD storage visibility in container creation modals.
- **PA-200 Online Firmware Updater (OTA) & Hardened Swapfile Sysupgrade (v5.2.0):** New **PA-200 Appliance → Online Update** submenu checks GitHub Releases every 24 hours (and on demand), displays release notes, strictly verifies `SHA256SUMS` + `sysupgrade -T`, and upgrades in 1 click (optional opt-in unattended auto-apply). `platform_pre_upgrade()` automatically stops active LXC containers and runs `swapoff -a` before `switch_to_ramfs()`, fixing `/dev/sda2` `resize2fs` expansion when `/swapfile` is active!
- **Decoupled Community Scripts / LXC App Store (`ph7ti/octeon-openwrt-scripts`, New in v5.2.0, [Details](docs/COMMUNITY_SCRIPTS.md)):** Inspired by Proxmox Helper-Scripts (`community-scripts.org`), the **81 E2E-tested self-hosted services across 10 categories** now live in the independent hardware-agnostic repository [**`ph7ti/octeon-openwrt-scripts`**](https://github.com/ph7ti/octeon-openwrt-scripts) so firmware/kernel releases and container scripts evolve independently. Syncing downloads **only `catalog.json` (`< 2s`)**, individual recipes download **on demand** when you click Deploy (internet required), and a WAN hotplug hook automatically pre-fetches and strips the **2.2 MB OpenWrt Lite** base rootfs in the background as soon as the PA-200 goes online!
- **Native LXC Container Platform & Auto-Attach Web Terminal v5.0.1 ([Details](docs/LXC_CONTAINERS.md)):** Dedicated top-level **`Containers (LXC)`** LuCI menu with 1-click native `mips64` big-endian provisioning (**OpenWrt 24.10**, **Gentoo Linux `mips3_n64-openrc`**, **Alpine 3.14**, and **Custom URL/USB** including **32-bit O32 Debian 10 Buster** unlocked via **`CONFIG_MIPS32_O32=y`**!), separate **Default Gateway** and **DNS Server(s)** fields, preinstalled full LXC CLI + GNU `tar`/`gzip`/`xz`, live lifecycle control (`Console`/`Exec`/`Start`/`Stop`/`Freeze`/`Clone`/`Destroy`/Config Editor/Autostart), and LAN-only interactive **Web Terminal (`ttyd`)** with **1-click automatic `lxc-attach`** (`pa200-lxc-console` via `?arg=<container>`).
- **Safe Swapfile Management & Instant Web UI Sysupgrade (New in v5.0.1):** **System → Mount Points** replaces risky raw-device SWAP selection with a clean persistent **`/swapfile`** size-only configurator (`pa200-swapfile`); Web UI `sysupgrade` validation runs in `<1s` (preventing LuCI XHR timeouts and 5s `octeon_wdt` hardware watchdog resets), automatically preserves **8 GB RAM** (`mem=0`), auto-expands `/dev/sda2` via `resize2fs`, and restores config from `/dev/sda1` via `79_move_config`.
- **No-Disassembly TFTP + USB Installer & USB Auto-Provisioner v4.2 ([Details](docs/USB_AND_TFTP_INSTALL_V4_2.md)):** Install OpenWrt onto a sealed stock PAN-OS PA-200 **without opening the chassis** using our lightweight **`pa200-tftp-installer.elf` (~16 MiB)** + `pa200-install-from-usb` (with optional compressed stock PAN-OS SSD backup & restore!), and perform future offline/zero-touch firmware upgrades via USB from **PA-200 Appliance → USB Provisioner** or headless `AUTO_FLASH_YES` + SHA256 verification.
- **Native LuCI Appliance Command Center v4.2 (`luci-app-pa200` + `MaterialDark` + Multilingual UI, [Details](docs/PA200_LUCI_V4.md)):** Dedicated **PA-200 Appliance** menu in LuCI (`https://192.168.1.1`) featuring an interactive front-panel CPLD LED & RJ-45 bezel visualizer, live ECC EDAC & W83792G voltage/thermal monitoring, graphical dual-fan curve control (`/etc/config/pa200_fan`), unified Start/Stop/Restart service matrix, **Unified Load Balancer** (Multi-WAN `mwan3` policy/WAN2 wizard + `HAProxy 3.0` L4/L7 pool manager & live stats), **USB Provisioner**, real-time NGFW/SOC telemetry (`Netifyd` DPI, `Snort 3`, `CrowdSec`, `addrwatch` + active `arp-scan`, `FRR`, `strongSwan`), **MaterialDark** dark theme, preinstalled LuCI languages (**English, Português BR/PT, Español, 日本語, 中文**), and XZ-compressed recovery `initramfs`.
- **Enterprise Firewall & NGFW/SOC Suite v3.1 ([Details](docs/ENTERPRISE_FIREWALL_V3.md)):**
  - **NGFW Threat Prevention & DPI (New in v3.1):** **Snort 3** (`3.13.2` IDS/IPS with LuaJIT + DAQ3 `afpacket`/`nfq` + `kmod-nft-queue`), **CrowdSec** (`1.6.2` behavioral IPS + `crowdsec-firewall-bouncer` + LuCI), **Netifyd** (`4.4.7` / `nDPI 4.6` L7 App-ID DPI — 0.1% CPU / 19 MB RAM live!), and **addrwatch + arp-scan** (ARP spoofing & rogue MAC detection).
  - **Threat Intel, DNSSEC & Routing Policies:** `banIP` (GeoIP & threat blocklists over `nftables`), `Adblock` + `HTTPS DNS Proxy` (DoH), **Unbound** recursive DNSSEC/DoT (+ LuCI, pre-configured on port `5353` standby), **PBR** Policy-Based Routing (+ LuCI), **ACME** Let's Encrypt TLS (+ LuCI), **HAProxy 3.0 LTS**, `mwan3` Multi-WAN, and `FRR` (**BGP / OSPF / Zebra + `vtysh`**).
  - **Complete VPN Suite:** **WireGuard** (+ LuCI), **OpenVPN** (+ LuCI), **IPsec IKEv2** (`strongSwan 5.9` + **`luci-app-strongswan-swanctl`**), and **Tailscale-ready** (`kmod-tun` + `ca-bundle`).
  - **SOC Telemetry, HA & HTTPS UI:** `https://192.168.1.1` (`luci-ssl` + Material theme), **Keepalived** HA VRRP (+ LuCI), **rsyslog** (SIEM forwarding), **softflowd** (NetFlow/IPFIX), **SNMPv3** (`snmpd-ssl` + LuCI), **vnStat2** (+ LuCI), **Watchcat** (+ LuCI), `LuCI Statistics` (`collectd` + `lm-sensors`), `nlbwmon`, **SQM/CAKE**, **`pa200-status`** CLI appliance dashboard, `DDNS`, `WoL`, `SFTP`, `tcpdump`, `iperf3`, `mtr`, `htop`, `nano`, `curl`.
- **Internal Mini-PCIe Slot (`PCIe Port 0`) Wi-Fi Ready:** Verified live on the PA-200's soldered Mini-PCIe slot (`358 RB` / `J5-1`) — includes `wpad-basic-mbedtls`, `iw`, `kmod-iwlwifi` (+ `iwl6000g2a` firmware for Intel Centrino 6205), `kmod-ath9k`, `kmod-ath10k` (`qca988x`), and `kmod-mt76x2` so you can add an internal Mini-PCIe Wi-Fi card + external antennas!
- **Peripherals, Containers & Versatile USB:** Silicon Image SiI3132 SATA II (`sata_sil24`), USB 2.0 host (`EHCI`/`OHCI` + USB storage `ext4`/`FAT32`/`exFAT`/`NTFS3`, USB 4G/5G tethering & Gigabit WAN failover `cdc_ether`/`rndis`/`r8152`/`ax88179`, USB-Serial console server `ftdi`/`cp210x`/`ch341`), I2C buses, X1226 RTC (`rtc0`), Octeon Watchdog, Hardware RNG, **LXC container-ready** (all 9 cgroup controllers, namespaces, `veth`, `macvlan`, `br-netfilter`), LACP bonding/GRE/VXLAN/`nft-tproxy`/`nft-bridge`, and fixed `sysupgrade`.

---

## Screenshots & Hardware Proof

All screenshots below were captured live from a real **Palo Alto Networks PA-200** running **OpenWrt 24.10 (`v5.4.0`)** with the preinstalled **MaterialDark** theme.

### PA-200 Appliance Dashboard (Exclusive Menu)
Live front-panel CPLD LED & RJ-45 bezel visualizer, dual-core CPU % card, 8 GB ECC DDR3 EDAC telemetry, dual-fan W83792G thermal sensors, SSD storage, and voltage rails:

![PA-200 Appliance Dashboard](docs/screenshots/01_pa200_dashboard.png)

### Exclusive PA-200 Menus & Built-In Tools

| Operation Profiles & Smart Conflict Guard | Tailscale Mesh VPN (Visual LuCI UI) |
| :---: | :---: |
| ![Operation Profiles](docs/screenshots/02_pa200_profiles.png) | ![Tailscale VPN](docs/screenshots/03_pa200_tailscale.png) |
| **Online Firmware Updater (OTA + SHA-256)** | **LXC App Store (`ph7ti/octeon-openwrt-scripts`)** |
| ![PA-200 Online Update](docs/screenshots/04_pa200_ota.png) | ![LXC App Store](docs/screenshots/05_lxc_appstore.png) |

### Monitoring, Statistics & System Enhancements

| Statistics (Short Intervals + RRD Retention Policy) | Visual Scheduled Tasks (`crontab.guru`-style) |
| :---: | :---: |
| ![Statistics & RRD Retention](docs/screenshots/06_statistics_graphs.png) | ![Visual Crontab Builder](docs/screenshots/07_crontab_builder.png) |

**Precise Process Monitor (`Status → Processes` — direct `/proc` decimal `%CPU` & `%MEM` / RSS MB):**

![Precise Process Monitor](docs/screenshots/08_processes_monitor.png)

### Real Hardware CLI Proof (`ssh root@pa200`)
Verbatim SSH output from the live appliance proving `Palo Alto Networks PA-200` device-tree model, `Linux 6.6.159 mips64` SMP kernel, dual-core `Cavium Octeon II` CPU, `7948 MB` ECC DDR3 RAM with EDAC, `W83792G` dual-fan cooling, Lattice CPLD LEDs, `mgmt0`/`lan0`–`lan3` + Mini-PCIe Wi-Fi, and `pa200-status` live telemetry:

![PA-200 Real Hardware CLI Proof](docs/screenshots/09_cli_hardware.png)

---

## Quick Start

### Option A — Use Prebuilt Release Binaries (Fastest)

1. Connect a **spare 2.5" SATA SSD** to your Linux PC via SATA or a SATA-to-USB adapter and identify its device name (`lsblk`).
2. Run the flash script — it **automatically downloads and SHA-256 verifies** the latest [GitHub Release](https://github.com/ph7ti/port_openwrt_to_pa200/releases) (`openwrt-octeon-generic-paloalto_pa200-ext4-sysupgrade.tar.gz`) into `./release/` and prompts for installed RAM (press **Enter** for the stock **4 GB** default, or choose **8 GB** / **auto**):
   ```bash
   sudo ./scripts/flash_pa200_ssd.sh /dev/sdX
   # Non-interactive / specific release examples:
   # sudo ./scripts/flash_pa200_ssd.sh /dev/sdX --ram 4
   # sudo ./scripts/flash_pa200_ssd.sh /dev/sdX --ram 8 --version v5.4.0
   ```
   *(For no-disassembly USB/TFTP provisioning on Linux, `./scripts/prepare_pa200_usb.sh` also auto-downloads the latest release. On **Windows**, use `.\scripts\provision_pa200_windows.ps1` for native USB provisioning or WSL2 SSD flashing!)*
3. Install the SSD inside the PA-200, power it on, and connect to **`https://192.168.1.1`** (LuCI) or `ssh root@192.168.1.1` on ports **`MGMT`**, **`lan1`**, **`lan2`**, or **`lan3`**.

### Option B — Build & Customize from Source

```bash
# 1. Install host build dependencies (Debian / Ubuntu)
sudo apt update && sudo apt install -y \
  build-essential flex bison g++ gawk gettext git libncurses-dev \
  libssl-dev python3-setuptools rsync swig unzip zlib1g-dev file wget

# 2. Clone OpenWrt 24.10, apply the PA-200 port, and compile
make build
# (Or run `make menuconfig` to customize packages before compiling)

# 3. Flash the target SATA SSD
sudo make flash DEV=/dev/sdX
```

---

## Documentation Index

| Document | Description |
| :--- | :--- |
| [User Guide (English)](docs/en/GUIDE.md) | Step-by-step tutorial from opening the chassis to first boot, LuCI, SSH & reverting |
| [Guia de Uso (Português)](docs/pt/GUIA.md) | Tutorial passo a passo completo em português (abertura do chassi até o primeiro uso) |
| [Guía de Uso (Español)](docs/es/GUIA.md) | Tutorial paso a paso completo en español (apertura del chasis hasta el primer uso) |
| [Initial Config Scenarios (EN)](docs/INITIAL_CONFIG_SCENARIOS.md) · [PT](docs/pt/INITIAL_CONFIG_SCENARIOS.md) · [ES](docs/es/INITIAL_CONFIG_SCENARIOS.md) | 7 copy-paste UCI templates for Router + Wi-Fi, Static/DHCP WAN, Multi-WAN (`mwan3`), and 2× PA-200 HA (`Keepalived` VRRP) |
| [No-Disassembly TFTP + USB Install (EN)](docs/USB_AND_TFTP_INSTALL_V4_2.md) · [PT](docs/pt/USB_AND_TFTP_INSTALL_V4_2.md) · [ES](docs/es/USB_AND_TFTP_INSTALL_V4_2.md) | Install OpenWrt without opening the chassis (`pa200-tftp-installer.elf`), PAN-OS backup/restore & USB Auto-Provisioner |
| [Native LuCI Dashboard v4.2 (EN)](docs/PA200_LUCI_V4.md) · [PT](docs/pt/PA200_LUCI_V4.md) · [ES](docs/es/PA200_LUCI_V4.md) | Native `luci-app-pa200` web UI (`MaterialDark`, Load Balancer, USB Provisioner, Dual-Fan, CPLD LEDs & NGFW/SOC telemetry) |
| [Enterprise Firewall v3.0 / v3.1 (EN)](docs/ENTERPRISE_FIREWALL_V3.md) · [PT](docs/pt/ENTERPRISE_FIREWALL_V3.md) · [ES](docs/es/ENTERPRISE_FIREWALL_V3.md) | Complete security stack (`Snort 3`, `CrowdSec`, `Netifyd`, `banIP`, `Adblock`, `DoH`, `Unbound`, `FRR`, `strongSwan`, `pa200-status`) |
| [Community Scripts / LXC App Store (EN)](docs/COMMUNITY_SCRIPTS.md) · [PT](docs/pt/COMMUNITY_SCRIPTS.md) · [ES](docs/es/COMMUNITY_SCRIPTS.md) | 1-click self-hosted `mips64` LXC apps synced from `ph7ti/octeon-openwrt-scripts` |
| [LXC Containers Guide (EN)](docs/LXC_CONTAINERS.md) · [PT](docs/pt/LXC_CONTAINERS.md) · [ES](docs/es/LXC_CONTAINERS.md) | Step-by-step tutorial for running **OpenWrt Lite**, **Gentoo**, **Alpine**, and **Debian** LXC containers on PA-200 (`mips64`) |
| [Technical Details](docs/TECHNICAL_DETAILS.md) | Deep dive into everything modified (DTS, SMP, `mem=` fix, `sata_sil24`, W83792G fan PWM, CPLD LEDs, power tuning) |
| [Hardware Findings](docs/HARDWARE_FINDINGS.md) | Complete board reverse engineering, chip BOM, photos, MDIO/I2C/CPLD/MTD maps & 8 GB RAM upgrade |
| [PA-220 Feasibility Study (On Hold)](docs/PA220_FEASIBILITY.md) | Hardware comparison and OpenWrt feasibility analysis for the quad-core CN7130 Palo Alto PA-220 |
| [Notes for Other Ports](docs/NOTES_FOR_OTHER_PORTS.md) | Reusable lessons for porting OpenWrt to other Cavium Octeon enterprise appliances |

---

## Tested Hardware & Known Limitations

- **Tested Unit:** Palo Alto Networks **PA-200** — Board `MERLIN` rev `1.0`, SoC `OCTEON CN6320-AAP pass 2.2` (dual-core 800 MHz), `U-Boot 4.1.6.0-7` (Apr 2012), 4 GB & 8 GB ECC DDR3 RAM, Virtium StorFly 16 GB SATA SSD, Intel Centrino Advanced-N 6205 Mini-PCIe Wi-Fi, dual 40 mm 3-pin fans (`FAN2` + `FAN1`).
- **Known Limitations (see [Technical Details](docs/TECHNICAL_DETAILS.md#known-limitations--caveats)):**
  - **Newer PA-200 revisions (CN6220 / U-Boot 8.x):** Not yet verified; always test on a **spare SSD** first and keep a backup of the original SSD.
  - **I2C-0 address `0x61` warning:** Do **not** probe `0x61` on I2C bus 0 with `i2cget`/`i2cdump` — it can wedge the I2C bus until a physical power cycle.
  - **Harmless boot warning:** `** Bad partition - ide 2:6 **` during U-Boot startup is **expected** — it triggers automatic fallback to partition 1 (`ide 2:1`) without modifying U-Boot Flash.

---

## Repository Structure

```text
.
├── LICENSE                         # MIT License
├── Makefile                        # High-level build / release / flash targets
├── README.md                       # Project overview (this file)
├── openwrt-pa200/
│   ├── OPENWRT_COMMIT              # Tested upstream OpenWrt 24.10 commit hash
│   ├── pa200.config                # Full OpenWrt .config seed (LuCI, VPN, SQM, LXC, USB, Wi-Fi)
│   ├── paloalto-pa200-openwrt-24.10.patch  # Complete diff against OpenWrt 24.10
│   └── files/                      # PA-200 DTS, kernel patches (410/411/412) & base-files (fan/LEDs)
├── scripts/
│   ├── build_openwrt_pa200.sh      # Reproducible build & release packaging script
│   ├── flash_pa200_ssd.sh          # Safe SATA SSD partitioning & flashing script
│   └── configure_pa200_mgmt.sh     # Provision dedicated MGT port (mgmt0) for out-of-band LAN Web/SSH access
├── docs/
│   ├── en/GUIDE.md                 # Full step-by-step tutorial (English)
│   ├── pt/GUIA.md                  # Full step-by-step tutorial (Portuguese)
│   ├── es/GUIA.md                  # Full step-by-step tutorial (Spanish)
│   ├── PA200_LUCI_V4.md            # Native luci-app-pa200 v4.0 dashboard & control center guide
│   ├── ENTERPRISE_FIREWALL_V3.md   # Enterprise Firewall & NGFW/SOC v3.0/v3.1 stack guide
│   ├── TECHNICAL_DETAILS.md        # Engineering details of the port
│   ├── LXC_CONTAINERS.md           # LXC containers tutorial (Gentoo, Alpine, Debian & OpenWrt on MIPS64)
│   ├── HARDWARE_FINDINGS.md        # Hardware teardown, IC BOM & memory/bus maps
│   ├── PA220_FEASIBILITY.md        # Palo Alto PA-220 (CN7130) feasibility study (on hold)
│   └── NOTES_FOR_OTHER_PORTS.md    # Reusable takeaways for other Octeon ports
├── pictures/                       # High-resolution motherboard & IC photos
└── logs/                           # Reference U-Boot, stock PAN-OS & OpenWrt boot logs
```

---

## License

This project is released under the [MIT License](LICENSE). OpenWrt and the Linux kernel remain under their respective licenses (GPL-2.0).

*Disclaimer: Palo Alto Networks and PA-200 are trademarks of Palo Alto Networks, Inc. This is an independent community hardware preservation project with no affiliation with Palo Alto Networks.*
