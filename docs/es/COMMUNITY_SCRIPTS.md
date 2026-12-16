# PA-200 Community Scripts / Tienda de Apps LXC (`v5.2.0`)

> **Languages / Idiomas:** [English](../COMMUNITY_SCRIPTS.md) | [Português](../pt/COMMUNITY_SCRIPTS.md) | **Español**
>
> [Volver al README](../../README.md) | [Guía de Contenedores LXC](LXC_CONTAINERS.md) | [Repositorio Independiente (`ph7ti/octeon-openwrt-scripts`)](https://github.com/ph7ti/octeon-openwrt-scripts)

Inspirado en [Proxmox VE Community Scripts](https://community-scripts.org/), **PA-200 Community Scripts** permite desplegar servicios autoalojados aislados y listos para usar dentro de **contenedores LXC MIPS64 Big-Endian (`mips64_octeonplus`)** en 1 clic — desde la interfaz web LuCI (**Containers (LXC) → App Store / Scripts**) o por CLI (`pa200-app-deploy`).

> **Requiere Conexión a Internet:** Desde la **`v5.2.0`**, el catálogo y las recetas viven en su propio repositorio independiente — **[`ph7ti/octeon-openwrt-scripts`](https://github.com/ph7ti/octeon-openwrt-scripts)** — permitiendo publicar nuevos servicios y correcciones sin depender de nuevas versiones del firmware/kernel del PA-200.

---

## 1. Cómo Funciona

1. **Catálogo Desacoplado + Descarga Bajo Demanda (`v5.2.0`):**
   - Al pulsar **Sync Catalog (GitHub)** (o ejecutar `pa200-app-deploy sync`) se descarga **únicamente `catalog.json`** (~25 KB, `< 2s`) desde [`ph7ti/octeon-openwrt-scripts`](https://github.com/ph7ti/octeon-openwrt-scripts) hacia `/srv/lxc/.pa200-scripts/`.
   - Las recetas individuales (`apps/<app-id>.sh`) se descargan **bajo demanda** solo al pulsar **Deploy** en esa aplicación, manteniendo el firmware ligero.
2. **Pre-Caché Automático de la Base OpenWrt Lite (`v5.2.0`):**
   - En cuanto el PA-200 detecta conexión a internet (`hotplug.d/iface/99-pa200-rootfs-prefetch`), sincroniza `catalog.json` y descarga/optimiza automáticamente el rootfs **OpenWrt Lite** (`~2.2 MB`) en segundo plano en `/srv/lxc/.cache/`.
   - Al desplegar tu primer contenedor, la imagen base ya estará lista localmente.
3. **Despliegue Automatizado en 1 Clic:**
   - Utiliza el rootfs servidor **OpenWrt Lite** (`mips64_octeonplus`), construido desde `downloads.openwrt.org` sin LuCI ni paquetes de router doméstico, conservando `procd`, `netifd`, `dropbear`, `opkg` y `vi`/`vim`, con los puertos `:80/:443` libres (también soporta `Alpine`/`Gentoo` para recetas personalizadas).
   - Configura red (`dhcp` o IP estática), **Gateway y DNS separados**, límites `cgroup2` de RAM/CPU, directorio persistente opcional (`--data-dir /srv/lxc-data/<nombre>` → `/data`), `/dev/net/tun` (para VPN como Tailscale) y arranque automático.
   - Descarga y ejecuta `apps/<app-id>.sh` dentro del contenedor mediante `lxc-attach`.
   - Guarda metadatos en `/srv/lxc/<nombre>/.pa200-app.json` para mostrar la insignia de la app y el botón directo **Web UI** junto a la **Consola** automática.

---

## 2. Uso por CLI (`pa200-app-deploy`)

```sh
# Listar todas las aplicaciones disponibles en el catálogo activo
pa200-app-deploy list

# Sincronizar el catálogo más reciente desde GitHub
pa200-app-deploy sync

# Desplegar AdGuard Home con IP estática y DNS personalizado
pa200-app-deploy install adguardhome \
  --name adguard \
  --ip 192.168.1.53/24 \
  --gw 192.168.1.1 \
  --dns 1.1.1.1 \
  --ram 512M \
  --autostart 1

# Desplegar broker Mosquitto MQTT con DHCP
pa200-app-deploy install mosquitto --name mqtt --autostart 1
```

---

## 3. Catálogo Curado (Servicios Nativos `mips64_octeonplus` en 10 Categorías)

El catálogo completo y actualizado (con **95+ servicios verificados E2E** en **VPN y Redes, DNS y Privacidad, Proxy, Productividad y Herramientas, Archivos y Multimedia, Monitoreo y Alertas, Autenticación y Seguridad, Bases de Datos, Automatización e IoT y Web y Desarrollo**) puede consultarse directamente en:

- **Repositorio oficial:** [`ph7ti/octeon-openwrt-scripts`](https://github.com/ph7ti/octeon-openwrt-scripts)
- **Tabla de referencia en inglés:** [COMMUNITY_SCRIPTS.md (EN)](../COMMUNITY_SCRIPTS.md#3-curated-catalog-81-verified-native-mips64_octeonplus-services-across-10-categories)

---

## 4. Contribuir con Nuevas Recetas (OpenWrt, Alpine o Gentoo)

Añadir un nuevo servicio solo requiere **2 archivos** (sin recompilar el firmware):

1. **Crea `apps/<app-id>.sh`** (script POSIX `sh` ejecutable que instala y habilita el servicio dentro del contenedor y escribe `/root/PA200_APP_INFO.txt`).
2. **Añade una entrada en `catalog.json`:**
   ```json
   {
     "id": "my-service",
     "name": "My Service",
     "category": "Web & Dev",
     "distro": "openwrt",
     "arch": "mips64",
     "default_name": "my-service",
     "default_ram": "512M",
     "default_cpus": "0-1",
     "ports": ["8080/tcp"],
     "web_proto": "http",
     "web_port": 8080,
     "web_path": "/",
     "description": "Resumen breve de una línea del servicio."
   }
   ```
   - Usa `"distro": "alpine"` o `"distro": "gentoo"` para recetas basadas en Alpine (`apk`) o Gentoo (`emerge`).
   - Usa `"needs_tun": true` si el servicio requiere `/dev/net/tun` dentro del contenedor.
3. Haz merge a `main` — todos los PA-200 verán la nueva receta inmediatamente al pulsar **Sync Catalog (GitHub)**.

---

## 5. Pruebas Automatizadas E2E

Antes de publicar nuevas recetas, ejecuta [`scripts/test_community_apps.sh`](../../scripts/test_community_apps.sh) contra un PA-200 activo:

```sh
# Validación completa + despliegue real + pruebas funcionales en todo el catálogo
./scripts/test_community_apps.sh --host 192.168.0.130

# Solo validación estática de esquema y sintaxis POSIX (offline)
./scripts/test_community_apps.sh --static-only

# Probar un subconjunto y conservar contenedores con fallos para inspección
./scripts/test_community_apps.sh --host 192.168.0.130 --apps "mariadb nginx-php8 postgresql" --keep-failed
```
