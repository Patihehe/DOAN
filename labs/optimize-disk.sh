#!/bin/bash
set -euo pipefail

echo "=== Dung luong truoc khi don ==="
docker system df

printf '\n>> [AUTO] Xoa image rac (dangling)\n'
docker image prune -f

printf '\n=== Dung luong sau khi don ===\n'
docker system df

cat <<'EOF'

=== TUY CHON (chay thu cong neu can) ===
(A) Xoa container da dung (mat trang thai lab dang do):
    docker container prune -f

(B) Xoa base image Labtainers khong dung (~8GB):
    docker rmi labtainers/labtainer.wireshark2 labtainers/labtainer.wireshark \
               labtainers/labtainer.netmon labtainers/labtainer.tap \
               labtainers/labtainer.java labtainers/labtainer.lamp \
               labtainers/labtainer.firefox labtainers/labtainer.centos 2>/dev/null

(C) Xoa build cache va image .student.tmp:
    docker builder prune -f
    docker images --format '{{.Repository}}:{{.Tag}}' | grep -E '\.student\.tmp$' | xargs -r -n1 docker rmi
EOF
