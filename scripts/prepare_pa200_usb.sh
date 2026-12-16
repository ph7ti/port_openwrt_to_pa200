#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Prepare a USB flash drive for Palo Alto PA-200 no-disassembly installation
# (TFTP + USB) and/or offline/zero-touch USB firmware upgrades.
#
# Automatically downloads the latest (or specified) release binaries from GitHub
# into ./release/ and verifies SHA-256 checksums if local binaries are missing.
#
# Usage:
#   sudo ./scripts/prepare_pa200_usb.sh /dev/sdX [binaries_dir] [options]
#   ./scripts/prepare_pa200_usb.sh --dir /mnt/usb [binaries_dir] [options]

set -euo pipefail

PROJ_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DEFAULT_RELEASE_DIR="$PROJ_DIR/release"
DEFAULT_BUILD_DIR="$PROJ_DIR/openwrt/bin/targets/octeon/generic"
GITHUB_REPO="${PA200_GITHUB_REPO:-ph7ti/port_openwrt_to_pa200}"
FALLBACK_TAG="v5.4.0"

ASSET_SYSUPGRADE="openwrt-octeon-generic-paloalto_pa200-ext4-sysupgrade.tar.gz"
ASSET_KERNEL="openwrt-octeon-generic-paloalto_pa200-vmlinux.elf"
ASSET_ROOTFS="openwrt-octeon-generic-paloalto_pa200-rootfs.tar.gz"
ASSET_TFTP="openwrt-octeon-generic-paloalto_pa200-tftp-installer.elf"
ASSET_INITRAMFS="openwrt-octeon-generic-paloalto_pa200-initramfs-kernel.bin"

DEV=""
MOUNT_DIR=""
BIN_DIR=""
RELEASE_TAG=""
DO_FORMAT=0
AUTO_FLASH=0
CLEAN_RESET=0
FORCE_DOWNLOAD=0
NO_DOWNLOAD=0
WITH_INITRAMFS=0

usage() {
  cat <<EOF
Usage:
  sudo $0 /dev/sdX [binaries_dir] [options]
  $0 --dir /path/to/mounted/usb [binaries_dir] [options]

Options:
  --dir <path>      Write directly to an already-mounted USB folder (no sudo needed)
  --format          Wipe /dev/sdX and format a fresh FAT32 partition (PA200_USB)
  --auto-flash      Create /pa200-update/AUTO_FLASH_YES for zero-touch headless upgrade
  --clean-reset     Also create /pa200-update/CLEAN_RESET (reset config on auto-flash)
  --version <tag>   GitHub release tag to download (default: latest release)
  --download        Force download/verify release binaries from GitHub ($GITHUB_REPO)
  --no-download     Disable automatic GitHub download (use local binaries only)
  --with-initramfs  Also download/copy optional ~88 MiB initramfs-kernel.bin recovery image
  -h, --help        Show this help

Examples:
  ./scripts/prepare_pa200_usb.sh --dir /media/\$USER/PA200_USB
  sudo ./scripts/prepare_pa200_usb.sh /dev/sdb --format --auto-flash
  ./scripts/prepare_pa200_usb.sh --dir /mnt/usb --version v5.4.0
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dir) shift; MOUNT_DIR="${1:-}" ;;
    --dir=*) MOUNT_DIR="${1#--dir=}" ;;
    --version|--release) shift; RELEASE_TAG="${1:-}" ;;
    --version=*|--release=*) RELEASE_TAG="${1#*=}" ;;
    --format) DO_FORMAT=1 ;;
    --auto-flash) AUTO_FLASH=1 ;;
    --clean-reset) CLEAN_RESET=1 ;;
    --download) FORCE_DOWNLOAD=1 ;;
    --no-download) NO_DOWNLOAD=1 ;;
    --with-initramfs) WITH_INITRAMFS=1 ;;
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

  local assets=("$ASSET_SYSUPGRADE" "$ASSET_TFTP")
  if [[ "$WITH_INITRAMFS" -eq 1 ]]; then
    assets+=("$ASSET_INITRAMFS")
  fi

  for asset in "${assets[@]}"; do
    local target="$dest_dir/$asset"
    if [[ -f "$target" && -f "$sumfile" ]] && verify_sha256_entry "$sumfile" "$target" 2>/dev/null; then
      echo "  Cached & verified: $asset"
      continue
    fi
    # Optional assets: skip if SHA256SUMS exists and doesn't list them
    if [[ "$asset" != "$ASSET_SYSUPGRADE" && -f "$sumfile" ]]; then
      if ! awk -v fn="$asset" '$2 == fn || $2 == ("*" fn) {found=1} END{exit !found}' "$sumfile"; then
        continue
      fi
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

SYSUPGRADE="$BIN_DIR/$ASSET_SYSUPGRADE"
KERNEL_ELF="$BIN_DIR/$ASSET_KERNEL"
ROOTFS_TGZ="$BIN_DIR/$ASSET_ROOTFS"
TFTP_ELF="$BIN_DIR/$ASSET_TFTP"
INITRAMFS_ELF="$BIN_DIR/$ASSET_INITRAMFS"

NEED_DOWNLOAD=0
if [[ "$FORCE_DOWNLOAD" -eq 1 || -n "$RELEASE_TAG" ]]; then
  NEED_DOWNLOAD=1
elif [[ ! -f "$SYSUPGRADE" && ! ( -f "$KERNEL_ELF" && -f "$ROOTFS_TGZ" ) ]]; then
  NEED_DOWNLOAD=1
fi

if [[ "$NEED_DOWNLOAD" -eq 1 ]]; then
  if [[ "$NO_DOWNLOAD" -eq 1 ]]; then
    echo "ERROR: No PA-200 release binaries found in $BIN_DIR (and --no-download was set)."
    exit 1
  fi
  [[ -n "$RELEASE_TAG" ]] || RELEASE_TAG="$(resolve_latest_tag)"
  download_release_assets "$BIN_DIR" "$RELEASE_TAG"
fi

if [[ ! -f "$SYSUPGRADE" && ! ( -f "$KERNEL_ELF" && -f "$ROOTFS_TGZ" ) ]]; then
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
  mkdir -p "$MOUNT_DIR"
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
    if command -v sfdisk >/dev/null 2>&1; then
      sfdisk --wipe always "$DEV" <<'EOF'
label: dos
type=c, bootable
EOF
    elif command -v parted >/dev/null 2>&1; then
      parted -s "$DEV" mklabel msdos mkpart primary fat32 1MiB 100% set 1 boot on
    else
      echo "ERROR: Neither 'sfdisk' nor 'parted' is installed."
      exit 1
    fi
    command -v partprobe >/dev/null 2>&1 && partprobe "$DEV" || true
    command -v udevadm >/dev/null 2>&1 && udevadm settle || true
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

# Populate /pa200-install/ (for no-disassembly TFTP + USB fresh installs)
COPIED_INSTALL=0
if [[ -f "$SYSUPGRADE" ]]; then
  echo "Copying sysupgrade image -> /pa200-install/ ..."
  cp -f "$SYSUPGRADE" "$TARGET_DIR/pa200-install/"
  COPIED_INSTALL=1
fi
if [[ -f "$KERNEL_ELF" && -f "$ROOTFS_TGZ" ]]; then
  echo "Copying kernel + rootfs tarball -> /pa200-install/ ..."
  cp -f "$KERNEL_ELF" "$TARGET_DIR/pa200-install/"
  cp -f "$ROOTFS_TGZ" "$TARGET_DIR/pa200-install/"
  COPIED_INSTALL=1
fi
if [[ -f "$TFTP_ELF" ]]; then
  echo "Copying TFTP installer ELF -> /pa200-install/ ..."
  cp -f "$TFTP_ELF" "$TARGET_DIR/pa200-install/"
  COPIED_INSTALL=1
fi
if [[ -f "$INITRAMFS_ELF" ]]; then
  echo "Copying recovery initramfs -> /pa200-install/ ..."
  cp -f "$INITRAMFS_ELF" "$TARGET_DIR/pa200-install/"
  COPIED_INSTALL=1
fi
if [[ "$COPIED_INSTALL" -eq 1 ]]; then
  (
    cd "$TARGET_DIR/pa200-install"
    shopt -s nullglob
    files=(openwrt-octeon-generic-paloalto_pa200-*)
    if (( ${#files[@]} > 0 )); then
      sha256sum "${files[@]}" > SHA256SUMS
    fi
  )
fi

# Populate /pa200-update/ (for LuCI USB Provisioner & Zero-Touch Auto-Flash)
if [[ -f "$SYSUPGRADE" ]]; then
  echo "Copying sysupgrade archive -> /pa200-update/ ..."
  cp -f "$SYSUPGRADE" "$TARGET_DIR/pa200-update/"
  (
    cd "$TARGET_DIR/pa200-update"
    sha256sum "$ASSET_SYSUPGRADE" > SHA256SUMS
  )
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
echo "  2. Stock PAN-OS PA-200 (No Disassembly): boot ${ASSET_TFTP} via U-Boot TFTP and run:"
echo "     pa200-install-from-usb --ram auto --backup-panos"
