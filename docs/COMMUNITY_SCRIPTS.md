# PA-200 Community Scripts / LXC App Store (`v5.1.1`)

> [Back to README](../README.md) | [LXC Containers Guide](LXC_CONTAINERS.md)

Inspired by [Proxmox VE Helper-Scripts](https://community-scripts.org/), **PA-200 Community Scripts** lets you deploy isolated, ready-to-use self-hosted services inside native **MIPS64 Big-Endian LXC containers** in a single click — either from the LuCI web UI (**Containers (LXC) → App Store / Scripts**) or via CLI (`pa200-app-deploy`).

---

## 1. How It Works

1. **Built-in + Live GitHub Catalog:**
   - Every firmware image includes an offline snapshot in `/usr/share/pa200-scripts/`.
   - Clicking **Sync Catalog (GitHub)** (or running `pa200-app-deploy sync`) downloads the latest [`community-scripts/catalog.json`](../community-scripts/catalog.json) and recipe scripts from GitHub into `/srv/lxc/.pa200-scripts/` — so new community apps become available **without reflashing firmware**.
2. **1-Click Automated Deployment:**
   - Creates a lean Alpine-like **OpenWrt 24.10 Slim Server** base container (`mips64_octeonplus`, `~2.2 MB` cached rootfs — auto-built offline via `opkg --offline-root` directly from official `downloads.openwrt.org` with LuCI, `uhttpd`, `rpcd`, `firewall4`, `dnsmasq`, PPP, and `kmod-*` stripped, keeping `procd`, `netifd`, `dropbear`, `opkg`, and `/bin/vi` + `vim` alias, with ports `:80/:443` free; `Alpine`/`Gentoo` also supported for custom recipes).
   - Configures network (`dhcp` or static IP), **separate Gateway & DNS Server(s)**, cgroup2 memory/CPU limits, optional `/dev/net/tun` pass-through (for VPN containers like Tailscale), and autostart.
   - Runs `community-scripts/apps/<app-id>.sh` inside the container via `lxc-attach`.
   - Saves app metadata in `/srv/lxc/<name>/.pa200-app.json` so **Containers (LXC)** displays the app badge and a direct **Web UI** button alongside the auto-attach **Console**.

---

## 2. CLI Usage (`pa200-app-deploy`)

```sh
# List all available apps in the active catalog
pa200-app-deploy list

# Sync the latest community scripts from GitHub
pa200-app-deploy sync

# Deploy AdGuard Home with a static IP and custom DNS
pa200-app-deploy install adguardhome \
  --name adguard \
  --ip 192.168.1.53/24 \
  --gw 192.168.1.1 \
  --dns 1.1.1.1 \
  --ram 512M \
  --autostart 1

# Deploy Mosquitto MQTT broker with DHCP
pa200-app-deploy install mosquitto --name mqtt --autostart 1
```

---

## 3. Curated Catalog (29 Verified Native `mips64_octeonplus` Services)

| Category | App ID | Service | Default RAM | Default Ports / Web UI |
| :--- | :--- | :--- | :--- | :--- |
| **DNS & Privacy** | `adguardhome` | AdGuard Home | 512M | `53/udp,tcp`, Web `:3000` → `:80` |
| **DNS & Privacy** | `unbound-dnscrypt` | Unbound + DNSCrypt-Proxy2 | 256M | `53/udp,tcp` |
| **DNS & Privacy** | `powerdns` | PowerDNS Authoritative (SQLite3 + API) | 256M | `53/udp,tcp`, Web/API `:8081` |
| **DNS & Privacy** | `squid-proxy` | Squid Caching Proxy | 512M | `3128/tcp` |
| **DNS & Privacy** | `tor-privoxy` | Tor + Privoxy Gateway | 256M | `8118/tcp` (HTTP), `9050/tcp` (SOCKS5) |
| **Web & Dev** | `nginx-php8` | Nginx SSL + PHP 8.3 (LEMP) | 512M | Web `:80` / `:443` |
| **Web & Dev** | `git-server` | Git Server (OpenSSH + HTTP) | 256M | `22/tcp` |
| **Web & Dev** | `python3-box` | Python 3.11 Automation Box | 512M | `22/tcp` |
| **Productivity & Tools** | `homer` | Homer Homelab Dashboard | 128M | Web `:80` |
| **Productivity & Tools** | `cyberchef` | CyberChef Offline Toolkit (GCHQ) | 128M | Web `:80` |
| **Productivity & Tools** | `dokuwiki` | DokuWiki Technical Wiki (PHP 8.3) | 256M | Web `:80/install.php` |
| **Productivity & Tools** | `privatebin` | PrivateBin Encrypted Pastebin | 256M | Web `:80` |
| **Productivity & Tools** | `radicale` | Radicale 3 (CalDAV / CardDAV) | 256M | Web `:5232` |
| **Productivity & Tools** | `freshrss` | FreshRSS News Aggregator | 256M | Web `:80` |
| **Productivity & Tools** | `wallos` | Wallos Subscription Tracker | 256M | Web `:80` |
| **Databases** | `postgresql` | PostgreSQL 15 | 1024M | `5432/tcp` |
| **Databases** | `mariadb` | MariaDB 11.4 LTS | 1024M | `3306/tcp` |
| **Databases** | `redis` | Redis 6 | 512M | `6379/tcp` |
| **IoT & Monitoring** | `mosquitto` | Eclipse Mosquitto MQTT | 256M | `1883/tcp`, `9001/tcp` |
| **IoT & Monitoring** | `netdata` | Netdata Real-Time Monitor | 512M | Web `:19999` |
| **IoT & Monitoring** | `go2rtc` | go2rtc Camera Gateway (RTSP/WebRTC) | 256M | Web `:1984`, RTSP `:8554`, WebRTC `:8555` |
| **Files & Media** | `syncthing` | Syncthing P2P File Sync | 512M | Web `:8384`, `22000/tcp,udp` |
| **Files & Media** | `transmission` | Transmission Web BitTorrent | 512M | Web `:9091/transmission/web/` |
| **Files & Media** | `openlist` | OpenList Unified File Portal | 256M | Web `:5244` |
| **Files & Media** | `rclone` | Rclone Multi-Cloud Sync + React Web UI | 256M | Web `:5572` |
| **VPN & Network** | `tailscale` | Tailscale Mesh / Subnet Node | 256M | `41641/udp` (`/dev/net/tun` auto-enabled) |
| **VPN & Network** | `netbird` | NetBird Zero-Trust Mesh VPN | 256M | `51820/udp` (`/dev/net/tun` auto-enabled) |
| **VPN & Network** | `cloudflared` | Cloudflare Zero-Trust Tunnel | 256M | Outbound only |
| **VPN & Network** | `freeradius` | FreeRADIUS 3 (802.1X / VPN) | 256M | `1812/udp`, `1813/udp` |

---

## 4. Contributing New Recipes (OpenWrt, Alpine, or Gentoo)

Adding a new service takes just **2 files** (no firmware rebuild required!):

1. **Create `community-scripts/apps/<app-id>.sh`** (executable POSIX `sh` script that installs and enables the service inside the container and writes `/root/PA200_APP_INFO.txt`).
2. **Add an entry to `community-scripts/catalog.json`:**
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
     "description": "Short one-line summary of what this container provides."
   }
   ```
   - Set `"distro": "alpine"` or `"distro": "gentoo"` to build recipes using Alpine 3.14 (`apk`) or Gentoo (`emerge`) base images.
   - Set `"needs_tun": true` if the service requires `/dev/net/tun` inside the container.
3. Merge to `main` — every PA-200 immediately receives the new script when clicking **Sync Catalog (GitHub)**!

---

## 5. Automated E2E Deployment & Compatibility Tests

Before pushing new or updated recipes to `main`, run [`scripts/test_community_apps.sh`](../scripts/test_community_apps.sh) against a live PA-200:

```sh
# Run full 3-phase validation + live deploy + functional checks across all catalog apps
./scripts/test_community_apps.sh --host 192.168.0.130

# Run only static schema + POSIX shell validation (offline)
./scripts/test_community_apps.sh --static-only

# Test a subset of apps and preserve any failed container for inspection
./scripts/test_community_apps.sh --host 192.168.0.130 --apps "mariadb nginx-php8 postgresql" --keep-failed
```

Per-app logs and the Markdown summary matrix are saved in `/tmp/pa200_app_tests/SUMMARY.md`. Each test deploys a temporary `t-<app>` container, verifies process health, listening sockets, and protocol responses (`SELECT 1`, PHP HTTP `200`, `PING/PONG`, MQTT publish, HTTP proxy `200`, Web UI HTML, `/dev/net/tun`), then stops and destroys the temporary container automatically.
