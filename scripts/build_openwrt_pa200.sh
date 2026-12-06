#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Reproducible OpenWrt 24.10 build script for Palo Alto Networks PA-200.
#
# Usage:
#   ./scripts/build_openwrt_pa200.sh                    # Interactive RAM prompt (default: 4 GB), build & package
#   ./scripts/build_openwrt_pa200.sh --ram 4            # Build with 4 GB RAM default (stock PA-200)
#   ./scripts/build_openwrt_pa200.sh --ram 8            # Build with 8 GB RAM default (upgraded PA-200)
#   ./scripts/build_openwrt_pa200.sh --ram auto         # Build with auto-detect (all RAM reported by U-Boot)
#   ./scripts/build_openwrt_pa200.sh --menuconfig       # Open menuconfig before compiling
#   ./scripts/build_openwrt_pa200.sh --check-deps       # Only check host dependencies
#   ./scripts/build_openwrt_pa200.sh --package-release  # Only collect compiled binaries into ./release/

set -euo pipefail

PROJ_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OPENWRT_DIR="$PROJ_DIR/openwrt"
PORT_DIR="$PROJ_DIR/openwrt-pa200"
RELEASE_DIR="$PROJ_DIR/release"
OPENWRT_BRANCH="openwrt-24.10"
OPENWRT_REPO="https://github.com/openwrt/openwrt.git"

RUN_MENUCONFIG=0
ONLY_CHECK_DEPS=0
ONLY_PACKAGE=0
RAM_ARG=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --menuconfig) RUN_MENUCONFIG=1 ;;
    --check-deps) ONLY_CHECK_DEPS=1 ;;
    --package-release) ONLY_PACKAGE=1 ;;
    --ram)
      shift
      RAM_ARG="${1:-}"
      [[ -z "$RAM_ARG" ]] && { echo "ERROR: --ram requires a value."; exit 1; }
      ;;
    --ram=*)
      RAM_ARG="${1#--ram=}"
      ;;
    -h|--help)
      echo "Usage: $0 [--ram 4|8|auto|<MB>] [--menuconfig] [--check-deps] [--package-release]"
      exit 0
      ;;
    *)
      echo "Unknown option: $1"
      exit 1
      ;;
  esac
  shift
done

check_deps() {
  local missing=()
  for cmd in git make gcc g++ gawk flex bison python3 rsync unzip wget file tar patch; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
  done
  if [[ ${#missing[@]} -gt 0 ]]; then
    echo "ERROR: Missing required host commands: ${missing[*]}"
    echo "On Debian/Ubuntu, install build prerequisites with:"
    echo "  sudo apt update && sudo apt install -y build-essential flex bison g++ gawk gettext git libncurses-dev libssl-dev python3-setuptools rsync swig unzip zlib1g-dev file wget"
    exit 1
  fi
  echo "Host dependencies OK."
}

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
      RAM_DESC="Auto-detect (mem=0)"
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

package_release() {
  local bin_dir="$OPENWRT_DIR/bin/targets/octeon/generic"
  local sysupgrade="$bin_dir/openwrt-octeon-generic-paloalto_pa200-ext4-sysupgrade.tar.gz"
  local rootfs="$bin_dir/openwrt-octeon-generic-paloalto_pa200-rootfs.tar.gz"
  local initramfs="$bin_dir/openwrt-octeon-generic-paloalto_pa200-initramfs-kernel.bin"
  local tftp_installer="$bin_dir/openwrt-octeon-generic-paloalto_pa200-tftp-installer.elf"
  local manifest="$bin_dir/openwrt-octeon-generic-paloalto_pa200.manifest"

  if [[ ! -f "$sysupgrade" || ! -f "$rootfs" ]]; then
    echo "ERROR: Compiled OpenWrt artifacts not found in $bin_dir. Run the build first."
    exit 1
  fi

  mkdir -p "$RELEASE_DIR"
  local tmp_extract
  tmp_extract="$(mktemp -d /tmp/pa200_rel.XXXXXX)"
  trap 'rm -rf "$tmp_extract"' RETURN

  tar -xzf "$sysupgrade" -C "$tmp_extract"
  cp "$tmp_extract"/sysupgrade-*/kernel "$RELEASE_DIR/openwrt-octeon-generic-paloalto_pa200-vmlinux.elf"
  chmod +x "$RELEASE_DIR/openwrt-octeon-generic-paloalto_pa200-vmlinux.elf"
  cp "$rootfs" "$RELEASE_DIR/"
  cp "$sysupgrade" "$RELEASE_DIR/"
  [[ -f "$initramfs" ]] && cp "$initramfs" "$RELEASE_DIR/"
  [[ -f "$tftp_installer" ]] && cp "$tftp_installer" "$RELEASE_DIR/"
  [[ -f "$manifest" ]] && cp "$manifest" "$RELEASE_DIR/"

  (cd "$RELEASE_DIR" && sha256sum openwrt-octeon-generic-paloalto_pa200-* > SHA256SUMS)

  echo ""
  echo "=== Release artifacts ready in $RELEASE_DIR ==="
  ls -lh "$RELEASE_DIR"
  echo ""
  cat "$RELEASE_DIR/SHA256SUMS"
}

if [[ "$ONLY_CHECK_DEPS" -eq 1 ]]; then
  check_deps
  exit 0
fi

if [[ "$ONLY_PACKAGE" -eq 1 ]]; then
  package_release
  exit 0
fi

check_deps

if [[ -z "$RAM_ARG" ]]; then
  if [[ -t 0 ]]; then
    echo "=== PA-200 Default RAM Configuration ==="
    echo "How much DDR3 RAM is installed in your PA-200?"
    echo "  [1] 4 GB (stock PA-200) [default]"
    echo "  [2] 8 GB (upgraded with 2x 4 GB DDR3 DIMMs)"
    echo "  [3] Auto-detect (use all RAM detected by U-Boot)"
    echo "  Or enter a custom size in MB (e.g., 2048, 4096, 8192)"
    read -rp "Select RAM option [default: 1 (4 GB)]: " RAM_ARG || RAM_ARG=""
  else
    RAM_ARG="4"
  fi
fi

resolve_ram_param "$RAM_ARG"
echo "Selected kernel RAM setting: $RAM_DESC"

if [[ ! -d "$OPENWRT_DIR/.git" ]]; then
  echo "=== [1/5] Cloning OpenWrt ($OPENWRT_BRANCH) ==="
  git clone --depth 1 --branch "$OPENWRT_BRANCH" "$OPENWRT_REPO" "$OPENWRT_DIR"
else
  echo "=== [1/5] Existing OpenWrt checkout detected in $OPENWRT_DIR ==="
fi

echo "=== [2/5] Applying Palo Alto PA-200 board support patch & DTS ==="
cp -a "$PORT_DIR/files/." "$OPENWRT_DIR/"
if (cd "$OPENWRT_DIR" && git apply --check "$PORT_DIR/paloalto-pa200-openwrt-24.10.patch" 2>/dev/null); then
  (cd "$OPENWRT_DIR" && git apply "$PORT_DIR/paloalto-pa200-openwrt-24.10.patch")
  echo "Patch applied cleanly."
elif (cd "$OPENWRT_DIR" && git apply --reverse --check "$PORT_DIR/paloalto-pa200-openwrt-24.10.patch" 2>/dev/null); then
  echo "Patch already applied — skipping."
else
  echo "WARNING: Patch did not apply cleanly (upstream may have changed). Check $OPENWRT_DIR."
  exit 1
fi

# Apply selected default RAM parameter to PA200_CMDLINE in image/Makefile
sed -i -E "s|^PA200_CMDLINE:=.*|PA200_CMDLINE:=-console=ttyS0,9600n8 root=/dev/sda2 rootfstype=ext4,ext3,ext2 rootwait ${MEM_PARAM}|" \
  "$OPENWRT_DIR/target/linux/octeon/image/Makefile"

echo "=== [3/5] Updating and installing OpenWrt feeds ==="
(cd "$OPENWRT_DIR" && ./scripts/feeds update -a && ./scripts/feeds install -a)

echo "=== [4/5] Configuring OpenWrt for Palo Alto PA-200 ==="
if [[ ! -f "$OPENWRT_DIR/.config" ]]; then
  cp "$PORT_DIR/pa200.config" "$OPENWRT_DIR/.config"
  (cd "$OPENWRT_DIR" && make defconfig)
fi

if [[ "$RUN_MENUCONFIG" -eq 1 ]]; then
  (cd "$OPENWRT_DIR" && make menuconfig)
fi

echo "=== [5/5] Compiling OpenWrt ($(nproc) parallel jobs) ==="
(cd "$OPENWRT_DIR" && make -j"$(nproc)" download && make -j"$(nproc)")

package_release
