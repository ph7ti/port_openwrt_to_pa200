# Guía Paso a Paso de Uso (Español)

> **Idiomas:** [English](../en/GUIDE.md) | [Português](../pt/GUIA.md) | **Español** | [Volver al README](../../README.md)

Esta guía explica paso a paso cómo instalar **OpenWrt 24.10** en un firewall **Palo Alto Networks PA-200** — desde la apertura del chasis metálico hasta el acceso a la interfaz web LuCI.

---

## Antes de Comenzar

### Qué Necesitas
- Un firewall **Palo Alto Networks PA-200** (probado en placa `MERLIN` rev `1.0`, SoC `CN6320`, `U-Boot 4.1.6.0-7`).
- Un **SSD SATA 2,5" de repuesto** (16 GB o mayor — muy recomendado para conservar intacto el SSD original con PAN-OS como respaldo instantáneo).
- Una **PC con Linux** (nativo o máquina virtual con passthrough USB) **o una PC con Windows** (usando `scripts/provision_pa200_windows.ps1` — modo USB+TFTP 100% nativo sin Linux, o grabación de SSD vía WSL2) y un **adaptador SATA a USB** (o puerto SATA interno disponible).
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

## Paso 3 — Clonar el Repositorio (¡Sin Descarga Manual!)

Clona este repositorio en tu PC Linux o Windows:
```bash
git clone https://github.com/ph7ti/port_openwrt_to_pa200.git
cd port_openwrt_to_pa200
```

### Opción A — Descarga Automática con los Scripts de Aprovisionamiento (Recomendado)
**¡NO es necesario descargar manualmente ninguna imagen desde GitHub Releases!**
- En **Linux**, al ejecutar `sudo ./scripts/flash_pa200_ssd.sh /dev/sdX` (o `./scripts/prepare_pa200_usb.sh`), el script **descarga automáticamente** la última release (`openwrt-octeon-generic-paloalto_pa200-ext4-sysupgrade.tar.gz` + `SHA256SUMS`) en `./release/` y verifica el SHA-256 antes de grabar.
- En **Windows**, al ejecutar `.\scripts\provision_pa200_windows.ps1`, el script **descarga y verifica automáticamente** la última release en `.\release\` y prepara un **USB de aprovisionamiento** (100% nativo en Windows, sin WSL) o graba el **SSD SATA mediante WSL2**:
  ```powershell
  # Windows (Nativo — prepara el USB E:\ para instalación TFTP+USB sin abrir el chasis o upgrade USB):
  .\scripts\provision_pa200_windows.ps1 -DriveLetter E -Format

  # Windows (WSL2 + Administrador — graba el SSD SATA directamente):
  .\scripts\provision_pa200_windows.ps1 -Mode ssd -DiskNumber 2 -Ram 4
  ```
  *(Puedes indicar una versión específica con `--version v5.4.0` en Linux o `-Version v5.4.0` en Windows, o trabajar sin conexión con `--no-download` / `-NoDownload`.)*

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
3. Ejecuta el script de grabación (sustituye `/dev/sdb` por tu SSD de destino — **descargará y verificará el SHA-256 automáticamente** desde GitHub Releases si `./release/` está vacía):
   ```bash
   sudo ./scripts/flash_pa200_ssd.sh /dev/sdb
   ```
   *(En Windows con WSL2, ejecuta PowerShell como Administrador: `.\scripts\provision_pa200_windows.ps1 -Mode ssd -DiskNumber <N> -Ram 4`.)*
4. Cuando el script pregunte **cuánta memoria RAM tiene instalada tu PA-200**:
   - Pulsa **`Enter`** (o escribe `1`) para **4 GB** *(valor por defecto — PA-200 estándar de fábrica)*.
   - Escribe **`2`** para **8 GB** *(si ampliaste con un segundo módulo DDR3 de 4 GB)*.
   - Escribe **`3`** para **Autodetección** *(usa toda la RAM reportada por U-Boot)*.
   - *(También puedes pasar `--ram 4`, `--ram 8` o `--ram auto` por línea de comandos.)*
   El script parchea automáticamente el parámetro `mem=` dentro de `/boot/vmlinux.oct2-mp` en el SSD, de modo que **una sola imagen precompilada funciona con total seguridad en equipos de 4 GB y 8 GB.**
5. Revisa el resumen del disco mostrado por el script y escribe **`YES-PA200`** para confirmar.

**Qué crea el script en el SSD:**
- **Partición 1 (`512 MiB`, `ext3` clásico sin *extents* de ext4):** contiene `/boot/vmlinux.oct2-mp` (la ruta exacta que U-Boot 4.1.6 carga automáticamente desde `ide 2:1`).
- **Partición 2 (todo el espacio restante, `ext4`):** sistema de archivos raíz (`/`) completo y escribible de OpenWrt, expandido automáticamente con `resize2fs`.

6. Cuando aparezca `SUCCESS!`, desconecta el SSD de forma segura de tu PC.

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
2. Abre **`https://192.168.1.1`** en el navegador para acceder a la interfaz web **LuCI** (acepta el certificado autofirmado en la primera visita; usuario `root`, sin contraseña inicial — configura una inmediatamente).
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

## LEDs Frontales, Control Doble de Ventiladores y Funciones v5.4.0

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
- **Suite Completa v5.4.0 Preinstalada:** Accede a LuCI por **HTTPS (`https://192.168.1.1`)** con tema **MaterialDark** y centro de control **Appliance PA-200** ([Panel LuCI Nativo](PA200_LUCI_V4.md)): **Operation Profiles** (`Home` / `Homelab` / `Corporate SMB` / `Corporate Edge`), **Tailscale VPN** visual, **Actualización Online (OTA)**, **Aprovisionamiento USB e Instalación Sin Abrir el Chasis** ([Guía TFTP + USB](USB_AND_TFTP_INSTALL_V4_2.md)), **Firewall Enterprise y NGFW/SOC** ([Guía Firewall](ENTERPRISE_FIREWALL_V3.md)), **Contenedores LXC y App Store** ([Guía LXC](LXC_CONTAINERS.md) · [Community Scripts](COMMUNITY_SCRIPTS.md)) y **7 Escenarios Listos de Configuración Inicial** ([Escenarios Iniciales](INITIAL_CONFIG_SCENARIOS.md)).

---

## Volver al PAN-OS Original

Dado que la Flash NOR de U-Boot **nunca fue modificada**:
1. Apaga el PA-200.
2. Vuelve a instalar el SSD Virtium original con PAN-OS (o restaura `~/pa200_original_panos.img.gz` en un SSD de 16 GB con `gunzip -c ~/pa200_original_panos.img.gz | sudo dd of=/dev/sdX bs=4M status=progress`).
3. Enciende el equipo — PAN-OS arrancará normalmente como de fábrica.
