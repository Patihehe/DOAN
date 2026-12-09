#!/bin/bash
set -euo pipefail
shopt -s nullglob

: "${LABTAINER_DIR:?LOI: chua co \$LABTAINER_DIR}"
HERE="$(cd -- "$(dirname -- "$0")" && pwd)"
APPLY_SCRIPT="$HERE/apply-shared-siem.sh"
[[ -f "$APPLY_SCRIPT" ]] || { echo "LOI: khong tim thay $APPLY_SCRIPT"; exit 1; }

LABS=()
for d in "$LABTAINER_DIR"/labs/*/; do
  lab="$(basename "$d")"
  [[ -f "$d/dockerfiles/Dockerfile.$lab.siem.student" ]] && LABS+=("$lab")
done

if (( ${#LABS[@]} == 0 )); then
  echo "Khong tim thay lab nao co container siem trong $LABTAINER_DIR/labs."
  exit 1
fi

echo ">> Ap image chung cho: ${LABS[*]}"
for lab in "${LABS[@]}"; do
  printf '\n======== %s ========\n' "$lab"
  bash "$APPLY_SCRIPT" "$lab"
done

printf '\n>> DA AP XONG. Chay rebuild:\n   cd "$LABTAINER_DIR/scripts/labtainer-student"\n'
printf '   rebuild %s\n' "${LABS[@]}"