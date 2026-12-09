#!/bin/sh
# PA-200 Community Script: HAProxy 3.0 Reverse Proxy & L4/L7 Load Balancer
set -eu
opkg update
opkg install haproxy ca-bundle || {
	sleep 3
	opkg update
	opkg install haproxy ca-bundle
}

mkdir -p /var/lib/haproxy /etc/haproxy
cat > /etc/haproxy.cfg <<'CFG'
global
    maxconn 2048
    user nobody
    group nogroup
    daemon

defaults
    mode http
    timeout connect 5s
    timeout client  30s
    timeout server  30s

frontend http_in
    bind *:80
    default_backend local_welcome

backend local_welcome
    http-request return status 200 content-type text/html string "<html><body style='font-family:sans-serif;background:#0d1117;color:#e6edf3;padding:2rem;'><h1>PA-200 HAProxy 3.0 Ready</h1><p>Edit <code>/etc/haproxy.cfg</code> and open port <code>:8404</code> for live stats.</p></body></html>"

listen stats
    bind *:8404
    mode http
    stats enable
    stats uri /
    stats refresh 5s
CFG

/etc/init.d/haproxy enable
/etc/init.d/haproxy restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":8404" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== HAProxy 3.0 Load Balancer ===
Frontend : http://<container-ip>:80/
Stats UI : http://<container-ip>:8404/
Config   : /etc/haproxy.cfg
Verify   : haproxy -c -f /etc/haproxy.cfg
INFO
cat /root/PA200_APP_INFO.txt
