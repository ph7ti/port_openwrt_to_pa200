#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Prepare a USB flash drive for Palo Alto PA-200 no-disassembly installation
# (TFTP + USB) and/or offline/zero-touch USB firmware upgrades (v4.2).
#
# Usage:
#   sudo ./scripts/prepare_pa200_usb.sh /dev/sdX [binaries_dir] [--format] [--auto-flash] [--clean-reset]
#   ./scripts/prepare_pa200_usb.sh --dir /mnt/usb [binaries_dir] [--auto-flash] [--clean-reset]

set -euo pipefail

PROJ_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DEFAULT_RELEASE_DIR="$PROJ_DIR/release"
DEFAULT_BUILD_DIR="$PROJ_DIR/openwrt/bin/targets/octeon/generic"

DEV=""
MOUNT_DIR=""
BIN_DIR=""
DO_FORMAT=0
AUTO_FLASH=0
CLEAN_RESET=0

usage() {
  cat <<EOF
Usage:
  sudo $0 /dev/sdX [binaries_dir] [--format] [--auto-flash] [--clean-reset]
  $0 --dir /path/to/mounted/usb [binaries_dir] [--auto-flash] [--clean-reset]

Options:
  --dir <path>    Write directly to an already-mounted USB folder (no sudo needed)
  --format        Wipe /dev/sdX and format a fresh FAT32 partition (PA200_USB)
  --auto-flash    Create /pa200-update/AUTO_FLASH_YES for zero-touch headless upgrade
  --clean-reset   Also create /pa200-update/CLEAN_RESET (reset config on auto-flash)
  -h, --help      Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dir) shift; MOUNT_DIR="${1:-}" ;;
    --dir=*) MOUNT_DIR="${1#--dir=}" ;;
    --format) DO_FORMAT=1 ;;
    --auto-flash) AUTO_FLASH=1 ;;
    --clean-reset) CLEAN_RESET=1 ;;
    -h|--help) usage; exit 0 ;;
    *)
      if [[ -z "$DEV" && -z "$MOUNT_DIR" ]]; then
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
  if [[ -f "$DEFAULT_RELEASE_DIR/openwrt-octeon-generic-paloalto_pa200-ext4-sysupgrade.tar.gz" ]]; then
    BIN_DIR="$DEFAULT_RELEASE_DIR"
  else
    BIN_DIR="$DEFAULT_BUILD_DIR"
  fi
fi

SYSUPGRADE="$BIN_DIR/openwrt-octeon-generic-paloalto_pa200-ext4-sysupgrade.tar.gz"
KERNEL_ELF="$BIN_DIR/openwrt-octeon-generic-paloalto_pa200-vmlinux.elf"
ROOTFS_TGZ="$BIN_DIR/openwrt-octeon-generic-paloalto_pa200-rootfs.tar.gz"
INITRAMFS_ELF="$BIN_DIR/openwrt-octeon-generic-paloalto_pa200-initramfs-kernel.bin"

if [[ ! -f "$SYSUPGRADE" && ! -f "$KERNEL_ELF" ]]; then
  echo "ERROR: No PA-200 release binaries found in $BIN_DIR."
  exit 1
fi

OWN_MNT=0
TARGET_DIR=""
cleanup() {
  if [[ "$OWN_MNT" -eq 1 && -n "$TARGET_DIR" ]]; then
    sync
    umount "$TARGET_DIR" 2>/dev/null || true
    rmdir "$TARGET_DIR" 2>/dev/null || true
  fi
}
trap cleanup EXIT

if [[ -n "$MOUNT_DIR" ]]; then
  [[ -d "$MOUNT_DIR" ]] || { echo "ERROR: Directory not found: $MOUNT_DIR"; exit 1; }
  TARGET_DIR="$MOUNT_DIR"
else
  [[ $EUID -eq 0 ]] || { echo "ERROR: Block device mode requires sudo (or use --dir /mounted/usb)."; exit 1; }
  [[ -n "$DEV" && -b "$DEV" ]] || { echo "ERROR: Invalid block device: $DEV"; usage; exit 1; }

  ROOT_SRC="$(findmnt -no SOURCE / || true)"
  ROOT_DISK="$(lsblk -no PKNAME "$ROOT_SRC" 2>/dev/null | head -n 1 || true)"
  BASE_DEV="$DEV"
  if [[ "$(lsblk -no TYPE "$DEV" | head -n 1)" == "part" ]]; then
    PK="$(lsblk -no PKNAME "$DEV" | head -n 1)"
    BASE_DEV="/dev/$PK"
  fi
  if [[ -n "$ROOT_DISK" && "$BASE_DEV" == "/dev/$ROOT_DISK" ]]; then
    echo "ERROR: Refusing to touch $DEV because it is on your active Linux root disk!"
    exit 1
  fi

  PART="$DEV"
  if [[ "$DO_FORMAT" -eq 1 ]]; then
    [[ "$(lsblk -no TYPE "$DEV" | head -n 1)" == "disk" ]] || {
      echo "ERROR: --format requires a whole disk (e.g. /dev/sdb), not a partition."
      exit 1
    }
    echo "=== Formatting $DEV as FAT32 (PA200_USB) ==="
    lsblk -o NAME,SIZE,FSTYPE,LABEL,MODEL,MOUNTPOINTS "$DEV"
    read -rp "Type 'YES-USB' to erase and format $DEV: " ans
    [[ "$ans" == "YES-USB" ]] || { echo "Aborted."; exit 1; }
    for p in "${DEV}"?*; do [[ -b "$p" ]] && umount "$p" 2>/dev/null || true; done
    sfdisk --wipe always "$DEV" <<'EOF'
label: dos
type=c, bootable
EOF
    partprobe "$DEV"
    udevadm settle
    sleep 1
    PART_SEP=""
    [[ "$DEV" =~ [0-9]$ ]] && PART_SEP="p"
    PART="${DEV}${PART_SEP}1"
    mkfs.vfat -F 32 -n PA200_USB "$PART"
  elif [[ "$(lsblk -no TYPE "$DEV" | head -n 1)" == "disk" ]]; then
    PART_SEP=""
    [[ "$DEV" =~ [0-9]$ ]] && PART_SEP="p"
    if [[ -b "${DEV}${PART_SEP}1" ]]; then
      PART="${DEV}${PART_SEP}1"
    fi
  fi

  EXISTING="$(findmnt -no TARGET "$PART" 2>/dev/null | head -n 1 || true)"
  if [[ -n "$EXISTING" ]]; then
    TARGET_DIR="$EXISTING"
  else
    TARGET_DIR="$(mktemp -d /tmp/pa200_usb_prep.XXXXXX)"
    mount "$PART" "$TARGET_DIR"
    OWN_MNT=1
  fi
fi

echo "=== Preparing PA-200 USB Provisioning Drive at $TARGET_DIR ==="
mkdir -p "$TARGET_DIR/pa200-install" "$TARGET_DIR/pa200-update" "$TARGET_DIR/pa200-backup"

if [[ -f "$KERNEL_ELF" && -f "$ROOTFS_TGZ" ]]; then
  echo "Copying full-install images -> /pa200-install/ ..."
  cp -f "$KERNEL_ELF" "$TARGET_DIR/pa200-install/"
  cp -f "$ROOTFS_TGZ" "$TARGET_DIR/pa200-install/"
  [[ -f "$INITRAMFS_ELF" ]] && cp -f "$INITRAMFS_ELF" "$TARGET_DIR/pa200-install/"
  (cd "$TARGET_DIR/pa200-install" && sha256sum openwrt-octeon-generic-paloalto_pa200-* > SHA256SUMS)
fi

if [[ -f "$SYSUPGRADE" ]]; then
  echo "Copying sysupgrade archive -> /pa200-update/ ..."
  cp -f "$SYSUPGRADE" "$TARGET_DIR/pa200-update/"
  (cd "$TARGET_DIR/pa200-update" && sha256sum openwrt-octeon-generic-paloalto_pa200-* > SHA256SUMS)
fi

if [[ "$AUTO_FLASH" -eq 1 ]]; then
  touch "$TARGET_DIR/pa200-update/AUTO_FLASH_YES"
  echo "Enabled Zero-Touch Auto-Flash trigger: /pa200-update/AUTO_FLASH_YES"
  if [[ "$CLEAN_RESET" -eq 1 ]]; then
    touch "$TARGET_DIR/pa200-update/CLEAN_RESET"
    echo "Enabled Clean Reset marker: /pa200-update/CLEAN_RESET"
  fi
else
  rm -f "$TARGET_DIR/pa200-update/AUTO_FLASH_YES" "$TARGET_DIR/pa200-update/CLEAN_RESET"
fi

sync
echo ""
echo "=== USB Provisioning Drive Ready ==="
ls -lh "$TARGET_DIR/pa200-install" "$TARGET_DIR/pa200-update"
echo ""
echo "How to use:"
echo "  1. Existing OpenWrt PA-200: plug USB in and open https://192.168.1.1 -> PA-200 Appliance -> USB Provisioner"
if [[ "$AUTO_FLASH" -eq 1 ]]; then
  echo "     (Zero-Touch AUTO_FLASH_YES is armed: plugging into a running v4.2+ PA-200 will auto-validate SHA256 & flash!)"
fi
echo "  2. Stock PAN-OS PA-200 (No Disassembly): boot pa200-tftp-installer.elf via U-Boot TFTP and run:"
echo "     pa200-install-from-usb --ram auto --backup-panos"
