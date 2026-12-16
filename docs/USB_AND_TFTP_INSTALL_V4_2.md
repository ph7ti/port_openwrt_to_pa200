# No-Disassembly Installation (TFTP + USB) & USB Provisioning (Project v4.2)

> **Languages / Idiomas:** **English** | [Português](pt/USB_AND_TFTP_INSTALL_V4_2.md) | [Español](es/USB_AND_TFTP_INSTALL_V4_2.md)
>
> [Back to README](../README.md) | [Native LuCI Dashboard v4.2](PA200_LUCI_V4.md) | [Technical Details](TECHNICAL_DETAILS.md)

**Project v4.2** adds complete **no-disassembly installation and USB firmware provisioning** for the Palo Alto Networks PA-200 — allowing you to replace stock PAN-OS (with optional full SSD backup to USB!) or upgrade existing OpenWrt appliances **without ever opening the chassis**.

---

## Why TFTP + USB? (Hardware Reality)
- The stock PanOS bootloader (`U-Boot 4.1.6.0-7`) does **not** include a USB mass-storage driver, so it cannot boot directly from a USB stick.
- However, stock U-Boot **does** support `tftpboot` over the **MGMT (`octmgmt0`)** Ethernet port and `bootoctlinux` to launch a Linux ELF directly in RAM.
- Once our lightweight **`openwrt-octeon-generic-paloalto_pa200-tftp-installer.elf` (~16 MiB)** boots into RAM (~3 seconds over TFTP, safely below the classic 32 MiB TFTP block limit), the Linux kernel brings up both **USB 2.0 storage** and the **internal SATA SSD (`/dev/sda`)**, letting you back up PAN-OS and install OpenWrt cleanly from a USB flash drive or HTTP!

---

## Scenario 1 — Fresh Install on a Sealed Stock PAN-OS PA-200 (Zero Disassembly)

### Step 1: Prepare a USB Flash Drive on your PC
```bash
# Format & populate a USB stick with /pa200-install/ and /pa200-update/ (+ SHA256SUMS):
sudo ./scripts/prepare_pa200_usb.sh /dev/sdX --format

# Or write to an already-mounted FAT32/exFAT/ext4 USB drive (no sudo needed):
./scripts/prepare_pa200_usb.sh --dir /media/$USER/MYUSB
```

### Step 2: Start a TFTP Server on your PC (IP `192.168.1.100`)
Place `openwrt-octeon-generic-paloalto_pa200-tftp-installer.elf` in your TFTP root (for example using `dnsmasq`, `tftpd-hpa`, or `atftpd`):
```bash
sudo dnsmasq --no-daemon --port=0 --enable-tftp --tftp-root=./release
```

### Step 3: Boot the Lightweight TFTP Installer from U-Boot (Serial `9600 8-N-1`)
Connect a serial console cable (`9600 8-N-1`) and an Ethernet cable from your PC to the PA-200 **`MGMT`** port, plug the prepared USB drive into the PA-200 front/rear USB port, power on, interrupt U-Boot, and run:
```text
setenv ipaddr 192.168.1.1
setenv serverip 192.168.1.100
tftpboot 0x20000000 openwrt-octeon-generic-paloalto_pa200-tftp-installer.elf
bootoctlinux 0x20000000 numcores=2 mem=0
```

### Step 4: Back Up Stock PAN-OS & Install OpenWrt to `/dev/sda`
Once the live installer shell comes up (serial console or `ssh root@192.168.1.1`):
```sh
# Recommended: back up the entire original PAN-OS SSD to USB /pa200-backup/ first, then install OpenWrt:
pa200-install-from-usb --ram auto --backup-panos

# Or install directly without backup:
pa200-install-from-usb --ram auto --no-backup

# Or install over HTTP from your PC without any USB drive (e.g. `python3 -m http.server 8000` in ./release):
pa200-install-from-usb --url http://192.168.1.100:8000 --ram auto
```
When it prints `SUCCESS!`, run `reboot` — your PA-200 boots straight into OpenWrt!

### Reverting Back to Stock PAN-OS Without Opening the Chassis
Boot `pa200-tftp-installer.elf` via TFTP, plug in the USB drive containing `/pa200-backup/panos-sda-*.img.gz`, and run:
```sh
pa200-install-from-usb --restore-panos /pa200-backup/panos-sda-YYYYMMDD-HHMMSS.img.gz
```

---

## Scenario 2 — Offline & Zero-Touch USB Upgrades (PA-200 Already Running OpenWrt v4.2+)

### Option A — Assisted Web UI (`PA-200 Appliance → USB Provisioner`)
1. Prepare a USB drive with `sudo make usb-prep DEV=/dev/sdX` (populates `/pa200-update/` with `*-ext4-sysupgrade.tar.gz` + `SHA256SUMS`).
2. Plug the USB drive into the running PA-200 and open **`https://192.168.1.1`** → **PA-200 Appliance → USB Provisioner**.
3. Click **Scan USB Drives**, **Verify SHA256**, and choose **Upgrade (Keep Config)**, **Clean Flash (Reset)**, or **Backup Config to USB**.

### Option B — Headless Zero-Touch USB Auto-Flash (No PC, No Browser, No Serial!)
1. Prepare the USB drive with the explicit `--auto-flash` trigger:
   ```bash
   sudo make usb-prep DEV=/dev/sdX AUTO=1
   # (Or add `--clean-reset` to wipe OpenWrt settings during auto-flash)
   ```
2. Plug the USB drive into the running PA-200. The hotplug daemon (`90-pa200-usb-provision`) enforces **3 mandatory safety gates**:
   - UCI `pa200_usb.main.auto_flash == '1'`
   - Explicit `/pa200-update/AUTO_FLASH_YES` trigger file present
   - Valid **`SHA256SUMS`** match for the PA-200 `sysupgrade` archive
3. Front-panel CPLD LED feedback:
   - **Blinking Amber `STATUS`:** Validated and flashing (`AUTO_FLASH_YES` is automatically renamed to `AUTO_FLASH_DONE_<timestamp>` before reboot to prevent boot loops).
   - **Blinking Red `ALARM`:** Checksum mismatch or invalid archive (details written to `/pa200-update/flash-error.log`).

---

## Building the Lightweight TFTP Installer from Source
```bash
make build           # Full OpenWrt v4.2 build
make tftp-installer  # Generates ~16 MiB openwrt-octeon-generic-paloalto_pa200-tftp-installer.elf
make release         # Collects all 7 artifacts + SHA256SUMS into ./release/
```
