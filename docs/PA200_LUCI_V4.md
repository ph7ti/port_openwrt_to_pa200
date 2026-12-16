# PA-200 Native LuCI Dashboard, Dark Theme & Load Balancer (Project v4.0 / v4.1)

> **Languages / Idiomas:** **English** | [Português](pt/PA200_LUCI_V4.md) | [Español](es/PA200_LUCI_V4.md)
>
> [Back to README](../README.md) | [Enterprise Firewall & NGFW v3.1](ENTERPRISE_FIREWALL_V3.md) | [Technical Details](TECHNICAL_DETAILS.md)

**Project v4.0 / v4.1** introduces **`luci-app-pa200`** (a native OpenWrt 24.10 LuCI web application with `ucode` `rpcd` backend + client-side JS views), **`luci-theme-material-dark`** (dark mode variant of the Material design theme selectable under **System → System → Language and Style → Design**), preinstalled multilingual LuCI support (**English, Português BR/PT, Español, 日本語, 简体中文**), and an XZ-compressed live-boot `initramfs` image.

---

## Features in `luci-app-pa200`

Located in the LuCI menu under **PA-200 Appliance**, the module provides six auto-refreshing views:

### 1. Dashboard (`PA-200 Appliance → Dashboard`)
- **Interactive Front-Panel Bezel:** Live visual representation of the PA-200 chassis (`PWR`, `STAT`, `ALM`, `HA`, `TEMP`, `FAN` CPLD LEDs) and all 5 physical RJ-45 Ethernet ports (`MGMT`, `LAN0/WAN`, `LAN1`, `LAN2`, `LAN3`) with real-time link speed (`100M` / `1000M` / `DOWN`).
- **System, SMP & ECC Memory (EDAC):** Dual-core `CN6320` status, kernel version, uptime, load average, ECC RAM utilization, and live hardware `EDAC` `CE` / `UE` error counters.
- **Thermal & Dual-Fan Summary:** CPU temperature (`W83792G temp1`), DDR3 DIMM temperatures (`jc42`), `FAN2` primary PWM RPM & mode, and `FAN1` auxiliary DC header state & RPM.
- **W83792G Voltage Rails:** Live readout of `Vcore`, `DDR3 VDDQ`, `+3.0V`, `AVCC`, `+3.3V`, `+2.5V`, `+5.0V`, and `+5.0V Standby`.
- **Unified Enterprise & NGFW/SOC Service Matrix:** Live status (`RUNNING` / `Standby`), autostart state, one-click **Start / Stop / Restart** actions, and deep links to each service's LuCI configuration screen.

### 2. Thermal & Dual-Fan (`PA-200 Appliance → Thermal & Dual-Fan`)
- Native UCI editor for `/etc/config/pa200_fan` paired with live 5-second sensor telemetry.
- Configure **FAN2 (`Q10`)** profile (`auto`, `quiet`, `full`), minimum PWM (`16–240`), poll interval, hysteresis, DDR3 DIMM offset, and all 5 stepped curve thresholds (`temp_low` .. `temp_crit`).
- Configure **FAN1 (`Q23`)** auxiliary DC mode (`auto`, `always`, `off`) and activation threshold (`fan1_on_temp`).

### 3. NGFW & SOC Live (`PA-200 Appliance → NGFW & SOC Live`)
- **Netifyd L7 DPI:** Live flow count, CPU %, memory RSS, DNS hint cache size, per-interface packet/byte counters (`br-lan`, `lan0`), and active L2 devices parsed from `/var/run/netifyd/status.json`.
- **Snort 3 IDS / IPS:** Configured mode (`ids`/`ips`), DAQ method (`afpacket`/`nfq`/`pcap`), `HOME_NET`, NFQ queues, Start/Stop toggle, and recent Snort alerts.
- **CrowdSec Behavioral IPS:** Non-blocking LAPI & Firewall Bouncer status, active decisions table, bouncers, and Hub collections (with quick setup commands when in standby).
- **addrwatch & LAN Discovery:** `addrwatch` daemon control, IPv4 ARP neighbor table, and one-click active **`arp-scan`** on `br-lan` or `lan0` with MAC vendor lookup.
- **FRR & strongSwan:** Live `vtysh` route summary and `swanctl --list-sas` IKEv2 SA status.

### 4. Load Balancer (`PA-200 Appliance → Load Balancer`)
- **Multi-WAN Outbound Load Balancing (`mwan3`):** Live WAN1/WAN2 online status, latency & packet loss per track IP, one-click switching between **Balanced (Active-Active)** and **Failover** policies with custom link weights, and a quick **Secondary WAN (`wanb`)** setup helper to convert an unused port (`lan1`–`lan3` or USB Ethernet) into WAN2 and revert cleanly back to `br-lan`.
- **HAProxy 3.0 L4/L7 Server Load Balancer:** Native UCI configuration (`/etc/config/pa200_lb`) for Virtual Services / backend server pools (`http` L7 or `tcp` L4, `roundrobin`/`leastconn`/`source`/`uri`, active health checks, `X-Forwarded-For`, sticky cookie persistence), automatic `haproxy -c` syntax validation before applying `/etc/haproxy.cfg`, and live backend UP/DOWN & session telemetry via `/var/run/haproxy.sock` + `/stats`.

### 5. USB Provisioner (`PA-200 Appliance → USB Provisioner`)
- Live scanning of removable USB drives (`/dev/sd[b-z]*`, with internal SATA `/dev/sda` protected), SHA-256 checksum verification, one-click offline **Upgrade (Keep Config)** / **Clean Flash (Reset)** / **Backup Config to USB**, zero-touch `AUTO_FLASH_YES` policy controls (`/etc/config/pa200_usb`), and quick TFTP+USB no-disassembly install commands. See [USB_AND_TFTP_INSTALL_V4_2.md](USB_AND_TFTP_INSTALL_V4_2.md).

### 6. Front-Panel & CPLD (`PA-200 Appliance → Front-Panel & CPLD`)
- Live control (ON/OFF and Linux LED triggers: `none`, `timer`, `heartbeat`, `default-on`, `netdev`, `phy0rx`, etc.) of all 11 Lattice `LCMXO640C` CPLD LEDs under `/sys/class/leds/pa200:*`.
- **Identify Chassis (6s)** button (blinks `pa200:amber:ha`) and **Restore Health LEDs** button.
- Live read-only dump of CPLD hardware registers (`/sys/kernel/pa200_cpld/regs`).

---

## Architecture & Source Layout

- **Package Path:** [`openwrt-pa200/files/package/pa200/luci-app-pa200/`](../openwrt-pa200/files/package/pa200/luci-app-pa200/)
- **RPC Backend (`rpcd-mod-ucode`):** [`luci.pa200`](../openwrt-pa200/files/package/pa200/luci-app-pa200/root/usr/share/rpcd/ucode/luci.pa200) exposing `getHardwareStatus`, `getServicesStatus`, `setServiceAction`, `setLed`, `identifyAppliance`, `getNgfwTelemetry`, `getLoadBalancerStatus`, `setMwanPolicy`, `configureWan2`, `applyHaproxyConfig`, and `runArpScan` over `ubus`.
- **ACL & Menu:** [`luci-app-pa200.json` (ACL)](../openwrt-pa200/files/package/pa200/luci-app-pa200/root/usr/share/rpcd/acl.d/luci-app-pa200.json) and [`luci-app-pa200.json` (Menu)](../openwrt-pa200/files/package/pa200/luci-app-pa200/root/usr/share/luci/menu.d/luci-app-pa200.json).
- **Frontend Views:** `overview.js`, `cooling.js`, `ngfw.js`, `lb.js`, `leds.js`, and `pa200.css` (compatible with both Material and Bootstrap LuCI themes).

---

## Testing & Verification on Live Hardware

You can test the `ubus` RPC backend directly over SSH on the PA-200:
```sh
ubus -v list luci.pa200
ubus call luci.pa200 getHardwareStatus
ubus call luci.pa200 getServicesStatus
ubus call luci.pa200 getNgfwTelemetry
```
And access the full web dashboard at **`https://192.168.1.1`** → **PA-200 Appliance**.
