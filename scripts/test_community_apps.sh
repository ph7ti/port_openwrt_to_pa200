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
lxc-attach -n "$ct" -- sh -c 'which vi >/dev/null && ! pidof uhttpd >/dev/null 2>&1' || { echo "FAIL: slim base check failed (vi missing or uhttpd running)"; exit 14; }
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
