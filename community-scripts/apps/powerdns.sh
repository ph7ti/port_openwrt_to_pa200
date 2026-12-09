#!/bin/sh
# PA-200 Community Script: PowerDNS Authoritative Server (SQLite3 + REST API)
set -eu
opkg update
opkg install pdns pdns-backend-sqlite3 pdns-tools sqlite3-cli || {
	sleep 3
	opkg update
	opkg install pdns pdns-backend-sqlite3 pdns-tools sqlite3-cli
}

mkdir -p /srv/pdns /etc/powerdns /var/run/pdns

if [ ! -f /srv/pdns/pdns.sqlite3 ]; then
	SCHEMA="$(find /usr/share -name '*sqlite3*.sql' 2>/dev/null | head -n 1 || true)"
	if [ -n "$SCHEMA" ] && [ -f "$SCHEMA" ]; then
		sqlite3 /srv/pdns/pdns.sqlite3 < "$SCHEMA"
	else
		sqlite3 /srv/pdns/pdns.sqlite3 <<'SQL'
PRAGMA foreign_keys = 1;
CREATE TABLE domains (
  id                    INTEGER PRIMARY KEY,
  name                  VARCHAR(255) NOT NULL COLLATE NOCASE,
  master                VARCHAR(128) DEFAULT NULL,
  last_check            INTEGER DEFAULT NULL,
  type                  VARCHAR(8) NOT NULL,
  notified_serial       INTEGER DEFAULT NULL,
  account               VARCHAR(40) DEFAULT NULL,
  options               VARCHAR(65535) DEFAULT NULL,
  catalog               VARCHAR(255) DEFAULT NULL
);
CREATE UNIQUE INDEX name_index ON domains(name);
CREATE INDEX catalog_idx ON domains(catalog);
CREATE TABLE records (
  id                    INTEGER PRIMARY KEY,
  domain_id             INTEGER DEFAULT NULL,
  name                  VARCHAR(255) DEFAULT NULL,
  type                  VARCHAR(10) DEFAULT NULL,
  content               VARCHAR(65535) DEFAULT NULL,
  ttl                   INTEGER DEFAULT NULL,
  prio                  INTEGER DEFAULT NULL,
  disabled              BOOLEAN DEFAULT 0,
  ordername             VARCHAR(255),
  auth                  BOOL DEFAULT 1,
  FOREIGN KEY(domain_id) REFERENCES domains(id) ON DELETE CASCADE ON UPDATE CASCADE
);
CREATE INDEX records_lookup_idx ON records(name, type);
CREATE INDEX records_lookup_id_idx ON records(domain_id, name, type);
CREATE INDEX records_order_idx ON records(domain_id, ordername);
CREATE TABLE supermasters (
  ip                    VARCHAR(64) NOT NULL,
  nameserver            VARCHAR(255) NOT NULL COLLATE NOCASE,
  account               VARCHAR(40) NOT NULL
);
CREATE UNIQUE INDEX ip_nameserver_pk ON supermasters(ip, nameserver);
CREATE TABLE comments (
  id                    INTEGER PRIMARY KEY,
  domain_id             INTEGER NOT NULL,
  name                  VARCHAR(255) NOT NULL,
  type                  VARCHAR(10) NOT NULL,
  modified_at           INT NOT NULL,
  account               VARCHAR(40) DEFAULT NULL,
  comment               VARCHAR(65535) NOT NULL,
  FOREIGN KEY(domain_id) REFERENCES domains(id) ON DELETE CASCADE ON UPDATE CASCADE
);
CREATE INDEX comments_idx ON comments(domain_id, name, type);
CREATE INDEX comments_order_idx ON comments(domain_id, modified_at);
CREATE TABLE domainmetadata (
 id                     INTEGER PRIMARY KEY,
 domain_id              INT NOT NULL,
 kind                   VARCHAR(32) COLLATE NOCASE,
 content                TEXT,
 FOREIGN KEY(domain_id) REFERENCES domains(id) ON DELETE CASCADE ON UPDATE CASCADE
);
CREATE INDEX domainmetaidindex ON domainmetadata(domain_id);
CREATE TABLE cryptokeys (
 id                     INTEGER PRIMARY KEY,
 domain_id              INT NOT NULL,
 flags                  INT NOT NULL,
 active                 BOOL,
 published              BOOL DEFAULT 1,
 content                TEXT,
 FOREIGN KEY(domain_id) REFERENCES domains(id) ON DELETE CASCADE ON UPDATE CASCADE
);
CREATE INDEX domainidindex ON cryptokeys(domain_id);
CREATE TABLE tsigkeys (
 id                     INTEGER PRIMARY KEY,
 name                   VARCHAR(255) COLLATE NOCASE,
 algorithm              VARCHAR(50) COLLATE NOCASE,
 secret                 VARCHAR(255)
);
CREATE UNIQUE INDEX namealgoindex ON tsigkeys(name, algorithm);
SQL
	fi
fi

cat > /etc/powerdns/pdns.conf <<'CONF'
launch=gsqlite3
gsqlite3-database=/srv/pdns/pdns.sqlite3
local-address=0.0.0.0
local-port=53
api=yes
api-key=pa200-pdns-api
webserver=yes
webserver-address=0.0.0.0
webserver-port=8081
webserver-allow-from=127.0.0.1,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16
CONF

# Ensure powerdns user (if present) can read/write SQLite DB
if grep -q '^pdns:' /etc/passwd 2>/dev/null; then
	chown -R pdns:pdns /srv/pdns /var/run/pdns
fi

/etc/init.d/pdns enable
/etc/init.d/pdns restart

for _i in 1 2 3 4 5 6 7 8; do
	netstat -tln 2>/dev/null | grep -q ":8081" && netstat -uln 2>/dev/null | grep -q ":53" && break
	sleep 1
done

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== PowerDNS Authoritative Server ===
DNS Port : 53/udp & 53/tcp
Web/API  : http://<container-ip>:8081/
API Key  : pa200-pdns-api  (change in /etc/powerdns/pdns.conf)
Database : /srv/pdns/pdns.sqlite3
CLI      : pdnsutil list-all-zones
INFO
cat /root/PA200_APP_INFO.txt
