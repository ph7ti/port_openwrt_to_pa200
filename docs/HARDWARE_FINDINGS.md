# Palo Alto PA-200 Hardware Findings & Reverse Engineering Notes

> [Back to README](../README.md) | [Technical Details](TECHNICAL_DETAILS.md) | [Notes for Other Ports](NOTES_FOR_OTHER_PORTS.md)

Complete hardware documentation collected from physical teardown ([pictures/](../pictures/)), U-Boot inspection (`printenv`, `hmd`, `cpld_reg display`, `pci`), stock PAN-OS `dmesg`, and OpenWrt 24.10 runtime probing (`lspci`, `mdio`, `i2cdetect`).

---

## 1. System Overview (Tested Unit)

| Property | Value |
| :--- | :--- |
| **Model** | Palo Alto Networks PA-200 |
| **Internal Board Codename** | `MERLIN` rev `1.0` (`CVMX_BOARD_TYPE_MERLIN`) |
| **PCB / ODM Markings** | `B930A403AB3B800821 MADE IN TAIWAN`, sticker `(R)COB-B800-3501 101` / `BIOS:V1.1.0.B0` |
| **SoC / CPU** | Cavium **OCTEON II CN6320-AAP pass 2.2** (MIPS64r2 big-endian, CPU rev `000d900a`) |
| **Clocks** | Core `800 MHz`, IO `800 MHz`, DDR `666 MHz` (`1332 MT/s`) |
| **RAM** | **2× full-size ECC DDR3 DIMM slots** (`J9`, `J10`, hardware ECC monitored by `octeon_lmc_edac`). Ships with 1× 4 GB Virtium ECC DDR3 (Micron `D9PFJ`). **Tested and working with 2× 4 GB = 8 GB (8192 MB)!** |
| **Bootloader** | `U-Boot 4.1.6.0-7` (Apr 18 2012) stored in 8 MiB parallel CFI NOR Flash |
| **Storage** | 2.5" SATA SSD — stock: `Virtium StorFly VSFA25RC016G-201` (16 GB / 14.84 GiB, LBA48) |
| **Console** | Front RJ-45 (`Amphenol`), RS-232 (`9600 8-N-1`, no flow control), `ttyS0` @ `0x1180000000800` |

---

## 2. Motherboard IC Bill of Materials (BOM)

Refer to high-resolution photos in [pictures/](../pictures/):

| Component | Chip / Marking | Bus / Address | Linux Driver | Photo Reference |
| :--- | :--- | :--- | :--- | :--- |
| **SoC** | Cavium `CN6320-AAP` (under large heatsink) | Native | `octeon` | [Full Board](../pictures/20261203_160722.jpg) |
| **SATA Controller** | **Silicon Image `SiI3132CNU`** (`QCN339.1-1`) | PCIe Port 1 (`01:00.0`, `1095:3132`) | `sata_sil24` (`CONFIG_SATA_SIL24=y`) | [SATA Close-up](../pictures/20261203_160858.jpg) |
| **Quad Data Ethernet PHY** | **Marvell `88E1240`** (under small heatsink + `GST5009 LF` magnetics) | MDIO `smi0` (`0x1180000001800`) @ `0x00`–`0x03`, PHY ID `0x01410e31` | `marvell` (`CONFIG_MARVELL_PHY=y`) | [Front Ports / PHY](../pictures/20261203_160722.jpg) |
| **Mgmt Ethernet PHY** | **Broadcom `BCM5241`** (`U12`, 25 MHz xtal + `Pulse H1102NL`) | MDIO `smi1` (`0x1180000001900`) @ `0x00`, PHY ID `0x0143bc31` | `broadcom` (`CONFIG_BROADCOM_PHY=y`) | [Mgmt PHY & Console](../pictures/20261203_160736.jpg) |
| **CPLD** | **Lattice `LCMXO640C-3TN100C`** (MachXO 640) | Bootbus CS2 `0x1b040000` (8-bit, 64 KiB) | Built-in PA-200 CPLD LED driver (`/sys/class/leds/pa200:*`) | [CPLD & Hwmon](../pictures/20261203_161019.jpg) |
| **Hardware Monitor** | **Winbond `W83792G`** (`U10`) | I2C `twsi0` (`0-002c`, subclient `0x48`) | `w83792d` (`CONFIG_SENSORS_W83792D=y`) + PA-200 PWM quirk | [CPLD & Hwmon](../pictures/20261203_161019.jpg) |
| **RTC** | **Intersil/Xicor `X1226`** (+ `CR1220` coin cell) | I2C `twsi0` (`0-006f`) | `rtc-x1205` (`CONFIG_RTC_DRV_X1205=y`) | [Battery Area](../pictures/20261203_160736.jpg) |
| **Boot NOR Flash** | 8 MiB CFI parallel NOR (`U34`, TSOP-56, `QC OK` sticker) | Bootbus CS0 `0x1f400000` (1×16 in 8-bit bank) | Intentionally disabled in DTS for safety | [Flash & JTAG](../pictures/20261203_161019.jpg) |
| **Clock Generator** | `ICS 413512B1100L` | Clock tree | Hardware configured | [Board Center](../pictures/20261203_160736.jpg) |
| **USB 2.0 Host** | Native CN6320 `uctl` (front USB-A port) | `0x16f0000000000` (EHCI) / `0x400` (OHCI), IRQ `56` | `ehci-platform` / `ohci-platform` | [Front Panel](../pictures/20261203_161001.jpg) |
| **Mini-PCIe Slot** | 52-pin Mini-PCIe (`358 RB` / `J5-1` half-height clip) | PCIe Port 0 (`01:00.0`, Gen1 x1, MSI) | `iwlwifi`, `ath9k`, `ath10k`, `mt76x2` | [Mini-PCIe & SATA](../pictures/20261203_160858.jpg) |
| **Dual Fan Power Stages** | 2× ON Semi `MJD45H11` (`Q10` primary, `Q23` aux) + `2N7002` | `W83792G` `FAN2` (PWM) & `FAN1` (DC) | `w83792d` + `pa200-fancontrol` | [2nd Fan Header](../pictures/20261204_152233.png) |
| **Debug Headers** | `J1` (14-pin EJTAG), `JP3` (PLD JTAG), `CASE OPEN`, `PWRBT`, `RESET` | — | — | [JTAG & Edge](../pictures/20261203_160747.jpg) |

---

## 3. Notable Hardware Discoveries

### 1. Upgradable DDR3 RAM (4 GB → 8 GB Confirmed!)
Unlike most embedded appliances with soldered RAM, the PA-200 motherboard has **two standard full-size DDR3 DIMM sockets** (`J9` and `J10`, visible in [20261203_160836.jpg](../pictures/20261203_160836.jpg)).
- Stock configuration: 1× 4 GB DDR3 module (Virtium, Micron `D9PFJ`).
- Adding a second matching 4 GB DDR3 module (salvaged from a donor PA-200) is **immediately recognized by U-Boot (`DRAM: 8192 MB`)** and fully usable in OpenWrt (**`8139 MB` total**, **`~8.04 GB` available**)!

### 2. Non-AHCI SATA Controller (`SiI3132CNU`)
PCIe Port 0 is unpopulated (timeout on boot); PCIe Port 1 (x1, Gen1) connects to a **Silicon Image SiI3132** 2-port SATA II controller (`1095:3132`), of which port 0 (`ata1`) connects to the 2.5" SATA cable (3.0 Gbps link). It uses `sata_sil24`, **not** `ahci`.

### 3. True 5-Port Direct PHY Architecture (No Proprietary Switch ASIC!)
U-Boot and OpenWrt see all 5 front RJ-45 ports directly as independent Linux network interfaces (`mgmt0` + `lan0`–`lan3`), backed by standard off-the-shelf PHYs (**Broadcom BCM5241** on `smi1 @ 0` and **Marvell 88E1240** Quad SGMII on `smi0 @ 0..3`). There is no locked-down proprietary switch chip to reverse engineer!

### 4. Active Internal Mini-PCIe Expansion Slot (`358 RB` / `J5-1`, PCIe Port 0 Confirmed!)
Next to the SATA connector ([20261203_160858.jpg](../pictures/20261203_160858.jpg)), the PA-200 motherboard features a **soldered, powered, fully functional 52-pin Mini-PCIe slot (`358 RB`)** with a half-height retention clip (`J5-1`) and full-height mounting pads (`J5-2`):
- **Bus routing (verified live!):** Connected directly to **CN6320 PCIe Port 0** (`bus 0000:01`, x1, Gen1 2.5 GT/s, 64-bit BAR, MSI supported) — **not** SATA/mSATA.
- **Verified hardware:** Installing an **Intel Centrino Advanced-N 6205** (`8086:0085`, half-height Mini-PCIe) brings up `PCIe: Port 0 link active, 1 lanes, speed gen1` in both U-Boot and Linux 6.6!
- **Expansion possibilities:** Supports Mini-PCIe Wi-Fi cards (**Intel `iwlwifi`**, **Atheros `ath9k`/`ath10k`**, **MediaTek `mt76x2`** — note Intel Centrino restricts 5 GHz AP mode in firmware, while Atheros/MediaTek cards support full dual-band 2.4 + 5 GHz AP mode), extra PCIe NICs, or other PCIe x1 Mini-PCIe peripherals. *(mSATA SSDs are not compatible because the slot carries PCIe lanes, not SATA.)*

### 5. Functional 2nd Fan Header (`FAN1` / `Q23` — Software-Unlocked via DC Mode!)
Right next to DDR3 DIMM slot `J10` ([20261204_152233.png](../pictures/20261204_152233.png)), the PA-200 PCB has a **fully populated 2nd 3-pin fan header** with its own ON Semi `MJD45H11` (`5H11G`) PNP pass transistor (`Q23`), `2N7002` driver (`Q22`), flyback diode (`D19`), capacitor (`EC19`), and tachometer pull-up (`R455`):
- **Why it stays off at stock boot:** It is wired to `W83792G` **`FAN1` / `PWM1` (reg `0x81`)**, and unlike the stock primary fan (`FAN2`, which runs in PWM mode `pwm2_mode = 1`), **`FAN1` ONLY spins in DC mode (`pwm1_mode = 0`, bit 7 = 0 in reg `0x81`)**! Because U-Boot initializes `0x81 = 0x8f` (PWM mode), plugging a fan into it appears "dead" until `pwm1_mode` is switched to `0`!
- **Measured live behavior:** `pwm1_mode = 0` with `pwm1 >= 112` (`0x07..0x0f`) drives an identical 40 mm fan at **~4,115–4,326 RPM** with full tachometer reporting on `fan1_input` (`fan1_div = 8`), dropping DDR3 DIMM temperatures by ~4 °C; `pwm1 <= 96` (`0x00..0x06`) turns it silently OFF (`0 RPM`). Supported natively by `pa200-fancontrol` (`fan1_mode`: `auto`, `always`, or `off`).

---

## 4. Reference Bus & Register Dumps

### MDIO Bus Scan (OpenWrt `mdio-tools`)
```text
=== MDIO 8001180000001800 (smi0) ===
 DEV      PHY-ID  LINK
0x00  0x01410e31  down   # Marvell 88E1240 (lan0)
0x01  0x01410e31  down   # Marvell 88E1240 (lan1)
0x02  0x01410e31  down   # Marvell 88E1240 (lan2)
0x03  0x01410e31  down   # Marvell 88E1240 (lan3)

=== MDIO 8001180000001900 (smi1) ===
 DEV      PHY-ID  LINK
0x00  0x0143bc31  down   # Broadcom BCM5241 (mgmt0)
```

### I2C Bus 0 (`twsi0`, `0x1180000001000`)
- `0x18`, `0x19`: DDR3 DIMM 0 & DIMM 1 JEDEC JC42.4 thermal sensors (`jc42`, ~38–43 °C)
- `0x2c`: **Winbond `W83792G`** hardware monitor (`w83792d`, vendor `0x5c`, chip `0x7a`) — CPU temp on `temp1_input` (~49–51 °C); **primary fan (`Q10`)** on `fan2_input` / `pwm2` (PWM mode `pwm2_mode=1`, reg `0x82 = 0xff` ~23 Hz for smooth **2,721–4,115 RPM**); **auxiliary 2nd fan header (`Q23`, near DDR3 slot `J10`)** on `fan1_input` / `pwm1` (**requires DC mode `pwm1_mode=0`**, reg `0x81 = 0x0f`, ~4,100–4,300 RPM ON / `0x00` OFF!)
- `0x30`, `0x31`: DDR3 DIMM SPD write-protect
- `0x48`: `W83792G` internal I2C subclient
- `0x50`, `0x51`: DDR3 DIMM 0 & DIMM 1 SPD EEPROMs
- `0x54`, `0x57`: Board / TLV EEPROMs
- `0x61`: **WARNING — DO NOT PROBE** with `i2cget`/`i2cdump` (wedges I2C-0 SDA low until physical power cycle)
- `0x6f`: Xicor/Intersil `X1226` RTC (`rtc-x1205`)

### CPLD Registers (Bootbus CS2 @ `0x1b040000`, 8-bit)
```text
Offset 0  MERLIN_CPLD_REG_VERSION          = 0x15  (RO)
Offset 1  MERLIN_CPLD_REG_PWD_GOOD_STATUS  = 0xff  (RO)
Offset 2  MERLIN_CPLD_REG_RESET_CTRL       = 0xff  (DO NOT WRITE — resets board!)
Offset 3  MERLIN_CPLD_REG_LED_CTRL0        = 0x01  (RW, 7 bits implemented: 0x7f)
Offset 4  MERLIN_CPLD_REG_LED_CTRL1        = 0x00  (RW, 4 bits implemented: 0x0f)
Offset 5  MERLIN_CPLD_REG_GPIO_CAV         = 0x00
Offset 6  MERLIN_CPLD_REG_PW_SHUTDOWN      = 0x03  (DO NOT WRITE — powers off board!)
Offset 7  MERLIN_CPLD_REG_FAIL_SAFE_NOTIF  = 0x01
Offset 8  MERLIN_CPLD_REG_FAIL_SAFE_CTRL   = 0x00
```

#### Complete Front-Panel LED Bit Map (Verified Live)
| Register | Bit | Mask | Front-Panel LED | Color | Linux `/sys/class/leds/` Device |
| :--- | :---: | :---: | :--- | :--- | :--- |
| `LED_CTRL0` (3) | 0 | `0x01` | `PWR` | Green (also stays lit at `0x00`) | `pa200:green:power` |
| `LED_CTRL0` (3) | 1 | `0x02` | `FAN` | Green | `pa200:green:fan` |
| `LED_CTRL0` (3) | 2 | `0x04` | `FAN` | Red | `pa200:red:fan` |
| `LED_CTRL0` (3) | 3 | `0x08` | `ALARM` | Green | `pa200:green:alarm` |
| `LED_CTRL0` (3) | 4 | `0x10` | `ALARM` | Red | `pa200:red:alarm` |
| `LED_CTRL0` (3) | 5 | `0x20` | `STATUS` | Green | `pa200:green:status` |
| `LED_CTRL0` (3) | 6 | `0x40` | `STATUS` | Amber / Orange | `pa200:amber:status` |
| `LED_CTRL1` (4) | 0 | `0x01` | `HA` | Green | `pa200:green:ha` |
| `LED_CTRL1` (4) | 1 | `0x02` | `HA` | Amber / Orange | `pa200:amber:ha` |
| `LED_CTRL1` (4) | 2 | `0x04` | `TEMP` | Green | `pa200:green:temp` |
| `LED_CTRL1` (4) | 3 | `0x08` | `TEMP` | Amber / Orange | `pa200:amber:temp` |

### Stock 8 MiB CFI NOR Flash MTD Layout (Reference Only — DO NOT OVERWRITE)
```text
0x000000-0x100000 : "ub"          (1 MiB    - Primary U-Boot)
0x100000-0x3d0000 : "maint"       (2880 KiB - Maintenance kernel/recovery)
0x3d0000-0x3e0000 : "sysroot0"    (64 KiB   - Sysroot0 metadata)
0x3e0000-0x3f0000 : "sysroot1"    (64 KiB   - Sysroot1 metadata)
0x3f0000-0x400000 : "U-boot-env"  (64 KiB   - U-Boot environment)
0x400000-0x500000 : "ub-fs"       (1 MiB    - Failsafe U-Boot)
```

### Stock PAN-OS 16 GB SSD Partition Layout (Reference Only)
```text
/dev/sda1  ext3   7.8 MiB  LABEL=maint
/dev/sda2  ext3   1.9 GiB  LABEL=sysroot0   (contains /boot/vmlinux.oct2-mp)
/dev/sda3  ext3   1.9 GiB  LABEL=sysroot1
/dev/sda4  ext    11 GiB   Extended container
/dev/sda5  ext3   6.7 GiB  LABEL=pancfg
/dev/sda6  ext3   1.9 GiB  LABEL=panrepo    (checked by U-Boot as ide 2:6)
/dev/sda7  swap   7.8 MiB
/dev/sda8  ext3   2.4 GiB  LABEL=panlogs
```
