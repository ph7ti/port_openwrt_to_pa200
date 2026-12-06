#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Prepare and flash a SATA SSD for the Palo Alto Networks PA-200 with OpenWrt 24.10.
#
# Partition layout (2 MBR partitions — enables 5-second automatic U-Boot boot
# WITHOUT modifying the stock 8 MiB U-Boot NOR flash):
#   Partition 1 (/dev/sdX1): 512 MiB classic ext3 (128B inodes, no extents/64bit/metadata_csum)
#                            Holds /boot/vmlinux.oct2-mp (and optional vmlinux-initramfs.elf) loaded by U-Boot from ide 2:1
#   Partition 2 (/dev/sdX2): Remaining space (ext4)
#                            Full writable OpenWrt root filesystem (/)
#
# Usage:
#   sudo ./scripts/flash_pa200_ssd.sh /dev/sdX [binaries_dir] [--ram 4|8|auto|<MB>]

set -euo pipefail

PROJ_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DEFAULT_RELEASE_DIR="$PROJ_DIR/release"
DEFAULT_BUILD_DIR="$PROJ_DIR/openwrt/bin/targets/octeon/generic"

DEV=""
BIN_DIR=""
RAM_ARG=""

usage() {
  echo "Usage: sudo $0 /dev/sdX [binaries_dir] [--ram 4|8|auto|<MB>]"
  echo ""
  echo "Options:"
  echo "  --ram <value>   Installed RAM on the PA-200: 4 (default, 4096M), 8 (8192M),"
  echo "                  auto (all RAM reported by U-Boot), or custom MB (e.g., 2048)"
  echo ""
  echo "Examples:"
  echo "  sudo $0 /dev/sdb                  # Interactive RAM prompt (default: 4 GB)"
  echo "  sudo $0 /dev/sdb --ram 4          # Stock 4 GB PA-200"
  echo "  sudo $0 /dev/sdb --ram 8          # Upgraded 8 GB PA-200"
  echo "  sudo $0 /dev/sdb ./release --ram auto"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ram)
      shift
      RAM_ARG="${1:-}"
      [[ -z "$RAM_ARG" ]] && { echo "ERROR: --ram requires a value."; exit 1; }
      ;;
    --ram=*)
      RAM_ARG="${1#--ram=}"
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      if [[ -z "$DEV" ]]; then
        DEV="$1"
      elif [[ -z "$BIN_DIR" ]]; then
        BIN_DIR="$1"
      else
        echo "ERROR: Unexpected argument: $1"
        usage
        exit 1
      fi
      ;;
  esac
  shift
done

if [[ -z "$BIN_DIR" ]]; then
  if [[ -f "$DEFAULT_RELEASE_DIR/openwrt-octeon-generic-paloalto_pa200-vmlinux.elf" ]]; then
    BIN_DIR="$DEFAULT_RELEASE_DIR"
  else
    BIN_DIR="$DEFAULT_BUILD_DIR"
  fi
fi

KERNEL_ELF="$BIN_DIR/openwrt-octeon-generic-paloalto_pa200-vmlinux.elf"
INITRAMFS_ELF="$BIN_DIR/openwrt-octeon-generic-paloalto_pa200-initramfs-kernel.bin"
ROOTFS_TGZ="$BIN_DIR/openwrt-octeon-generic-paloalto_pa200-rootfs.tar.gz"

if [[ $EUID -ne 0 ]]; then
  echo "ERROR: This script must be run as root (use sudo)."
  usage
  exit 1
fi

if [[ -z "$DEV" || ! -b "$DEV" ]]; then
  echo "ERROR: Please specify a valid target block device (e.g., /dev/sdb)."
  echo ""
  lsblk -o NAME,SIZE,FSTYPE,LABEL,MODEL,MOUNTPOINTS
  exit 1
fi

# Prevent accidentally targeting a partition (e.g., /dev/sdb1) instead of whole disk
if [[ "$(lsblk -no TYPE "$DEV" | head -n 1)" != "disk" ]]; then
  echo "ERROR: $DEV is not a whole disk device. Pass the disk (e.g., /dev/sdb), not a partition."
  exit 1
fi

# Refuse to flash the disk hosting the current Linux root filesystem
ROOT_SRC="$(findmnt -no SOURCE / || true)"
ROOT_DISK="$(lsblk -no PKNAME "$ROOT_SRC" 2>/dev/null | head -n 1 || true)"
if [[ -n "$ROOT_DISK" && "$DEV" == "/dev/$ROOT_DISK" ]]; then
  echo "ERROR: Refusing to flash $DEV because it hosts your active root filesystem (/)."
  exit 1
fi

for f in "$KERNEL_ELF" "$ROOTFS_TGZ"; do
  if [[ ! -f "$f" ]]; then
    echo "ERROR: Required file not found: $f"
    echo "Download a GitHub Release into ./release/ or build from source with ./scripts/build_openwrt_pa200.sh"
    exit 1
  fi
done

resolve_ram_param() {
  local raw="${1,,}"
  case "$raw" in
    ""|"1"|"4"|"4g"|"4gb"|"4096"|"4096m")
      RAM_DESC="4 GB (mem=4096M)"
      MEM_PARAM="mem=4096M"
      ;;
    "2"|"8"|"8g"|"8gb"|"8192"|"8192m")
      RAM_DESC="8 GB (mem=8192M)"
      MEM_PARAM="mem=8192M"
      ;;
    "3"|"auto"|"0")
      RAM_DESC="Auto-detect (all RAM reported by U-Boot)"
      MEM_PARAM="mem=0"
      ;;
    *)
      if [[ "$raw" =~ ^([0-9]+)m?$ ]] && (( BASH_REMATCH[1] >= 256 && BASH_REMATCH[1] <= 32768 )); then
        RAM_DESC="${BASH_REMATCH[1]} MB (mem=${BASH_REMATCH[1]}M)"
        MEM_PARAM="mem=${BASH_REMATCH[1]}M"
      else
        echo "ERROR: Invalid RAM value '$1'. Use 4, 8, auto, or a value in MB between 256 and 32768."
        exit 1
      fi
      ;;
  esac
}

patch_elf_cmdline() {
  local elf_file="$1"
  local new_cmdline="$2"
  python3 - "$elf_file" "$new_cmdline" <<'PYEOF'
import sys

path = sys.argv[1]
cmdline = sys.argv[2].encode("ascii")
marker = b"CMDLINE:"
slot_size = 0x400

if len(cmdline) >= slot_size:
    raise SystemExit(f"ERROR: cmdline too long ({len(cmdline)} >= {slot_size})")

with open(path, "r+b") as f:
    data = f.read()
    idx = data.find(marker)
    if idx < 0:
        raise SystemExit(f"ERROR: CMDLINE: marker not found in {path}")
    start = idx + len(marker)
    f.seek(start)
    f.write(cmdline + b"\x00" * (slot_size - len(cmdline)))
PYEOF
}

if [[ -z "$RAM_ARG" ]]; then
  echo "=== PA-200 RAM Configuration ==="
  echo "How much DDR3 RAM is installed in your PA-200?"
  echo "  [1] 4 GB (stock PA-200) [default]"
  echo "  [2] 8 GB (upgraded with 2x 4 GB DDR3 DIMMs)"
  echo "  [3] Auto-detect (use all RAM detected by U-Boot)"
  echo "  Or enter a custom size in MB (e.g., 2048, 4096, 8192)"
  read -rp "Select RAM option [default: 1 (4 GB)]: " RAM_ARG || RAM_ARG=""
fi

resolve_ram_param "$RAM_ARG"
KERNEL_CMDLINE="-console=ttyS0,9600n8 root=/dev/sda2 rootfstype=ext4,ext3,ext2 rootwait ${MEM_PARAM}"

echo ""
echo "=== Target Device Inspection: $DEV ==="
lsblk -o NAME,SIZE,FSTYPE,LABEL,MODEL,MOUNTPOINTS "$DEV"
echo ""
echo "Source binaries directory : $BIN_DIR"
echo "  Kernel ELF              : $(basename "$KERNEL_ELF")"
echo "  RootFS TAR              : $(basename "$ROOTFS_TGZ")"
echo "  RAM Setting             : $RAM_DESC"
echo "  Patched Kernel Cmdline  : $KERNEL_CMDLINE"
echo ""
echo "WARNING: ALL DATA ON $DEV WILL BE PERMANENTLY ERASED!"
echo "Double-check that $DEV is your target PA-200 SATA SSD (and NOT your PC disk or original PAN-OS backup)."
read -rp "Type 'YES-PA200' to continue: " CONFIRM
if [[ "$CONFIRM" != "YES-PA200" ]]; then
  echo "Aborted by user."
  exit 1
fi

# Unmount any existing partitions on the target disk
for part in "${DEV}"?*; do
  [[ -b "$part" ]] && umount "$part" 2>/dev/null || true
done

echo ""
echo "=== [1/4] Creating MBR (DOS) partition table ==="
# Partition 1: 512 MiB classic ext3 for U-Boot 'ext2load ide 2:1 /boot/vmlinux.oct2-mp'
#              (large enough to also hold optional vmlinux-initramfs.elf recovery image)
# Partition 2: Remaining disk space as ext4 for OpenWrt rootfs (/dev/sda2)
sfdisk --wipe always "$DEV" <<'EOF'
label: dos
start=2048, size=1048576, type=83, bootable
type=83
EOF

partprobe "$DEV"
udevadm settle
sleep 1

# Handle both /dev/sdX1 and /dev/nvme0n1p1 naming conventions
PART_SEP=""
[[ "$DEV" =~ [0-9]$ ]] && PART_SEP="p"
PART1="${DEV}${PART_SEP}1"
PART2="${DEV}${PART_SEP}2"

echo ""
echo "=== [2/4] Formatting partitions ==="
# Partition 1 MUST be classic ext3 without ext4 extents/64bit/metadata_csum (U-Boot 2012 requirement)
mkfs.ext3 -F -m 0 -b 4096 -I 128 -O ^extent,^64bit,^metadata_csum -L boot "$PART1"
# Partition 2 is modern ext4 for OpenWrt root filesystem
mkfs.ext4 -F -L openwrt "$PART2"

echo ""
echo "=== [3/4] Writing kernel to $PART1 and OpenWrt rootfs to $PART2 ==="
MNT_BOOT="$(mktemp -d /tmp/pa200_boot.XXXXXX)"
MNT_ROOT="$(mktemp -d /tmp/pa200_root.XXXXXX)"
cleanup() {
  umount "$MNT_BOOT" 2>/dev/null || true
  umount "$MNT_ROOT" 2>/dev/null || true
  rmdir "$MNT_BOOT" "$MNT_ROOT" 2>/dev/null || true
}
trap cleanup EXIT

mount "$PART1" "$MNT_BOOT"
mkdir -p "$MNT_BOOT/boot"
cp "$KERNEL_ELF" "$MNT_BOOT/boot/vmlinux.oct2-mp"
patch_elf_cmdline "$MNT_BOOT/boot/vmlinux.oct2-mp" "$KERNEL_CMDLINE"
chmod 755 "$MNT_BOOT/boot/vmlinux.oct2-mp"

if [[ -f "$INITRAMFS_ELF" ]]; then
  INITRAMFS_BYTES="$(stat -c%s "$INITRAMFS_ELF")"
  BOOT_AVAIL_BYTES="$(df -B1 --output=avail "$MNT_BOOT" | tail -n 1 | tr -d ' ')"
  # Keep at least 4 MiB free on /boot; skip oversized full-suite initramfs cleanly
  if (( INITRAMFS_BYTES + 4194304 < BOOT_AVAIL_BYTES )); then
    cp "$INITRAMFS_ELF" "$MNT_BOOT/boot/vmlinux-initramfs.elf"
    patch_elf_cmdline "$MNT_BOOT/boot/vmlinux-initramfs.elf" "$KERNEL_CMDLINE"
    chmod 755 "$MNT_BOOT/boot/vmlinux-initramfs.elf"
  else
    INITRAMFS_MIB=$(( INITRAMFS_BYTES / 1048576 ))
    BOOT_AVAIL_MIB=$(( BOOT_AVAIL_BYTES / 1048576 ))
    echo "NOTE: Skipping optional vmlinux-initramfs.elf (${INITRAMFS_MIB} MiB > ${BOOT_AVAIL_MIB} MiB free on /boot)."
    echo "      Normal PA-200 SSD boot uses /boot/vmlinux.oct2-mp + /dev/sda2 rootfs."
  fi
fi

mount "$PART2" "$MNT_ROOT"
tar -xzpf "$ROOTFS_TGZ" -C "$MNT_ROOT"
mkdir -p "$MNT_ROOT/boot"

# Fallback symlink in case U-Boot init=/sbin/init_single_core is ever passed unpatched
if [[ ! -e "$MNT_ROOT/sbin/init_single_core" ]]; then
  ln -s /sbin/init "$MNT_ROOT/sbin/init_single_core"
fi

sync

echo ""
echo "=== [4/4] Verification ==="
ls -lh "$MNT_BOOT/boot/"
echo "Verified embedded CMDLINE:"
strings "$MNT_BOOT/boot/vmlinux.oct2-mp" | grep -m 1 '^CMDLINE:'
df -h "$MNT_BOOT" "$MNT_ROOT"

cleanup
trap - EXIT

echo ""
echo "SUCCESS! Safely disconnect $DEV, install it into your Palo Alto PA-200, and power it on."
echo "  - RAM configured : $RAM_DESC"
echo "  - Serial console : 9600 8-N-1 (no flow control)"
echo "  - LAN / LuCI UI  : https://192.168.1.1 (connect to MGMT, lan1, lan2, or lan3)"
echo "  - WAN (DHCP)     : lan0 (leftmost data port)"
