# Running LXC Containers on the Palo Alto PA-200 (Gentoo, Alpine & Debian)

> **Languages / Idiomas:** **English** | [Português](pt/LXC_CONTAINERS.md) | [Español](es/LXC_CONTAINERS.md)
>
> [Back to README](../README.md) | [Enterprise Firewall v3.x](ENTERPRISE_FIREWALL_V3.md) | [Technical Details](TECHNICAL_DETAILS.md)

Our OpenWrt 24.10 kernel for the **Palo Alto PA-200** ships with full Linux container kernel support out of the box:
- All **cgroup** controllers (`CONFIG_KERNEL_CGROUPS`, `CGROUP_FREEZER`, `CGROUP_DEVICE`, `CPUSETS`, `BLK_CGROUP`)
- Full **namespaces** (`CONFIG_KERNEL_NAMESPACES` — PID, NET, UTS, IPC, MNT, USER)
- Virtual container networking (`kmod-veth`, `kmod-macvlan`, `kmod-br-netfilter`)
- Generous **4 GB or 8 GB ECC DDR3 RAM** and **SATA SSD** storage (`/srv/lxc`)

---

## 1. MIPS64 Big-Endian Compatibility Matrix (Read This First!)

The PA-200 uses a **Cavium OCTEON II CN6320** CPU running **MIPS64 Big-Endian (`mips64`, pure 64-bit `n64` ABI)**.
The upstream LXC image catalog (`images.linuxcontainers.org`, used by the *Download* button in `luci-app-lxc`) does **not** publish `mips64` big-endian images, and little-endian `mips64el` binaries **cannot** run natively on big-endian hardware.

| Distribution | Architecture / ABI | Works on Stock PA-200 Kernel? | Security / Maintenance Status | Best Use Case |
| :--- | :--- | :--- | :--- | :--- |
| **Gentoo Linux** | `mips3_n64` (64-bit MSB, OpenRC) | **Yes — 100% native** | **Actively maintained** (rolling autobuilds) | Full general-purpose Linux container with current security updates |
| **Alpine Linux** | `mips64` (64-bit MSB, `musl`, v3.14) | **Yes — 100% native** | **EOL** (dropped after Alpine 3.14) | Ultra-light (~3 MB) **offline / internal lab** containers only |
| **Debian** | `mips` (32-bit MSB O32, Buster) | **Yes — 100% native (v5.0+ `CONFIG_MIPS32_O32=y` enabled!)** | **EOL** (`archive.debian.org`) | Legacy `apt`/glibc internal lab workloads |
| **OpenWrt 24.10 Slim** *(Default)* | `mips64_octeonplus` (64-bit MSB, `musl`) | **Yes — 100% native** | **Actively maintained** (OpenWrt 24.10) | **Recommended ~2.2 MB slim server `musl` container** (router bloat stripped offline, `vi`/`vim` ready, `:80/:443` free) |

> [!TIP]
> **New in Project v5.0 / v5.0.1:** All LXC tools (`lxc-start`, `lxc-ls`, `lxc-attach`, `lxc-auto`, etc.), GNU `tar`/`gzip`/`xz`, `CONFIG_MIPS32_O32=y`, the LAN-only **Web Terminal (`ttyd`)** with **automatic per-container `lxc-attach`**, and the dedicated **`Containers (LXC)`** LuCI web menu (1-click provisioning with separate **Default Gateway** & **DNS Server(s)** fields, live lifecycle management, embedded auto-attach Console modal, config editor, and command runner) are **preinstalled out of the box**! Open `https://192.168.1.1` → **Containers (LXC) → Provision / Create** to deploy a container with zero CLI setup.

### Automatic Per-Container Web Console (`ttyd` + `pa200-lxc-console`) *(New in v5.0.1)*

In v5.0.1, `ttyd` is automatically configured on first boot (and verified automatically whenever any new container is provisioned) with URL argument support (`option url_arg '1'`) and the safe wrapper `/usr/sbin/pa200-lxc-console`:

- **Host Web Terminal** (**Services → Terminal**, `http://192.168.1.1:7681/` with no query string): runs `/bin/login` for the normal PA-200 host shell.
- **Per-Container Auto-Attach Console** (**Containers (LXC) → Console** button, `http://192.168.1.1:7681/?arg=<container>`): strictly validates the container name (`^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,31}$`), automatically starts the container if stopped, detects the best shell (`/bin/bash`, `/bin/ash`, or `/bin/sh`), and attaches directly via `lxc-attach -n <container>` inside an embedded LuCI modal (or fullscreen tab) — no manual `lxc-attach` command required.

You can also provision from CLI with separate Gateway and DNS servers:
```sh
pa200-lxc-provision --name ct1 --distro openwrt --ip 192.168.1.210/24 --gw 192.168.1.1 --dns "1.1.1.1,8.8.8.8"
```

> [!WARNING]
> **Security Note on EOL Distributions:** Both **Alpine 3.14 (`mips64`)** and **Debian 10 Buster (`mips`)** no longer receive upstream security patches. Keep them strictly inside isolated LAN/lab VLANs and **never expose them directly to the internet**. For internet-facing containers on the PA-200, use **Gentoo (`mips3_n64-openrc`)** or **OpenWrt 24.10 (`octeon/generic`)**.

---

## 2. Host Setup: Install LXC & LuCI UI on the PA-200

SSH into your PA-200 (`ssh root@192.168.1.1`) and install the LXC userspace tools and optional LuCI interface in a **single line**:

> [!NOTE]
> In OpenWrt, each LXC CLI binary (`lxc-start`, `lxc-ls`, `lxc-stop`, etc.) is packaged separately — installing only `lxc` or `luci-app-lxc` does **not** install `lxc-start` or `lxc-ls`. Run the full single-line command below to ensure every command is present.

```sh
opkg update && opkg install lxc lxc-common lxc-start lxc-stop lxc-attach lxc-ls lxc-info lxc-destroy lxc-console lxc-create lxc-checkconfig lxc-auto luci-app-lxc
```

If you plan to extract `.tar.xz` archives (such as Gentoo stage3) directly on the PA-200, also install GNU `tar`, `gzip`, and `xz`:
```sh
opkg install tar gzip xz
```

Verify that the binaries and kernel container features are ready:
```sh
which lxc-start lxc-ls && lxc-checkconfig
```
Create the container storage directory on the SATA SSD (default OpenWrt `lxc.lxcpath` is `/srv/lxc`):
```sh
mkdir -p /srv/lxc
```
Reload the web UI so **Services → LXC Containers** appears in LuCI:
```sh
/etc/init.d/rpcd restart
/etc/init.d/uhttpd restart
```

---

## 3. Distribution 1 — Gentoo Linux (`mips3_n64-openrc`) *(Recommended & Actively Maintained)*

Gentoo is the **best full-featured Linux distribution actively maintained for 64-bit big-endian MIPS (`n64` ABI)**. Always choose **`mips3_n64-openrc`** (pure 64-bit big-endian with lightweight OpenRC — do **not** pick `mipsel3_*` which is little-endian, nor `multilib` which includes 32-bit O32/N32 binaries).

### Step 1: Download and Extract the Latest Official Stage3 Tarball
Run directly on the PA-200:

```sh
mkdir -p /srv/lxc/gentoo1/rootfs

# Fetch the latest stage3 filename from Gentoo's official autobuild pointer
BASE_URL="https://distfiles.gentoo.org/releases/mips/autobuilds/current-stage3-mips3_n64-openrc"
STAGE3=$(wget -qO- "${BASE_URL}/latest-stage3-mips3_n64-openrc.txt" | awk '/^stage3-.*\.tar\.xz/ {print $1; exit}')
echo "Downloading: ${STAGE3}"

wget -O "/tmp/${STAGE3}" "${BASE_URL}/${STAGE3}"
tar -xpf "/tmp/${STAGE3}" -C /srv/lxc/gentoo1/rootfs --xattrs-include='*.*' --numeric-owner
rm -f "/tmp/${STAGE3}"
```

### Step 2: Pre-Configure Networking, DNS & OpenRC Inside the Rootfs
```sh
# Copy DNS resolver from host
cp /etc/resolv.conf /srv/lxc/gentoo1/rootfs/etc/resolv.conf

# Configure static or DHCP networking on eth0 (OpenRC netifrc)
cat <<'EOF' > /srv/lxc/gentoo1/rootfs/etc/conf.d/net
config_eth0="192.168.1.210/24"
routes_eth0="default via 192.168.1.1"
dns_servers_eth0="192.168.1.1"
EOF
ln -sf net.lo /srv/lxc/gentoo1/rootfs/etc/init.d/net.eth0
ln -sf /etc/init.d/net.eth0 /srv/lxc/gentoo1/rootfs/etc/runlevels/default/net.eth0

# Disable hardware-only gettys/services that do not exist inside a container
rm -f /srv/lxc/gentoo1/rootfs/etc/runlevels/boot/hwclock \
      /srv/lxc/gentoo1/rootfs/etc/runlevels/boot/keymaps \
      /srv/lxc/gentoo1/rootfs/etc/runlevels/boot/termencoding
```

### Step 3: Create `/srv/lxc/gentoo1/config`
```sh
cat <<'EOF' > /srv/lxc/gentoo1/config
lxc.uts.name = gentoo1
lxc.arch = mips64
lxc.rootfs.path = dir:/srv/lxc/gentoo1/rootfs
lxc.init.cmd = /sbin/init

# Virtual Ethernet plugged into PA-200 br-lan
lxc.net.0.type = veth
lxc.net.0.link = br-lan
lxc.net.0.flags = up
lxc.net.0.name = eth0

# Resource limit (adjust freely — PA-200 supports 4 GB or 8 GB ECC RAM)
lxc.cgroup2.memory.max = 2048M

# Console & PTYs
lxc.tty.max = 4
lxc.pty.max = 1024
lxc.console.path = none
EOF
```

### Step 4: Start & Enter Gentoo
```sh
lxc-start -n gentoo1 -d
lxc-ls -f
lxc-attach -n gentoo1
```
Inside the container, set a root password and sync Portage:
```sh
passwd
emerge-webrsync
```

---

## 4. Distribution 2 — Alpine Linux (`3.14.2-mips64`) *(Native `n64` `musl` — Lab / Internal Only)*

Alpine Linux's final `mips64` release (`3.14.2`) uses **pure 64-bit big-endian `n64` ELF binaries (`MIPS-III`, `ld-musl-mips64-sf.so.1`)**, so it runs **100% natively on the stock PA-200 kernel** with an ultra-small ~3 MB footprint.

> [!CAUTION]
> Alpine dropped `mips64` after version **3.14** (now End-of-Life). Use this container **only for isolated internal labs/testing**, never exposed to the WAN. For an actively maintained lightweight `musl` container, see **Section 6 (OpenWrt 24.10)** below.

### Step 1: Download and Extract `alpine-minirootfs-3.14.2-mips64.tar.gz`
Run directly on the PA-200:

```sh
mkdir -p /srv/lxc/alpine1/rootfs

wget -O /tmp/alpine-3.14.2-mips64.tar.gz \
  https://dl-cdn.alpinelinux.org/alpine/v3.14/releases/mips64/alpine-minirootfs-3.14.2-mips64.tar.gz

tar -xzpf /tmp/alpine-3.14.2-mips64.tar.gz -C /srv/lxc/alpine1/rootfs --numeric-owner
rm -f /tmp/alpine-3.14.2-mips64.tar.gz
```

### Step 2: Configure DNS, Repositories & Network
```sh
cat <<'EOF' > /srv/lxc/alpine1/rootfs/etc/resolv.conf
nameserver 192.168.1.1
EOF

cat <<'EOF' > /srv/lxc/alpine1/rootfs/etc/apk/repositories
https://dl-cdn.alpinelinux.org/alpine/v3.14/main
https://dl-cdn.alpinelinux.org/alpine/v3.14/community
EOF

cat <<'EOF' > /srv/lxc/alpine1/rootfs/etc/network/interfaces
auto lo
iface lo inet loopback

auto eth0
iface eth0 inet dhcp
EOF

# Remove non-container serial/tty inittab entries
cat <<'EOF' > /srv/lxc/alpine1/rootfs/etc/inittab
::sysinit:/sbin/openrc sysinit
::sysinit:/sbin/openrc boot
::wait:/sbin/openrc default
tty1::respawn:/sbin/getty 38400 tty1
::ctrlaltdel:/sbin/reboot
::shutdown:/sbin/openrc shutdown
EOF
```

### Step 3: Create `/srv/lxc/alpine1/config`
```sh
cat <<'EOF' > /srv/lxc/alpine1/config
lxc.uts.name = alpine1
lxc.arch = mips64
lxc.rootfs.path = dir:/srv/lxc/alpine1/rootfs
lxc.init.cmd = /sbin/init

lxc.net.0.type = veth
lxc.net.0.link = br-lan
lxc.net.0.flags = up
lxc.net.0.name = eth0

lxc.cgroup2.memory.max = 512M
lxc.tty.max = 4
lxc.pty.max = 1024
lxc.console.path = none
EOF
```

### Step 4: Bootstrap OpenRC & Start Alpine
Because `alpine-minirootfs` does not preinstall the `openrc` binary until `apk add openrc`, run a quick one-time bootstrap via `chroot` before the first `lxc-start` (or use `lxc.init.cmd = /bin/sh` for stateless single-process containers):

```sh
# Install OpenRC inside the rootfs (network is already available on PA-200 host)
mount -t proc proc /srv/lxc/alpine1/rootfs/proc
chroot /srv/lxc/alpine1/rootfs /sbin/apk update
chroot /srv/lxc/alpine1/rootfs /sbin/apk add openrc alpine-base iproute2
chroot /srv/lxc/alpine1/rootfs /sbin/rc-update add networking boot
umount /srv/lxc/alpine1/rootfs/proc

# Start and attach!
lxc-start -n alpine1 -d
lxc-ls -f
lxc-attach -n alpine1
```

---

## 5. Distribution 3 — Debian (`mips` Big-Endian — Buster Archive)

### Important Architecture Details
1. Modern official Debian (`bookworm`/`trixie`) only ships **`mips64el` (Little-Endian)**, which **cannot** execute natively on the PA-200's **Big-Endian** CN6320 CPU.
2. `deb.debian.org/debian-ports` no longer carries a `mips64` big-endian archive.
3. The last official Big-Endian Debian release is **Debian 10 (*Buster*, architecture `mips` — 32-bit Big-Endian O32)** hosted permanently at `http://archive.debian.org/debian`.

### Prerequisite: Enable `CONFIG_MIPS32_O32=y` in the PA-200 Kernel
Our stock OpenWrt `octeon/generic` kernel is pure 64-bit (`# CONFIG_MIPS32_O32 is not set`). To run 32-bit Big-Endian Debian `mips` binaries natively inside LXC on the PA-200 (zero QEMU overhead), enable O32 compatibility in your build tree and recompile the kernel:

```bash
# On your Linux build PC, inside the repo root:
echo "CONFIG_MIPS32_O32=y" >> openwrt/target/linux/octeon/config-6.6
cd openwrt && make target/linux/compile -j$(nproc) && make target/linux/install
```
Flash the rebuilt `vmlinux.oct2-mp` to `/dev/sda1` (`/boot/vmlinux.oct2-mp`) on the PA-200 and reboot before starting the Debian container.

### Step 1: Build the Debian `mips` Rootfs on Your Linux PC (`debootstrap`)
On an Ubuntu/Debian x86_64 PC:

```bash
sudo apt update
sudo apt install -y debootstrap qemu-user-static binfmt-support

# Stage 1: Download Debian 10 Buster (mips big-endian) from archive.debian.org
sudo debootstrap \
  --arch=mips \
  --foreign \
  --variant=minbase \
  --include=iproute2,iputils-ping,isc-dhcp-client,ifupdown,netbase,ca-certificates,nano,openssh-server,sysvinit-core \
  buster \
  /tmp/debian-mips-rootfs \
  http://archive.debian.org/debian

# Stage 2: Complete package configuration via qemu-mips-static
sudo cp /usr/bin/qemu-mips-static /tmp/debian-mips-rootfs/usr/bin/
sudo chroot /tmp/debian-mips-rootfs /debootstrap/debootstrap --second-stage
sudo rm -f /tmp/debian-mips-rootfs/usr/bin/qemu-mips-static

# Configure archive.debian.org sources (disable expired release date check)
sudo tee /tmp/debian-mips-rootfs/etc/apt/sources.list <<'EOF'
deb [check-valid-until=no] http://archive.debian.org/debian buster main contrib non-free
deb [check-valid-until=no] http://archive.debian.org/debian-security buster/updates main contrib non-free
EOF

# Configure networking (DHCP on eth0) and DNS
sudo tee /tmp/debian-mips-rootfs/etc/network/interfaces <<'EOF'
auto lo
iface lo inet loopback

auto eth0
iface eth0 inet dhcp
EOF
echo "nameserver 192.168.1.1" | sudo tee /tmp/debian-mips-rootfs/etc/resolv.conf

# Pack rootfs tarball preserving ownership & permissions
sudo tar --numeric-owner -czpf /tmp/debian-buster-mips-rootfs.tar.gz -C /tmp/debian-mips-rootfs .
```

### Step 2: Copy to the PA-200 and Configure LXC
Transfer `/tmp/debian-buster-mips-rootfs.tar.gz` to the PA-200 (`scp -O /tmp/debian-buster-mips-rootfs.tar.gz root@192.168.1.1:/tmp/`), then on the PA-200:

```sh
mkdir -p /srv/lxc/debian1/rootfs
tar -xzpf /tmp/debian-buster-mips-rootfs.tar.gz -C /srv/lxc/debian1/rootfs --numeric-owner
rm -f /tmp/debian-buster-mips-rootfs.tar.gz

cat <<'EOF' > /srv/lxc/debian1/config
lxc.uts.name = debian1
lxc.arch = mips
lxc.rootfs.path = dir:/srv/lxc/debian1/rootfs
lxc.init.cmd = /sbin/init

lxc.net.0.type = veth
lxc.net.0.link = br-lan
lxc.net.0.flags = up
lxc.net.0.name = eth0

lxc.cgroup2.memory.max = 1024M
lxc.tty.max = 4
lxc.pty.max = 1024
lxc.console.path = none
EOF

lxc-start -n debian1 -d
lxc-ls -f
lxc-attach -n debian1
```
*(Notice `sysvinit-core` is used instead of `systemd`, avoiding cgroup/systemd startup quirks on older Debian kernels/containers.)*

---

## 6. Bonus — Actively Maintained Lightweight `musl` Container: OpenWrt 24.10 (`octeon/generic`)

If you want the **tiny footprint and `musl`/`BusyBox` efficiency of Alpine** with **current 2025/2026 security updates** and **zero kernel changes**, run an isolated **OpenWrt 24.10 `mips64`** container:

```sh
mkdir -p /srv/lxc/openwrt1/rootfs

wget -O /tmp/openwrt-rootfs.tar.gz \
  https://downloads.openwrt.org/releases/24.10.0/targets/octeon/generic/openwrt-24.10.0-octeon-generic-rootfs.tar.gz
tar -xzpf /tmp/openwrt-rootfs.tar.gz -C /srv/lxc/openwrt1/rootfs --numeric-owner
rm -f /tmp/openwrt-rootfs.tar.gz

cat <<'EOF' > /srv/lxc/openwrt1/rootfs/etc/config/network
config interface 'loopback'
	option device 'lo'
	option proto 'static'
	option ipaddr '127.0.0.1'
	option netmask '255.0.0.0'

config interface 'lan'
	option device 'eth0'
	option proto 'dhcp'
EOF

cat <<'EOF' > /srv/lxc/openwrt1/config
lxc.uts.name = openwrt1
lxc.arch = mips64
lxc.rootfs.path = dir:/srv/lxc/openwrt1/rootfs
lxc.init.cmd = /sbin/init

lxc.net.0.type = veth
lxc.net.0.link = br-lan
lxc.net.0.flags = up
lxc.net.0.name = eth0

lxc.cgroup2.memory.max = 512M
lxc.tty.max = 4
lxc.pty.max = 1024
lxc.console.path = none
EOF

lxc-start -n openwrt1 -d
# Disable dnsmasq inside the container so it never conflicts with the PA-200's LAN DHCP server
lxc-attach -n openwrt1 -- sh -c '/etc/init.d/dnsmasq disable && /etc/init.d/dnsmasq stop'
lxc-ls -f
```

---

## 7. Day-2 Operations, Accessing Containers, Static IPs & Autostart

### Accessing a Container
- **Instant root shell from the PA-200 host (no SSH or password needed inside the container):**
  ```sh
  lxc-attach -n alpine1
  ```
  Type `exit` to return to the PA-200 host shell.

- **Optional — Direct SSH access from your LAN (Alpine example):**
  Inside the container (`lxc-attach -n alpine1`):
  ```sh
  apk add openssh
  passwd
  sed -i 's/^#PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config
  rc-update add sshd default
  rc-service sshd start
  ```
  Then connect directly from any PC on your LAN: `ssh root@<CONTAINER_IP>`.

### Finding a Container's Current IP Address
Run any of the following on the **PA-200**:
```sh
lxc-ls -f                                      # Summary table with state and IP
lxc-info -n alpine1                            # PID, CPU, RAM, and IP address
lxc-attach -n alpine1 -- ip -4 addr show eth0  # Query eth0 directly inside the container
```
*(You can also view container leases in LuCI under **Status → Overview → Active DHCP Leases**. If the IP is blank `-` in Alpine, trigger DHCP with `lxc-attach -n alpine1 -- rc-service networking restart` or `lxc-attach -n alpine1 -- udhcpc -i eth0`.)*

### Assigning a Static IP Address

#### Option A — Directly in `/srv/lxc/<name>/config` (Simplest, Distro-Independent)
Append a static IPv4 address and gateway to the container config on the PA-200 (pick an IP outside your dynamic DHCP pool, e.g. `192.168.1.210/24`):
```sh
cat <<'EOF' >> /srv/lxc/alpine1/config
lxc.net.0.ipv4.address = 192.168.1.210/24
lxc.net.0.ipv4.gateway = 192.168.1.1
EOF
```
Set `eth0` to `manual` inside `/srv/lxc/alpine1/rootfs/etc/network/interfaces` so a DHCP client does not overwrite the static IP:
```sh
cat <<'EOF' > /srv/lxc/alpine1/rootfs/etc/network/interfaces
auto lo
iface lo inet loopback

auto eth0
iface eth0 inet manual
EOF
```
Restart the container:
```sh
lxc-stop -n alpine1 && lxc-start -n alpine1 -d && lxc-ls -f
```

#### Option B — DHCP Static Lease in LuCI
1. Pin a deterministic locally-administered MAC address in `/srv/lxc/<name>/config` (hex `0-9`/`a-f` only):
   ```ini
   lxc.net.0.hwaddr = 02:aa:20:00:01:01
   ```
2. Restart the container, then create a reservation in LuCI under **Network → DHCP and DNS → Static Leases** mapping that MAC to your chosen IP.

### Common LXC Management Commands
```sh
lxc-ls -f                   # List all containers, state, autostart & IP addresses
lxc-info -n gentoo1         # Show PID, CPU time, memory & network stats
lxc-attach -n gentoo1       # Open an interactive root shell inside the container
lxc-stop -n gentoo1         # Graceful shutdown
lxc-stop -n gentoo1 -k      # Immediate force stop
lxc-destroy -n gentoo1      # Permanently delete container and rootfs
```

### Auto-Start Containers on Boot (`lxc-auto`)
Edit `/etc/config/lxc-auto`:
```uci
config container
	option name 'gentoo1'
	option timeout '60'
```
Enable the init service:
```sh
/etc/init.d/lxc-auto enable
```

### Isolate Untrusted Containers in a Dedicated DMZ / Lab Bridge
Instead of attaching an untrusted container directly to `br-lan`, create a dedicated Linux bridge (e.g., `br-dmz`, `10.20.0.1/24`) in **Network → Interfaces** with its own firewall zone (`dmz` → `wan` allowed, `dmz` → `lan` **REJECT**), and simply change one line in `/srv/lxc/<name>/config`:
```ini
lxc.net.0.link = br-dmz
```

### Troubleshooting
- **`Exec format error` on `lxc-start` / `chroot`:** You extracted a little-endian (`mips64el`) or 32-bit O32 (`mips`) binary without `CONFIG_MIPS32_O32=y`. Always verify with `file /srv/lxc/<name>/rootfs/bin/sh` (must be `ELF 64-bit MSB` for stock PA-200 kernel).
- **Container starts with no IP:** Run `lxc-attach -n <name> -- ip addr` and check that `br-lan` exists on the host (`brctl show` / `bridge link`) and that `dnsmasq` on the PA-200 is serving DHCP on `br-lan`.
- **Debug startup errors cleanly:** Run `lxc-start -n <name> -F -l DEBUG -o /tmp/lxc-debug.log` in foreground mode to see exact kernel/init messages.
