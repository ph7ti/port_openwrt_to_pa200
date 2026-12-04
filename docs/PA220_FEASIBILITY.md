# Palo Alto Networks PA-220 — OpenWrt Compatibility & Feasibility Study

> **Status: ON HOLD** — Hardware feasibility has been analyzed based on public PA-220 specifications and OpenWrt 24.10's `octeon/generic` target. Active porting and testing are paused until a physical PA-220 unit is available for console inspection and validation.

---

## Executive Summary

**Can OpenWrt run on the Palo Alto PA-220? Almost certainly YES — with higher hardware potential than the PA-200, but a harder flashing/boot path.**

Unlike the PA-200 (dual-core OCTEON II `CN6320` + removable 2.5" SATA SSD), the PA-220 uses a **quad-core OCTEON III `CN7130`** with **8 GiB RAM** and **soldered eMMC**. The good news is that **OpenWrt 24.10 (`target/linux/octeon`) already has mainline support for the exact `CN7130` SoC** (used by the Ubiquiti EdgeRouter 4 and EdgeRouter 6P), including `cn71xx.dtsi`, `CONFIG_MMC_CAVIUM_OCTEON`, and OCTEON III networking (`octeon_ethernet`).

The main hurdles on the PA-220 are **not** the CPU — they are:
1. **Soldered eMMC storage** (cannot be removed and imaged on a PC like the PA-200's SATA SSD).
2. **Newer PAN-OS U-Boot restrictions** (later PAN-OS 8.x/9.x/10.x builds may restrict the U-Boot prompt or enforce kernel image signature verification).
3. **Unknown internal Ethernet switch / PHY topology** for the 8 front-panel Gigabit ports (`ethernet1/1`–`ethernet1/8`) until inspected over console/MDIO.

---

## Hardware Comparison: PA-200 vs. PA-220

| Subsystem | Palo Alto PA-200 (`MERLIN`) | Palo Alto PA-220 (`KINGFISHER`) | OpenWrt 24.10 Readiness (PA-220) |
|---|---|---|---|
| **SoC** | Cavium OCTEON II `CN6320-AAP` (MIPS64r2) | Cavium OCTEON III `CN7130-AAP` (MIPS64r2) | **Already supported** (`cn71xx.dtsi`, ER-4/ER-6P) |
| **CPU Cores / Clock** | 2 cores @ 800 MHz | 4 cores @ 1000 MHz (IO clock 500 MHz) | **Already supported** (`SMP`, 4 cores) |
| **RAM** | 4 GiB stock (2× DDR3 DIMMs, upgradable to 8 GiB) | 8 GiB DDR3 (soldered) | **Already supported** (same `mem=` fix applies if U-Boot passes unitless `mem=`) |
| **Primary Storage** | Removable 2.5" SATA SSD (`SiI3132` PCIe) | Soldered **eMMC** (`Octeon MMC/SD0`, 32 GiB) | Driver exists (`CONFIG_MMC_CAVIUM_OCTEON=y`), but flashing requires live boot / TFTP / USB |
| **Management NIC** | 1× 10/100 (`mix0`, Broadcom BCM5241) | 1× 10/100/1000 (`octrgmii0`, RGMII) | Standard OCTEON RGMII + PHY |
| **Data Ports** | 4× 10/100/1000 (`pip`, Marvell 88E1240 direct PHYs) | 8× 10/100/1000 (`octeth0`–`octeth7` or DSA switch) | Needs physical MDIO/DTS verification |
| **Cooling** | Active 40 mm fan (Winbond W83792G I2C) | **Fanless** (passive heatsink) | No fan controller needed; thermal sensors on I2C |
| **Console** | RJ45 RS-232 (`9600 8N1`) | RJ45 RS-232 + Micro-USB (`9600 8N1`) | Same `ttyS0` |
| **Bootloader** | Cavium U-Boot `4.1.x` (unlocked) | Cavium U-Boot (PAN-OS 8.x–10.x) | **Must verify** whether interactive shell / unsigned boot is allowed |

---

## Reusable Code Already in OpenWrt 24.10 & This Repository

### From OpenWrt 24.10 (`target/linux/octeon`)
- [`cn71xx.dtsi`](../openwrt-pa200/) (upstream in `target/linux/octeon/files/arch/mips/boot/dts/cavium-octeon/cn71xx.dtsi`) — base SoC definitions for CN7130 (UART, TWSI/I2C, MDIO/SMI, PIP/BGX/RGMII, USB3, MMC/eMMC).
- `cn7130_ubnt_edgerouter-4.dts` / `cn7130_ubnt_edgerouter-6p.dts` — working CN7130 reference boards in the exact same `octeon/generic` target.
- `CONFIG_MMC_CAVIUM_OCTEON` — Octeon eMMC controller driver.

### From This PA-200 Port
- **`120-cmdline-hack.patch` (`mem=` stripping & unitless `mem=` safety)**: Palo Alto U-Boot passes legacy SDK `mem=` arguments; our fix (parsing `mem=` into `max_memory` and stripping `mem=` from `arcs_cmdline` before generic MIPS `early_parse_mem`) is directly reusable on `KINGFISHER`.
- **`410-pa200-smp-and-bootbus.patch` (SMP `core_mask` merge)**: If PA-220 U-Boot leaves `sysinfo->core_mask` as single-core while booting with `-numcores=4` (or `coremask=0xf`), the exact same `core_mask` merge brings up all 4 cores.
- **Anti-brick policy**: Keeping the U-Boot SPI/NOR flash read-only or omitted from the DTS preserves the factory bootloader at all times.
- **Build pipeline & multi-profile target**: Adding a `paloalto_pa220` device entry to `target/linux/octeon/image/Makefile` can reuse the same repository, `Makefile`, and build workflow with minimal extra code.

---

## Key Risks & Blockers to Check Once Hardware Arrives

### 1. Bootloader Lock / Signature Verification (Highest Risk)
- On PA-200, U-Boot `4.1.6.0-7` drops cleanly to an unrestricted `Octeon merlin#` prompt and boots any ELF kernel via `bootoctlinux`.
- On PA-220, newer PAN-OS firmware versions tightened U-Boot security:
  - Check whether pressing `Ctrl-C` / `Enter` / `maint` gives a U-Boot prompt or Maintenance Mode.
  - Check `printenv` for `bootcmd`, `verify`, or signed-kernel checks (`bootoctlinux` vs. custom `boot_panos`).
  - If U-Boot is locked or requires signed kernels, porting becomes significantly harder (potentially requiring SPI flash dump/patch via SOIC clip or finding an older unlocked U-Boot version).

### 2. Soldered eMMC (No "Swap SSD" Safety Net)
- Because the eMMC cannot be popped out and cloned on a PC before touching it:
  - **First rule:** Boot an **initramfs** OpenWrt ELF image over **TFTP (`tftpboot`) or USB (`fatload usb` / `ext2load usb`)** into RAM *without writing a single byte to eMMC*.
  - From the running RAM-only OpenWrt system, back up the entire eMMC (`dd if=/dev/mmcblk0 | ssh ...`) before modifying any partition!
  - Even better: check if U-Boot supports booting directly from a USB flash drive (`usb start; ext2load usb 0:1 ...`) — that would enable a **100% zero-touch, zero-brick USB boot** leaving factory PAN-OS untouched on eMMC!

### 3. Ethernet Switch / PHY Mapping
- PA-220 exposes 8 Gigabit data ports (`ethernet1/1`–`ethernet1/8`) plus 1 Management port (`MGMT`).
- On `CN7130`, this is typically implemented via an internal switch (e.g., Marvell 88E6xxx / Broadcom / Realtek DSA switch) or dual quad-SGMII PHYs connected to the CN7130's QLM lanes.
- Needs live inspection of U-Boot `mdio` / `mii` commands and Linux `dmesg` / `mdio-tool` from the initramfs image.

---

## Step-by-Step Bring-Up Plan (When PA-220 Hardware Is Available)

1. **Connect Serial Console (`9600 8N1`)** and capture a full factory boot log from power-on through U-Boot (`printenv`, `bdinfo`, `mmc info`, `usb start`, `mii info`, `i2c probe`, `flinfo`).
2. **Verify Unsigned Boot Path**: Test `tftpboot` or `usb` loading of an OpenWrt `octeon/generic` **initramfs** kernel (`bootoctlinux $loadaddr coremask=0xf ...`).
3. **Full eMMC Backup**: Once initramfs boots into RAM, dump `/dev/mmcblk0` over Ethernet (`ssh`) to a safe external drive.
4. **Hardware Discovery from Initramfs**:
   - Inspect `/proc/device-tree` (if U-Boot passes an FDT) or U-Boot `fdt print` — CN7130 U-Boot often embeds a full factory Device Tree!
   - Scan MDIO buses (`0`, `1`), I2C buses (`0`, `1`), PCIe, USB, CPLD/GPIO LEDs, and eMMC partition layout (`fdisk -l /dev/mmcblk0`).
5. **Author `cn7130_paloalto_pa220.dts`** based on `cn71xx.dtsi` + `cn7130_ubnt_edgerouter-e300.dtsi` and add `define Device/paloalto_pa220` to `target/linux/octeon/image/Makefile`.
6. **Validate & Release**: Verify all 4 cores, 8 GiB RAM, all 9 Ethernet ports, thermal sensors, LEDs, and clean reboot before publishing support.
