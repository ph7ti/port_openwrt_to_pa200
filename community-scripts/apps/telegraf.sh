#!/bin/sh
# PA-200 Community Script: Telegraf Telemetry & Metrics Agent
set -eu
opkg update
opkg install telegraf-full

cat > /etc/telegraf.conf <<'CONF'
[agent]
  interval = "5s"
  round_interval = true
  metric_batch_size = 1000
  metric_buffer_limit = 10000
  flush_interval = "5s"
  hostname = "pa200-telegraf"

[[inputs.cpu]]
  percpu = true
  totalcpu = true

[[inputs.mem]]

[[inputs.disk]]
  ignore_fs = ["tmpfs", "devtmpfs", "devfs", "overlay"]

[[inputs.net]]

[[inputs.system]]

[[outputs.prometheus_client]]
  listen = ":9273"
  path = "/metrics"
CONF

/etc/init.d/telegraf enable
/etc/init.d/telegraf restart

for _i in $(seq 1 12); do
	netstat -tln 2>/dev/null | grep -q ":9273" && break
	sleep 1
done
sleep 6

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== Telegraf Telemetry Agent ===
Metrics HTTP : http://<container-ip>:9273/metrics (Prometheus endpoint)
Config       : /etc/telegraf.conf
NOTE: Add [[outputs.influxdb_v2]] in /etc/telegraf.conf to push to InfluxDB.
INFO
cat /root/PA200_APP_INFO.txt
