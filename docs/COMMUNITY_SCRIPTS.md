# PA-200 Community Scripts / LXC App Store (`v5.2.0`)

> **Languages / Idiomas:** **English** | [Português](pt/COMMUNITY_SCRIPTS.md) | [Español](es/COMMUNITY_SCRIPTS.md)
>
> [Back to README](../README.md) | [LXC Containers Guide](LXC_CONTAINERS.md) | [Independent Scripts Repository (`ph7ti/octeon-openwrt-scripts`)](https://github.com/ph7ti/octeon-openwrt-scripts)

Inspired by [Proxmox VE Community Scripts](https://community-scripts.org/), **PA-200 Community Scripts** lets you deploy isolated, ready-to-use self-hosted services inside native **MIPS64 Big-Endian (`mips64_octeonplus`) LXC containers** in a single click — either from the LuCI web UI (**Containers (LXC) → App Store / Scripts**) or via CLI (`pa200-app-deploy`).

> **Internet Connection Required:** Starting in **`v5.2.0`**, the Community Scripts catalog and recipes live in their own independent repository — **[`ph7ti/octeon-openwrt-scripts`](https://github.com/ph7ti/octeon-openwrt-scripts)** — so new services and recipe fixes ship independently of PA-200 kernel/firmware releases.

---

## 1. How It Works

1. **Decoupled Catalog + On-Demand Recipe Download (`v5.2.0`):**
   - Clicking **Sync Catalog (GitHub)** (or running `pa200-app-deploy sync`) downloads **only `catalog.json`** (~25 KB, `< 2s`) from [`ph7ti/octeon-openwrt-scripts`](https://github.com/ph7ti/octeon-openwrt-scripts) into `/srv/lxc/.pa200-scripts/`.
   - Individual recipe scripts (`apps/<app-id>.sh`) are downloaded **on demand** only when you click **Deploy** for that specific app, keeping firmware size lean and flash/storage usage minimal.
2. **Automatic OpenWrt Lite Base Cache Pre-Fetch (`v5.2.0`):**
   - As soon as the PA-200 detects an active internet connection (`hotplug.d/iface/99-pa200-rootfs-prefetch`), it automatically syncs `catalog.json` and pre-downloads + strips the **OpenWrt Lite** (`~2.2 MB`) base container rootfs in the background to `/srv/lxc/.cache/`.
   - When you deploy your first container, the base image is already ready locally.
3. **1-Click Automated Deployment:**
   - Uses the cached **OpenWrt Lite** (`mips64_octeonplus`) server rootfs (auto-built via `opkg --offline-root` directly from official `downloads.openwrt.org` with LuCI, `uhttpd`, `rpcd`, `firewall4`, `dnsmasq`, PPP, and `kmod-*` stripped, keeping `procd`, `netifd`, `dropbear`, `opkg`, and `/bin/vi` + `vim` alias, with ports `:80/:443` free; `Alpine`/`Gentoo` also supported for custom recipes).
   - Configures network (`dhcp` or static IP), **separate Gateway & DNS Server(s)**, cgroup2 memory/CPU limits, optional `/dev/net/tun` pass-through (for VPN containers like Tailscale), and autostart.
   - Downloads and runs `apps/<app-id>.sh` inside the container via `lxc-attach`.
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

## 3. Curated Catalog (81 Verified Native `mips64_octeonplus` Services Across 10 Categories)

| Category | App ID | Service | Default RAM | Default Ports / Web UI |
| :--- | :--- | :--- | :--- | :--- |
| **VPN & Network** | `chrony` | Chrony Stratum NTP Server | 128M | `123/udp` |
| **VPN & Network** | `cloudflared` | Cloudflare Tunnel | 256M | - |
| **VPN & Network** | `frp` | FRP Fast Reverse Proxy | 128M | `7000/tcp`, `7500/tcp` (Web `:7500/`) |
| **VPN & Network** | `kea-dhcp` | ISC Kea DHCP4 + REST API | 256M | `67/udp`, `8000/tcp` |
| **VPN & Network** | `keepalived` | Keepalived VRRP HA | 128M | - |
| **VPN & Network** | `netbird` | NetBird Zero-Trust VPN | 256M | `51820/udp` |
| **VPN & Network** | `ocserv` | OpenConnect SSL-VPN (ocserv) | 256M | `4443/tcp`, `4443/udp` |
| **VPN & Network** | `softether` | SoftEther VPN 5 Server | 256M | `443/tcp`, `992/tcp`, `1194/udp`, `5555/tcp` |
| **VPN & Network** | `tailscale` | Tailscale Mesh Node | 256M | `41641/udp` |
| **VPN & Network** | `wireguard` | WireGuard Concentrator | 128M | `51820/udp` |
| **VPN & Network** | `zerotier-one` | ZeroTier One SD-WAN | 256M | `9993/udp` |
| **DNS & Privacy** | `adguardhome` | AdGuard Home | 512M | `53/udp`, `53/tcp`, `3000/tcp`, `80/tcp` (Web `:3000/`) |
| **DNS & Privacy** | `bind9` | ISC BIND 9 DNS | 256M | `53/udp`, `53/tcp`, `953/tcp` |
| **DNS & Privacy** | `knot-dns` | Knot DNS Authoritative | 256M | `53/udp`, `53/tcp` |
| **DNS & Privacy** | `nextdns` | NextDNS Encrypted CLI | 128M | `53/udp`, `53/tcp` |
| **DNS & Privacy** | `pdns-recursor` | PowerDNS Recursor | 256M | `53/udp`, `53/tcp`, `8082/tcp` (Web `:8082/`) |
| **DNS & Privacy** | `powerdns` | PowerDNS Authoritative | 256M | `53/udp`, `53/tcp`, `8081/tcp` (Web `:8081/`) |
| **DNS & Privacy** | `smartdns` | SmartDNS Dual-Stack | 128M | `53/udp`, `53/tcp` |
| **DNS & Privacy** | `tor-snowflake` | Tor Snowflake Proxy | 128M | - |
| **DNS & Privacy** | `unbound-dnscrypt` | Unbound + DNSCrypt-Proxy2 | 256M | `53/udp`, `53/tcp` |
| **Proxy** | `haproxy` | HAProxy 3.0 Load Balancer | 256M | `80/tcp`, `8404/tcp` (Web `:8404/`) |
| **Proxy** | `hev-socks5-server` | hev-socks5-server | 128M | `1080/tcp`, `1080/udp` |
| **Proxy** | `sing-box` | sing-box Universal Proxy | 256M | `1080/tcp`, `9090/tcp` |
| **Proxy** | `squid-proxy` | Squid Caching Proxy | 512M | `3128/tcp` |
| **Proxy** | `tinyproxy` | Tinyproxy HTTP/HTTPS | 128M | `8888/tcp` |
| **Proxy** | `tor-privoxy` | Tor + Privoxy Gateway | 256M | `8118/tcp`, `9050/tcp` |
| **Proxy** | `xray-core` | Xray-core Proxy Platform | 256M | `1080/tcp`, `1081/tcp` |
| **Productivity & Tools** | `baikal` | Baikal CalDAV/CardDAV | 256M | `80/tcp` (Web `:80/admin/`) |
| **Productivity & Tools** | `cyberchef` | CyberChef (GCHQ) | 128M | `80/tcp` (Web `:80/`) |
| **Productivity & Tools** | `dokuwiki` | DokuWiki | 256M | `80/tcp` (Web `:80/install.php`) |
| **Productivity & Tools** | `dolibarr` | Dolibarr ERP & CRM | 512M | `80/tcp` (Web `:80/`) |
| **Productivity & Tools** | `freshrss` | FreshRSS Aggregator | 256M | `80/tcp` (Web `:80/`) |
| **Productivity & Tools** | `grav` | Grav Flat-File CMS | 256M | `80/tcp` (Web `:80/`) |
| **Productivity & Tools** | `grocy` | Grocy Household ERP | 256M | `80/tcp` (Web `:80/`) |
| **Productivity & Tools** | `homer` | Homer Dashboard | 128M | `80/tcp` (Web `:80/`) |
| **Productivity & Tools** | `it-tools` | IT-Tools Swiss Knife | 128M | `80/tcp` (Web `:80/`) |
| **Productivity & Tools** | `librespeed` | LibreSpeed Speedtest | 128M | `80/tcp` (Web `:80/`) |
| **Productivity & Tools** | `miniflux` | Miniflux RSS + PostgreSQL | 512M | `8080/tcp` (Web `:8080/`) |
| **Productivity & Tools** | `privatebin` | PrivateBin | 256M | `80/tcp` (Web `:80/`) |
| **Productivity & Tools** | `radicale` | Radicale 3 (CalDAV/CardDAV) | 256M | `5232/tcp` (Web `:5232/`) |
| **Productivity & Tools** | `roundcube` | Roundcube Webmail | 256M | `80/tcp` (Web `:80/`) |
| **Productivity & Tools** | `rss-bridge` | RSS-Bridge Generator | 128M | `80/tcp` (Web `:80/`) |
| **Productivity & Tools** | `wallos` | Wallos Subscription Tracker | 256M | `80/tcp` (Web `:80/`) |
| **Productivity & Tools** | `wordpress` | WordPress CMS + MariaDB | 512M | `80/tcp` (Web `:80/`) |
| **Files & Media** | `aria2` | Aria2 + AriaNg Web UI | 256M | `80/tcp`, `6800/tcp` (Web `:80/`) |
| **Files & Media** | `borgbackup` | BorgBackup SSH Repository | 256M | `22/tcp` |
| **Files & Media** | `minidlna` | MiniDLNA UPnP Media | 256M | `8200/tcp`, `1900/udp` (Web `:8200/`) |
| **Files & Media** | `openlist` | OpenList File Portal | 256M | `5244/tcp` (Web `:5244/`) |
| **Files & Media** | `owntone` | OwnTone DAAP/AirPlay | 256M | `3689/tcp` (Web `:3689/`) |
| **Files & Media** | `rclone` | Rclone Sync + Web UI | 256M | `5572/tcp` (Web `:5572/`) |
| **Files & Media** | `restic-rest-server` | Restic REST Backup Server | 256M | `8000/tcp` (Web `:8000/metrics`) |
| **Files & Media** | `samba4` | Samba 4 SMB/CIFS NAS | 256M | `445/tcp`, `139/tcp` |
| **Files & Media** | `syncthing` | Syncthing File Sync | 512M | `8384/tcp`, `22000/tcp`, `22000/udp` (Web `:8384/`) |
| **Files & Media** | `transmission` | Transmission Web | 512M | `9091/tcp`, `51413/tcp`, `51413/udp` (Web `:9091/transmission/web/`) |
| **Files & Media** | `tvheadend` | Tvheadend IPTV & DVR | 512M | `9981/tcp`, `9982/tcp` (Web `:9981/`) |
| **Monitoring & Alerts** | `apcupsd` | apcupsd APC UPS Daemon | 128M | `3551/tcp` |
| **Monitoring & Alerts** | `asterisk` | Asterisk 20 IP-PBX VoIP | 256M | `5060/udp`, `5060/tcp` |
| **Monitoring & Alerts** | `mumble` | uMurmur (Mumble VoIP) | 128M | `64738/tcp`, `64738/udp` |
| **Monitoring & Alerts** | `netdata` | Netdata Real-Time Monitor | 512M | `19999/tcp` (Web `:19999/`) |
| **Monitoring & Alerts** | `nut-ups` | NUT UPS Monitor Server | 128M | `3493/tcp` |
| **Monitoring & Alerts** | `prometheus-exporter` | Prometheus Node Exporter | 128M | `9100/tcp` (Web `:9100/metrics`) |
| **Monitoring & Alerts** | `telegraf` | Telegraf Metrics Agent | 256M | `9273/tcp` (Web `:9273/metrics`) |
| **Monitoring & Alerts** | `vnstat` | vnStat 2 Bandwidth Monitor | 128M | - |
| **Auth & Security** | `acme-ca` | acme.sh Auto TLS Client | 128M | - |
| **Auth & Security** | `clamav` | ClamAV Antivirus Engine | 1024M | `3310/tcp` |
| **Auth & Security** | `fail2ban` | Fail2Ban Intrusion Guard | 256M | - |
| **Auth & Security** | `freeradius` | FreeRADIUS 3 Server | 256M | `1812/udp`, `1813/udp` |
| **Auth & Security** | `openldap` | OpenLDAP Directory Server | 256M | `389/tcp`, `636/tcp` |
| **Databases** | `adminer` | Adminer DB Web Manager | 128M | `80/tcp` (Web `:80/`) |
| **Databases** | `mariadb` | MariaDB 11.4 LTS | 1024M | `3306/tcp` |
| **Databases** | `memcached` | Memcached In-Memory Cache | 256M | `11211/tcp`, `11211/udp` |
| **Databases** | `phpmyadmin` | phpMyAdmin Web UI | 256M | `80/tcp` (Web `:80/`) |
| **Databases** | `postgresql` | PostgreSQL 15 | 1024M | `5432/tcp` |
| **Databases** | `redis` | Redis 6 | 512M | `6379/tcp` |
| **Automation & Scheduling** | `domoticz` | Domoticz Home Automation | 512M | `8080/tcp` (Web `:8080/`) |
| **Automation & Scheduling** | `go2rtc` | go2rtc Camera Gateway | 256M | `1984/tcp`, `8554/tcp`, `8555/tcp`, `8555/udp` (Web `:1984/`) |
| **Automation & Scheduling** | `mosquitto` | Eclipse Mosquitto MQTT | 256M | `1883/tcp`, `9001/tcp` |
| **Automation & Scheduling** | `python3-box` | Python 3.11 Automation Box | 512M | `22/tcp` |
| **Automation & Scheduling** | `tasmoadmin` | TasmoAdmin IoT Console | 256M | `80/tcp` (Web `:80/`) |
| **Web & Dev** | `git-server` | Git Server (SSH + HTTP) | 256M | `22/tcp` |
| **Web & Dev** | `nginx-php8` | Nginx + PHP 8.3 (LEMP) | 512M | `80/tcp`, `443/tcp` (Web `:80/`) |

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
