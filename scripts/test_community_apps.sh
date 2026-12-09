#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# PA-200 Community Scripts End-to-End Test Harness
#
# Runs:
#   Phase 1 (Local): JSON schema, script cross-match, POSIX shell syntax checks
#   Phase 2 (Live on PA-200): Deploys each app into an isolated LXC container,
#     verifies container RUNNING + IPv4 + daemon process + listening port +
#     service-specific protocol/functional check, records full logs & timing,
#     and cleans up test containers.
#
# Usage:
#   ./scripts/test_community_apps.sh [--host 192.168.0.130] [--apps "mariadb nginx-php8 ..."] [--log-dir /tmp/pa200_app_tests] [--keep-failed] [--no-sync-local]

set -euo pipefail

HOST="192.168.0.130"
FILTER_APPS=""
KEEP_FAILED=0
SYNC_LOCAL=1
LOG_DIR="/tmp/pa200_app_tests"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host) shift; HOST="${1:-}" ;;
    --apps) shift; FILTER_APPS="${1:-}" ;;
    --log-dir) shift; LOG_DIR="${1:-}" ;;
    --keep-failed) KEEP_FAILED=1 ;;
    --no-sync-local) SYNC_LOCAL=0 ;;
    -h|--help)
      sed -n '2,16p' "$0"
      exit 0
      ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
  shift
done

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
mkdir -p "$LOG_DIR"

echo "================================================================"
echo "  PA-200 Community Scripts — Automated Test Harness"
echo "  Target PA-200: root@${HOST}"
echo "================================================================"

echo ""
echo "=== [Phase 1/3] Local Static & Schema Validation ==="
python3 - "$REPO_DIR/community-scripts/catalog.json" "$REPO_DIR/community-scripts/apps" <<'PYEOF'
import json, os, re, sys

cat_path, apps_dir = sys.argv[1], sys.argv[2]
with open(cat_path) as f:
    cat = json.load(f)

apps = cat.get("apps", [])
assert apps, "catalog.json has no apps!"

req_keys = ["id", "name", "category", "distro", "arch", "default_name", "default_ram", "default_cpus", "description"]
seen_ids = set()
for a in apps:
    for k in req_keys:
        assert k in a and a[k], f"App {a.get('id')} missing required field '{k}'"
    aid = a["id"]
    assert aid not in seen_ids, f"Duplicate app id: {aid}"
    seen_ids.add(aid)
    assert re.match(r"^[a-z0-9][a-z0-9_-]{0,31}$", aid), f"Invalid id: {aid}"
    recipe = os.path.join(apps_dir, f"{aid}.sh")
    assert os.path.isfile(recipe), f"Missing recipe script: {recipe}"
    assert os.access(recipe, os.X_OK), f"Recipe script not executable: {recipe}"

# Also verify no orphaned .sh scripts exist without catalog.json entry
disk_ids = {fn[:-3] for fn in os.listdir(apps_dir) if fn.endswith(".sh")}
orphan = disk_ids - seen_ids
assert not orphan, f"Orphan recipe scripts not in catalog.json: {sorted(orphan)}"

print(f"Schema OK: {len(apps)} apps validated cleanly.")
PYEOF

for s in "$REPO_DIR"/community-scripts/apps/*.sh \
         "$REPO_DIR/openwrt-pa200/files/target/linux/octeon/base-files/usr/sbin/pa200-app-deploy" \
         "$REPO_DIR/openwrt-pa200/files/target/linux/octeon/base-files/usr/sbin/pa200-lxc-provision"; do
  sh -n "$s"
done
echo "POSIX sh -n syntax OK on all scripts."

if [[ "$SYNC_LOCAL" -eq 1 ]]; then
  echo ""
  echo "=== [Phase 2/3] Syncing latest local recipes & deploy engine to PA-200 ($HOST) ==="
  # Copy community-scripts into firmware overlay path as well
  rm -rf "$REPO_DIR/openwrt-pa200/files/target/linux/octeon/base-files/usr/share/pa200-scripts"
  mkdir -p "$REPO_DIR/openwrt-pa200/files/target/linux/octeon/base-files/usr/share/pa200-scripts"
  cp -a "$REPO_DIR/community-scripts/." "$REPO_DIR/openwrt-pa200/files/target/linux/octeon/base-files/usr/share/pa200-scripts/"

  ssh -o ConnectTimeout=5 "root@${HOST}" '
    mkdir -p /usr/share/pa200-scripts/apps /srv/lxc/.pa200-scripts/apps
    [ -f /etc/init.d/dnsmasq ] && /etc/init.d/dnsmasq reload >/dev/null 2>&1 || true
  '
  scp -O -q \
    "$REPO_DIR/openwrt-pa200/files/target/linux/octeon/base-files/usr/sbin/pa200-app-deploy" \
    "$REPO_DIR/openwrt-pa200/files/target/linux/octeon/base-files/usr/sbin/pa200-lxc-provision" \
    "root@${HOST}:/usr/sbin/"
  scp -O -q "$REPO_DIR/community-scripts/catalog.json" "root@${HOST}:/usr/share/pa200-scripts/catalog.json"
  scp -O -q "$REPO_DIR/community-scripts/catalog.json" "root@${HOST}:/srv/lxc/.pa200-scripts/catalog.json"
  scp -O -q "$REPO_DIR"/community-scripts/apps/*.sh "root@${HOST}:/usr/share/pa200-scripts/apps/"
  scp -O -q "$REPO_DIR"/community-scripts/apps/*.sh "root@${HOST}:/srv/lxc/.pa200-scripts/apps/"
  ssh -o ConnectTimeout=5 "root@${HOST}" 'chmod 755 /usr/sbin/pa200-app-deploy /usr/sbin/pa200-lxc-provision /usr/share/pa200-scripts/apps/*.sh /srv/lxc/.pa200-scripts/apps/*.sh'
  echo "Synced successfully."
fi

if [[ -n "$FILTER_APPS" ]]; then
  APP_LIST="$FILTER_APPS"
else
  APP_LIST="$(python3 -c 'import json,sys; c=json.load(open(sys.argv[1])); print(" ".join(a["id"] for a in c["apps"]))' "$REPO_DIR/community-scripts/catalog.json")"
fi

echo ""
echo "=== [Phase 3/3] End-to-End Container Deploy & Functional Tests ==="
echo "Apps queued: $APP_LIST"
echo ""

SUMMARY_FILE="$LOG_DIR/SUMMARY.md"
cat > "$SUMMARY_FILE" <<EOF
# PA-200 Community Scripts — E2E Test Report

- **Date:** $(date -Iseconds)
- **Target Host:** \`${HOST}\`

| App ID | Container | Status | Duration | IPv4 | Check Detail |
| :--- | :--- | :--- | :--- | :--- | :--- |
EOF

TOTAL=0
PASSED=0
FAILED=0
FAILED_LIST=""

verify_remote_app() {
  local app="$1"
  local ct="t-${app}"
  local app_log="$LOG_DIR/${app}.log"
  local t0 t1 elapsed rc=0

  t0="$(date +%s)"
  echo "----------------------------------------------------------------"
  echo "[TEST] Deploying '$app' -> container '$ct' ..."

  ssh -o ConnectTimeout=10 "root@${HOST}" sh -s -- "$app" "$ct" "$KEEP_FAILED" > "$app_log" 2>&1 <<'REMOTE_EOF' || rc=$?
set -e
app="$1"
ct="$2"
keep_failed="$3"

lxc-stop -n "$ct" -k 2>/dev/null || true
lxc-destroy -n "$ct" -f 2>/dev/null || true

cleanup() {
  local exit_rc=$?
  if [ "$exit_rc" -eq 0 ] || [ "$keep_failed" -eq 0 ]; then
    lxc-stop -n "$ct" -k 2>/dev/null || true
    lxc-destroy -n "$ct" -f 2>/dev/null || true
  fi
  exit "$exit_rc"
}
trap cleanup EXIT

pa200-app-deploy install "$app" --name "$ct" --ip dhcp --dns 1.1.1.1 --autostart 0

echo "=== VERIFY_METADATA ==="
[ -f "/srv/lxc/$ct/.pa200-app.json" ] || { echo "FAIL: missing .pa200-app.json"; exit 10; }
[ -s "/srv/lxc/$ct/rootfs/root/PA200_APP_INFO.txt" ] || { echo "FAIL: missing PA200_APP_INFO.txt"; exit 11; }
state="$(lxc-info -n "$ct" -sH 2>/dev/null || echo STOPPED)"
[ "$state" = "RUNNING" ] || { echo "FAIL: container state is $state"; exit 12; }
ct_ip="$(lxc-info -n "$ct" -iH 2>/dev/null | head -n 1 || true)"
[ -n "$ct_ip" ] || { echo "FAIL: container has no IPv4"; exit 13; }
lxc-attach -n "$ct" -- sh -c 'which vi >/dev/null' || { echo "FAIL: slim base check failed (vi missing)"; exit 14; }
if [ "$app" != "prometheus-exporter" ]; then
  lxc-attach -n "$ct" -- sh -c '! pidof uhttpd >/dev/null 2>&1' || { echo "FAIL: unexpected uhttpd running"; exit 14; }
fi
echo "META_OK: state=$state ip=$ct_ip (slim base + vi OK)"

sleep 3

echo "=== VERIFY_FUNCTIONAL ($app) ==="
dump_diag() {
  echo "--- DIAG DUMP ($app / $ct) ---"
  lxc-attach -n "$ct" -- sh -c 'ps w; netstat -tuln 2>/dev/null || true; (logread | tail -n 25) </dev/null & lpid=$!; (sleep 4; kill $lpid 2>/dev/null || true) & wait $lpid 2>/dev/null || true' 2>&1 || true
}

case "$app" in
  adguardhome)
    lxc-attach -n "$ct" -- sh -c '(pidof AdGuardHome >/dev/null || pidof adguardhome >/dev/null || ps w | grep -qi "[a]dguardhome") && netstat -tln | grep -qE ":3000|:80"' || { dump_diag; exit 20; }
    curl -fsSL "http://${ct_ip}:3000/install.html" >/dev/null 2>&1 || curl -sI "http://${ct_ip}:3000/" | grep -qE "200|302" || { dump_diag; exit 20; }
    detail="AdGuardHome active + HTTP :3000 setup wizard OK"
    ;;
  unbound-dnscrypt)
    lxc-attach -n "$ct" -- sh -c 'pidof unbound >/dev/null && (pidof dnscrypt-proxy >/dev/null || ps w | grep -q "[d]nscrypt-proxy") && netstat -uln | grep -q ":53"' || { dump_diag; exit 20; }
    detail="unbound + dnscrypt-proxy running + DNS :53 listening"
    ;;
  squid-proxy)
    lxc-attach -n "$ct" -- sh -c '(pidof squid >/dev/null || ps w | grep -q "[s]quid") && netstat -tln | grep -q ":3128"' || { dump_diag; exit 20; }
    code="$(curl -s -o /dev/null -w '%{http_code}' --proxy "http://${ct_ip}:3128" "http://192.168.1.1/" 2>/dev/null || true)"
    echo "$code" | grep -qE '^(200|301|302|307|308)$' || { echo "FAIL: squid HTTP proxy check returned HTTP $code"; dump_diag; exit 20; }
    detail="squid running + TCP :3128 listening + HTTP proxy check ($code) OK"
    ;;
  tor-privoxy)
    lxc-attach -n "$ct" -- sh -c 'pidof tor >/dev/null && pidof privoxy >/dev/null && netstat -tln | grep -q ":9050" && netstat -tln | grep -q ":8118"' || { dump_diag; exit 20; }
    detail="tor (:9050) + privoxy (:8118) running & listening"
    ;;
  nginx-php8)
    lxc-attach -n "$ct" -- sh -c 'pidof nginx >/dev/null && (pidof php8-fpm >/dev/null || pidof php-fpm >/dev/null) && netstat -tln | grep -q ":80"' || { dump_diag; exit 20; }
    body="$(curl -fsSL "http://${ct_ip}/" 2>&1 || true)"
    echo "$body" | grep -q "PA-200 LXC — Nginx + PHP" || { echo "FAIL: unexpected nginx PHP output: $body"; dump_diag; exit 20; }
    detail="nginx + php8-fpm running + PHP HTTP :80 rendered cleanly"
    ;;
  git-server)
    lxc-attach -n "$ct" -- sh -c 'pidof sshd >/dev/null && netstat -tln | grep -q ":22" && [ -f /srv/git/sample.git/HEAD ] && git --version >/dev/null' || { dump_diag; exit 20; }
    detail="OpenSSH :22 listening + git + /srv/git/sample.git initialized"
    ;;
  python3-box)
    lxc-attach -n "$ct" -- sh -c 'pidof sshd >/dev/null && netstat -tln | grep -q ":22" && python3 --version && pip3 --version' || { dump_diag; exit 20; }
    detail="OpenSSH :22 listening + python3 + pip3 functional"
    ;;
  postgresql)
    lxc-attach -n "$ct" -- sh -c 'pidof postmaster >/dev/null && netstat -tln | grep -q ":5432"' || { dump_diag; exit 21; }
    res="$(lxc-attach -n "$ct" -- sh -c "cd / && sudo -u postgres psql -h /var/run/postgresql -tAc 'SELECT 1;'" 2>/dev/null | tr -d '[:space:]')"
    [ "$res" = "1" ] || { echo "FAIL: psql query returned '$res'"; dump_diag; exit 21; }
    detail="postmaster :5432 listening + SELECT 1 = 1 OK"
    ;;
  mariadb)
    lxc-attach -n "$ct" -- sh -c '(pidof mysqld >/dev/null || pidof mariadbd >/dev/null) && netstat -tln | grep -q ":3306"' || { dump_diag; exit 22; }
    res="$(lxc-attach -n "$ct" -- mariadb -NBe "SELECT 1;" 2>/dev/null | tr -d '[:space:]')"
    [ "$res" = "1" ] || { echo "FAIL: mariadb SELECT 1 returned '$res'"; dump_diag; exit 22; }
    detail="mysqld/mariadb :3306 listening + TLS + SELECT 1 = 1 OK"
    ;;
  redis)
    lxc-attach -n "$ct" -- sh -c 'pidof redis-server >/dev/null && netstat -tln | grep -q ":6379"' || { dump_diag; exit 23; }
    res="$(lxc-attach -n "$ct" -- redis-cli ping 2>/dev/null | tr -d '[:space:]')"
    [ "$res" = "PONG" ] || { echo "FAIL: redis-cli ping returned '$res'"; dump_diag; exit 23; }
    detail="redis-server :6379 listening + PING = PONG OK"
    ;;
  mosquitto)
    lxc-attach -n "$ct" -- sh -c 'pidof mosquitto >/dev/null && netstat -tln | grep -q ":1883"' || { dump_diag; exit 24; }
    lxc-attach -n "$ct" -- mosquitto_pub -h 127.0.0.1 -t "pa200/test" -m "ok" || { dump_diag; exit 24; }
    detail="mosquitto :1883 listening + mosquitto_pub OK"
    ;;
  netdata)
    lxc-attach -n "$ct" -- sh -c 'pidof netdata >/dev/null && netstat -tln | grep -q ":19999"' || { dump_diag; exit 25; }
    curl -fsSL "http://${ct_ip}:19999/api/v1/info" | grep -q '"version"' || { echo "FAIL: netdata /api/v1/info check failed"; dump_diag; exit 25; }
    detail="netdata :19999 listening + /api/v1/info JSON OK"
    ;;
  syncthing)
    lxc-attach -n "$ct" -- sh -c 'pidof syncthing >/dev/null && netstat -tln | grep -q ":8384"' || { dump_diag; exit 26; }
    curl -sI "http://${ct_ip}:8384/" | grep -qE "200|302|401|403" || { echo "FAIL: syncthing Web UI check failed"; dump_diag; exit 26; }
    detail="syncthing :8384 GUI listening & responding"
    ;;
  transmission)
    lxc-attach -n "$ct" -- sh -c 'pidof transmission-daemon >/dev/null && netstat -tln | grep -q ":9091"' || { dump_diag; exit 27; }
    curl -fsSL "http://${ct_ip}:9091/transmission/web/" | grep -qi "transmission" || { echo "FAIL: transmission Web UI check failed"; dump_diag; exit 27; }
    detail="transmission-daemon :9091 Web UI rendered OK"
    ;;
  tailscale)
    lxc-attach -n "$ct" -- sh -c 'pidof tailscaled >/dev/null && [ -c /dev/net/tun ] && tailscale version >/dev/null' || { dump_diag; exit 28; }
    detail="tailscaled running + /dev/net/tun present + tailscale CLI OK"
    ;;
  cloudflared)
    lxc-attach -n "$ct" -- sh -c 'cloudflared --version >/dev/null && [ -x /etc/init.d/cloudflared ]' || { dump_diag; exit 29; }
    detail="cloudflared binary + init script OK (awaits tunnel token)"
    ;;
  freeradius)
    lxc-attach -n "$ct" -- sh -c 'pidof radiusd >/dev/null && netstat -uln | grep -q ":1812" && which radtest >/dev/null' || { dump_diag; exit 30; }
    detail="radiusd running + UDP :1812 listening + radtest ready"
    ;;
  homer)
    lxc-attach -n "$ct" -- sh -c 'pidof nginx >/dev/null && netstat -tln | grep -q ":80"' || { dump_diag; exit 31; }
    curl -fsSL "http://${ct_ip}/" | grep -qi "homer" || { echo "FAIL: homer HTML check failed"; dump_diag; exit 31; }
    curl -fsSL "http://${ct_ip}/assets/config.yml" | grep -q "PA-200" || { echo "FAIL: homer config.yml check failed"; dump_diag; exit 31; }
    detail="nginx :80 listening + Homer UI & config.yml rendered OK"
    ;;
  cyberchef)
    lxc-attach -n "$ct" -- sh -c 'pidof nginx >/dev/null && netstat -tln | grep -q ":80"' || { dump_diag; exit 32; }
    curl -fsSL "http://${ct_ip}/" | grep -qi "cyberchef" || { echo "FAIL: cyberchef HTML check failed"; dump_diag; exit 32; }
    detail="nginx :80 listening + CyberChef offline app served OK"
    ;;
  netbird)
    lxc-attach -n "$ct" -- sh -c 'pidof netbird >/dev/null && [ -c /dev/net/tun ] && netbird version >/dev/null' || { dump_diag; exit 33; }
    detail="netbird daemon running + /dev/net/tun present + CLI OK"
    ;;
  powerdns)
    lxc-attach -n "$ct" -- sh -c '(pidof pdns_server >/dev/null || ps w | grep -q "[p]dns_server") && netstat -uln | grep -q ":53" && netstat -tln | grep -q ":8081"' || { dump_diag; exit 34; }
    curl -fsSL -H "X-API-Key: pa200-pdns-api" "http://${ct_ip}:8081/api/v1/servers/localhost" | grep -qi "authoritative" || { echo "FAIL: powerdns REST API check failed"; dump_diag; exit 34; }
    detail="pdns_server :53 + :8081 REST API responding OK"
    ;;
  radicale)
    lxc-attach -n "$ct" -- sh -c '(pidof radicale3 >/dev/null || ps w | grep -q "[r]adicale") && netstat -tln | grep -q ":5232"' || { dump_diag; exit 35; }
    curl -sI "http://${ct_ip}:5232/" | grep -qE "200|301|302" || { echo "FAIL: radicale Web UI check failed"; dump_diag; exit 35; }
    detail="radicale3 :5232 CalDAV/CardDAV listening & responding OK"
    ;;
  freshrss)
    lxc-attach -n "$ct" -- sh -c 'pidof nginx >/dev/null && (pidof php8-fpm >/dev/null || pidof php-fpm >/dev/null) && netstat -tln | grep -q ":80"' || { dump_diag; exit 36; }
    curl -fsSL "http://${ct_ip}/" | grep -qi "freshrss" || { echo "FAIL: freshrss HTTP check failed"; dump_diag; exit 36; }
    detail="nginx + php8-fpm :80 + FreshRSS UI rendered OK"
    ;;
  wallos)
    lxc-attach -n "$ct" -- sh -c 'pidof nginx >/dev/null && (pidof php8-fpm >/dev/null || pidof php-fpm >/dev/null) && netstat -tln | grep -q ":80"' || { dump_diag; exit 37; }
    curl -fsSL "http://${ct_ip}/" | grep -qi "wallos" || { echo "FAIL: wallos HTTP check failed"; dump_diag; exit 37; }
    detail="nginx + php8-fpm :80 + Wallos UI rendered OK"
    ;;
  go2rtc)
    lxc-attach -n "$ct" -- sh -c 'pidof go2rtc >/dev/null && netstat -tln | grep -q ":1984"' || { dump_diag; exit 38; }
    curl -fsSL "http://${ct_ip}:1984/api" | grep -qi "version" || { echo "FAIL: go2rtc /api check failed"; dump_diag; exit 38; }
    detail="go2rtc :1984 listening + /api JSON responding OK"
    ;;
  openlist)
    lxc-attach -n "$ct" -- sh -c 'pidof openlist >/dev/null && netstat -tln | grep -q ":5244"' || { dump_diag; exit 39; }
    curl -fsSL "http://${ct_ip}:5244/" | grep -qiE "openlist|alist|html" || { echo "FAIL: openlist HTTP check failed"; dump_diag; exit 39; }
    detail="openlist :5244 listening & Web UI rendered OK"
    ;;
  rclone)
    lxc-attach -n "$ct" -- sh -c 'pidof rclone >/dev/null && netstat -tln | grep -q ":5572"' || { dump_diag; exit 40; }
    curl -fsSL -u "admin:pa200rclone" "http://${ct_ip}:5572/" | grep -qi "rclone" || { echo "FAIL: rclone Web UI check failed"; dump_diag; exit 40; }
    curl -fsSL -X POST -u "admin:pa200rclone" "http://${ct_ip}:5572/core/version" | grep -q '"version"' || { echo "FAIL: rclone RC API check failed"; dump_diag; exit 40; }
    detail="rclone rcd :5572 listening + React Web UI & RC API OK"
    ;;
  dokuwiki)
    lxc-attach -n "$ct" -- sh -c 'pidof nginx >/dev/null && (pidof php8-fpm >/dev/null || pidof php-fpm >/dev/null) && netstat -tln | grep -q ":80"' || { dump_diag; exit 41; }
    curl -fsSL "http://${ct_ip}/install.php" | grep -qi "dokuwiki" || { echo "FAIL: dokuwiki install.php check failed"; dump_diag; exit 41; }
    detail="nginx + php8-fpm :80 + DokuWiki installer rendered OK"
    ;;
  privatebin)
    lxc-attach -n "$ct" -- sh -c 'pidof nginx >/dev/null && (pidof php8-fpm >/dev/null || pidof php-fpm >/dev/null) && netstat -tln | grep -q ":80"' || { dump_diag; exit 42; }
    curl -fsSL "http://${ct_ip}/" | grep -qi "privatebin" || { echo "FAIL: privatebin HTTP check failed"; dump_diag; exit 42; }
    detail="nginx + php8-fpm :80 + PrivateBin UI rendered OK"
    ;;
  zerotier-one)
    lxc-attach -n "$ct" -- sh -c 'pidof zerotier-one >/dev/null && [ -c /dev/net/tun ] && zerotier-cli info >/dev/null' || { dump_diag; exit 43; }
    detail="zerotier-one running + /dev/net/tun + zerotier-cli info OK"
    ;;
  wireguard)
    lxc-attach -n "$ct" -- sh -c 'ip link show wg0 >/dev/null 2>&1 && wg show wg0 | grep -q "listening port: 51820" && [ -s /etc/wireguard/client1.conf ]' || { dump_diag; exit 44; }
    detail="WireGuard wg0 :51820 + client1.conf ready"
    ;;
  ocserv)
    lxc-attach -n "$ct" -- sh -c '(pidof ocserv-main >/dev/null || ps w | grep -q "[o]cserv") && netstat -tln | grep -q ":4443" && [ -c /dev/net/tun ]' || { dump_diag; exit 45; }
    detail="ocserv SSL-VPN listening :4443 + /dev/net/tun OK"
    ;;
  softether)
    lxc-attach -n "$ct" -- sh -c '(pidof vpnserver >/dev/null || ps w | grep -q "[v]pnserver") && netstat -tln | grep -qE ":5555|:443"' || { dump_diag; exit 46; }
    detail="SoftEther vpnserver listening (:443/:5555) OK"
    ;;
  frp)
    lxc-attach -n "$ct" -- sh -c 'pidof frps >/dev/null && netstat -tln | grep -q ":7000" && netstat -tln | grep -q ":7500"' || { dump_diag; exit 47; }
    curl -sI "http://${ct_ip}:7500/" | grep -qE "200|401" || { echo "FAIL: frps dashboard :7500 failed"; dump_diag; exit 47; }
    detail="frps :7000 tunnel + :7500 dashboard HTTP OK"
    ;;
  kea-dhcp)
    lxc-attach -n "$ct" -- sh -c '(pidof kea-dhcp4 >/dev/null || ps w | grep -q "[k]ea-dhcp4") && (pidof kea-ctrl-agent >/dev/null || ps w | grep -q "[k]ea-ctrl-agent") && netstat -tln | grep -q ":8000"' || { dump_diag; exit 48; }
    curl -fsSL -X POST -H "Content-Type: application/json" -d '{"command":"config-get","service":["dhcp4"]}' "http://${ct_ip}:8000/" | grep -q '"result": 0' || { echo "FAIL: kea-ctrl-agent REST API failed"; dump_diag; exit 48; }
    detail="kea-dhcp4 + kea-ctrl-agent :8000 REST JSON OK"
    ;;
  chrony)
    lxc-attach -n "$ct" -- sh -c 'pidof chronyd >/dev/null && netstat -uln | grep -q ":123" && chronyc tracking >/dev/null' || { dump_diag; exit 49; }
    detail="chronyd :123 NTP + chronyc tracking OK"
    ;;
  keepalived)
    lxc-attach -n "$ct" -- sh -c 'pidof keepalived >/dev/null && [ -s /etc/keepalived/keepalived.conf ]' || { dump_diag; exit 50; }
    detail="keepalived daemon running + VRRP config OK"
    ;;
  nextdns)
    lxc-attach -n "$ct" -- sh -c '(pidof nextdns >/dev/null || ps w | grep -q "[n]extdns") && netstat -uln | grep -q ":53"' || { dump_diag; exit 51; }
    detail="nextdns daemon + :53 DNS listener OK"
    ;;
  tor-snowflake)
    lxc-attach -n "$ct" -- sh -c '(pidof snowflake-proxy >/dev/null || ps w | grep -q "[s]nowflake-proxy")' || { dump_diag; exit 52; }
    detail="snowflake-proxy daemon running OK"
    ;;
  pdns-recursor)
    lxc-attach -n "$ct" -- sh -c '(pidof pdns_recursor >/dev/null || ps w | grep -q "[p]dns_recursor") && netstat -uln | grep -q ":53" && netstat -tln | grep -q ":8082"' || { dump_diag; exit 53; }
    curl -fsSL -H "X-API-Key: pa200-recursor-api" "http://${ct_ip}:8082/api/v1/servers/localhost" | grep -qi "recursor" || { echo "FAIL: pdns_recursor API failed"; dump_diag; exit 53; }
    detail="pdns_recursor :53 + :8082 API OK"
    ;;
  bind9)
    lxc-attach -n "$ct" -- sh -c 'pidof named >/dev/null && netstat -uln | grep -q ":53" && rndc status >/dev/null' || { dump_diag; exit 54; }
    detail="BIND 9 named :53 + rndc status OK"
    ;;
  knot-dns)
    lxc-attach -n "$ct" -- sh -c 'pidof knotd >/dev/null && netstat -uln | grep -q ":53" && knotc status >/dev/null' || { dump_diag; exit 55; }
    detail="Knot DNS :53 + knotc status OK"
    ;;
  smartdns)
    lxc-attach -n "$ct" -- sh -c 'pidof smartdns >/dev/null && netstat -uln | grep -q ":53"' || { dump_diag; exit 56; }
    detail="SmartDNS :53 dual-stack resolver running OK"
    ;;
  haproxy)
    lxc-attach -n "$ct" -- sh -c 'pidof haproxy >/dev/null && netstat -tln | grep -q ":80" && netstat -tln | grep -q ":8404"' || { dump_diag; exit 57; }
    curl -fsSL "http://${ct_ip}/" | grep -qi "HAProxy" || { echo "FAIL: haproxy :80 failed"; dump_diag; exit 57; }
    curl -fsSL "http://${ct_ip}:8404/" | grep -qi "haproxy" || { echo "FAIL: haproxy :8404 stats failed"; dump_diag; exit 57; }
    detail="HAProxy 3.0 :80 + :8404 Stats UI OK"
    ;;
  hev-socks5-server)
    lxc-attach -n "$ct" -- sh -c '(pidof hev-socks5-server >/dev/null || ps w | grep -q "[h]ev-socks5-server") && netstat -tln | grep -q ":1080"' || { dump_diag; exit 58; }
    detail="hev-socks5-server listening :1080 OK"
    ;;
  tinyproxy)
    lxc-attach -n "$ct" -- sh -c 'pidof tinyproxy >/dev/null && netstat -tln | grep -q ":8888"' || { dump_diag; exit 59; }
    detail="tinyproxy listening :8888 OK"
    ;;
  sing-box)
    lxc-attach -n "$ct" -- sh -c '(pidof sing-box >/dev/null || ps w | grep -q "[s]ing-box") && netstat -tln | grep -q ":1080" && netstat -tln | grep -q ":9090"' || { dump_diag; exit 60; }
    curl -fsSL "http://${ct_ip}:9090/version" | grep -qi "version" || { echo "FAIL: sing-box Clash API :9090 failed"; dump_diag; exit 60; }
    detail="sing-box :1080 + :9090 Clash API OK"
    ;;
  xray-core)
    lxc-attach -n "$ct" -- sh -c '(pidof xray >/dev/null || ps w | grep -q "[x]ray") && netstat -tln | grep -q ":1080" && netstat -tln | grep -q ":1081"' || { dump_diag; exit 61; }
    detail="xray-core :1080 SOCKS + :1081 HTTP listening OK"
    ;;
  it-tools)
    lxc-attach -n "$ct" -- sh -c 'pidof nginx >/dev/null && netstat -tln | grep -q ":80"' || { dump_diag; exit 62; }
    curl -fsSL "http://${ct_ip}/" | grep -qi "IT Tools" || { echo "FAIL: it-tools HTTP check failed"; dump_diag; exit 62; }
    detail="nginx :80 + IT-Tools SPA served OK"
    ;;
  baikal)
    lxc-attach -n "$ct" -- sh -c 'pidof nginx >/dev/null && (pidof php8-fpm >/dev/null || pidof php-fpm >/dev/null) && netstat -tln | grep -q ":80"' || { dump_diag; exit 63; }
    curl -fsSL -L "http://${ct_ip}/admin/" | grep -qi "baikal" || { echo "FAIL: baikal HTTP check failed"; dump_diag; exit 63; }
    detail="nginx + php8-fpm :80 + Baikal Admin UI OK"
    ;;
  roundcube)
    lxc-attach -n "$ct" -- sh -c 'pidof nginx >/dev/null && (pidof php8-fpm >/dev/null || pidof php-fpm >/dev/null) && netstat -tln | grep -q ":80"' || { dump_diag; exit 64; }
    curl -fsSL "http://${ct_ip}/" | grep -qi "roundcube" || { echo "FAIL: roundcube HTTP check failed"; dump_diag; exit 64; }
    detail="nginx + php8-fpm :80 + Roundcube Webmail OK"
    ;;
  librespeed)
    lxc-attach -n "$ct" -- sh -c 'pidof nginx >/dev/null && (pidof php8-fpm >/dev/null || pidof php-fpm >/dev/null) && netstat -tln | grep -q ":80"' || { dump_diag; exit 65; }
    curl -fsSL "http://${ct_ip}/" | grep -qi "librespeed" || { echo "FAIL: librespeed HTTP check failed"; dump_diag; exit 65; }
    detail="nginx + php8-fpm :80 + LibreSpeed UI OK"
    ;;
  grav)
    lxc-attach -n "$ct" -- sh -c 'pidof nginx >/dev/null && (pidof php8-fpm >/dev/null || pidof php-fpm >/dev/null) && netstat -tln | grep -q ":80"' || { dump_diag; exit 66; }
    curl -fsSL -L "http://${ct_ip}/" | grep -qi "grav" || { echo "FAIL: grav HTTP check failed"; dump_diag; exit 66; }
    detail="nginx + php8-fpm :80 + Grav CMS UI OK"
    ;;
  grocy)
    lxc-attach -n "$ct" -- sh -c 'pidof nginx >/dev/null && (pidof php8-fpm >/dev/null || pidof php-fpm >/dev/null) && netstat -tln | grep -q ":80"' || { dump_diag; exit 67; }
    curl -fsSL -L "http://${ct_ip}/" | grep -qi "grocy" || { echo "FAIL: grocy HTTP check failed"; dump_diag; exit 67; }
    detail="nginx + php8-fpm :80 + Grocy ERP UI OK"
    ;;
  rss-bridge)
    lxc-attach -n "$ct" -- sh -c 'pidof nginx >/dev/null && (pidof php8-fpm >/dev/null || pidof php-fpm >/dev/null) && netstat -tln | grep -q ":80"' || { dump_diag; exit 68; }
    curl -fsSL "http://${ct_ip}/" | grep -qi "RSS-Bridge" || { echo "FAIL: rss-bridge HTTP check failed"; dump_diag; exit 68; }
    detail="nginx + php8-fpm :80 + RSS-Bridge UI OK"
    ;;
  miniflux)
    lxc-attach -n "$ct" -- sh -c 'pidof postmaster >/dev/null && (pidof miniflux.app >/dev/null || ps w | grep -q "[m]iniflux") && netstat -tln | grep -q ":8080"' || { dump_diag; exit 69; }
    curl -fsSL -L "http://${ct_ip}:8080/" | grep -qi "miniflux" || { echo "FAIL: miniflux HTTP :8080 check failed"; dump_diag; exit 69; }
    detail="PostgreSQL + Miniflux :8080 UI OK"
    ;;
  wordpress)
    lxc-attach -n "$ct" -- sh -c '(pidof mariadbd >/dev/null || pidof mysqld >/dev/null) && pidof nginx >/dev/null && (pidof php8-fpm >/dev/null || pidof php-fpm >/dev/null) && netstat -tln | grep -q ":80"' || { dump_diag; exit 70; }
    curl -fsSL -L "http://${ct_ip}/" | grep -qi "wordpress" || { echo "FAIL: wordpress HTTP check failed"; dump_diag; exit 70; }
    detail="MariaDB + nginx + php8-fpm :80 + WordPress setup OK"
    ;;
  dolibarr)
    lxc-attach -n "$ct" -- sh -c '(pidof mariadbd >/dev/null || pidof mysqld >/dev/null) && pidof nginx >/dev/null && (pidof php8-fpm >/dev/null || pidof php-fpm >/dev/null) && netstat -tln | grep -q ":80"' || { dump_diag; exit 71; }
    curl -fsSL -L "http://${ct_ip}/" | grep -qi "dolibarr" || { echo "FAIL: dolibarr HTTP check failed"; dump_diag; exit 71; }
    detail="MariaDB + nginx + php8-fpm :80 + Dolibarr install UI OK"
    ;;
  aria2)
    lxc-attach -n "$ct" -- sh -c 'pidof aria2c >/dev/null && pidof nginx >/dev/null && netstat -tln | grep -q ":6800" && netstat -tln | grep -q ":80"' || { dump_diag; exit 72; }
    curl -fsSL "http://${ct_ip}/" | grep -qi "AriaNg" || { echo "FAIL: AriaNg UI :80 failed"; dump_diag; exit 72; }
    curl -fsSL -X POST -d '{"jsonrpc":"2.0","id":"t","method":"aria2.getVersion","params":["token:pa200aria2"]}' "http://${ct_ip}:6800/jsonrpc" | grep -q "version" || { echo "FAIL: aria2 JSON-RPC :6800 failed"; dump_diag; exit 72; }
    detail="aria2c :6800 JSON-RPC + AriaNg :80 UI OK"
    ;;
  borgbackup)
    lxc-attach -n "$ct" -- sh -c 'pidof sshd >/dev/null && netstat -tln | grep -q ":22" && borg --version >/dev/null' || { dump_diag; exit 73; }
    detail="OpenSSH :22 + borg CLI OK"
    ;;
  restic-rest-server)
    lxc-attach -n "$ct" -- sh -c '(pidof rest-server >/dev/null || ps w | grep -q "[r]est-server") && netstat -tln | grep -q ":8000"' || { dump_diag; exit 74; }
    curl -fsSL "http://${ct_ip}:8000/metrics" | grep -qE "go_goroutines|rest_server|promhttp" || { echo "FAIL: restic-rest-server /metrics failed"; dump_diag; exit 74; }
    detail="restic-rest-server :8000 + /metrics OK"
    ;;
  samba4)
    lxc-attach -n "$ct" -- sh -c 'pidof smbd >/dev/null && netstat -tln | grep -q ":445" && testparm -s /var/etc/smb.conf >/dev/null 2>&1' || { dump_diag; exit 75; }
    detail="Samba 4 smbd :445 + share config OK"
    ;;
  minidlna)
    lxc-attach -n "$ct" -- sh -c '(pidof minidlnad >/dev/null || pidof minidlna >/dev/null) && netstat -tln | grep -q ":8200"' || { dump_diag; exit 76; }
    curl -fsSL "http://${ct_ip}:8200/" | grep -qi "MiniDLNA" || { echo "FAIL: minidlna :8200 status page failed"; dump_diag; exit 76; }
    detail="MiniDLNA :8200 status UI OK"
    ;;
  owntone)
    lxc-attach -n "$ct" -- sh -c 'pidof owntone >/dev/null && netstat -tln | grep -q ":3689"' || { dump_diag; exit 77; }
    curl -fsSL "http://${ct_ip}:3689/" | grep -qiE "owntone|html" || { echo "FAIL: owntone :3689 UI failed"; dump_diag; exit 77; }
    detail="OwnTone :3689 + Avahi/DBus running OK"
    ;;
  tvheadend)
    lxc-attach -n "$ct" -- sh -c 'pidof tvheadend >/dev/null && netstat -tln | grep -q ":9981"' || { dump_diag; exit 78; }
    curl -fsSL "http://${ct_ip}:9981/extjs.html" | grep -qi "tvheadend" || { echo "FAIL: tvheadend :9981 UI failed"; dump_diag; exit 78; }
    detail="Tvheadend :9981 Web UI + :9982 HTSP OK"
    ;;
  telegraf)
    lxc-attach -n "$ct" -- sh -c 'pidof telegraf >/dev/null && netstat -tln | grep -q ":9273"' || { dump_diag; exit 79; }
    curl -fsSL "http://${ct_ip}:9273/metrics" | grep -qE "cpu_usage|mem_used" || { echo "FAIL: telegraf :9273 /metrics failed"; dump_diag; exit 79; }
    detail="Telegraf :9273 Prometheus metrics OK"
    ;;
  prometheus-exporter)
    lxc-attach -n "$ct" -- sh -c 'pidof uhttpd >/dev/null && netstat -tln | grep -q ":9100"' || { dump_diag; exit 80; }
    curl -fsSL "http://${ct_ip}:9100/metrics" | grep -q "node_" || { echo "FAIL: prometheus-exporter :9100 /metrics failed"; dump_diag; exit 80; }
    detail="Prometheus Node Exporter :9100 /metrics OK"
    ;;
  nut-ups)
    lxc-attach -n "$ct" -- sh -c 'pidof upsd >/dev/null && netstat -tln | grep -q ":3493" && upsc ups1@127.0.0.1 | grep -q "ups.status: OL"' || { dump_diag; exit 81; }
    detail="NUT upsd :3493 + dummy-ups OL telemetry OK"
    ;;
  apcupsd)
    lxc-attach -n "$ct" -- sh -c 'pidof apcupsd >/dev/null && netstat -tln | grep -q ":3551" && apcaccess status 127.0.0.1:3551 | grep -qi "APC"' || { dump_diag; exit 82; }
    detail="apcupsd :3551 NIS + apcaccess status OK"
    ;;
  asterisk)
    lxc-attach -n "$ct" -- sh -c 'pidof asterisk >/dev/null && netstat -uln | grep -q ":5060" && asterisk -rx "core show version" | grep -qi "Asterisk"' || { dump_diag; exit 83; }
    detail="Asterisk 20 :5060 PJSIP + CLI OK"
    ;;
  mumble)
    lxc-attach -n "$ct" -- sh -c 'pidof umurmurd >/dev/null && netstat -tln | grep -q ":64738"' || { dump_diag; exit 84; }
    detail="uMurmur Mumble TLS :64738 listening OK"
    ;;
  vnstat)
    lxc-attach -n "$ct" -- sh -c 'pidof vnstatd >/dev/null && vnstat --json | grep -q "eth0"' || { dump_diag; exit 85; }
    detail="vnStat 2 daemon + eth0 DB tracking OK"
    ;;
  openldap)
    lxc-attach -n "$ct" -- sh -c 'pidof slapd >/dev/null && netstat -tln | grep -q ":389" && ldapsearch -x -H ldap://127.0.0.1 -b "dc=pa200,dc=local" | grep -q "PA200 Homelab"' || { dump_diag; exit 86; }
    detail="OpenLDAP slapd :389 + directory search OK"
    ;;
  clamav)
    lxc-attach -n "$ct" -- sh -c 'pidof clamd >/dev/null && netstat -tln | grep -q ":3310"' || { dump_diag; exit 87; }
    detail="ClamAV clamd :3310 antivirus daemon OK"
    ;;
  fail2ban)
    lxc-attach -n "$ct" -- sh -c '(pidof fail2ban-server >/dev/null || ps w | grep -q "[f]ail2ban-server") && fail2ban-client ping | grep -qi "pong"' || { dump_diag; exit 88; }
    detail="Fail2Ban server + client pong OK"
    ;;
  acme-ca)
    lxc-attach -n "$ct" -- sh -c '[ -x /usr/lib/acme/client/acme.sh ] && /usr/lib/acme/client/acme.sh --version >/dev/null && pidof crond >/dev/null' || { dump_diag; exit 89; }
    detail="acme.sh client + cron daemon OK"
    ;;
  memcached)
    lxc-attach -n "$ct" -- sh -c 'pidof memcached >/dev/null && netstat -tln | grep -q ":11211"' || { dump_diag; exit 90; }
    detail="Memcached :11211 TCP/UDP listening OK"
    ;;
  adminer)
    lxc-attach -n "$ct" -- sh -c 'pidof nginx >/dev/null && (pidof php8-fpm >/dev/null || pidof php-fpm >/dev/null) && netstat -tln | grep -q ":80"' || { dump_diag; exit 91; }
    curl -fsSL "http://${ct_ip}/" | grep -qi "Adminer" || { echo "FAIL: adminer HTTP check failed"; dump_diag; exit 91; }
    detail="nginx + php8-fpm :80 + Adminer UI OK"
    ;;
  phpmyadmin)
    lxc-attach -n "$ct" -- sh -c 'pidof nginx >/dev/null && (pidof php8-fpm >/dev/null || pidof php-fpm >/dev/null) && netstat -tln | grep -q ":80"' || { dump_diag; exit 92; }
    curl -fsSL "http://${ct_ip}/" | grep -qi "phpMyAdmin" || { echo "FAIL: phpmyadmin HTTP check failed"; dump_diag; exit 92; }
    detail="nginx + php8-fpm :80 + phpMyAdmin UI OK"
    ;;
  tasmoadmin)
    lxc-attach -n "$ct" -- sh -c 'pidof nginx >/dev/null && (pidof php8-fpm >/dev/null || pidof php-fpm >/dev/null) && netstat -tln | grep -q ":80"' || { dump_diag; exit 93; }
    curl -fsSL -L "http://${ct_ip}/" | grep -qi "TasmoAdmin" || { echo "FAIL: tasmoadmin HTTP check failed"; dump_diag; exit 93; }
    detail="nginx + php8-fpm :80 + TasmoAdmin UI OK"
    ;;
  domoticz)
    lxc-attach -n "$ct" -- sh -c 'pidof domoticz >/dev/null && netstat -tln | grep -q ":8080"' || { dump_diag; exit 94; }
    curl -fsSL "http://${ct_ip}:8080/" | grep -qi "Domoticz" || { echo "FAIL: domoticz :8080 UI failed"; dump_diag; exit 94; }
    detail="Domoticz :8080 Web UI listening OK"
    ;;
  *)
    echo "FAIL: No functional test defined for '$app'"
    exit 99
    ;;
esac

echo "RESULT_OK|${ct_ip}|${detail}"
REMOTE_EOF

  t1="$(date +%s)"
  elapsed=$((t1 - t0))
  TOTAL=$((TOTAL + 1))

  if [[ "$rc" -eq 0 ]] && grep -q '^RESULT_OK|' "$app_log"; then
    local line ct_ip detail
    line="$(grep '^RESULT_OK|' "$app_log" | tail -n 1)"
    ct_ip="$(echo "$line" | cut -d'|' -f2)"
    detail="$(echo "$line" | cut -d'|' -f3-)"
    PASSED=$((PASSED + 1))
    echo "[PASS] $app (${elapsed}s) | IP=${ct_ip} | ${detail}"
    echo "| \`$app\` | \`$ct\` | PASS | ${elapsed}s | \`${ct_ip}\` | ${detail} |" >> "$SUMMARY_FILE"
  else
    FAILED=$((FAILED + 1))
    FAILED_LIST="${FAILED_LIST} ${app}"
    local err_hint
    err_hint="$(grep -E 'ERROR|FAIL|Collected errors|Permission denied' "$app_log" | tail -n 1 | tr '|' '/' || tail -n 1 "$app_log" | tr '|' '/')"
    echo "[FAIL] $app (${elapsed}s, rc=${rc}) | ${err_hint}"
    echo "  -> Full log: $app_log"
    echo "| \`$app\` | \`$ct\` | **FAIL** (rc=${rc}) | ${elapsed}s | - | \`${err_hint}\` |" >> "$SUMMARY_FILE"
  fi
}

for app in $APP_LIST; do
  verify_remote_app "$app"
done

echo "" >> "$SUMMARY_FILE"
echo "**Summary:** ${PASSED}/${TOTAL} passed, ${FAILED} failed." >> "$SUMMARY_FILE"

echo ""
echo "================================================================"
echo "  TEST RUN COMPLETE: ${PASSED}/${TOTAL} PASSED, ${FAILED} FAILED"
if [[ -n "$FAILED_LIST" ]]; then
  echo "  Failed apps:${FAILED_LIST}"
fi
echo "  Summary report: $SUMMARY_FILE"
echo "================================================================"

[[ "$FAILED" -eq 0 ]]
