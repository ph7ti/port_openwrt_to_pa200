#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Prepare and flash a SATA SSD for the Palo Alto Networks PA-200 with OpenWrt 24.10.
#
# Automatically downloads the latest (or specified) release from GitHub into ./release/
# and verifies SHA-256 checksums if local binaries are not already present.
#
# Partition layout (2 MBR partitions — enables 5-second automatic U-Boot boot
# WITHOUT modifying the stock 8 MiB U-Boot NOR flash):
#   Partition 1 (/dev/sdX1): 512 MiB classic ext3 (128B inodes, no extents/64bit/metadata_csum)
#                            Holds /boot/vmlinux.oct2-mp (and optional vmlinux-initramfs.elf) loaded by U-Boot from ide 2:1
#   Partition 2 (/dev/sdX2): Remaining space (ext4)
#                            Full writable OpenWrt root filesystem (/)
#
# Usage:
#   sudo ./scripts/flash_pa200_ssd.sh /dev/sdX [binaries_dir] [options]

set -euo pipefail

PROJ_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DEFAULT_RELEASE_DIR="$PROJ_DIR/release"
DEFAULT_BUILD_DIR="$PROJ_DIR/openwrt/bin/targets/octeon/generic"
GITHUB_REPO="${PA200_GITHUB_REPO:-ph7ti/port_openwrt_to_pa200}"
FALLBACK_TAG="v5.4.0"

ASSET_SYSUPGRADE="openwrt-octeon-generic-paloalto_pa200-ext4-sysupgrade.tar.gz"
ASSET_KERNEL="openwrt-octeon-generic-paloalto_pa200-vmlinux.elf"
ASSET_ROOTFS="openwrt-octeon-generic-paloalto_pa200-rootfs.tar.gz"
ASSET_INITRAMFS="openwrt-octeon-generic-paloalto_pa200-initramfs-kernel.bin"

DEV=""
BIN_DIR=""
RAM_ARG=""
RELEASE_TAG=""
FORCE_DOWNLOAD=0
NO_DOWNLOAD=0
WITH_INITRAMFS=0
ASSUME_YES=0

usage() {
  cat <<EOF
Usage: sudo $0 /dev/sdX [binaries_dir] [options]

Options:
  --ram <value>     Installed RAM on the PA-200: 4 (default, 4096M), 8 (8192M),
                    auto (all RAM reported by U-Boot), or custom MB (e.g., 2048)
  --version <tag>   GitHub release tag to download (default: latest release)
  --download        Force download/verify release binaries from GitHub ($GITHUB_REPO)
  --no-download     Disable automatic GitHub download (use local binaries only)
  --with-initramfs  Also download/write optional ~88 MiB vmlinux-initramfs.elf to /boot
  --yes             Non-interactive mode (skip YES-PA200 confirmation prompt)
  -h, --help        Show this help

Examples:
  sudo $0 /dev/sdb                       # Auto-download latest release & prompt RAM
  sudo $0 /dev/sdb --ram 4               # Stock 4 GB PA-200
  sudo $0 /dev/sdb --ram 8               # Upgraded 8 GB PA-200
  sudo $0 /dev/sdb --version v5.4.0 --ram auto
  sudo $0 /dev/sdb ./release --ram auto --no-download
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --ram)
      shift
      RAM_ARG="${1:-}"
      [[ -z "$RAM_ARG" ]] && { echo "ERROR: --ram requires a value."; exit 1; }
      ;;
    --ram=*) RAM_ARG="${1#--ram=}" ;;
    --version|--release)
      shift
      RELEASE_TAG="${1:-}"
      [[ -z "$RELEASE_TAG" ]] && { echo "ERROR: --version requires a tag (e.g. v5.4.0)."; exit 1; }
      ;;
    --version=*|--release=*) RELEASE_TAG="${1#*=}" ;;
    --download) FORCE_DOWNLOAD=1 ;;
    --no-download) NO_DOWNLOAD=1 ;;
    --with-initramfs) WITH_INITRAMFS=1 ;;
    --yes|-y) ASSUME_YES=1 ;;
    -h|--help) usage; exit 0 ;;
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

have_downloader() {
  command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1
}

http_fetch() {
  local url="$1"
  local out="$2"
  local tmp="${out}.part"
  rm -f "$tmp"
  if command -v curl >/dev/null 2>&1; then
    curl -fSL --retry 3 --retry-delay 2 --progress-bar "$url" -o "$tmp"
  elif command -v wget >/dev/null 2>&1; then
    wget -q --show-progress --tries=3 -O "$tmp" "$url"
  else
    echo "ERROR: Neither 'curl' nor 'wget' is installed."
    return 1
  fi
  mv -f "$tmp" "$out"
}

resolve_latest_tag() {
  local api_url="https://api.github.com/repos/${GITHUB_REPO}/releases/latest"
  local json=""
  local tag=""
  if command -v curl >/dev/null 2>&1; then
    json="$(curl -fsSL -H "Accept: application/vnd.github+json" "$api_url" 2>/dev/null || true)"
  elif command -v wget >/dev/null 2>&1; then
    json="$(wget -qO- "$api_url" 2>/dev/null || true)"
  fi
  tag="$(printf '%s\n' "$json" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
  if [[ -z "$tag" ]]; then
    echo "WARNING: Could not query GitHub latest release API; falling back to ${FALLBACK_TAG}." >&2
    tag="$FALLBACK_TAG"
  fi
  printf '%s\n' "$tag"
}

verify_sha256_entry() {
  local sumfile="$1"
  local file="$2"
  local bn expected actual
  bn="$(basename "$file")"
  [[ -f "$sumfile" && -f "$file" ]] || return 1
  expected="$(awk -v fn="$bn" '$2 == fn || $2 == ("*" fn) {print $1; exit}' "$sumfile")"
  [[ -n "$expected" ]] || return 0
  actual="$(sha256sum "$file" | awk '{print $1}')"
  if [[ "$expected" != "$actual" ]]; then
    echo "ERROR: SHA-256 mismatch for $bn!" >&2
    echo "  Expected: $expected" >&2
    echo "  Actual  : $actual" >&2
    return 1
  fi
  return 0
}

download_release_assets() {
  local dest_dir="$1"
  local tag="$2"
  local base_url="https://github.com/${GITHUB_REPO}/releases/download/${tag}"
  local sumfile="$dest_dir/SHA256SUMS"

  have_downloader || { echo "ERROR: curl or wget is required to download release images."; exit 1; }
  mkdir -p "$dest_dir"

  echo "=== Downloading PA-200 release ${tag} from ${GITHUB_REPO} -> ${dest_dir} ==="
  if http_fetch "${base_url}/SHA256SUMS" "$sumfile"; then
    echo "  Downloaded SHA256SUMS"
  else
    echo "WARNING: SHA256SUMS not found in release ${tag}; checksum verification will be skipped."
    rm -f "$sumfile"
  fi

  local assets=("$ASSET_SYSUPGRADE")
  if [[ "$WITH_INITRAMFS" -eq 1 ]]; then
    assets+=("$ASSET_INITRAMFS")
  fi

  for asset in "${assets[@]}"; do
    local target="$dest_dir/$asset"
    if [[ -f "$target" && -f "$sumfile" ]] && verify_sha256_entry "$sumfile" "$target" 2>/dev/null; then
      echo "  Cached & verified: $asset"
      continue
    fi
    echo "  Downloading: $asset"
    if http_fetch "${base_url}/${asset}" "$target"; then
      if [[ -f "$sumfile" ]]; then
        verify_sha256_entry "$sumfile" "$target" || { rm -f "$target"; exit 1; }
        echo "  Verified SHA-256: $asset"
      fi
    else
      if [[ "$asset" == "$ASSET_SYSUPGRADE" ]]; then
        echo "ERROR: Failed to download mandatory image: ${base_url}/${asset}"
        exit 1
      else
        echo "  NOTE: Optional asset $asset not available in ${tag}, skipping."
      fi
    fi
  done
}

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
DEV_TYPE="$(lsblk -no TYPE "$DEV" | head -n 1)"
if [[ "$DEV_TYPE" != "disk" && "$DEV_TYPE" != "loop" ]]; then
  echo "ERROR: $DEV is not a whole disk device (detected type: ${DEV_TYPE:-unknown}). Pass the disk (e.g., /dev/sdb), not a partition."
  exit 1
fi

# Refuse to flash the disk hosting the current Linux root filesystem
ROOT_SRC="$(findmnt -no SOURCE / || true)"
ROOT_DISK="$(lsblk -no PKNAME "$ROOT_SRC" 2>/dev/null | head -n 1 || true)"
if [[ -n "$ROOT_DISK" && "$DEV" == "/dev/$ROOT_DISK" ]]; then
  echo "ERROR: Refusing to flash $DEV because it hosts your active root filesystem (/)."
  exit 1
fi

# Resolve binary directory
if [[ -z "$BIN_DIR" ]]; then
  if [[ -f "$DEFAULT_RELEASE_DIR/$ASSET_SYSUPGRADE" ]] || [[ -f "$DEFAULT_RELEASE_DIR/$ASSET_KERNEL" && -f "$DEFAULT_RELEASE_DIR/$ASSET_ROOTFS" ]]; then
    BIN_DIR="$DEFAULT_RELEASE_DIR"
  elif [[ -f "$DEFAULT_BUILD_DIR/$ASSET_SYSUPGRADE" ]] || [[ -f "$DEFAULT_BUILD_DIR/$ASSET_KERNEL" && -f "$DEFAULT_BUILD_DIR/$ASSET_ROOTFS" ]]; then
    BIN_DIR="$DEFAULT_BUILD_DIR"
  else
    BIN_DIR="$DEFAULT_RELEASE_DIR"
  fi
fi

SYSUPGRADE_TGZ="$BIN_DIR/$ASSET_SYSUPGRADE"
KERNEL_ELF="$BIN_DIR/$ASSET_KERNEL"
INITRAMFS_ELF="$BIN_DIR/$ASSET_INITRAMFS"
ROOTFS_TGZ="$BIN_DIR/$ASSET_ROOTFS"

NEED_DOWNLOAD=0
if [[ "$FORCE_DOWNLOAD" -eq 1 || -n "$RELEASE_TAG" ]]; then
  NEED_DOWNLOAD=1
elif [[ ! -f "$SYSUPGRADE_TGZ" && ! ( -f "$KERNEL_ELF" && -f "$ROOTFS_TGZ" ) ]]; then
  NEED_DOWNLOAD=1
fi

if [[ "$NEED_DOWNLOAD" -eq 1 ]]; then
  if [[ "$NO_DOWNLOAD" -eq 1 ]]; then
    echo "ERROR: Required PA-200 images not found in $BIN_DIR (and --no-download was set)."
    echo "Expected either:"
    echo "  - $ASSET_SYSUPGRADE (GitHub Release format)"
    echo "  - $ASSET_KERNEL + $ASSET_ROOTFS (local build format)"
    exit 1
  fi
  [[ -n "$RELEASE_TAG" ]] || RELEASE_TAG="$(resolve_latest_tag)"
  download_release_assets "$BIN_DIR" "$RELEASE_TAG"
fi

# Choose flashing mode: prefer modern sysupgrade archive when present (or legacy kernel+rootfs)
IMAGE_MODE=""
if [[ -f "$SYSUPGRADE_TGZ" ]]; then
  IMAGE_MODE="sysupgrade"
elif [[ -f "$KERNEL_ELF" && -f "$ROOTFS_TGZ" ]]; then
  IMAGE_MODE="legacy"
else
  echo "ERROR: No valid PA-200 release images found in $BIN_DIR."
  exit 1
fi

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
  if [[ "$ASSUME_YES" -eq 1 ]]; then
    RAM_ARG="4"
  else
    echo "=== PA-200 RAM Configuration ==="
    echo "How much DDR3 RAM is installed in your PA-200?"
    echo "  [1] 4 GB (stock PA-200) [default]"
    echo "  [2] 8 GB (upgraded with 2x 4 GB DDR3 DIMMs)"
    echo "  [3] Auto-detect (use all RAM detected by U-Boot)"
    echo "  Or enter a custom size in MB (e.g., 2048, 4096, 8192)"
    read -rp "Select RAM option [default: 1 (4 GB)]: " RAM_ARG || RAM_ARG=""
  fi
fi

resolve_ram_param "$RAM_ARG"
KERNEL_CMDLINE="-console=ttyS0,9600n8 root=/dev/sda2 rootfstype=ext4,ext3,ext2 rootwait ${MEM_PARAM}"

echo ""
echo "=== Target Device Inspection: $DEV ==="
lsblk -o NAME,SIZE,FSTYPE,LABEL,MODEL,MOUNTPOINTS "$DEV"
echo ""
echo "Source binaries directory : $BIN_DIR"
if [[ "$IMAGE_MODE" == "sysupgrade" ]]; then
  echo "  Image Source            : $(basename "$SYSUPGRADE_TGZ") (sysupgrade ext4 archive)"
else
  echo "  Kernel ELF              : $(basename "$KERNEL_ELF")"
  echo "  RootFS TAR              : $(basename "$ROOTFS_TGZ")"
fi
echo "  RAM Setting             : $RAM_DESC"
echo "  Patched Kernel Cmdline  : $KERNEL_CMDLINE"
echo ""

if [[ "$ASSUME_YES" -ne 1 ]]; then
  echo "WARNING: ALL DATA ON $DEV WILL BE PERMANENTLY ERASED!"
  echo "Double-check that $DEV is your target PA-200 SATA SSD (and NOT your PC disk or original PAN-OS backup)."
  read -rp "Type 'YES-PA200' to continue: " CONFIRM
  if [[ "$CONFIRM" != "YES-PA200" ]]; then
    echo "Aborted by user."
    exit 1
  fi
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
if command -v sfdisk >/dev/null 2>&1; then
  sfdisk --wipe always "$DEV" <<'EOF'
label: dos
start=2048, size=1048576, type=83, bootable
type=83
EOF
elif command -v parted >/dev/null 2>&1; then
  parted -s "$DEV" mklabel msdos \
    mkpart primary ext3 1MiB 513MiB \
    set 1 boot on \
    mkpart primary ext4 513MiB 100%
else
  echo "ERROR: Neither 'sfdisk' nor 'parted' is installed."
  exit 1
fi

command -v partprobe >/dev/null 2>&1 && partprobe "$DEV" || true
command -v udevadm >/dev/null 2>&1 && udevadm settle || true
sleep 1

# Handle both /dev/sdX1 and /dev/nvme0n1p1 / /dev/loop0p1 naming conventions
PART_SEP=""
[[ "$DEV" =~ [0-9]$ ]] && PART_SEP="p"
PART1="${DEV}${PART_SEP}1"
PART2="${DEV}${PART_SEP}2"

if [[ ! -b "$PART1" || ! -b "$PART2" ]]; then
  echo "ERROR: Partitions $PART1 / $PART2 did not appear after partitioning $DEV."
  exit 1
fi

echo ""
echo "=== [2/4] Formatting partitions ==="
# Partition 1 MUST be classic ext3 without ext4 extents/64bit/metadata_csum (U-Boot 2012 requirement)
mkfs.ext3 -F -m 0 -b 4096 -I 128 -O ^extent,^64bit,^metadata_csum -L boot "$PART1"
if [[ "$IMAGE_MODE" == "legacy" ]]; then
  # Partition 2 is modern ext4 for OpenWrt root filesystem
  mkfs.ext4 -F -L openwrt "$PART2"
fi

echo ""
echo "=== [3/4] Writing kernel to $PART1 and OpenWrt rootfs to $PART2 ==="
MNT_BOOT="$(mktemp -d /tmp/pa200_boot.XXXXXX)"
MNT_ROOT="$(mktemp -d /tmp/pa200_root.XXXXXX)"
TMP_EXTRACT="$(mktemp -d /tmp/pa200_extract.XXXXXX)"
cleanup() {
  umount "$MNT_BOOT" 2>/dev/null || true
  umount "$MNT_ROOT" 2>/dev/null || true
  rmdir "$MNT_BOOT" "$MNT_ROOT" 2>/dev/null || true
  rm -rf "$TMP_EXTRACT" 2>/dev/null || true
}
trap cleanup EXIT

mount "$PART1" "$MNT_BOOT"
mkdir -p "$MNT_BOOT/boot"

if [[ "$IMAGE_MODE" == "sysupgrade" ]]; then
  TAR_DIR="$(tar -tzf "$SYSUPGRADE_TGZ" | awk 'NR==1 {sub(/\/.*/, ""); print}')"
  echo "Extracting kernel & ext4 rootfs image from $(basename "$SYSUPGRADE_TGZ") (${TAR_DIR})..."
  tar -xzf "$SYSUPGRADE_TGZ" -C "$TMP_EXTRACT" "${TAR_DIR}/kernel"
  cp "$TMP_EXTRACT/${TAR_DIR}/kernel" "$MNT_BOOT/boot/vmlinux.oct2-mp"
  patch_elf_cmdline "$MNT_BOOT/boot/vmlinux.oct2-mp" "$KERNEL_CMDLINE"
  chmod 755 "$MNT_BOOT/boot/vmlinux.oct2-mp"

  echo "Writing ext4 rootfs image directly to $PART2..."
  tar -xzOf "$SYSUPGRADE_TGZ" "${TAR_DIR}/root" | dd of="$PART2" bs=4M conv=fsync status=progress
  sync

  echo "Checking & expanding ext4 rootfs on $PART2 to fill partition..."
  e2fsck -fy "$PART2" || [[ $? -eq 1 ]]
  resize2fs "$PART2"
  command -v e2label >/dev/null 2>&1 && e2label "$PART2" openwrt || true

  mount "$PART2" "$MNT_ROOT"
else
  cp "$KERNEL_ELF" "$MNT_BOOT/boot/vmlinux.oct2-mp"
  patch_elf_cmdline "$MNT_BOOT/boot/vmlinux.oct2-mp" "$KERNEL_CMDLINE"
  chmod 755 "$MNT_BOOT/boot/vmlinux.oct2-mp"

  mount "$PART2" "$MNT_ROOT"
  tar -xzpf "$ROOTFS_TGZ" -C "$MNT_ROOT"
fi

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
strings "$MNT_BOOT/boot/vmlinux.oct2-mp" | awk '/^CMDLINE:/ && !p {print; p=1}'
df -h "$MNT_BOOT" "$MNT_ROOT"

cleanup
trap - EXIT

echo ""
echo "SUCCESS! Safely disconnect $DEV, install it into your Palo Alto PA-200, and power it on."
echo "  - RAM configured : $RAM_DESC"
echo "  - Serial console : 9600 8-N-1 (no flow control)"
echo "  - LAN / LuCI UI  : https://192.168.1.1 (connect to MGMT, lan1, lan2, or lan3)"
echo "  - WAN (DHCP)     : lan0 (leftmost data port)"
