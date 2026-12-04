# Notes & Lessons for Other Cavium Octeon / Enterprise Appliance Ports

> [Back to README](../README.md) | [Technical Details](TECHNICAL_DETAILS.md) | [Hardware Findings](HARDWARE_FINDINGS.md)

If you are porting OpenWrt or mainline Linux to another retired **Cavium OCTEON / OCTEON II / OCTEON III** enterprise appliance (such as Palo Alto PA-500, PA-220, Cisco/Viptela, Juniper, Riverbed, Fortinet, or Lanner/Portwell ODM boxes), these lessons from the PA-200 bring-up can save you days of debugging.

---

## 1. Never Touch U-Boot Flash Unless You Truly Have To
- Many enterprise appliances boot from removable SATA SSDs, CF cards, or internal USB DOMs, even when their U-Boot console looks "locked" or custom-branded.
- **Always inspect the stock disk read-only first** (`mount -o ro,noload /dev/sdXN ...`) on a Linux host:
  - Look for `/boot/u-boot*.bin`, `/boot/vmlinux*`, `/var/log/dmesg`, `/var/log/messages`, `/etc/fstab`, and `/lib/modules/`.
  - `strings` on the stock U-Boot image inside `/boot` immediately reveals the exact `bootcmd`, default filenames, and whether cryptographic verification (`verify`) is even implemented.
  - `readelf -h -l` on the stock `vmlinux` tells you the exact ELF class, endianness, `LOAD` address (`0xffffffff81100000`), and entry constraints.
- If U-Boot falls back to a known partition/filename when a vendor partition is absent (like `ide 2:6` → `ide 2:1 /boot/vmlinux.oct2-mp` on the PA-200), **use that fallback on a spare disk** for 100% risk-free, instantly reversible bring-up.
- In your Linux Device Tree, consider deleting or marking `read-only` the `bootbus` / NOR flash node (`0x1f400000`) so Linux cannot accidentally erase U-Boot.

---

## 2. Beware Classic Cavium SDK U-Boot Pitfalls on Modern Linux 6.x

| Pitfall | Symptom | Solution |
| :--- | :--- | :--- |
| **Unitless `mem=2560` in `bootcmd`** | Instant `Kernel panic: early_init_dt_alloc_memory_arch: Failed to allocate ... bytes` | Cavium's old 2.6.x SDK treated unitless `mem=` as MiB; Linux 6.x `memparse()` treats it as **bytes**! Reset `max_memory = ULLONG_MAX; reserve_low_mem = 0;` in `octeon_use_image_cmdline()` when overriding `cmdline`. |
| **U-Boot 2012 `ext2load` vs `ext4`** | `** Unable to read ... **` or corrupt load | Format the boot partition as **classic `ext3` / `ext2`** (`mkfs.ext3 -b 4096 -I 128 -O ^extent,^64bit,^metadata_csum`) and keep it ≤ 2 GiB; put rootfs on a separate `ext4` partition (`sda2`). |
| **Custom `init=` or `quiet` in U-Boot** | Kernel panic (`Requested init ... failed`) or silent boot | Use OpenWrt's `CONFIG_IMAGE_CMDLINE_HACK=y` with a leading `-` (`CMDLINE := -console=ttyS0,9600n8 root=/dev/sda2 ...`) to completely replace U-Boot's `arcs_cmdline`. |
| **Wrong UART `clock-frequency` in DTS** | Garbled characters right after `bootconsole [early0] disabled` | Check U-Boot's `IO clock` line (`800 MHz` on CN6320, `600 MHz` on CN6130, `500 MHz` on CN5020) and match `clock-frequency` + `current-speed` in `uart0`. |
| **Wrong USB controller node (`usbn` vs `uctl`)** | USB dead or bus hang on CN6xxx | `octeon_3xxx.dtsi` includes CN5xxx `usbn@1180068000000`. Delete `usbn` on Octeon II (`CN6xxx`) and define `uctl@118006f000000` (`ehci` + `ohci`). |
| **`.notes` ELF section on old U-Boot** | U-Boot refuses or fails to allocate ELF segments | Keep OpenWrt's `strip-kernel` (`strip -R .notes`) before `append-dtb-elf`. |
| **Missing `/aliases` in custom DTS** | Random MAC addresses on every boot | Include `local-mac-address = [ 00 00 00 00 00 00 ];` on `mix0`/`ethernet@*` AND `/aliases { mix0 = &mix0; pip = &pip; };` so `octeon_fill_mac_addresses()` fills the factory MACs from `octeon_bootinfo`. |
| **`CVMX_BOARD_TYPE` enum collisions** | Wrong board detected in `01_sysinfo` or `ubnt_prune_device_tree` | Vendors reuse private board-type numbers that collide with Ubiquiti enums (`UBNT_E200`). Override detection via `/sys/firmware/devicetree/base/compatible` in `01_sysinfo`. |

---

## 3. Fast Two-Stage Hardware Bring-Up Workflow

1. **Stage 1 (Minimum Bootable Kernel + Diagnostics):**
   - Visually inspect the PCB! Never assume `AHCI` — many Octeon II/III boards use discrete PCIe SATA chips like **Silicon Image SiI3132 (`sata_sil24`)** or Marvell 88SE91xx/92xx. Build the storage driver **`=y` (built-in)**!
   - Build in the common PHY drivers (`MARVELL_PHY`, `BROADCOM_PHY`, `VITESSE_PHY`, `REALTEK_PHY`, `AT803X_PHY`, `MICREL_PHY`, `SMSC_PHY`) and include **`mdio-tools`**, **`pciutils`**, **`i2c-tools`**, and **`ethtool`** in the first image.
   - Leave `phy-handle` out of the first DTS if you don't know the MDIO addresses yet; expose `smi0`/`smi1` and boot once.
2. **Stage 2 (Exact DTS Binding):**
   - Run `for b in $(mdio); do echo "=== $b ==="; mdio "$b"; done` on the live OpenWrt shell.
   - Look up the returned 32-bit `PHY-ID` values directly in Linux `include/linux/*phy*.h` and `drivers/net/phy/`.
   - Add exact `phy-handle` bindings, fix `01_network` interface names, enable the RTC/hwmon drivers, and rebuild!

---

## 4. Ideas for Community Contributions on This PA-200 Port

- **Enable 2nd CPU core (full SMP):** Inspect `octeon_bootinfo->major_version`, `minor_version`, `core_mask`, and `ext_core_mask` vs `octeon_boot_desc_ptr->core_mask` in `arch/mips/cavium-octeon/setup.c` so both CN6320 cores come online.
- **Winbond `W83792G` hwmon node:** Run `i2cdetect -y -r 0` (and `1`) to identify the exact I2C address (`0x2c`–`0x2f`), add the DT node, and verify `lm-sensors` fan/temperature telemetry.
- **Lattice `LCMXO640C` CPLD LED driver:** Reverse engineer the bootbus CS/offset of `MERLIN_CPLD_REG_LED_CTRL0/1` (using `u-boot-merlin_mp.bin`) to expose front-panel LEDs via Linux `syscon` / `leds-syscon` or a lightweight platform driver.
- **Test on PA-200 rev 2.0 (`CN6220` / `U-Boot 8.x`):** Report findings via GitHub Issues or Pull Requests!
