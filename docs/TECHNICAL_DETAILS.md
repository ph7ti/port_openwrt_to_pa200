# Technical Details: How OpenWrt 24.10 Runs on the Palo Alto PA-200

> [Back to README](../README.md) | [Hardware Findings](HARDWARE_FINDINGS.md) | [Notes for Other Ports](NOTES_FOR_OTHER_PORTS.md)

This document explains every engineering decision, kernel patch, Device Tree node, and bootloader detail required to run mainline **Linux 6.6.159 / OpenWrt 24.10** on the **Palo Alto Networks PA-200** (`MERLIN` rev `1.0`, Cavium OCTEON II `CN6320-AAP` pass 2.2).

---

## 1. Stock U-Boot Boot Chain (Zero-Brick Autoboot Strategy)

Inspecting `/boot/u-boot-merlin_mp.bin` and running `printenv` on `U-Boot 4.1.6.0-7` (Apr 2012) revealed the exact default environment:

```text
bootcmd=$(kld); $(boot)
kernel=vmlinux.oct2-mp
extra=quiet
mem=2560
console=console=ttyS0,9600n8
rootfs=root=/dev/sda$(partition)
kld=ext2load ide 2:$(kernel_partition) $(loadaddr) /boot/$(kernel)
boot=bootoctlinux $(loadaddr) $(console) $(rw) mem=$(mem) $(rootfs) numcores=$(numcores) $(extra) mtdparts=$(mtdparts) init=/sbin/init_single_core
loadaddr=0x20000000
numcores=2
partition=1
kernel_partition=1
```

Key findings that shaped our design:
1. **No cryptographic signature verification:** `verify not supported` — U-Boot loads any valid 64-bit big-endian MIPS64 ELF image (`vmlinux.elf`, single `LOAD` segment at `0xffffffff81100000`).
2. **Automatic fallback to partition 1 (`ide 2:1`):** At boot, U-Boot calls `ext2setpartition` on partition 6 (`ide 2:6`, stock `panrepo`) to choose between `sysroot0` (`sda2`) and `sysroot1` (`sda3`). When partition 6 does not exist, U-Boot falls back cleanly to `kernel_partition=1` and executes `ext2load ide 2:1 0x20000000 /boot/vmlinux.oct2-mp`.
3. **Classic `ext2`/`ext3` requirement in U-Boot 2012:** U-Boot's `ext2fs.c` does **not** support `ext4` extents, 64-bit metadata, or `metadata_csum` (and uses 128-byte inodes). Therefore, we place a small **128 MiB classic `ext3`** boot partition (`mkfs.ext3 -b 4096 -I 128 -O ^extent,^64bit,^metadata_csum`) on **`/dev/sda1`** holding `/boot/vmlinux.oct2-mp`, while **`/dev/sda2`** uses full modern **`ext4`** for OpenWrt's root filesystem (`/`).
4. **Zero modification to the 8 MiB U-Boot NOR flash:** No `setenv`/`saveenv` or U-Boot flashing is required. Swapping back the original SSD restores stock PAN-OS immediately.

---

## 2. Kernel Command Line Override & The Critical `mem=2560` Bug Fix

U-Boot's default `boot` command passes four incompatible parameters to mainline Linux 6.6:
- `root=/dev/sda1` (our OpenWrt rootfs is on `/dev/sda2`)
- `init=/sbin/init_single_core` (does not exist in OpenWrt → would cause kernel panic)
- `quiet` (suppresses serial diagnostics)
- **`mem=2560` (unitless!)** — **Critical bug!**

### Why `mem=2560` Caused an Early Kernel Panic
Cavium's legacy Linux 2.6.32 SDK treated unitless `mem=2560` as **2560 MiB**. Mainline Linux 6.6 (`arch/mips/cavium-octeon/setup.c`, using `memparse()`) interprets unitless `mem=2560` as **2560 bytes**, causing `plat_mem_setup()` to register only 2.5 KB of RAM and panic immediately while unflattening the Device Tree:
```text
Kernel panic - not syncing: early_init_dt_alloc_memory_arch: Failed to allocate 4712 bytes align=0x40
```

### Our Fix (`patches-6.6/120-cmdline-hack.patch` + `image/Makefile`)
OpenWrt's `octeon` target already enables `CONFIG_IMAGE_CMDLINE_HACK=y`, where a leading `-` in `CMDLINE` replaces `arcs_cmdline`. However, leaving `mem=4096M` or `mem=8192M` inside `arcs_cmdline` triggers generic MIPS `early_parse_mem()`, which **overwrites** Octeon's `cvmx_bootmem` physical RAM map and breaks `octeon_bootinfo` (`Incompatible bootmem descriptor version: 0.0`).

We therefore extended `octeon_use_image_cmdline()` in `target/linux/octeon/patches-6.6/120-cmdline-hack.patch` to:
1. Reset `max_memory = ULLONG_MAX; reserve_low_mem = 0;` (clearing U-Boot's broken unitless `mem=2560`).
2. Parse any explicit `mem=...` token into `max_memory` (treating `mem=0` as `ULLONG_MAX`).
3. **Strip `mem=...` out of `arcs_cmdline` via `memmove()`** so generic MIPS `early_parse_mem()` never overwrites Octeon's `cvmx_bootmem` map!

```c
if (replace) {
    char *mem_arg, *endp;

    strlcpy(arcs_cmdline, p, sizeof(arcs_cmdline));
    max_memory = ULLONG_MAX;
    reserve_low_mem = 0;

    mem_arg = strstr(arcs_cmdline, "mem=");
    if (mem_arg) {
        max_memory = memparse(mem_arg + 4, &endp);
        if (max_memory == 0)
            max_memory = ULLONG_MAX;
        /* Strip mem= so generic MIPS early_parse_mem() does not overwrite cvmx_bootmem */
        while (*endp == ' ')
            endp++;
        memmove(mem_arg, endp, strlen(endp) + 1);
    }
}
```

And defined the safe stock **4 GB** default in `target/linux/octeon/image/Makefile`:
```makefile
PA200_CMDLINE:=-console=ttyS0,9600n8 root=/dev/sda2 rootfstype=ext4,ext3,ext2 rootwait mem=4096M
```

**Result:**
- Stock **4 GB** units work safely by default (`mem=4096M`), even if the kernel ELF is copied manually.
- Both `scripts/flash_pa200_ssd.sh` and `scripts/build_openwrt_pa200.sh` interactively prompt the user for installed RAM (**defaulting to 4 GB** if Enter is pressed, with options for **8 GB** `mem=8192M`, **auto-detect** `mem=0`, or custom MB).
- During flashing, `scripts/flash_pa200_ssd.sh` patches the 1024-byte `CMDLINE:` slot directly inside `/boot/vmlinux.oct2-mp` on the SSD, so **a single prebuilt Release image supports 4 GB, 8 GB, and auto-detect without recompiling**.
- Furthermore, because `plat_mem_setup()` allocates RAM from U-Boot's `cvmx_bootmem` pool until `total >= max_memory` **or** physical RAM is exhausted, the kernel never over-allocates beyond what U-Boot actually detected.

---

## 3. Custom Device Tree (`cn6320_paloalto_pa200.dts`)

File: [cn6320_paloalto_pa200.dts](../openwrt-pa200/files/target/linux/octeon/files/arch/mips/boot/dts/cavium-octeon/cn6320_paloalto_pa200.dts)

Built on top of Linux 6.6's `/include/ "octeon_3xxx.dtsi"` and embedded directly into the kernel ELF `.appended_dtb` section via `CONFIG_MIPS_ELF_APPENDED_DTB=y` and `append-dtb-elf`:

| Subsystem | DTS Configuration | Why It Was Needed |
| :--- | :--- | :--- |
| **UART0 / UART1** | `clock-frequency = <800000000>`, `current-speed = <9600>` | CN6320 IO clock is **800 MHz** (not 500/600 MHz like CN5020/CN6130); wrong clock causes garbled serial output. |
| **Bootbus / NOR Flash** | `/delete-node/ bootbus@1180000000000;` | Keeps U-Boot's chip-select timings intact and prevents Linux from exposing the 8 MiB U-Boot CFI NOR flash as writable (anti-brick safety). |
| **USB 2.0 (CN6320)** | `/delete-node/ usbn@1180068000000;` + `uctl@118006f000000` (`ehci` + `ohci`, IRQ `<0 56>`) | `usbn` belongs to CN3xxx/CN5xxx; CN6320 uses `uctl` with big-endian EHCI/OHCI registers. |
| **MDIO & Data PHYs** | `smi0` (`0x1180000001800`): `phy0`–`phy3` @ `0..3` → `pip/interface@0/ethernet@0..3` (`lan0`–`lan3`) | Binds the 4 SGMII ports to the **Marvell 88E1240** Quad Gigabit PHY (`0x01410e31`), eliminating deprecated link-status warnings and enabling native carrier/speed negotiation. |
| **MDIO & Mgmt PHY** | `smi1` (`0x1180000001900`): `mgmtphy` @ `0` → `mix0` (`mgmt0`) | Binds `octeon_mgmt` to the **Broadcom BCM5241** 10/100 MII PHY (`0x0143bc31`). |
| **Factory MACs** | `local-mac-address = [ 00 00 00 00 00 00 ];` + `/aliases` (`mix0`, `pip`) | Enables Linux's `octeon_fill_mac_addresses()` to populate the real factory MACs from U-Boot `octeon_bootinfo->mac_addr_base` (`b4:0c:25:38:e5:00`–`04`). |
| **I2C, RTC & Thermal/Fan** | `twsi0` (`0x1180000001000`): `jc42@18`, `jc42@19` (DDR3 DIMM temps), `hwmon@2c` (`winbond,w83792d`), `rtc@6f` (`xicor,x1205`) + `twsi1` (`0x1180000001200`) | Auto-probes both DDR3 thermal sensors, the Winbond W83792G CPU temp/voltage/fan controller, and the onboard X1226 RTC (`/dev/rtc0`). |

---

## 4. Kernel Drivers Enabled (`target/linux/octeon/config-6.6`)

All storage and core PHY drivers are built-in (`=y`) rather than loadable modules so `/dev/sda2` mounts directly without requiring an initramfs:

- **`CONFIG_SATA_SIL24=y`** — **Essential!** The PA-200's SATA controller is a PCIe x1 **Silicon Image SiI3132** (`1095:3132`), which is **not AHCI**. Without `sata_sil24` built-in, the kernel cannot see the SSD.
- **`CONFIG_MARVELL_PHY=y`** — Drives the Marvell **88E1240** Quad Gigabit SGMII PHY (`lan0`–`lan3`).
- **`CONFIG_BROADCOM_PHY=y`** + `CONFIG_BCM_NET_PHYLIB=y` — Drives the Broadcom **BCM5241** 10/100 MII PHY (`mgmt0`).
- **`CONFIG_RTC_CLASS=y`** + **`CONFIG_RTC_DRV_X1205=y`** (`HCTOSYS` / `SYSTOHC`) — Drives the X1226 RTC (`0-006f`).
- **`CONFIG_HWMON=y`**, **`CONFIG_SENSORS_W83792D=y`**, **`CONFIG_SENSORS_JC42=y`**, **`CONFIG_SENSORS_LM75=y`**, **`CONFIG_I2C_CHARDEV=y`** — Winbond W83792G hardware monitor (`0-002c`), DDR3 DIMM JC42 thermal sensors (`0-0018`, `0-0019`), and `/dev/i2c-*` access.
- **Power optimization options:**
  - `# CONFIG_OCTEON_ILM is not set` — Removes the Octeon Interrupt Latency Monitor that fired **1,000 interrupts/second** continuously, keeping the CPU awake.
  - `CONFIG_NO_HZ=y` + `CONFIG_NO_HZ_IDLE=y` — Replaces periodic timer ticks (`CONFIG_HZ_PERIODIC`) with tickless idle so both cores stay asleep in `r4k_wait`.
  - `CONFIG_PCIEASPM=y` + `CONFIG_PCIEASPM_POWERSAVE=y` — Enables PCIe Active State Power Management (`powersave` policy).
- Already enabled in OpenWrt's `octeon/generic`: `CONFIG_EXT4_FS=y`, `CONFIG_EXT4_USE_FOR_EXT2=y`, `CONFIG_OCTEON_ETHERNET=y`, `CONFIG_OCTEON_MGMT_ETHERNET=y`, `CONFIG_MDIO_OCTEON=y`, `CONFIG_I2C_OCTEON=y`, `CONFIG_OCTEON_WDT=y`, `CONFIG_HW_RANDOM_OCTEON=y`, `CONFIG_USB_EHCI_HCD_PLATFORM=y`, `CONFIG_USB_OHCI_HCD_PLATFORM=y`, `CONFIG_LEDS_CLASS=y`.

---

## 4B. Dual-Core SMP, Variable Fan Control & CPLD LEDs

### 1. Enabling Both CPU Cores (`patches-6.6/410-pa200-smp-and-bootbus.patch`)
Although stock U-Boot launches the kernel with `coremask: 0x3`, its older `cvmx_bootinfo` structure leaves `sysinfo->core_mask` incomplete for Linux 6.6. Merging `octeon_boot_desc_ptr->core_mask` into `sysinfo->core_mask.coremask_bitmap[0]` in `arch/mips/cavium-octeon/setup.c` brings up **both CN6320 cores (`0-1`)** cleanly (`smp: Brought up 1 node, 2 CPUs`, 1600 BogoMIPS per core) with Core 1 idling in `r4k_wait`.

### 2. Variable Fan Speed Control (`patches-6.6/411-pa200-w83792d-pwm-prescale.patch` + `pa200-fancontrol`)
Stock U-Boot leaves the Winbond `W83792G` FAN2 pre-scale register (`0x82`) at `0x81` (~1.5 kHz PWM), which keeps the PA-200's 3-wire fan transistor saturated at ~4,100 RPM for any non-zero duty cycle.
- Writing **`0x82 = 0xff`** (low-frequency clock + max prescale 128 → **~23 Hz PWM**) inside `w83792d_init_client()` (gated by `of_machine_is_compatible("paloalto,pa-200")`) unlocks smooth, linear speed control via standard Linux `pwm2`:
  - `pwm2 = 16` → **~2,721 RPM** (quiet idle)
  - `pwm2 = 32` → **~2,960 RPM**
  - `pwm2 = 64` → **~3,245 RPM**
  - `pwm2 = 112` → **~3,650 RPM**
  - `pwm2 = 160` → **~3,924 RPM**
  - `pwm2 = 240` → **~4,115 RPM** (100% full speed)
- **Auxiliary 2nd Fan Header (`FAN1` / `Q23`, next to DDR3 `J10`):** Unlike `FAN2` (PWM mode), the PA-200's second 3-pin fan header is wired to `W83792G` **`FAN1` / `PWM1`** (reg `0x81`) and **only spins in DC mode (`pwm1_mode = 0`)** — U-Boot's default `0x8f` (PWM mode) leaves it off! `pa200-fancontrol` supports `FAN1` natively via UCI (`fan1_mode`: `auto` thermal boost ≥ `fan1_on_temp`, `always` continuous cooling, or `off` with critical fail-safe).
- Because W83792G's `temp2` and `temp3` inputs are unconnected (`-30.5 °C`) while the CPU thermistor is on `temp1` (`~50 °C`), our lightweight UCI service (`/etc/init.d/pa200-fancontrol`, `/etc/config/pa200_fan`) monitors **CPU `temp1` + both DDR3 DIMM `jc42` sensors**, applies 2 °C downward hysteresis, sets `fan1_div = 8` and `fan2_div = 8`, drives the `FAN`/`TEMP`/`ALARM` LEDs, and enforces an unconditional **100% fail-safe** on both fans on exit or sensor failure.

### 3. Lattice `LCMXO640C` CPLD LED Driver (`patches-6.6/410-pa200-smp-and-bootbus.patch`)
Reading `CVMX_MIO_BOOT_REG_CFGX(2)` revealed that U-Boot maps the CPLD on **Bootbus CS2 at physical `0x1b040000`** (8-bit, 64 KiB). Live bit testing mapped all 11 implemented LED bits across `LED_CTRL0` (offset 3, `0x7f`) and `LED_CTRL1` (offset 4, `0x0f`).
- Our kernel driver exposes all 11 LEDs as standard **`/sys/class/leds/pa200:*`** devices (spinlock-protected) while keeping `RESET_CTRL` (offset 2) and `PW_SHUTDOWN` (offset 6) strictly read-only.
- Boot sequence: kernel initializes `PWR` green + `STATUS` amber (`0x41`); once OpenWrt userspace finishes booting (`etc/board.d/01_leds`), `STATUS` switches to **solid green**; `pa200-fancontrol` dynamically maintains `FAN` (green/red), `TEMP` (green/amber), and `ALARM` (red on fault). All 11 LEDs are also configurable in LuCI (`System → LED Configuration`).

### 4. ECC DDR3 EDAC Fix (`patches-6.6/412-pa200-edac-lmc-grain.patch`)
The PA-200 uses **ECC DDR3 memory**, monitored by Cavium's `octeon_lmc_edac` driver. Upstream Linux 6.6 leaves `mci->dimms[0]->grain = 0`, causing `drivers/edac/edac_mc.c` to print a noisy `WARN_ON_ONCE(!e->grain)` stack trace on the first corrected single-bit ECC error. Initializing `mci->dimms[0]->grain = 8` (64-bit ECC bus width) keeps ECC logging clean and warning-free.

---

## 5. OpenWrt Userland Integration

- **`base-files/lib/preinit/01_sysinfo`:** Palo Alto's custom `CVMX_BOARD_TYPE_MERLIN` shares the same numeric enum ID as `CVMX_BOARD_TYPE_UBNT_E200`. Returning early on `"paloalto,pa-200"*` lets OpenWrt's generic Device Tree sysinfo handler set `/tmp/sysinfo/board_name` = `paloalto,pa-200` and `model` = `Palo Alto Networks PA-200`.
- **`base-files/etc/board.d/01_network`:** Configures `mgmt0 lan1 lan2 lan3` as `br-lan` (`192.168.1.1/24` with DHCP + LuCI) and `lan0` as `wan` (DHCP).
- **`base-files/etc/board.d/01_leds`:** Switches `pa200:green:status` ON and `pa200:amber:status` OFF once OpenWrt finishes booting.
- **`base-files/etc/config/pa200_fan` + `etc/init.d/pa200-fancontrol` + `usr/sbin/pa200-fancontrol`:** Automatic thermal fan speed & `FAN`/`TEMP`/`ALARM` LED controller, enabled automatically via `etc/uci-defaults/99-pa200-init` (which also pins `opkg flag hold base-files` so `opkg upgrade` cannot overwrite PA-200 board files).
- **`base-files/lib/upgrade/platform.sh`:** Adds `paloalto,pa-200` support so `sysupgrade` mounts `/dev/sda1` (`ext3`) at `/boot`, writes the new kernel to `/boot/boot/vmlinux.oct2-mp` (i.e. `/boot/vmlinux.oct2-mp` inside partition 1 for U-Boot `ide 2:1`), and flashes rootfs to `/dev/sda2`.
- **`openwrt-pa200/pa200.config`:** Full v2.0 package seed including LuCI, WireGuard (+ LuCI), OpenVPN (+ LuCI), Tailscale kernel deps (`kmod-tun`, `ca-bundle`), SQM/CAKE (+ LuCI), LXC cgroups/namespaces/`veth`/`macvlan`/`br-netfilter`, IPsec/GRE/VXLAN/LACP/`conntrack-netlink`/`nft-tproxy`/`nft-bridge`, USB storage (`ext4`/`FAT32`/`exFAT`/`NTFS3`), USB 4G/5G/Gigabit/Serial, and Mini-PCIe Wi-Fi (`wpad-basic-mbedtls`, `iw`, `iwlwifi` + `iwl6000g2a`, `ath9k`, `ath10k` + `qca988x`, `mt76x2`).
- **`image/Makefile`:** Adds `Device/paloalto_pa200` with `KERNEL := kernel-bin | strip-kernel | patch-cmdline | append-dtb-elf` and preinstalls `blkid`, `ethtool`, `i2c-tools`, `kmod-of-mdio`, `mdio-tools`, `pciutils`, and `sfdisk`.

---

## 6. Known Limitations & Caveats

1. **Hardware revisions & U-Boot versions:**
   - Verified on **MERLIN rev 1.0**, **CN6320-AAP pass 2.2** (dual-core 800 MHz), **U-Boot 4.1.6.0-7** (Apr 2012), 4 GB & 8 GB DDR3 RAM.
   - Newer PA-200 boards (e.g., `MERLIN` rev `2.0`, `CN6220-AAP`, `U-Boot 8.x`) may have different U-Boot defaults or signature/lockdown behavior. Always test on a spare SSD first.
2. **Do NOT probe I2C-0 address `0x61`:**
   - Running `i2cget` or `i2cdump` on I2C bus 0 address `0x61` wedges SDA low until a physical power cycle (which also prevents warm `reboot` and RTC access until power-cycled).
3. **Harmless `** Bad partition - ide 2:6 **` & `UBNT E200/E220` messages at boot:**
   - Both are completely harmless: the first triggers U-Boot's automatic fallback to `ide 2:1`; the second is due to the shared Cavium board enum ID (`mmc-slot@0 not found`, no-op).
4. **RTC backup battery (`CR1220`):**
   - Most retired PA-200 units have a depleted CR1220 coin cell (`rtc-x1205 0-006f: power failure detected`). Replacing the CR1220 cell lets the RTC keep time across power cycles.
5. **Serial console speed:**
   - Fixed at `9600 8-N-1` to match stock U-Boot; verbose kernel logs take a few extra seconds to print at 9600 baud (completely normal).
6. **`opkg` packages & kernel modules (`kmod-*`):**
   - All pure-userspace `mips64_octeonplus` packages (`htop`, `nano`, `tcpdump`, `iperf3`, `curl`, `luci-app-*`, etc.) install normally via `opkg update && opkg install <pkg>`.
   - Because this port uses a custom-compiled kernel (`CONFIG_SATA_SIL24=y`, PA-200 patches, `NO_HZ_IDLE`), its kernel vermagic differs from official `downloads.openwrt.org` `kmods`. Consequently, `opkg list-upgradable` may report unresolved `kmod-*` dependencies for legacy `firewall`/`libnetfilter-conntrack3` (harmless — OpenWrt already uses `firewall4`/nftables), and `base-files` is pinned via `opkg flag hold base-files`. To add extra `kmod-*` modules (e.g., WireGuard or USB storage), select them via `make menuconfig && make build`.
