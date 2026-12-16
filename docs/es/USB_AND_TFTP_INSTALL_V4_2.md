# Instalación Sin Abrir el Chasis (TFTP + USB) y Aprovisionamiento USB (Proyecto v4.2)

> **Languages / Idiomas:** [English](../USB_AND_TFTP_INSTALL_V4_2.md) | [Português](../pt/USB_AND_TFTP_INSTALL_V4_2.md) | **Español**
>
> [Volver al README](../../README.md) | [Panel LuCI Nativo v4.2](PA200_LUCI_V4.md) | [Detalles Técnicos](../TECHNICAL_DETAILS.md)

El **Proyecto v4.2** añade soporte completo para **instalación sin abrir el chasis y aprovisionamiento de firmware por USB** en el Palo Alto Networks PA-200 — permitiendo reemplazar el PAN-OS original (con respaldo completo opcional del SSD al pendrive) o actualizar equipos OpenWrt existentes **sin abrir jamás la carcasa**.

---

## ¿Por qué TFTP + USB? (Realidad del Hardware)
- El bootloader original de PanOS (`U-Boot 4.1.6.0-7`) **no** incluye controlador de almacenamiento USB, por lo que no puede arrancar directamente desde una memoria USB.
- Sin embargo, el U-Boot original **sí** soporta `tftpboot` por el puerto Ethernet **MGMT (`octmgmt0`)** y `bootoctlinux` para lanzar un kernel Linux ELF directamente en RAM.
- Una vez que nuestra imagen ligera **`openwrt-octeon-generic-paloalto_pa200-tftp-installer.elf` (~16 MiB)** arranca en RAM (~3 segundos por TFTP, muy por debajo del límite clásico de 32 MiB de TFTP), el kernel Linux habilita tanto el **almacenamiento USB 2.0** como el **SSD SATA interno (`/dev/sda`)**, permitiendo respaldar PAN-OS e instalar OpenWrt limpiamente desde un USB o servidor HTTP.

---

## Escenario 1 — Instalación Limpia en un PA-200 con PAN-OS Original (Sin Desarmar)

### Paso 1: Preparar una Memoria USB en tu PC
```bash
# Formatea y prepara el USB con /pa200-install/ y /pa200-update/ (+ SHA256SUMS),
# descargando automáticamente la última release desde GitHub:
sudo ./scripts/prepare_pa200_usb.sh /dev/sdX --format

# O escribir directamente en un USB FAT32/exFAT/ext4 ya montado (sin sudo):
./scripts/prepare_pa200_usb.sh --dir /media/$USER/MYUSB
```

### Paso 2: Iniciar un Servidor TFTP en tu PC (IP `192.168.1.100`)
Coloca `openwrt-octeon-generic-paloalto_pa200-tftp-installer.elf` en la raíz TFTP (por ejemplo con `dnsmasq`, `tftpd-hpa` o `atftpd`):
```bash
sudo dnsmasq --no-daemon --port=0 --enable-tftp --tftp-root=./release
```

### Paso 3: Arrancar el Instalador TFTP desde U-Boot (Consola Serial `9600 8-N-1`)
Conecta un cable serial (`9600 8-N-1`) y un cable Ethernet desde tu PC al puerto **`MGMT`** del PA-200, inserta el USB preparado en el puerto USB frontal/trasero, enciende el equipo, interrumpe U-Boot y ejecuta:
```text
setenv ipaddr 192.168.1.1
setenv serverip 192.168.1.100
tftpboot 0x20000000 openwrt-octeon-generic-paloalto_pa200-tftp-installer.elf
bootoctlinux 0x20000000 numcores=2 mem=0
```

### Paso 4: Respaldar PAN-OS Original e Instalar OpenWrt en `/dev/sda`
Cuando cargue la consola del instalador en RAM (serial o `ssh root@192.168.1.1`):
```sh
# Recomendado: respalda el SSD PAN-OS original en /pa200-backup/ del USB y luego instala OpenWrt:
pa200-install-from-usb --ram auto --backup-panos

# O instalar directamente sin respaldo:
pa200-install-from-usb --ram auto --no-backup

# O instalar por HTTP desde tu PC sin memoria USB (ej. `python3 -m http.server 8000` en ./release):
pa200-install-from-usb --url http://192.168.1.100:8000 --ram auto
```
Cuando aparezca `SUCCESS!`, ejecuta `reboot` — tu PA-200 arrancará automáticamente en OpenWrt.

### Volver a PAN-OS Original Sin Abrir el Chasis
Arranca `pa200-tftp-installer.elf` por TFTP, conecta el USB con `/pa200-backup/panos-sda-*.img.gz` y ejecuta:
```sh
pa200-install-from-usb --restore-panos /pa200-backup/panos-sda-YYYYMMDD-HHMMSS.img.gz
```

---

## Escenario 2 — Actualizaciones Offline y Zero-Touch por USB (PA-200 con OpenWrt v4.2+)

### Opción A — Interfaz Web Asistida (`PA-200 Appliance → USB Provisioner`)
1. Prepara un USB con `sudo make usb-prep DEV=/dev/sdX` (coloca `*-ext4-sysupgrade.tar.gz` + `SHA256SUMS` en `/pa200-update/`).
2. Conecta el USB al PA-200 encendido y abre **`https://192.168.1.1`** → **PA-200 Appliance → USB Provisioner**.
3. Pulsa **Scan USB Drives**, **Verify SHA256** y elige **Upgrade (Keep Config)**, **Clean Flash (Reset)** o **Backup Config to USB**.

### Opción B — Auto-Flash Zero-Touch por USB (Sin PC, Sin Navegador, Sin Serial)
1. Prepara el USB con el disparador explícito `--auto-flash`:
   ```bash
   sudo make usb-prep DEV=/dev/sdX AUTO=1
   # (O añade `--clean-reset` para restablecer la configuración de OpenWrt durante el auto-flash)
   ```
2. Conecta el USB al PA-200 en funcionamiento. El daemon hotplug (`90-pa200-usb-provision`) exige **3 controles obligatorios de seguridad**:
   - UCI `pa200_usb.main.auto_flash == '1'`
   - Archivo disparador `/pa200-update/AUTO_FLASH_YES` presente
   - Verificación válida de **`SHA256SUMS`** para el archivo `sysupgrade` del PA-200
3. Indicadores LED CPLD del panel frontal:
   - **`STATUS` parpadeando en ámbar:** Validado y flasheando (`AUTO_FLASH_YES` se renombra automáticamente a `AUTO_FLASH_DONE_<timestamp>` antes de reiniciar para evitar bucles).
   - **`ALARM` parpadeando en rojo:** Error de checksum o archivo inválido (detalles guardados en `/pa200-update/flash-error.log`).

---

## Compilar el Instalador TFTP Ligero desde el Código Fuente
```bash
make build           # Compilación completa de OpenWrt
make tftp-installer  # Genera openwrt-octeon-generic-paloalto_pa200-tftp-installer.elf (~16 MiB)
make release         # Reúne los binarios + SHA256SUMS en ./release/
```
