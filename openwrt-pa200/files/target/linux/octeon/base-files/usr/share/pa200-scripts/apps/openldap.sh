#!/bin/sh
# PA-200 Community Script: OpenLDAP Directory Server (LDAP/LDAPS)
set -eu
opkg update
opkg install openldap-server openldap-utils openssl-util

mkdir -p /var/openldap-data /etc/openldap/ssl /var/run
if [ ! -f /etc/openldap/ssl/ldap.crt ] || [ ! -f /etc/openldap/ssl/ldap.key ]; then
	openssl req -x509 -nodes -newkey rsa:2048 -days 3650 \
		-subj "/CN=ldap.pa200.local" \
		-keyout /etc/openldap/ssl/ldap.key \
		-out /etc/openldap/ssl/ldap.crt
	chmod 600 /etc/openldap/ssl/ldap.key
fi

cat > /etc/openldap/slapd.conf <<'CONF'
include		/etc/openldap/schema/core.schema
include		/etc/openldap/schema/cosine.schema
include		/etc/openldap/schema/inetorgperson.schema
pidfile		/var/run/slapd.pid
argsfile	/var/run/slapd.args

TLSCertificateFile	/etc/openldap/ssl/ldap.crt
TLSCertificateKeyFile	/etc/openldap/ssl/ldap.key

modulepath	/usr/lib/openldap
moduleload	back_mdb.la

database	config
database	mdb
maxsize		16777216
suffix		"dc=pa200,dc=local"
rootdn		"cn=admin,dc=pa200,dc=local"
rootpw		pa200ldap
directory	/var/openldap-data
index		objectClass	eq
database	monitor
CONF
chmod 600 /etc/openldap/slapd.conf

# Allow LAN access in addition to localhost and LDAPS
sed -i 's|ldap://localhost/|ldap:///|' /etc/init.d/ldap 2>/dev/null || true

/etc/init.d/ldap enable
/etc/init.d/ldap restart

for _i in 1 2 3 4 5 6; do
	netstat -tln 2>/dev/null | grep -q ":389" && break
	sleep 1
done

cat > /tmp/base.ldif <<'LDIF'
dn: dc=pa200,dc=local
objectClass: top
objectClass: dcObject
objectClass: organization
o: PA200 Homelab
dc: pa200

dn: ou=People,dc=pa200,dc=local
objectClass: organizationalUnit
ou: People

dn: ou=Groups,dc=pa200,dc=local
objectClass: organizationalUnit
ou: Groups
LDIF
ldapadd -x -H ldap://127.0.0.1 -D "cn=admin,dc=pa200,dc=local" -w pa200ldap -f /tmp/base.ldif || true
rm -f /tmp/base.ldif

cat > /root/PA200_APP_INFO.txt <<'INFO'
=== OpenLDAP Server ===
Ports   : 389/tcp (LDAP), 636/tcp (LDAPS)
Base DN : dc=pa200,dc=local
Bind DN : cn=admin,dc=pa200,dc=local
Password: pa200ldap (change rootpw in /etc/openldap/slapd.conf!)
Data Dir: /var/openldap-data
Test CLI: ldapsearch -x -H ldap://127.0.0.1 -b dc=pa200,dc=local
INFO
cat /root/PA200_APP_INFO.txt
