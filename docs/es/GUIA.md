# Guía Paso a Paso de Uso (Español)

> **Idiomas:** [English](../en/GUIDE.md) | [Português](../pt/GUIA.md) | **Español** | [Volver al README](../../README.md)

Esta guía explica paso a paso cómo instalar **OpenWrt 24.10** en un firewall **Palo Alto Networks PA-200** — desde la apertura del chasis metálico hasta el acceso a la interfaz web LuCI.

---

## Antes de Comenzar

### Qué Necesitas
- Un firewall **Palo Alto Networks PA-200** (probado en placa `MERLIN` rev `1.0`, SoC `CN6320`, `U-Boot 4.1.6.0-7`).
- Un **SSD SATA 2,5" de repuesto** (16 GB o mayor — muy recomendado para conservar intacto el SSD original con PAN-OS como respaldo instantáneo).
- Una **PC con Linux** (nativo o máquina virtual con passthrough USB) y un **adaptador SATA a USB** (o puerto SATA interno disponible).
- Un **destornillador Phillips** (para abrir la carcasa y retirar el soporte del SSD).
- *(Recomendado)* Un **cable consola RJ-45 tipo Cisco + adaptador USB-Serial** para observar el registro de arranque (`9600 8-N-1`, sin control de flujo).
- *(Opcional)* Un segundo módulo **DDR3 UDIMM de 4 GB** compatible (el PA-200 tiene **2 ranuras DDR3 de tamaño estándar** y soporta hasta **8 GB de RAM**).

### Advertencias de Seguridad
- **Cero riesgo de brick en U-Boot:** este método **nunca** escribe en la memoria Flash NOR interna de 8 MiB de U-Boot.
- **Verifica cuidadosamente `/dev/sdX`:** grabar en el disco equivocado borrará todos sus datos. Comprueba siempre con `lsblk` antes de ejecutar el script.
- **Apaga y desconecta siempre la corriente** del PA-200 antes de abrir el chasis o manipular el SSD y la memoria RAM.

---

## Paso 1 — Abrir el Chasis del PA-200

1. Desconecta el adaptador de corriente y todos los cables Ethernet y de consola del PA-200.
2. Retira los tornillos que sujetan la tapa metálica superior (laterales/parte trasera) y desliza o levanta la cubierta.
3. Localiza el **SSD SATA 2,5"** (habitualmente un Virtium StorFly de 16 GB) fijado en su soporte interno, conectado mediante el cable de datos SATA rojo y el cable de alimentación de 4 pines.
4. Desconecta con cuidado los cables SATA de datos y alimentación, y desatornilla el SSD del soporte.
5. *(Opcional — Ampliación de RAM)* Observa las **dos ranuras azules DDR3 DIMM** junto al disipador de la CPU (`J9`/`J10`). Si dispones de un segundo módulo DDR3 de 4 GB compatible (por ejemplo, de otro PA-200 fuera de servicio), puedes instalarlo ahora en la ranura libre para obtener **8 GB de RAM totales**.

---

## Paso 2 — Respaldar el SSD Original (Muy Recomendado)

Incluso si utilizas un segundo SSD para OpenWrt, es recomendable crear una imagen completa del SSD original:

1. Conecta el SSD **original** a tu PC Linux mediante el adaptador SATA-USB.
2. Identifica el dispositivo (sustituye `/dev/sdX` por la letra real):
   ```bash
   lsblk -o NAME,SIZE,MODEL,LABEL
   ```
3. Crea una copia de seguridad comprimida completa:
   ```bash
   sudo dd if=/dev/sdX bs=4M status=progress | gzip -1 > ~/pa200_original_panos.img.gz
   ```
4. Desconecta el SSD original de forma segura y guárdalo en un lugar seguro.

---

## Paso 3 — Obtener o Compilar las Imágenes de OpenWrt

Clona este repositorio en tu PC Linux:
```bash
git clone https://github.com/ph7ti/port_openwrt_to_pa200.git
cd port_openwrt_to_pa200
```

### Opción A — Descargar Binarios Precompilados (Más Rápido)
1. Ve a la página de [GitHub Releases](https://github.com/ph7ti/port_openwrt_to_pa200/releases).
2. Descarga en la carpeta `./release/`:
   - `openwrt-octeon-generic-paloalto_pa200-vmlinux.elf`
   - `openwrt-octeon-generic-paloalto_pa200-rootfs.tar.gz`
   - *(Opcional)* `openwrt-octeon-generic-paloalto_pa200-initramfs-kernel.bin`
   - `SHA256SUMS`
3. Verifica las sumas de comprobación:
   ```bash
   (cd release && sha256sum -c --ignore-missing SHA256SUMS)
   ```

### Opción B — Compilar desde el Código Fuente (para Personalizar Paquetes o Kernel)
Asegúrate de contar con al menos **20 GB libres** en un sistema de archivos Linux (`ext4` — **no** compiles sobre NTFS/FAT):
```bash
# Instalar dependencias de compilación (Debian / Ubuntu 22.04 / 24.04)
sudo apt update && sudo apt install -y \
  build-essential flex bison g++ gawk gettext git libncurses-dev \
  libssl-dev python3-setuptools rsync swig unzip zlib1g-dev file wget

# Compilar la imagen estándar del PA-200 (incluye LuCI + herramientas de diagnóstico)
make build

# O abrir menuconfig para personalizar paquetes antes de compilar:
make menuconfig
```
Los archivos compilados y `SHA256SUMS` se guardarán automáticamente en `./release/`.

---

## Paso 4 — Grabar el SSD SATA de Destino

1. Conecta el **SSD SATA de destino** (el de repuesto) a tu PC Linux.
2. Verifica cuidadosamente el nombre del dispositivo (por ejemplo `/dev/sdb`):
   ```bash
   lsblk -o NAME,SIZE,FSTYPE,LABEL,MODEL,MOUNTPOINTS
   ```
3. Ejecuta el script de grabación (sustituye `/dev/sdb` por tu SSD de destino):
   ```bash
   sudo ./scripts/flash_pa200_ssd.sh /dev/sdb
   ```
4. Cuando el script pregunte **cuánta memoria RAM tiene instalada tu PA-200**:
   - Pulsa **`Enter`** (o escribe `1`) para **4 GB** *(valor por defecto — PA-200 estándar de fábrica)*.
   - Escribe **`2`** para **8 GB** *(si ampliaste con un segundo módulo DDR3 de 4 GB)*.
   - Escribe **`3`** para **Autodetección** *(usa toda la RAM reportada por U-Boot)*.
   - *(También puedes pasar `--ram 4`, `--ram 8` o `--ram auto` por línea de comandos.)*
   El script parchea automáticamente el parámetro `mem=` dentro de `/boot/vmlinux.oct2-mp` en el SSD, de modo que **una sola imagen precompilada funciona con total seguridad en equipos de 4 GB y 8 GB.**
5. Revisa el resumen del disco mostrado por el script y escribe **`YES-PA200`** para confirmar.

**Qué crea el script en el SSD:**
- **Partición 1 (`128 MiB`, `ext3` clásico sin *extents* de ext4):** contiene `/boot/vmlinux.oct2-mp` (la ruta exacta que U-Boot 4.1.6 carga automáticamente desde `ide 2:1`).
- **Partición 2 (todo el espacio restante, `ext4`):** sistema de archivos raíz (`/`) completo y escribible de OpenWrt.

5. Cuando aparezca `SUCCESS!`, desconecta el SSD de forma segura de tu PC.

---

## Paso 5 — Reensamblar y Encender el PA-200

1. Atornilla el SSD con OpenWrt en el soporte interno del PA-200 y vuelve a conectar los cables SATA de datos y alimentación.
2. Cierra la tapa metálica y coloca de nuevo los tornillos.
3. *(Recomendado en el primer arranque)* Conecta el cable de consola al puerto RJ-45 **Console** y abre tu terminal a **`9600` baudios, `8-N-1`, sin control de flujo**:
   ```bash
   picocom -b 9600 /dev/ttyUSB0
   # o: minicom -D /dev/ttyUSB0 -b 9600
   ```
4. Conecta el cable de alimentación.
5. Observa el arranque:
   - U-Boot mostrará `** Bad partition - ide 2:6 **` — **esto es completamente normal y esperado**: activa el respaldo automático hacia la partición 1 (`ide 2:1`) y carga `/boot/vmlinux.oct2-mp` tras la cuenta atrás de 5 segundos.
   - Espera unos 25–30 segundos a que OpenWrt 24.10 finalice el inicio.
   - Pulsa **`Enter`** en la consola serial para entrar al shell `root@OpenWrt:~#`.

---

## Paso 6 — Conectar por Red, LuCI y SSH

Asignación predeterminada de puertos en OpenWrt (mirando el panel frontal):

| Puerto Físico | Interfaz Linux | PHY / Velocidad | Rol Predeterminado |
| :--- | :--- | :--- | :--- |
| **MGMT** (RJ-45 individual junto al USB) | `mgmt0` | Broadcom BCM5241 (10/100) | **LAN** (`br-lan`, `192.168.1.1`) |
| **Puerto 1** (el más a la izquierda del bloque de 4) | `lan0` | Marvell 88E1240 (10/100/1000) | **WAN** (cliente DHCP) |
| **Puerto 2** | `lan1` | Marvell 88E1240 (10/100/1000) | **LAN** (`br-lan`, `192.168.1.1`) |
| **Puerto 3** | `lan2` | Marvell 88E1240 (10/100/1000) | **LAN** (`br-lan`, `192.168.1.1`) |
| **Puerto 4** | `lan3` | Marvell 88E1240 (10/100/1000) | **LAN** (`br-lan`, `192.168.1.1`) |

1. Conecta un cable Ethernet desde tu PC a **`MGMT`**, **`lan1`**, **`lan2`** o **`lan3`**. Tu PC recibirá automáticamente una dirección IP en `192.168.1.0/24` por DHCP.
2. Abre **`http://192.168.1.1`** en el navegador para acceder a la interfaz web **LuCI** (usuario `root`, sin contraseña inicial — configura una inmediatamente).
3. O conéctate por SSH:
   ```bash
   ssh root@192.168.1.1
   ```
4. Establece una contraseña de `root` y verifica el sistema:
   ```sh
   passwd
   cat /sys/devices/system/cpu/online  # Debe mostrar: 0-1 (ambos núcleos activos)
   free -m                             # Confirma toda la RAM (4 GB u 8 GB)
   df -h                               # Confirma el rootfs ext4 (~14,4 GB en SSD de 16 GB)
   ip a                                # Confirma mgmt0 + lan0..lan3 con sus MAC de fábrica
   hwclock -r                          # Confirma el RTC X1226 (cambia la pila CR1220 si se reinicia)
   cat /sys/bus/i2c/devices/0-002c/fan2_input   # RPM actual del ventilador (~2720 en reposo)
   ls /sys/class/leds/                 # Los 11 LEDs del panel frontal (CPLD)
   ```

---

## LEDs Frontales, Control Doble de Ventiladores y Expansiones (v2.0)

- **LEDs Automáticos:** `STATUS` se ilumina en **ámbar/naranja** durante el arranque y cambia a **verde fijo** cuando OpenWrt está listo; `FAN` y `TEMP` permanecen **verdes** en operación normal (cambiando a rojo/ámbar y activando `ALARM` rojo ante fallo del ventilador o sobrecalentamiento). Los 11 LEDs (`/sys/class/leds/pa200:*`) también son configurables en LuCI en **System → LED Configuration**.
- **Control Automático de Dos Ventiladores (`pa200-fancontrol`):**
  - **Ventilador Principal (`FAN2`):** Supervisa las temperaturas de la CPU y los módulos DDR3 y regula suavemente entre **~2.720 RPM** (silencioso en reposo) y **4.115 RPM** (carga máxima), con histéresis de 2 °C y *fail-safe* al 100%.
  - **2º Conector de Ventilador (`FAN1`, junto al slot DDR3 `J10`):** Desbloqueado automáticamente mediante modo DC (`pwm1_mode = 0`, ~4.100–4.300 RPM). Modos disponibles: `auto` (se enciende con ≥ 55 °C), `always` (siempre activo) u `off`:
  ```sh
  uci set pa200_fan.main.mode='auto'        # FAN2 principal: auto | quiet | full
  uci set pa200_fan.main.fan1_mode='auto'   # FAN1 auxiliar: auto | always | off
  uci set pa200_fan.main.fan1_on_temp='55'  # Umbral (°C) de FAN1 en modo auto
  uci commit pa200_fan
  /etc/init.d/pa200-fancontrol restart
  ```
- **Wi-Fi Interno vía Mini-PCIe (`358 RB` / `J5-1`, PCIe Port 0):** ¡La ranura Mini-PCIe interna (half-height) está activa en el Puerto PCIe 0! La imagen v2.0 incluye controladores y firmware para **Intel (`iwlwifi` + `iwl6000g2a` para Centrino 6205)**, **Atheros/Qualcomm (`ath9k`, `ath10k` + `qca988x`)** y **MediaTek (`mt76x2`)**, junto con `wpad-basic-mbedtls` e `iw`. Conecta antenas externas **U.FL (MHF1) → RP-SMA** antes de habilitar el radio en LuCI (**Network → Wireless**). *(Nota: Intel 6205 soporta AP en 2.4 GHz y Cliente en 2.4/5 GHz; para AP Dual-Band 5 GHz completo usa tarjetas Atheros/MediaTek. Los SSD mSATA no son compatibles porque la ranura utiliza líneas PCIe.)*
- **Suite v3.1 — PA-200 Enterprise Firewall & NGFW/SOC ([Guía Completa](../ENTERPRISE_FIREWALL_V3.md)):** Accede a LuCI por **HTTPS (`https://192.168.1.1`)** (con tema **Material** opcional), ejecuta **`pa200-status`** por SSH/consola para telemetría en vivo de hardware/ECC/ventiladores/NGFW y usa **Snort 3** (IDS/IPS + `kmod-nft-queue`), **CrowdSec + Firewall Bouncer** (+ LuCI), **Netifyd** (DPI / App-ID L7), **addrwatch + arp-scan**, **Unbound** DNSSEC/DoT (+ LuCI), **PBR** (+ LuCI), **ACME** Let's Encrypt (+ LuCI), **HAProxy 3.0**, **Keepalived** HA VRRP (+ LuCI), **rsyslog** (SIEM), **softflowd** (NetFlow), **SNMPv3** (+ LuCI), **vnStat2** y **Watchcat** (+ LuCI), **banIP**, **Adblock + DoH**, **MWAN3**, **FRR** (BGP/OSPF), **WireGuard / OpenVPN / strongSwan IPsec (+ LuCI) / listo para Tailscale**, **SQM/CAKE**, **nlbwmon**, **LuCI Statistics** (`lm-sensors`), contenedores **LXC** ([Tutorial LXC: Gentoo, Alpine, Debian y OpenWrt](../LXC_CONTAINERS.md)) y USB completo.

---

## Volver al PAN-OS Original

Dado que la Flash NOR de U-Boot **nunca fue modificada**:
1. Apaga el PA-200.
2. Vuelve a instalar el SSD Virtium original con PAN-OS (o restaura `~/pa200_original_panos.img.gz` en un SSD de 16 GB con `gunzip -c ~/pa200_original_panos.img.gz | sudo dd of=/dev/sdX bs=4M status=progress`).
3. Enciende el equipo — PAN-OS arrancará normalmente como de fábrica.
