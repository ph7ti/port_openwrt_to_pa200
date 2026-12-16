# Executando Containers LXC no Palo Alto PA-200 (OpenWrt, Gentoo, Alpine & Debian)

> **Languages / Idiomas:** [English](../LXC_CONTAINERS.md) | **Português** | [Español](../es/LXC_CONTAINERS.md)
>
> [Voltar ao README](../../README.md) | [Firewall Enterprise v3.x](ENTERPRISE_FIREWALL_V3.md) | [Community Scripts](COMMUNITY_SCRIPTS.md)

Nosso kernel OpenWrt 24.10 para o **Palo Alto PA-200** já vem com suporte completo a containers Linux de fábrica:
- Todos os controladores **cgroup** (`CONFIG_KERNEL_CGROUPS`, `CGROUP_FREEZER`, `CGROUP_DEVICE`, `CPUSETS`, `BLK_CGROUP`)
- Todos os **namespaces** (`CONFIG_KERNEL_NAMESPACES` — PID, NET, UTS, IPC, MNT, USER)
- Rede virtual de containers (`kmod-veth`, `kmod-macvlan`, `kmod-br-netfilter`)
- **4 GB ou 8 GB de RAM DDR3 ECC** e armazenamento em **SSD SATA** (`/srv/lxc`)

---

## 1. Matriz de Compatibilidade MIPS64 Big-Endian (Leia Primeiro!)

O PA-200 usa CPU **Cavium OCTEON II CN6320** rodando **MIPS64 Big-Endian (`mips64`, ABI `n64`)**. O catálogo upstream do LXC (`images.linuxcontainers.org`) **não** publica imagens `mips64` big-endian, e binários little-endian (`mips64el`) **não** executam nativamente em hardware big-endian.

| Distribuição | Arquitetura / ABI | Funciona no Kernel PA-200? | Status de Segurança | Melhor Caso de Uso |
| :--- | :--- | :--- | :--- | :--- |
| **OpenWrt 24.10 Lite** *(Padrão)* | `mips64_octeonplus` (64-bit MSB, `musl`) | **Sim — 100% nativo** | **Ativamente mantido** (OpenWrt 24.10) | **Recomendado (~2,2 MB)** — container servidor enxuto, `vi`/`vim` incluídos, portas `:80/:443` livres |
| **Gentoo Linux** | `mips3_n64` (64-bit MSB, OpenRC) | **Sim — 100% nativo** | **Ativamente mantido** (rolling) | Linux completo de propósito geral com atualizações de segurança atuais |
| **Alpine Linux** | `mips64` (64-bit MSB, `musl`, v3.14) | **Sim — 100% nativo** | **EOL** (descontinuado após 3.14) | Apenas laboratórios internos/offline (~3 MB) |
| **Debian** | `mips` (32-bit MSB O32, Buster) | **Sim — 100% nativo (`CONFIG_MIPS32_O32=y` na v5.0+)** | **EOL** (`archive.debian.org`) | Cargas legadas `apt`/glibc em laboratório interno |

> [!TIP]
> **Pré-instalado a partir da v5.0+:** Todas as ferramentas LXC (`lxc-start`, `lxc-ls`, `lxc-attach`, `lxc-auto`), GNU `tar`/`gzip`/`xz`, `CONFIG_MIPS32_O32=y`, o **Terminal Web HTTPS (`ttyd`)** com **`lxc-attach` automático por container** e o menu dedicado **`Containers (LXC)`** no LuCI (incluindo campos separados de **Gateway** e **DNS**, diretório persistente `/srv/lxc-data/<nome>` → `/data` e a **App Store**) já vêm prontos! Acesse `https://192.168.1.1` → **Containers (LXC) → Provisionar / Criar**.

### Console Web Automático por Container (`ttyd` + `pa200-lxc-console`)
- **Terminal do Host** (**Serviços → Terminal**, `https://192.168.1.1:7681/`): abre `/bin/login` no host PA-200.
- **Console do Container** (**Containers (LXC) → Console**, `https://192.168.1.1:7681/?arg=<container>`): valida o nome do container, inicia-o automaticamente se estiver parado, detecta o shell (`/bin/bash`, `/bin/ash`, `/bin/sh`) e conecta diretamente via `lxc-attach -n <container>`.

Provisionamento rápido via CLI (com Gateway, DNS e diretório persistente `/data` separados):
```sh
pa200-lxc-provision --name ct1 --distro openwrt \
  --ip 192.168.1.210/24 --gw 192.168.1.1 --dns "1.1.1.1,8.8.8.8" \
  --ram 512M --data-dir /srv/lxc-data/ct1 --autostart 1
```

> [!WARNING]
> **Nota de Segurança sobre Distros EOL:** **Alpine 3.14 (`mips64`)** e **Debian 10 Buster (`mips`)** não recebem mais patches de segurança. Mantenha-os apenas em VLANs/laboratórios internos. Para serviços expostos ou produção, use **OpenWrt 24.10 Lite** ou **Gentoo (`mips3_n64-openrc`)**.

---

## 2. Instalação Manual em Imagens Antigas (< v5.0)

Em versões anteriores à v5.0, instale o pacote completo do LXC via `opkg`:
```sh
opkg update && opkg install lxc lxc-common lxc-start lxc-stop lxc-attach lxc-ls lxc-info lxc-destroy lxc-console lxc-create lxc-checkconfig lxc-auto luci-app-lxc tar gzip xz
mkdir -p /srv/lxc
which lxc-start lxc-ls && lxc-checkconfig
```

---

## 3. Distribuição 1 — Gentoo Linux (`mips3_n64-openrc`) *(Mantido Ativamente)*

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

## 4. Distribuição 2 — Alpine Linux (`3.14.2-mips64`) *(Apenas Laboratório Interno)*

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
*(Ou simplesmente use **Containers (LXC) → Provisionar / Criar** na interface web e selecione **Alpine 3.14**.)*

---

## 5. Distribuição 3 — Debian 10 Buster (`mips` Big-Endian O32)

O kernel do PA-200 (`v5.0+`) já traz **`CONFIG_MIPS32_O32=y`** ativado nativamente. Para gerar o rootfs Debian `mips` no seu PC Linux (Ubuntu/Debian x86_64):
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
Depois, importe o `.tar.gz` no PA-200 via **Containers (LXC) → Provisionar / Criar** (opção **Custom URL/Arquivo**, arquitetura `mips`).

---

## 6. Operações do Dia a Dia, IP Estático, Autostart e Troubleshooting

### Comandos Mais Usados
```sh
lxc-ls -f                   # Listar containers, estado, autostart e IPs
lxc-info -n ct1             # PID, uso de CPU, RAM e rede
lxc-attach -n ct1           # Abrir shell root direto no container
lxc-stop -n ct1             # Desligamento gracioso (-k para forçar)
lxc-destroy -n ct1          # Remover container permanentemente
```

### Autostart no Boot (`/etc/config/lxc-auto`)
```uci
config container
	option name 'ct1'
	option timeout '60'
```
Habilite com `/etc/init.d/lxc-auto enable`.

### Isolamento em Bridge DMZ / Lab
Para isolar um container da `br-lan`, crie uma bridge dedicada (ex.: `br-dmz`, `10.20.0.1/24`) com zona de firewall `dmz → wan` (`ACCEPT`) e `dmz → lan` (`REJECT`), e altere em `/srv/lxc/<nome>/config`:
```ini
lxc.net.0.link = br-dmz
```

### Solução de Problemas
- **`Exec format error`:** Binário little-endian (`mips64el`) ou arquitetura incompatível. Verifique com `file /srv/lxc/<nome>/rootfs/bin/sh` (`ELF 64-bit MSB`).
- **Container sem IP:** Verifique com `lxc-attach -n <nome> -- ip addr` se `eth0` está ligada à `br-lan` e se o servidor DHCP está ativo.
- **Depurar inicialização:** Execute `lxc-start -n <nome> -F -l DEBUG -o /tmp/lxc-debug.log`.
