# Step-by-Step User Guide (English)

> **Languages:** **English** | [Português](../pt/GUIA.md) | [Español](../es/GUIA.md) | [Back to README](../../README.md)

This guide walks you through every step of installing **OpenWrt 24.10** on a **Palo Alto Networks PA-200** — from opening the metal chassis to accessing the OpenWrt LuCI web interface.

---

## Before You Start

### What You Need
- A **Palo Alto Networks PA-200** firewall (tested on `MERLIN` rev `1.0`, `CN6320`, `U-Boot 4.1.6.0-7`).
- A **spare 2.5" SATA SSD** (16 GB or larger — strongly recommended so your original PAN-OS SSD remains untouched as an instant backup!).
- A **Linux PC** (native Linux or VM with USB pass-through) **or a Windows PC** (using `scripts/provision_pa200_windows.ps1` — native USB+TFTP mode with no Linux required, or SSD flashing via WSL2) and a **SATA-to-USB adapter** (or free internal SATA port).
- A **Phillips screwdriver** (to open the chassis and remove the SSD bracket).
- *(Recommended)* An **RJ-45 Cisco-style console cable + USB-to-Serial adapter** to watch the boot log (`9600 8-N-1`, no flow control).
- *(Optional)* A second compatible **4 GB DDR3 UDIMM** module (the PA-200 has **2 full-size DDR3 slots** and supports up to **8 GB RAM**!).

### Safety Notes
- **Zero U-Boot flash risk:** This method **never** writes to the PA-200's internal 8 MiB U-Boot NOR flash.
- **Double-check `/dev/sdX`:** Flashing the wrong disk on your PC will erase it. Always verify with `lsblk` before running the flash script.
- **Always power off and unplug the PA-200** before opening the chassis or handling the SSD/RAM.

---

## Step 1 — Open the PA-200 Chassis

1. Unplug the power adapter and all Ethernet/console cables from the PA-200.
2. Remove the screws securing the top cover of the metal enclosure (sides/rear) and slide/lift the cover off.
3. Locate the **2.5" SATA SSD** (typically a Virtium StorFly 16 GB module) mounted on its internal bracket, connected via a red SATA data cable and a 4-pin power cable.
4. Gently unplug the SATA data and power connectors and unscrew the SSD from the bracket.
5. *(Optional — RAM Upgrade)* Notice the **two blue DDR3 DIMM slots** near the CPU heatsink (`J9`/`J10`). If you have a second matching 4 GB DDR3 module (e.g. from a donor PA-200), you can install it into the empty slot now for **8 GB total RAM**.

---

## Step 2 — Back Up the Original SSD (Strongly Recommended)

Even if you plan to use a separate spare SSD for OpenWrt, taking a full disk image of the original Virtium SSD is great practice:

1. Connect the **original** SSD to your Linux PC via SATA-USB.
2. Identify the device (replace `/dev/sdX` with the actual letter shown):
   ```bash
   lsblk -o NAME,SIZE,MODEL,LABEL
   ```
3. Create a compressed full backup:
   ```bash
   sudo dd if=/dev/sdX bs=4M status=progress | gzip -1 > ~/pa200_original_panos.img.gz
   ```
4. Safely disconnect the original SSD and store it somewhere safe.

---

## Step 3 — Clone the Repository (No Manual Download Needed!)

Clone this repository on your Linux or Windows PC:
```bash
git clone https://github.com/ph7ti/port_openwrt_to_pa200.git
cd port_openwrt_to_pa200
```

### Option A — Automatic Download via Provisioning Scripts (Recommended — Fastest)
**You do NOT need to manually download any image from GitHub Releases!**
- On **Linux**, running `sudo ./scripts/flash_pa200_ssd.sh /dev/sdX` (or `./scripts/prepare_pa200_usb.sh`) **automatically downloads** the latest release (`openwrt-octeon-generic-paloalto_pa200-ext4-sysupgrade.tar.gz` + `SHA256SUMS`) into `./release/` and verifies SHA-256 before flashing.
- On **Windows**, running `.\scripts\provision_pa200_windows.ps1` **automatically downloads and verifies** the latest release into `.\release\` and prepares either a **USB provisioning drive** (100% native Windows, no WSL required) or flashes a **SATA SSD via WSL2**:
  ```powershell
  # Windows (Native — prepares USB drive E:\ for TFTP+USB no-disassembly install or USB upgrades):
  .\scripts\provision_pa200_windows.ps1 -DriveLetter E -Format

  # Windows (WSL2 + Administrator — flashes SATA SSD directly):
  .\scripts\provision_pa200_windows.ps1 -Mode ssd -DiskNumber 2 -Ram 4
  ```
  *(You can pin a specific release with `--version v5.4.0` on Linux or `-Version v5.4.0` on Windows, or skip downloads offline with `--no-download` / `-NoDownload`.)*

### Option B — Build from Source (for Custom Packages or Kernel Tweaks)
Ensure you have at least **20 GB of free disk space** on a Linux `ext4` filesystem (do **not** build on NTFS/FAT):
```bash
# Install dependencies (Debian / Ubuntu 22.04 / 24.04)
sudo apt update && sudo apt install -y \
  build-essential flex bison g++ gawk gettext git libncurses-dev \
  libssl-dev python3-setuptools rsync swig unzip zlib1g-dev file wget

# Build standard PA-200 image (includes LuCI + diagnostic tools)
make build

# OR customize packages before building:
make menuconfig
```
The compiled images and `SHA256SUMS` will be automatically placed in `./release/`.

---

## Step 4 — Flash the Target SATA SSD

1. Connect your **target (spare) SATA SSD** to your Linux PC.
2. Confirm its block device name carefully (e.g. `/dev/sdb`):
   ```bash
   lsblk -o NAME,SIZE,FSTYPE,LABEL,MODEL,MOUNTPOINTS
   ```
3. Run the flashing script (replace `/dev/sdb` with your target SSD — it will **automatically download and SHA-256 verify** the latest GitHub Release if `./release/` is empty):
   ```bash
   sudo ./scripts/flash_pa200_ssd.sh /dev/sdb
   ```
   *(On Windows with WSL2, run PowerShell as Administrator: `.\scripts\provision_pa200_windows.ps1 -Mode ssd -DiskNumber <N> -Ram 4`.)*
4. When asked **how much RAM is installed in your PA-200**:
   - Press **`Enter`** (or type `1`) for **4 GB** *(default — standard stock PA-200)*.
   - Type **`2`** for **8 GB** *(if you upgraded with a second 4 GB DDR3 DIMM)*.
   - Type **`3`** for **Auto-detect** *(uses all RAM reported by U-Boot)*.
   - *(You can also pass `--ram 4`, `--ram 8`, or `--ram auto` on the command line.)*
   The script automatically patches the embedded kernel `CMDLINE:` inside `/boot/vmlinux.oct2-mp` on the SSD, so **one single release image works safely on both 4 GB and 8 GB PA-200 units!**
5. Review the device summary printed by the script and type **`YES-PA200`** when prompted.

**What the script creates on the SSD:**
- **Partition 1 (`512 MiB`, classic `ext3` without ext4 extents):** Contains `/boot/vmlinux.oct2-mp` (the exact filename U-Boot 4.1.6 automatically loads from `ide 2:1`).
- **Partition 2 (all remaining space, `ext4`):** The full writable OpenWrt root filesystem (`/`), automatically expanded with `resize2fs`.

6. Once the script prints `SUCCESS!`, safely unplug the SSD from your PC.

---

## Step 5 — Reassemble and Power On the PA-200

1. Mount the flashed OpenWrt SSD onto the PA-200 bracket and reconnect the SATA data and power cables.
2. Close the metal cover and reinstall the screws.
3. *(Recommended for first boot)* Connect a serial console cable to the **Console** RJ-45 port and open your terminal at **`9600` baud, `8-N-1`, no flow control**:
   ```bash
   picocom -b 9600 /dev/ttyUSB0
   # or: minicom -D /dev/ttyUSB0 -b 9600
   ```
4. Plug in the power cable.
5. Watch the boot sequence:
   - U-Boot will print `** Bad partition - ide 2:6 **` — **this is normal and expected!** It causes U-Boot to fall back to partition 1 (`ide 2:1`) and load `/boot/vmlinux.oct2-mp` automatically after the 5-second countdown.
   - Wait ~25–30 seconds for OpenWrt 24.10 to finish booting.
   - Press **`Enter`** on the serial console to get the `root@OpenWrt:~#` shell.

---

## Step 6 — Connect via Ethernet, LuCI & SSH

Default PA-200 OpenWrt port mapping (looking at the front panel):

| Physical Port | Linux Interface | PHY / Speed | Default Role |
| :--- | :--- | :--- | :--- |
| **MGMT** (single RJ-45 next to USB) | `mgmt0` | Broadcom BCM5241 (10/100) | **LAN** (`br-lan`, `192.168.1.1`) |
| **Port 1** (leftmost of 4-port block) | `lan0` | Marvell 88E1240 (10/100/1000) | **WAN** (DHCP client) |
| **Port 2** | `lan1` | Marvell 88E1240 (10/100/1000) | **LAN** (`br-lan`, `192.168.1.1`) |
| **Port 3** | `lan2` | Marvell 88E1240 (10/100/1000) | **LAN** (`br-lan`, `192.168.1.1`) |
| **Port 4** | `lan3` | Marvell 88E1240 (10/100/1000) | **LAN** (`br-lan`, `192.168.1.1`) |

1. Plug an Ethernet cable from your PC into **`MGMT`**, **`lan1`**, **`lan2`**, or **`lan3`**. Your PC will receive an IP address in `192.168.1.0/24` via DHCP.
2. Open **`https://192.168.1.1`** in your browser to access the **LuCI Web UI** (accept the self-signed certificate on first visit; default user: `root`, no password initially — set one immediately!).
3. Or connect via SSH:
   ```bash
   ssh root@192.168.1.1
   ```
4. Set a root password and verify the system:
   ```sh
   passwd
   cat /sys/devices/system/cpu/online  # Should show: 0-1 (both cores active)
   free -m                             # Confirm full RAM (4 GB or 8 GB)
   df -h                               # Confirm full ext4 rootfs (~14.4 GB on 16 GB SSD)
   ip a                                # Confirm mgmt0 + lan0..lan3 with factory MAC addresses
   hwclock -r                          # Confirm X1226 RTC (replace CR1220 battery if clock resets)
   cat /sys/bus/i2c/devices/0-002c/fan2_input   # Current variable fan RPM (~2720 at idle)
   ls /sys/class/leds/                 # All 11 front-panel CPLD LEDs
   ```

---

## Front-Panel LEDs, Dual-Fan Control & v5.4.0 Features

- **Automatic Front-Panel LEDs:** `STATUS` glows **amber** during boot and switches to **solid green** once OpenWrt is ready; `FAN` and `TEMP` glow **green** when healthy (switching to red/amber and triggering `ALARM` red on fan stall or overheating). All 11 LEDs (`/sys/class/leds/pa200:*`) can also be customized in LuCI under **System → LED Configuration**.
- **Automatic Dual-Fan Thermal Control (`pa200-fancontrol`):**
  - **Primary Fan (`FAN2`):** Monitors CPU and DDR3 DIMM temperatures and smoothly regulates speed between **~2,720 RPM** (quiet idle) and **4,115 RPM** (full load) with 2 °C hysteresis and 100% fail-safe.
  - **Auxiliary 2nd Fan Header (`FAN1`, next to DDR3 slot `J10`):** Unlocked automatically via DC mode (`pwm1_mode = 0`, ~4,100–4,300 RPM). Choose `auto` (turns on when ≥ 55 °C), `always`, or `off`:
  ```sh
  uci set pa200_fan.main.mode='auto'        # Primary FAN2: auto | quiet | full
  uci set pa200_fan.main.fan1_mode='auto'   # Auxiliary FAN1: auto | always | off
  uci set pa200_fan.main.fan1_on_temp='55'  # Threshold (°C) for FAN1 in auto mode
  uci commit pa200_fan
  /etc/init.d/pa200-fancontrol restart
  ```
- **Internal Mini-PCIe Wi-Fi (`358 RB` / `J5-1`, PCIe Port 0):** The soldered half-height Mini-PCIe slot is active on PCIe Port 0! Drivers & firmware for **Intel (`iwlwifi` + `iwl6000g2a` for Centrino 6205)**, **Atheros/Qualcomm (`ath9k`, `ath10k` + `qca988x`)**, and **MediaTek (`mt76x2`)** plus `wpad-basic-mbedtls` and `iw` are preinstalled. Attach external **U.FL (MHF1) → RP-SMA** antennas before enabling the radio under **Network → Wireless** in LuCI. *(Note: Intel Centrino 6205 supports 2.4 GHz AP and 2.4/5 GHz Client; use Atheros/MediaTek for full 5 GHz AP. mSATA SSDs are not compatible because the slot carries PCIe lanes.)*
- **Preinstalled v5.4.0 Appliance Suite:** Access LuCI over **HTTPS (`https://192.168.1.1`)** with **MaterialDark** theme and **PA-200 Appliance** command center ([LuCI Dashboard Guide](../PA200_LUCI_V4.md)): **Operation Profiles** (`Home` / `Homelab` / `Corporate SMB` / `Corporate Edge`), visual **Tailscale VPN**, **Online Firmware Updater (OTA)**, **USB Provisioner & No-Disassembly TFTP Install** ([USB & TFTP Guide](../USB_AND_TFTP_INSTALL_V4_2.md)), **Enterprise Firewall & NGFW/SOC** ([Firewall Guide](../ENTERPRISE_FIREWALL_V3.md)), **LXC Containers & 1-Click App Store** ([LXC Guide](../LXC_CONTAINERS.md) · [Community Scripts](../COMMUNITY_SCRIPTS.md)), and **7 Copy-Paste Initial Config Scenarios** ([Initial Config Scenarios](../INITIAL_CONFIG_SCENARIOS.md)).

---

## Reverting to Stock PAN-OS

Because the U-Boot NOR flash was **never modified**:
1. Power off the PA-200.
2. Swap the OpenWrt SSD back to the original Virtium PAN-OS SSD (or restore `~/pa200_original_panos.img.gz` onto a 16 GB SSD with `gunzip -c ~/pa200_original_panos.img.gz | sudo dd of=/dev/sdX bs=4M status=progress`).
3. Power on — stock PAN-OS boots normally as if nothing ever happened.
