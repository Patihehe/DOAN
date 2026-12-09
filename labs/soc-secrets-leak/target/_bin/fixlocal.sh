#!/bin/bash
PW="$1"
S(){ echo "$PW" | sudo -S "$@"; }

S bash /home/ubuntu/setup_app.sh > /tmp/setup_app.log 2>&1

CONF=/var/ossec/etc/ossec.conf
LF_ACC='<localfile><log_format>apache</log_format><location>/var/log/apache2/access.log</location></localfile>'
LF_AUTH='<localfile><log_format>syslog</log_format><location>/var/log/webapp/auth.log</location></localfile>'
FIM='<directories realtime="yes" check_all="yes">/var/www/html,/var/www/app</directories>'
LF="$LF_AUTH"
S grep -q 'apache2/access.log' "$CONF" || LF="${LF_ACC}${LF_AUTH}"
S sed -i "0,/<\/ossec_config>/ s#</ossec_config>#${LF}</ossec_config>#" "$CONF" >> /tmp/agent_cfg.log 2>&1
S sed -i "s#<syscheck>#<syscheck>\n    ${FIM}#" "$CONF" >> /tmp/agent_cfg.log 2>&1
S sed -i '/<sca>/,/<\/sca>/ s#<enabled>yes</enabled>#<enabled>no</enabled>#' "$CONF" >> /tmp/agent_cfg.log 2>&1
S systemctl restart wazuh-agent >> /tmp/agent_cfg.log 2>&1 || S service wazuh-agent restart >> /tmp/agent_cfg.log 2>&1 || true
