#!/bin/bash

systemctl stop systemd-resolved 2>/dev/null || true
pkill -f dnsmasq 2>/dev/null || true

cat > /etc/dnsmasq.conf <<EOF
port=53
no-resolv
log-queries
log-facility=/var/log/exfiltrated_data.log
address=/attacker.com/127.0.0.1
EOF

dnsmasq -C /etc/dnsmasq.conf || true

while true; do
  sleep 30
done
