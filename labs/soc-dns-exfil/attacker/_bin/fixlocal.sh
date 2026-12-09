#!/bin/bash
PW="$1"
echo "$PW" | sudo -S setsid bash /home/ubuntu/attack.sh >/home/ubuntu/attack.log 2>&1 < /dev/null &
exit 0
