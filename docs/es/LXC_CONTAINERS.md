# Ejecutar Contenedores LXC en el Palo Alto PA-200 (OpenWrt, Gentoo, Alpine y Debian)

> **Languages / Idiomas:** [English](../LXC_CONTAINERS.md) | [Português](../pt/LXC_CONTAINERS.md) | **Español**
>
> [Volver al README](../../README.md) | [Firewall Enterprise v3.x](ENTERPRISE_FIREWALL_V3.md) | [Community Scripts](COMMUNITY_SCRIPTS.md)

Nuestro kernel OpenWrt 24.10 para el **Palo Alto PA-200** incluye soporte completo para contenedores Linux de serie:
- Todos los controladores **cgroup** (`CONFIG_KERNEL_CGROUPS`, `CGROUP_FREEZER`, `CGROUP_DEVICE`, `CPUSETS`, `BLK_CGROUP`)
- Todos los **namespaces** (`CONFIG_KERNEL_NAMESPACES` — PID, NET, UTS, IPC, MNT, USER)
- Red virtual para contenedores (`kmod-veth`, `kmod-macvlan`, `kmod-br-netfilter`)
- **4 GB u 8 GB de RAM DDR3 ECC** y almacenamiento en **SSD SATA** (`/srv/lxc`)

---

## 1. Matriz de Compatibilidad MIPS64 Big-Endian (Leer Primero)

El PA-200 utiliza una CPU **Cavium OCTEON II CN6320** en modo **MIPS64 Big-Endian (`mips64`, ABI `n64`)**. El catálogo upstream de LXC (`images.linuxcontainers.org`) **no** publica imágenes `mips64` big-endian, y los binarios little-endian (`mips64el`) **no** pueden ejecutarse nativamente en hardware big-endian.

| Distribución | Arquitectura / ABI | ¿Funciona en Kernel PA-200? | Estado de Seguridad | Mejor Caso de Uso |
| :--- | :--- | :--- | :--- | :--- |
| **OpenWrt 24.10 Lite** *(Predeterminado)* | `mips64_octeonplus` (64-bit MSB, `musl`) | **Sí — 100% nativo** | **Mantenido activamente** (OpenWrt 24.10) | **Recomendado (~2,2 MB)** — contenedor servidor ligero, `vi`/`vim` incluidos, puertos `:80/:443` libres |
| **Gentoo Linux** | `mips3_n64` (64-bit MSB, OpenRC) | **Sí — 100% nativo** | **Mantenido activamente** (rolling) | Linux completo de propósito general con parches actuales |
| **Alpine Linux** | `mips64` (64-bit MSB, `musl`, v3.14) | **Sí — 100% nativo** | **EOL** (discontinuado tras 3.14) | Solo laboratorios internos/offline (~3 MB) |
| **Debian** | `mips` (32-bit MSB O32, Buster) | **Sí — 100% nativo (`CONFIG_MIPS32_O32=y` en v5.0+)** | **EOL** (`archive.debian.org`) | Cargas heredadas `apt`/glibc en laboratorio interno |

> [!TIP]
> **Preinstalado desde v5.0+:** Todas las herramientas LXC (`lxc-start`, `lxc-ls`, `lxc-attach`, `lxc-auto`), GNU `tar`/`gzip`/`xz`, `CONFIG_MIPS32_O32=y`, la **Terminal Web HTTPS (`ttyd`)** con **`lxc-attach` automático por contenedor** y el menú dedicado **`Containers (LXC)`** en LuCI (con campos separados de **Gateway** y **DNS**, directorio persistente `/srv/lxc-data/<nombre>` → `/data` y la **App Store**) vienen preinstalados. Abre `https://192.168.1.1` → **Containers (LXC) → Provision / Create**.

### Consola Web Automática por Contenedor (`ttyd` + `pa200-lxc-console`)
- **Terminal del Host** (**Servicios → Terminal**, `https://192.168.1.1:7681/`): abre `/bin/login` en el host PA-200.
- **Consola del Contenedor** (**Containers (LXC) → Console**, `https://192.168.1.1:7681/?arg=<container>`): valida el nombre, arranca el contenedor automáticamente si estaba detenido, detecta el shell (`/bin/bash`, `/bin/ash`, `/bin/sh`) y entra directamente con `lxc-attach -n <container>`.

Despliegue rápido por CLI (con Gateway, DNS y directorio persistente `/data` separados):
```sh
pa200-lxc-provision --name ct1 --distro openwrt \
  --ip 192.168.1.210/24 --gw 192.168.1.1 --dns "1.1.1.1,8.8.8.8" \
  --ram 512M --data-dir /srv/lxc-data/ct1 --autostart 1
```

> [!WARNING]
> **Nota de Seguridad sobre Distros EOL:** **Alpine 3.14 (`mips64`)** y **Debian 10 Buster (`mips`)** ya no reciben parches de seguridad. Úsalos solo en redes/laboratorios aislados. Para servicios en producción, utiliza **OpenWrt 24.10 Lite** o **Gentoo (`mips3_n64-openrc`)**.

---

## 2. Instalación Manual en Versiones Anteriores (< v5.0)

En versiones previas a la v5.0, instala los paquetes LXC completos mediante `opkg`:
```sh
opkg update && opkg install lxc lxc-common lxc-start lxc-stop lxc-attach lxc-ls lxc-info lxc-destroy lxc-console lxc-create lxc-checkconfig lxc-auto luci-app-lxc tar gzip xz
mkdir -p /srv/lxc
which lxc-start lxc-ls && lxc-checkconfig
```

---

## 3. Distribución 1 — Gentoo Linux (`mips3_n64-openrc`) *(Mantenido Activamente)*

```sh
mkdir -p /srv/lxc/gentoo1/rootfs
BASE_URL="https://distfiles.gentoo.org/releases/mips/autobuilds/current-stage3-mips3_n64-openrc"
STAGE3=$(wget -qO- "${BASE_URL}/latest-stage3-mips3_n64-openrc.txt" | awk '/^stage3-.*\.tar\.xz/ {print $1; exit}')
wget -O "/tmp/${STAGE3}" "${BASE_URL}/${STAGE3}"
tar -xpf "/tmp/${STAGE3}" -C /srv/lxc/gentoo1/rootfs --xattrs-include='*.*' --numeric-owner
rm -f "/tmp/${STAGE3}"

cp /etc/resolv.conf /srv/lxc/gentoo1/rootfs/etc/resolv.conf
cat <<'EOF' > /srv/lxc/gentoo1/rootfs/etc/conf.d/net
config_eth0="192.168.1.210/24"
routes_eth0="default via 192.168.1.1"
dns_servers_eth0="1.1.1.1"
EOF
ln -sf net.lo /srv/lxc/gentoo1/rootfs/etc/init.d/net.eth0
ln -sf /etc/init.d/net.eth0 /srv/lxc/gentoo1/rootfs/etc/runlevels/default/net.eth0
rm -f /srv/lxc/gentoo1/rootfs/etc/runlevels/boot/hwclock \
      /srv/lxc/gentoo1/rootfs/etc/runlevels/boot/keymaps \
      /srv/lxc/gentoo1/rootfs/etc/runlevels/boot/termencoding

cat <<'EOF' > /srv/lxc/gentoo1/config
lxc.uts.name = gentoo1
lxc.arch = mips64
lxc.rootfs.path = dir:/srv/lxc/gentoo1/rootfs
lxc.init.cmd = /sbin/init
lxc.net.0.type = veth
lxc.net.0.link = br-lan
lxc.net.0.flags = up
lxc.net.0.name = eth0
lxc.cgroup2.memory.max = 2048M
lxc.tty.max = 4
lxc.pty.max = 1024
lxc.console.path = none
EOF

lxc-start -n gentoo1 -d && lxc-ls -f
```

---

## 4. Distribución 2 — Alpine Linux (`3.14.2-mips64`) *(Solo Laboratorio Interno)*

```sh
mkdir -p /srv/lxc/alpine1/rootfs
wget -O /tmp/alpine-3.14.2-mips64.tar.gz \
  https://dl-cdn.alpinelinux.org/alpine/v3.14/releases/mips64/alpine-minirootfs-3.14.2-mips64.tar.gz
tar -xzpf /tmp/alpine-3.14.2-mips64.tar.gz -C /srv/lxc/alpine1/rootfs --numeric-owner
rm -f /tmp/alpine-3.14.2-mips64.tar.gz

echo "nameserver 1.1.1.1" > /srv/lxc/alpine1/rootfs/etc/resolv.conf
cat <<'EOF' > /srv/lxc/alpine1/rootfs/etc/network/interfaces
auto lo
iface lo inet loopback
auto eth0
iface eth0 inet dhcp
EOF

mount -t proc proc /srv/lxc/alpine1/rootfs/proc
chroot /srv/lxc/alpine1/rootfs /sbin/apk update
chroot /srv/lxc/alpine1/rootfs /sbin/apk add openrc alpine-base iproute2
chroot /srv/lxc/alpine1/rootfs /sbin/rc-update add networking boot
umount /srv/lxc/alpine1/rootfs/proc
```
*(O simplemente usa **Containers (LXC) → Provision / Create** en la interfaz web y elige **Alpine 3.14**.)*

---

## 5. Distribución 3 — Debian 10 Buster (`mips` Big-Endian O32)

El kernel del PA-200 (`v5.0+`) ya incluye **`CONFIG_MIPS32_O32=y`** activado. Para construir el rootfs Debian `mips` en un PC Linux (Ubuntu/Debian x86_64):
```bash
sudo apt update && sudo apt install -y debootstrap qemu-user-static binfmt-support
sudo debootstrap --arch=mips --foreign --variant=minbase \
  --include=iproute2,iputils-ping,isc-dhcp-client,ifupdown,netbase,ca-certificates,nano,openssh-server,sysvinit-core \
  buster /tmp/debian-mips-rootfs http://archive.debian.org/debian
sudo cp /usr/bin/qemu-mips-static /tmp/debian-mips-rootfs/usr/bin/
sudo chroot /tmp/debian-mips-rootfs /debootstrap/debootstrap --second-stage
sudo rm -f /tmp/debian-mips-rootfs/usr/bin/qemu-mips-static
sudo tar --numeric-owner -czpf /tmp/debian-buster-mips-rootfs.tar.gz -C /tmp/debian-mips-rootfs .
```
Luego impórtalo en el PA-200 mediante **Containers (LXC) → Provision / Create** (opción **Custom URL/Archivo**, arquitectura `mips`).

---

## 6. Operaciones Diarias, IP Estática, Autostart y Resolución de Problemas

### Comandos Más Usados
```sh
lxc-ls -f                   # Listar contenedores, estado, autostart e IPs
lxc-info -n ct1             # PID, uso de CPU, RAM y red
lxc-attach -n ct1           # Abrir shell root dentro del contenedor
lxc-stop -n ct1             # Apagado ordenado (-k para forzar)
lxc-destroy -n ct1          # Eliminar contenedor permanentemente
```

### Arranque Automático (`/etc/config/lxc-auto`)
```uci
config container
	option name 'ct1'
	option timeout '60'
```
Habilítalo con `/etc/init.d/lxc-auto enable`.

### Aislamiento en Bridge DMZ / Laboratorio
Para aislar un contenedor de `br-lan`, crea un bridge dedicado (ej. `br-dmz`, `10.20.0.1/24`) con zona de firewall `dmz → wan` (`ACCEPT`) y `dmz → lan` (`REJECT`), y cambia en `/srv/lxc/<nombre>/config`:
```ini
lxc.net.0.link = br-dmz
```

### Resolución de Problemas
- **`Exec format error`:** Binario little-endian (`mips64el`) o arquitectura incompatible. Verifica con `file /srv/lxc/<nombre>/rootfs/bin/sh` (`ELF 64-bit MSB`).
- **Contenedor sin IP:** Verifica con `lxc-attach -n <nombre> -- ip addr` que `eth0` esté conectada a `br-lan` y que el DHCP server esté activo.
- **Depurar arranque:** Ejecuta `lxc-start -n <nombre> -F -l DEBUG -o /tmp/lxc-debug.log`.
