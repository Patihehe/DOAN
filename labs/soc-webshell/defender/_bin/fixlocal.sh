#!/bin/bash
cat > /home/ubuntu/muc-tieu.txt <<'TXT'
=== DIA CHI ===
Dashboard SIEM (Wazuh):   https://172.20.0.20
He A (VA tai day):        ssh analyst@172.20.0.10   (mat khau: analyst) ; ma nguon /var/www/html
He B (KHAI THAC lay flag): http://172.20.0.40        (chi HTTP)
Nop flag he B:            http://172.20.0.40/submit.php?flag=FLAG-xxxxxx
TXT
chmod 644 /home/ubuntu/muc-tieu.txt 2>/dev/null || true

exit 0
