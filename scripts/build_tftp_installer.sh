#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Build the lightweight PA-200 TFTP Live Installer ELF (~15-17 MiB):
#   openwrt-octeon-generic-paloalto_pa200-tftp-installer.elf
#
# Purpose:
#   Fits comfortably below classic 32 MiB TFTP 16-bit block limits and loads
#   in ~3 seconds over the PA-200 MGMT Ethernet port from stock PanOS U-Boot,
#   enabling 100% no-disassembly installation (with optional stock PAN-OS SSD
#   backup to USB) via `pa200-install-from-usb`.

set -euo pipefail

PROJ_DIR="$(cd "$(dirname "$0")/.." && pwd)"
OPENWRT_DIR="$PROJ_DIR/openwrt"
RELEASE_DIR="$PROJ_DIR/release"

KDIR="$OPENWRT_DIR/build_dir/target-mips64_octeonplus_64_musl/linux-octeon_generic"
LINUX_DIR="$(ls -d "$KDIR"/linux-6.* 2>/dev/null | head -n 1 || true)"
DTB_FILE="$KDIR/image-cn6320_paloalto_pa200.dtb"
HOST_BIN="$OPENWRT_DIR/staging_dir/host/bin"
TOOLCHAIN_BIN="$(ls -d "$OPENWRT_DIR"/staging_dir/toolchain-mips64_octeonplus_64*_musl/bin 2>/dev/null | head -n 1 || true)"
CROSS_PREFIX="$TOOLCHAIN_BIN/mips64-openwrt-linux-musl-"
INIT_SCRIPT="$OPENWRT_DIR/target/linux/generic/other-files/init"
OUT_BIN_DIR="$OPENWRT_DIR/bin/targets/octeon/generic"
OUT_ELF="$OUT_BIN_DIR/openwrt-octeon-generic-paloalto_pa200-tftp-installer.elf"

for req in "$LINUX_DIR" "$DTB_FILE" "$HOST_BIN/patch-cmdline" "${CROSS_PREFIX}objcopy" "$INIT_SCRIPT"; do
  if [[ ! -e "$req" ]]; then
    echo "ERROR: Missing buildroot prerequisite: $req"
    echo "Run a full OpenWrt build (make build) first."
    exit 1
  fi
done

TMP_WORK="$(mktemp -d /tmp/pa200_tftp_inst.XXXXXX)"
ROOTFS_DIR="$TMP_WORK/rootfs"
BAK_DIR="$TMP_WORK/kbackup"
mkdir -p "$ROOTFS_DIR" "$BAK_DIR"

# Preserve original kernel build state so main OpenWrt build stays untouched
cp -a "$LINUX_DIR/.config" "$BAK_DIR/.config"
[[ -f "$LINUX_DIR/usr/initramfs_data.cpio" ]] && cp -a "$LINUX_DIR/usr/initramfs_data.cpio" "$BAK_DIR/"
[[ -f "$LINUX_DIR/usr/initramfs_data.o" ]] && cp -a "$LINUX_DIR/usr/initramfs_data.o" "$BAK_DIR/"
[[ -f "$LINUX_DIR/vmlinux" ]] && cp -a "$LINUX_DIR/vmlinux" "$BAK_DIR/"

cleanup() {
  if [[ -f "$BAK_DIR/.config" ]]; then
    cp -a "$BAK_DIR/.config" "$LINUX_DIR/.config"
  fi
  [[ -f "$BAK_DIR/initramfs_data.cpio" ]] && cp -a "$BAK_DIR/initramfs_data.cpio" "$LINUX_DIR/usr/"
  [[ -f "$BAK_DIR/initramfs_data.o" ]] && cp -a "$BAK_DIR/initramfs_data.o" "$LINUX_DIR/usr/"
  [[ -f "$BAK_DIR/vmlinux" ]] && cp -a "$BAK_DIR/vmlinux" "$LINUX_DIR/"
  rm -rf "$TMP_WORK"
}
trap cleanup EXIT

echo "=== [1/3] Assembling minimal TFTP installer rootfs from compiled .ipk packages ==="
python3 - "$OPENWRT_DIR" "$ROOTFS_DIR" <<'PYEOF'
import os, re, sys, tarfile, tempfile

openwrt_dir = sys.argv[1]
rootfs_dir = sys.argv[2]

pkg_dirs = [
    os.path.join(openwrt_dir, "bin/targets/octeon/generic/packages"),
    os.path.join(openwrt_dir, "bin/packages/mips64_octeonplus/base"),
    os.path.join(openwrt_dir, "bin/packages/mips64_octeonplus/packages"),
]

# Index Packages metadata across target/base/packages feeds
pkgs = {}
provides = {}

for pdir in pkg_dirs:
    idx_path = os.path.join(pdir, "Packages")
    if not os.path.isfile(idx_path):
        continue
    with open(idx_path, "r", encoding="utf-8", errors="ignore") as f:
        cur = {}
        for line in f:
            line = line.rstrip("\n")
            if not line:
                if "Package" in cur and "Filename" in cur:
                    name = cur["Package"]
                    cur["_path"] = os.path.join(pdir, cur["Filename"])
                    pkgs[name] = cur
                    for prov in cur.get("Provides", "").split(","):
                        prov = prov.strip().split(" ")[0]
                        if prov:
                            provides.setdefault(prov, name)
                cur = {}
                continue
            if ":" in line and not line.startswith(" "):
                k, v = line.split(":", 1)
                cur[k.strip()] = v.strip()
        if "Package" in cur and "Filename" in cur:
            name = cur["Package"]
            cur["_path"] = os.path.join(pdir, cur["Filename"])
            pkgs[name] = cur

seeds = [
    "base-files",
    "busybox",
    "procd",
    "ubox",
    "ubus",
    "ubusd",
    "uci",
    "netifd",
    "fstools",
    "dropbear",
    "ucode",
    "ucode-mod-fs",
    "sfdisk",
    "blkid",
    "e2fsprogs",
    "curl",
    "ca-bundle",
    "i2c-tools",
    "kmod",
    "kmod-usb-storage",
    "kmod-usb-storage-uas",
    "kmod-fs-vfat",
    "kmod-fs-exfat",
    "kmod-fs-ntfs3",
    "kmod-nls-cp437",
    "kmod-nls-iso8859-1",
    "kmod-nls-utf8",
]

resolved = []
seen = set()

def resolve(name):
    name = name.strip().split(" ")[0]
    if not name or name in ("kernel", "libc"):
        if name == "libc" and "libc" in pkgs and "libc" not in seen:
            seen.add("libc")
            resolved.append("libc")
        return
    if name not in pkgs:
        if name in provides:
            name = provides[name]
        else:
            return
    if name in seen:
        return
    seen.add(name)
    dep_str = pkgs[name].get("Depends", "")
    for d in dep_str.split(","):
        d = d.strip()
        if not d:
            continue
        d = re.sub(r"\s*\([^)]*\)", "", d).strip()
        resolve(d)
    resolved.append(name)

for s in seeds:
    resolve(s)

print(f"Resolved {len(resolved)} minimal installer packages.")

for name in resolved:
    ipk = pkgs[name]["_path"]
    if not os.path.isfile(ipk):
        continue
    with tarfile.open(ipk, "r:*") as outer:
        data_member = None
        for m in outer.getmembers():
            if m.name.endswith("data.tar.gz"):
                data_member = m
                break
        if not data_member:
            continue
        fobj = outer.extractfile(data_member)
        with tarfile.open(fileobj=fobj, mode="r:gz") as data_tar:
            for item in data_tar.getmembers():
                # Avoid extracting device nodes as non-root; kernel/devtmpfs handles /dev
                if item.isdev():
                    continue
                target_path = os.path.join(rootfs_dir, item.name.lstrip("./"))
                if os.path.lexists(target_path) and not item.isdir():
                    try:
                        os.unlink(target_path)
                    except OSError:
                        pass
                data_tar.extract(item, path=rootfs_dir)
PYEOF

cp -a "$INIT_SCRIPT" "$ROOTFS_DIR/init"
chmod 755 "$ROOTFS_DIR/init"
mkdir -p "$ROOTFS_DIR/dev" "$ROOTFS_DIR/proc" "$ROOTFS_DIR/sys" "$ROOTFS_DIR/tmp" "$ROOTFS_DIR/mnt" "$ROOTFS_DIR/root" "$ROOTFS_DIR/var"

cat > "$ROOTFS_DIR/etc/banner" <<'EOF'
====================================================================
  Palo Alto PA-200 — TFTP Live Installer & Recovery Image (v4.2)
====================================================================
  Running 100% in RAM — internal SATA SSD (/dev/sda) is untouched.

  1. Plug in your prepared USB flash drive (from `make usb-prep`)
  2. Run the no-disassembly installer (with optional PAN-OS backup):
       pa200-install-from-usb --ram auto --backup-panos
  3. Or install over HTTP without USB:
       pa200-install-from-usb --url http://<PC-IP>:8000 --ram auto
  4. Restore a saved stock PAN-OS SSD backup:
       pa200-install-from-usb --restore-panos /pa200-backup/<img.gz>
====================================================================
EOF

# Remove non-essential fat from the installer initramfs
rm -rf "$ROOTFS_DIR/usr/lib/opkg" "$ROOTFS_DIR/usr/share/doc" "$ROOTFS_DIR/usr/share/man"

echo "Minimal installer rootfs uncompressed size: $(du -sh "$ROOTFS_DIR" | awk '{print $1}')"

echo "=== [2/3] Linking lightweight PA-200 TFTP Installer kernel (XZ initramfs) ==="
sed -i -E \
  -e "s|^CONFIG_INITRAMFS_SOURCE=.*|CONFIG_INITRAMFS_SOURCE=\"$ROOTFS_DIR\"|" \
  -e "s|^# CONFIG_RD_XZ is not set|CONFIG_RD_XZ=y|" \
  -e "s|^# CONFIG_INITRAMFS_COMPRESSION_XZ is not set|CONFIG_INITRAMFS_COMPRESSION_XZ=y|" \
  -e "s|^CONFIG_INITRAMFS_COMPRESSION_NONE=y|# CONFIG_INITRAMFS_COMPRESSION_NONE is not set|" \
  "$LINUX_DIR/.config"

rm -f "$LINUX_DIR/usr/initramfs_data.cpio"* "$LINUX_DIR/usr/initramfs_inc_data" "$LINUX_DIR/usr/initramfs_data.o"

make -C "$LINUX_DIR" \
  ARCH=mips \
  CROSS_COMPILE="$CROSS_PREFIX" \
  PATH="$HOST_BIN:$TOOLCHAIN_BIN:$PATH" \
  -j"$(nproc)" \
  vmlinux

echo "=== [3/3] Stripping, patching live-boot CMDLINE & embedding PA-200 DTB ==="
mkdir -p "$OUT_BIN_DIR"
"${CROSS_PREFIX}objcopy" \
  -R .reginfo -R .notes -R .note -R .comment -R .mdebug -R .note.gnu.build-id \
  -S "$LINUX_DIR/vmlinux" "$OUT_ELF"

"${CROSS_PREFIX}strip" -R .notes "$OUT_ELF" -o "${OUT_ELF}.stripped"
mv "${OUT_ELF}.stripped" "$OUT_ELF"

"$HOST_BIN/patch-cmdline" "$OUT_ELF" "-console=ttyS0,9600n8 mem=0"

"${CROSS_PREFIX}objcopy" \
  --set-section-flags=.appended_dtb=alloc,contents \
  --update-section ".appended_dtb=$DTB_FILE" \
  "$OUT_ELF"

chmod 755 "$OUT_ELF"

if [[ -d "$RELEASE_DIR" ]]; then
  cp -f "$OUT_ELF" "$RELEASE_DIR/"
  (cd "$RELEASE_DIR" && sha256sum openwrt-octeon-generic-paloalto_pa200-* > SHA256SUMS)
fi

echo ""
echo "=== SUCCESS: Lightweight TFTP Installer Ready ==="
ls -lh "$OUT_ELF"
strings "$OUT_ELF" | grep -m 1 '^CMDLINE:' || true
