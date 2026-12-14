#!/bin/bash
set -euo pipefail

: "${LABTAINER_DIR:?LOI: chua co \$LABTAINER_DIR}"
LABNAME="${1:-soc-ssh-defense}"
LAB="$LABTAINER_DIR/labs/$LABNAME"
DF="$LAB/dockerfiles/Dockerfile.$LABNAME.siem.student"
FX="$LAB/siem/_bin/fixlocal.sh"
[[ -f "$DF" ]] || { echo "LOI: khong thay $DF"; exit 1; }

echo ">> Lab: $LABNAME"
[[ -f "$DF.bak" ]] || cp "$DF" "$DF.bak" 2>/dev/null || true
[[ -f "$FX.bak" ]] || cp "$FX" "$FX.bak" 2>/dev/null || true

cat > "$DF" <<'SIEM_DF'
ARG registry
FROM localhost:5000/soc-wazuh:latest

ARG lab
ARG labdir
ARG imagedir
ARG user_name
ARG password
ARG apt_source
ARG version
LABEL version=$version
ENV APT_SOURCE $apt_source
RUN /usr/bin/apt-source.sh

RUN echo 'ubuntu ALL=(ALL) NOPASSWD: /bin/cat /var/ossec/logs/alerts/alerts.log, /usr/bin/cat /var/ossec/logs/alerts/alerts.log, /var/ossec/bin/agent_control' > /etc/sudoers.d/labtainer-wazuh \
    && chmod 440 /etc/sudoers.d/labtainer-wazuh

ENV TZ=Asia/Ho_Chi_Minh
RUN DEBIAN_FRONTEND=noninteractive apt-get update && apt-get install -y --no-install-recommends tzdata \
    && ln -snf /usr/share/zoneinfo/$TZ /etc/localtime && echo "$TZ" > /etc/timezone \
    && rm -rf /var/lib/apt/lists/* || true

RUN printf '%s\n' \
  '#!/bin/bash' \
  'for u in wazuh-indexer wazuh-dashboard; do' \
  '  id "$u" >/dev/null 2>&1 || continue' \
  '  chown -R "$u:$u" /usr/share/$u /var/lib/$u /var/log/$u /etc/$u /run/$u 2>/dev/null' \
  'done' \
  'rm -f /var/ossec/queue/rids/* /var/ossec/etc/client.keys /var/ossec/queue/agents-timestamp 2>/dev/null' \
  'exec /sbin/init --log-target=journal 3>&1' \
  > /entrypoint.sh && chmod +x /entrypoint.sh

ADD $labdir/$imagedir/sys_tar/sys.tar /
ADD $labdir/sys_$lab.tar.gz /

RUN id -u $user_name >/dev/null 2>&1 || useradd -ms /bin/bash $user_name
RUN echo "$user_name:$password" | chpasswd
RUN adduser $user_name sudo

USER $user_name
ENV HOME /home/$user_name

ADD $labdir/$imagedir/home_tar/home.tar $HOME
RUN rm -f $HOME/home.tar
ADD $labdir/$lab.tar.gz $HOME

USER root
RUN rm -rf /var/labtainer/did_param /home/$user_name/.local/.email /home/$user_name/.local/.seed /home/$user_name/.local/.container_name /home/$user_name/.local/.initialized /home/$user_name/.local/.watermark /home/$user_name/.local/zip /home/$user_name/.local/result \
    && mkdir -p /home/$user_name/.local/result /home/$user_name/.local/zip && echo "__LABNAME__" > /home/$user_name/.local/.labname \
    && chown -R $user_name:$user_name /home/$user_name/.local 2>/dev/null || true
RUN for s in wazuh-indexer wazuh-manager; do \
      mkdir -p /etc/systemd/system/$s.service.d && \
      printf '[Service]\nTimeoutStartSec=300\nRestart=on-failure\nRestartSec=10\n' > /etc/systemd/system/$s.service.d/override.conf; \
    done
CMD ["/entrypoint.sh"]
SIEM_DF

cat > "$FX" <<'SIEM_FIX'
#!/bin/bash
exit 0
SIEM_FIX

chmod +x "$FX"
sed -i "s/__LABNAME__/$LABNAME/g" "$DF"
sed -i 's/\r$//' "$FX" "$DF"

printf '>> Done. Da doi siem cua "%s" -> FROM soc-wazuh (backup: *.bak).\n' "$LABNAME"
printf '>> Tiep theo: cd "$LABTAINER_DIR/scripts/labtainer-student" && rebuild %s\n' "$LABNAME"
