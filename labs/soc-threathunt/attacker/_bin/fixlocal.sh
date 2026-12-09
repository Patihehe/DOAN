#!/bin/bash
setsid python3 /home/ubuntu/listen.py >/home/ubuntu/c2.log 2>&1 < /dev/null &
exit 0
