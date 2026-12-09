#!/bin/bash
if [ ! -f /home/ubuntu/answers.txt ]; then
cat > /home/ubuntu/answers.txt <<'TXT'
# ===== BAI LAM - Bai 2: Tu log -> alert =====
# Dien dap an ngay sau dau '=' (giu nguyen dinh dang C1= ...). Chi 1 gia tri (so) moi dong.
# Luu file lai sau khi dien, roi chay 'checkwork'.
C1=
C2=
C3=
C4=
C5=
C6=
C7=
C8=
TXT
chown ubuntu:ubuntu /home/ubuntu/answers.txt 2>/dev/null || true
chmod 644 /home/ubuntu/answers.txt 2>/dev/null || true
fi
exit 0
