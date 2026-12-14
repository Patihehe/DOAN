#!/bin/bash
set -euo pipefail

PASS="${1:?Usage: bash make-soc-wazuh.sh <admin_password>}"
C="soc-ssh-defense.siem.student"

if ! docker ps --format '{{.Names}}' | grep -qx "$C"; then
  echo "LOI: container $C khong chay. Hay chay 'labtainer soc-ssh-defense' va doi Wazuh len truoc."
  exit 1
fi

echo ">> 1) Ngung nguon su kien (agent target + attacker)"
docker exec soc-ssh-defense.target.student systemctl stop wazuh-agent 2>/dev/null || true
docker exec soc-ssh-defense.attacker.student pkill -f attack.sh 2>/dev/null || true
sleep 8

echo ">> 2) Don du lieu lab (alerts, index, agent keys)"
docker exec "$C" bash -c '
  find /var/ossec/logs/alerts -type f -delete 2>/dev/null
  : > /var/ossec/logs/ossec.log 2>/dev/null
  rm -f /var/ossec/queue/rids/* /var/ossec/queue/agents-timestamp 2>/dev/null
  : > /var/ossec/etc/client.keys 2>/dev/null
' || true
docker exec "$C" curl -s -k -u "admin:$PASS" -X DELETE \
  'https://localhost:9200/wazuh-alerts-*,wazuh-archives-*,wazuh-monitoring-*,wazuh-statistics-*' >/dev/null 2>&1 || true

echo ">> 3) Cap quyen doc cho thu muc Wazuh & tat service"
docker exec "$C" bash -c '
  chmod -R o+rX /usr/share/wazuh-indexer /usr/share/wazuh-dashboard /etc/wazuh-indexer /etc/wazuh-dashboard 2>/dev/null
  systemctl stop wazuh-dashboard filebeat wazuh-manager wazuh-indexer 2>/dev/null
' || true
sleep 5

echo ">> 4) Lam gon anh nen"
docker exec "$C" bash -c '
  rm -rf /root/wz /root/wazuh-install-files* /root/*.tar /root/*.tar.gz \
         /var/lib/apt/lists/* /var/cache/apt/archives/*.deb \
         /tmp/* /var/tmp/* /usr/share/doc/* /usr/share/man/* \
         /var/labtainer/did_param /home/ubuntu/.local/.labname /home/ubuntu/.local/.email \
         /home/ubuntu/.local/.seed /home/ubuntu/.local/.container_name \
         /home/ubuntu/.local/.initialized /home/ubuntu/.local/.watermark /home/ubuntu/.local/zip/* \
         /home/ubuntu/.local/result/* 2>/dev/null
  apt-get clean 2>/dev/null
  find /var/log -type f -exec truncate -s 0 {} + 2>/dev/null
' || true

echo ">> 5) Commit & push len local registry"
docker commit "$C" soc-wazuh:latest
docker start registry 2>/dev/null || docker run -d -p 5000:5000 --restart=always --name registry registry:2
sleep 3
docker tag soc-wazuh:latest localhost:5000/soc-wazuh:latest
docker push localhost:5000/soc-wazuh:latest

printf '\n>> XONG. soc-wazuh da san sang:\n'
docker images | grep soc-wazuh
echo ">> Tiep theo: bash apply-shared-siem.sh && rebuild soc-ssh-defense"
