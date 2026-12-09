#!/bin/sh
# PA-200 Community Script: Keepalived VRRP High-Availability Failover
set -eu
opkg update
opkg install keepalived

mkdir -p /etc/keepalived
cat > /etc/keepalived/keepalived.conf <<'CONF'
global_defs {
    router_id PA200_HA
}

vrrp_instance VI_PA200 {
    state MASTER
    interface vrrp0
    virtual_router_id 51
    priority 100
    advert_int 1
    authentication {
        auth_type PASS
        auth_pass pa200ha
    }
    virtual_ipaddress {
        169.254.250.1/24
    }
}
CONF

if ! grep -q "vrrp0" /etc/init.d/keepalived; then
	awk '/^start_service\(\)/ { print; print "\tip link show vrrp0 >/dev/null 2>&1 || { ip link add vrrp0 type veth peer name vrrp1 >/dev/null 2>&1 || true; ip link set vrrp0 up >/dev/null 2>&1 || true; ip link set vrrp1 up >/dev/null 2>&1 || true; }"; next } { print }' /etc/init.d/keepalived > /etc/init.d/keepalived.tmp
	mv /etc/init.d/keepalived.tmp /etc/init.d/keepalived
	chmod 755 /etc/init.d/keepalived
fi

uci -q set keepalived.globals.alt_config_file='/etc/keepalived/keepalived.conf'
uci -q commit keepalived

/etc/init.d/keepalived enable
/etc/init.d/keepalived restart

for _i in 1 2 3 4 5; do
	pidof keepalived >/dev/null 2>&1 && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Keepalived VRRP High Availability ===
Config : /etc/keepalived/keepalived.conf
NOTE: Safe sandbox VRRP instance binds isolated veth 'vrrp0' (169.254.250.1/24).
      Change 'interface vrrp0' to 'eth0' and set your LAN virtual_ipaddress for failover.
INFO
cat /root/PA200_APP_INFO.txt
