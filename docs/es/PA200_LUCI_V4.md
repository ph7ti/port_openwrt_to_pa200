# Panel LuCI Nativo PA-200, Tema Oscuro y Balanceador de Carga (Proyecto v4.0 / v4.1)

> **Languages / Idiomas:** [English](../PA200_LUCI_V4.md) | [Português](../pt/PA200_LUCI_V4.md) | **Español**
>
> [Volver al README](../../README.md) | [Firewall Enterprise y NGFW v3.1](ENTERPRISE_FIREWALL_V3.md) | [Detalles Técnicos](../TECHNICAL_DETAILS.md)

El **Proyecto v4.0 / v4.1** incorpora **`luci-app-pa200`** (aplicación web LuCI nativa para OpenWrt 24.10 con backend `rpcd` en `ucode` y vistas JS), **`luci-theme-material-dark`** (modo oscuro del tema Material seleccionable en **Sistema → Sistema → Idioma y Estilo → Diseño**), soporte multilingüe preinstalado (**English, Português BR/PT, Español, 日本語, 简体中文**) y una imagen live-boot `initramfs` comprimida en XZ.

---

## Funcionalidades de `luci-app-pa200`

Ubicado en el menú de LuCI bajo **Appliance PA-200**, ofrece vistas con actualización automática:

### 1. Panel General (`Appliance PA-200 → Panel General`)
- **Panel Frontal Interactivo:** Visualización en vivo del chasis del PA-200 (LEDs CPLD `PWR`, `STAT`, `ALM`, `HA`, `TEMP`, `FAN`) y los 5 puertos RJ-45 (`MGMT`, `LAN0/WAN`, `LAN1`, `LAN2`, `LAN3`) con velocidad de enlace en tiempo real (`100M` / `1000M` / `DOWN`).
- **Sistema, CPU %, SMP y Memoria ECC (EDAC):** Estado dual-core `CN6320`, consumo porcentual de CPU (`C0`/`C1`), versión del kernel, uptime, carga del sistema, uso de RAM ECC y contadores de hardware `EDAC` (`CE` / `UE`).
- **Resumen Térmico y Doble Ventilador:** Temperatura de CPU (`W83792G temp1`), temperaturas de módulos DDR3 (`jc42`), RPM y modo de `FAN2` (PWM principal) y estado/RPM de `FAN1` (conector DC auxiliar).
- **Rieles de Voltaje W83792G:** Lectura en vivo de `Vcore`, `DDR3 VDDQ`, `+3.0V`, `AVCC`, `+3.3V`, `+2.5V`, `+5.0V` y `+5.0V Standby`.
- **Matriz Unificada de Servicios Enterprise y NGFW/SOC:** Estado en tiempo real (`RUNNING` / `Standby`), inicio automático, botones de **Iniciar / Detener / Reiniciar** en 1 clic y enlaces directos a la configuración de cada servicio.

### 2. Térmica y Ventiladores (`Appliance PA-200 → Térmica y Ventiladores`)
- Editor UCI nativo para `/etc/config/pa200_fan` junto con telemetría de sensores cada 5 segundos.
- Configura el perfil de **FAN2 (`Q10`)** (`auto`, `quiet`, `full`), PWM mínimo (`16–240`), intervalo de lectura, histéresis, offset DDR3 y los 5 umbrales de la curva térmica (`temp_low` .. `temp_crit`).
- Configura el modo DC auxiliar de **FAN1 (`Q23`)** (`auto`, `always`, `off`) y su temperatura de activación (`fan1_on_temp`).

### 3. NGFW y SOC en Vivo (`Appliance PA-200 → NGFW y SOC en Vivo`)
- **Netifyd L7 DPI:** Flujos activos, % de CPU, RSS de memoria, caché DNS, contadores por interfaz (`br-lan`, `lan0`) y dispositivos L2 desde `/var/run/netifyd/status.json`.
- **Snort 3 IDS / IPS:** Modo configurado (`ids`/`ips`), DAQ (`afpacket`/`nfq`/`pcap`), `HOME_NET`, colas NFQ, control Iniciar/Detener y alertas recientes.
- **CrowdSec Behavioral IPS:** Estado de LAPI y Firewall Bouncer, tabla de decisiones activas, bouncers y colecciones del Hub.
- **addrwatch y Descubrimiento LAN:** Control del daemon `addrwatch`, tabla ARP IPv4 y **`arp-scan`** activo en 1 clic sobre `br-lan` o `lan0` con fabricante MAC.
- **FRR y strongSwan:** Resumen de rutas `vtysh` y estado de túneles IKEv2 mediante `swanctl --list-sas`.

### 4. Balanceador de Carga (`Appliance PA-200 → Balanceador de Carga`)
- **Balanceo Multi-WAN (`mwan3`):** Estado en vivo de WAN1/WAN2, latencia y pérdida de paquetes, cambio en 1 clic entre **Balanceado (Activo-Activo)** y **Failover**, y asistente para convertir un puerto libre (`lan1`–`lan3` o USB Ethernet) en **WAN Secundaria (`wanb`)** y revertirlo a `br-lan`.
- **HAProxy 3.0 Balanceador L4/L7:** Configuración UCI nativa (`/etc/config/pa200_lb`) para Servicios Virtuales / pools de backend (`http` L7 o `tcp` L4, `roundrobin`/`leastconn`/`source`/`uri`, health checks, `X-Forwarded-For`, sticky cookies), validación `haproxy -c` antes de aplicar `/etc/haproxy.cfg` y telemetría vía `/var/run/haproxy.sock` + `/stats`.

### 5. Aprovisionamiento USB (`Appliance PA-200 → Aprovisionamiento USB`)
- Escaneo de unidades USB removibles (`/dev/sd[b-z]*`, manteniendo protegido `/dev/sda`), verificación SHA-256, **Upgrade (Conservar Config)** / **Clean Flash (Reset)** / **Backup Config a USB** en 1 clic, política `AUTO_FLASH_YES` (`/etc/config/pa200_usb`) y guía rápida de instalación TFTP+USB sin abrir el chasis. Ver [USB_AND_TFTP_INSTALL_V4_2.md](USB_AND_TFTP_INSTALL_V4_2.md).

### 6. Panel Frontal y CPLD (`Appliance PA-200 → Panel Frontal y CPLD`)
- Control en vivo (ON/OFF y triggers Linux: `none`, `timer`, `heartbeat`, `default-on`, `netdev`, `phy0rx`, etc.) de los 11 LEDs del CPLD Lattice `LCMXO640C` en `/sys/class/leds/pa200:*`.
- Botones **Identificar Chasis (6s)** (parpadea `pa200:amber:ha`) y **Restaurar LEDs de Salud**.
- Volcado de solo lectura de los registros de hardware del CPLD (`/sys/kernel/pa200_cpld/regs`).

---

## Arquitectura y Código Fuente

- **Ruta del paquete:** [`openwrt-pa200/files/package/pa200/luci-app-pa200/`](../../openwrt-pa200/files/package/pa200/luci-app-pa200/)
- **Backend RPC (`rpcd-mod-ucode`):** [`luci.pa200`](../../openwrt-pa200/files/package/pa200/luci-app-pa200/root/usr/share/rpcd/ucode/luci.pa200) exponiendo `getHardwareStatus`, `getServicesStatus`, `setServiceAction`, `setLed`, `identifyAppliance`, `getNgfwTelemetry`, `getLoadBalancerStatus`, `setMwanPolicy`, `configureWan2`, `applyHaproxyConfig` y `runArpScan` vía `ubus`.
- **ACL y Menú:** [`luci-app-pa200.json` (ACL)](../../openwrt-pa200/files/package/pa200/luci-app-pa200/root/usr/share/rpcd/acl.d/luci-app-pa200.json) y [`luci-app-pa200.json` (Menú)](../../openwrt-pa200/files/package/pa200/luci-app-pa200/root/usr/share/luci/menu.d/luci-app-pa200.json).
- **Vistas Frontend:** `overview.js`, `cooling.js`, `ngfw.js`, `lb.js`, `leds.js` y `pa200.css`.

---

## Pruebas y Verificación en Hardware Real

Puedes probar el backend RPC `ubus` directamente por SSH en el PA-200:
```sh
ubus -v list luci.pa200
ubus call luci.pa200 getHardwareStatus
ubus call luci.pa200 getServicesStatus
ubus call luci.pa200 getNgfwTelemetry
```
Y acceder al panel web completo en **`https://192.168.1.1`** → **Appliance PA-200**.
