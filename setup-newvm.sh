#!/bin/bash
# ============================================================================
# setup-newvm.sh - Cai tron lo trinh SOC (13 bai) len 1 VM Labtainers moi.
#
#   Chay tren VM Labtainers (Linux), trong terminal da co bien $LABTAINER_DIR:
#       bash setup-newvm.sh
#
#   Tham so (tuy chon):
#       --url <link>     Link tai soc-wazuh.tar.gz (Drive/link truc tiep) neu may chua co file
#       --image <path>   Duong dan file anh nen co san (neu tu copy thu cong)
#       --symlink        Dung symlink thay vi copy lab (gon o, nhung mot so ban
#                        Labtainers khong ua symlink -> neu build loi thi bo co nay)
#       --prebuild       Dung san ca 13 bai luon (lau ~20-40', can phien desktop)
#       -h | --help
#
#   Script lam 4 viec:
#     1) Nap anh nen soc-wazuh + bat local registry (cong 5000)
#     2) Chep 12 bai co san thu muc vao $LABTAINER_DIR/labs
#     3) Sinh bai 11 (soc-detection-tuning) tu installer
#     4) Self-check -> bao "san sang"
# ============================================================================
set -eo pipefail

# ===================== CAU HINH (nguoi phat lab sua 1 lan) =====================
# Link tai anh nen soc-wazuh.tar.gz:
#   - Google Drive (vd https://drive.google.com/file/d/XXXX/view?usp=sharing)  -> tu dung gdown
#   - hoac link truc tiep .tar.gz (http/https)                                 -> tu dung wget/curl
# De TRONG neu muon nguoi dung tu copy file thu cong. Ghi de tam bang: --url <link>
IMAGE_URL="https://drive.google.com/file/d/13lZ-g1c8WbRHFbgGMfCG-6vVWCuu3qur/view?usp=sharing"
# (Tuy chon) sha256 cua file anh nen de kiem toan ven sau khi tai. De trong = bo qua.
IMAGE_SHA256=""
# ==============================================================================

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LABS_SRC="$SCRIPT_DIR/labs"
IMAGE_TAR=""
LINK_MODE="copy"
PREBUILD=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --image)   IMAGE_TAR="$2"; shift 2;;
    --url)     IMAGE_URL="$2"; shift 2;;
    --symlink) LINK_MODE="symlink"; shift;;
    --prebuild) PREBUILD=1; shift;;
    -h|--help)
      echo "Usage: bash setup-newvm.sh [--image <file>] [--url <link>] [--symlink] [--prebuild]"
      exit 0;;
    *) echo "Tham so khong hieu: $1"; exit 1;;
  esac
done

# Neu khong chi --image: tu tim soc-wazuh.tar(.gz) o cac cho hay dat.
IMG_SEARCH=(
  "$SCRIPT_DIR/soc-wazuh.tar.gz"  "$SCRIPT_DIR/soc-wazuh.tar"  "$SCRIPT_DIR/soc-wazuh.zip"
  "$PWD/soc-wazuh.tar.gz"         "$PWD/soc-wazuh.tar"         "$PWD/soc-wazuh.zip"
  "$HOME/soc-wazuh.tar.gz"        "$HOME/soc-wazuh.tar"        "$HOME/soc-wazuh.zip"
  "$HOME/Downloads/soc-wazuh.tar.gz" "$HOME/Downloads/soc-wazuh.tar" "$HOME/Downloads/soc-wazuh.zip"
)
if [[ -z "$IMAGE_TAR" ]]; then
  for p in "${IMG_SEARCH[@]}" \
           /media/sf_*/soc-wazuh.tar.gz /media/sf_*/soc-wazuh.tar /media/sf_*/soc-wazuh.zip \
           /mnt/hgfs/*/soc-wazuh.tar.gz /mnt/hgfs/*/soc-wazuh.tar /mnt/hgfs/*/soc-wazuh.zip; do
    [[ -f "$p" ]] && IMAGE_TAR="$p" && break
  done
fi

# Tai anh nen tu URL (Google Drive -> gdown; link truc tiep -> wget/curl). Ho tro resume.
download_image() {
  local url="$1" dest="$2"
  echo ">> Tai anh nen (~6GB) tu: $url"
  echo "   -> luu: $dest  (cho vai phut tuy mang)..."
  if [[ "$url" == *drive.google.com* || "$url" == *docs.google.com* ]]; then
    if ! python3 -c "import gdown" >/dev/null 2>&1; then
      echo ">> Cai gdown (de tai file lon tu Google Drive)..."
      python3 -m pip install --user -q gdown \
        || pip3 install --user -q gdown \
        || { echo "LOI: khong cai duoc gdown. Cai tay: python3 -m pip install --user gdown"; return 1; }
    fi
    python3 - "$url" "$dest" <<'PY'
import sys, gdown
gdown.download(sys.argv[1], sys.argv[2], fuzzy=True, quiet=False)
PY
  elif command -v wget >/dev/null 2>&1; then
    wget -c -O "$dest" "$url"
  elif command -v curl >/dev/null 2>&1; then
    curl -fL -C - -o "$dest" "$url"
  else
    echo "LOI: khong co gdown/wget/curl de tai."; return 1
  fi
  [[ -s "$dest" ]]
}

# 12 bai co san thu muc (bai 11 soc-detection-tuning sinh tu installer -> khong co o day)
LABS_COPY=(soc-onboarding soc-log-to-alert soc-baseline soc-ssh-defense soc-sqli-waf \
           soc-webshell soc-threathunt soc-dns-exfil soc-decoder soc-alert-triage \
           soc-privesc soc-shift-capstone)
LAB_GEN="soc-detection-tuning"
# Day du 13 bai theo thu tu lo trinh (de self-check + thong bao)
ALL_LABS=(soc-onboarding soc-log-to-alert soc-baseline soc-ssh-defense soc-sqli-waf \
          soc-webshell soc-threathunt soc-dns-exfil soc-decoder soc-alert-triage \
          soc-detection-tuning soc-privesc soc-shift-capstone)

echo "=================================================================="
echo " SETUP lo trinh SOC (13 bai) - Labtainers + Wazuh"
echo "=================================================================="

# ---------- 0) Kiem tra moi truong ----------
command -v docker >/dev/null 2>&1 || { echo "LOI: chua co docker."; exit 1; }
docker info >/dev/null 2>&1 || {
  echo "LOI: docker chua chay hoac khong co quyen."
  echo "     Thu: sudo usermod -aG docker \$USER  (roi dang xuat/dang nhap lai)"
  exit 1; }

if [[ -z "${LABTAINER_DIR:-}" ]]; then
  for d in "$HOME/labtainer/trunk" "$HOME/labtainer"; do
    [[ -d "$d/labs" ]] && LABTAINER_DIR="$d" && break
  done
fi
if [[ -z "${LABTAINER_DIR:-}" || ! -d "$LABTAINER_DIR/labs" ]]; then
  echo "LOI: khong xac dinh duoc LABTAINER_DIR (thu muc chua 'labs/')."
  echo "     Mo terminal Labtainers roi chay lai, hoac chi ro:"
  echo "         LABTAINER_DIR=~/labtainer/trunk bash setup-newvm.sh"
  exit 1
fi
export LABTAINER_DIR
echo ">> LABTAINER_DIR = $LABTAINER_DIR"
echo ">> Nguon lab     = $LABS_SRC"
echo ">> Che do chep   = $LINK_MODE"

if [[ "$(sysctl -n vm.max_map_count 2>/dev/null || echo 0)" -lt 262144 ]]; then
  echo ">> Tang vm.max_map_count=262144 cho wazuh-indexer..."
  sudo sysctl -w vm.max_map_count=262144 >/dev/null 2>&1 || true
  echo "vm.max_map_count=262144" | sudo tee /etc/sysctl.d/99-wazuh.conf >/dev/null 2>&1 || true
fi

# ---------- 1) Anh nen soc-wazuh + registry ----------
echo ""
echo "----- 1) Anh nen soc-wazuh -----"
if docker image inspect localhost:5000/soc-wazuh:latest >/dev/null 2>&1 \
   || docker image inspect soc-wazuh:latest >/dev/null 2>&1; then
  echo ">> Da co anh soc-wazuh - bo qua buoc load."
else
  # Chua co file local -> tu tai tu URL neu da cau hinh (IMAGE_URL hoac --url)
  if { [[ -z "$IMAGE_TAR" || ! -f "$IMAGE_TAR" ]]; } && [[ -n "$IMAGE_URL" ]]; then
    IMAGE_TAR="$SCRIPT_DIR/soc-wazuh.tar.gz"
    download_image "$IMAGE_URL" "$IMAGE_TAR" || { echo "LOI: tai anh nen that bai."; exit 1; }
  fi
  if [[ -z "$IMAGE_TAR" || ! -f "$IMAGE_TAR" ]]; then
    echo "LOI: khong co 'soc-wazuh.tar.gz' va chua cau hinh link tai."
    echo "   Cach 1 (khuyen nghi): nguoi phat lab dien IMAGE_URL o dau script,"
    echo "                         hoac chay:  bash setup-newvm.sh --url <link-tai>"
    echo "   Cach 2: tu tha file vao mot trong cac cho da tim:"
    echo "           $SCRIPT_DIR/ , $PWD/ , $HOME/ , $HOME/Downloads/ , /media/sf_*/ , /mnt/hgfs/*/"
    echo "   (File tao boi nguoi DA co lab: docker save soc-wazuh:latest | gzip > soc-wazuh.tar.gz)"
    exit 1
  fi
  if [[ -n "$IMAGE_SHA256" ]]; then
    echo ">> Kiem sha256 (toan ven file)..."
    got="$(sha256sum "$IMAGE_TAR" | awk '{print $1}')"
    [[ "$got" == "$IMAGE_SHA256" ]] || { echo "LOI: sha256 KHONG khop (file hong/tai thieu). Got: $got"; exit 1; }
    echo "   [OK] sha256 khop"
  fi
  echo ">> docker load tu: $IMAGE_TAR  (cho vai phut)..."
  # Tu nhan biet dinh dang theo NOI DUNG (khong phu thuoc duoi file): gzip / zip / tar tho
  if gzip -t "$IMAGE_TAR" >/dev/null 2>&1; then
    gunzip -c "$IMAGE_TAR" | docker load
  elif [[ "$(head -c2 "$IMAGE_TAR" 2>/dev/null)" == "PK" ]]; then
    echo ">> Phat hien file ZIP - giai nen lay .tar ben trong (can ~15GB trong tam)..."
    command -v unzip >/dev/null 2>&1 || sudo apt-get install -y unzip || sudo apt install -y unzip
    TMP_UNZIP="$(mktemp -d -p "$(dirname "$IMAGE_TAR")")"
    unzip -o "$IMAGE_TAR" -d "$TMP_UNZIP"
    INNER_TAR="$(find "$TMP_UNZIP" -maxdepth 2 -type f -name '*.tar' | head -1)"
    [[ -n "$INNER_TAR" ]] || { echo "LOI: trong ZIP khong tim thay file .tar"; rm -rf "$TMP_UNZIP"; exit 1; }
    docker load -i "$INNER_TAR"
    rm -rf "$TMP_UNZIP"
  else
    docker load -i "$IMAGE_TAR"
  fi
fi
docker tag soc-wazuh:latest localhost:5000/soc-wazuh:latest 2>/dev/null || true

if ! docker ps --format '{{.Names}}' | grep -qx registry; then
  echo ">> Bat local registry (cong 5000)..."
  docker start registry >/dev/null 2>&1 \
    || docker run -d -p 5000:5000 --restart=always --name registry registry:2 >/dev/null
  sleep 2
fi
echo ">> Push soc-wazuh len registry cuc bo..."
docker push localhost:5000/soc-wazuh:latest >/dev/null

# ---------- 2) Chep 12 bai co san thu muc ----------
echo ""
echo "----- 2) Chep lab vao $LABTAINER_DIR/labs -----"
for lab in "${LABS_COPY[@]}"; do
  src="$LABS_SRC/$lab"
  dst="$LABTAINER_DIR/labs/$lab"
  if [[ ! -d "$src" ]]; then echo "   ! bo qua $lab (khong thay $src)"; continue; fi
  rm -rf "$dst"
  if [[ "$LINK_MODE" == "symlink" ]]; then
    ln -s "$src" "$dst"; echo "   symlink $lab"
  else
    cp -r "$src" "$dst"; echo "   copy    $lab"
  fi
done

# ---------- 3) Sinh bai 11 (soc-detection-tuning) ----------
echo ""
echo "----- 3) Sinh bai 11 ($LAB_GEN) -----"
if [[ -f "$LABS_SRC/install-$LAB_GEN.sh" ]]; then
  bash "$LABS_SRC/install-$LAB_GEN.sh"
else
  echo "   ! khong thay $LABS_SRC/install-$LAB_GEN.sh - bo qua bai 11."
fi

# ---------- 4) Self-check ----------
echo ""
echo "----- 4) Kiem tra -----"
ok=1
if docker image inspect localhost:5000/soc-wazuh:latest >/dev/null 2>&1; then
  echo "   [OK] anh soc-wazuh"
else echo "   [X]  THIEU anh soc-wazuh"; ok=0; fi
if docker ps --format '{{.Names}}' | grep -qx registry; then
  echo "   [OK] registry cong 5000"
else echo "   [X]  registry khong chay"; ok=0; fi
miss=0
for lab in "${ALL_LABS[@]}"; do
  if [[ -f "$LABTAINER_DIR/labs/$lab/config/start.config" ]]; then :; else
    echo "   [X]  thieu lab $lab"; miss=$((miss+1)); ok=0
  fi
done
[[ $miss -eq 0 ]] && echo "   [OK] du 13 bai trong $LABTAINER_DIR/labs"

# ---------- 5) Prebuild (tuy chon) ----------
if [[ $PREBUILD -eq 1 && $ok -eq 1 ]]; then
  echo ""
  echo "----- 5) Prebuild 13 bai (lau, can phien desktop cho xterm) -----"
  cd "$LABTAINER_DIR"
  for lab in "${ALL_LABS[@]}"; do
    echo ">> build $lab ..."
    labtainer "$lab" </dev/null >/dev/null 2>&1 || echo "   ! loi build $lab (se build lai khi nguoi hoc chay)"
    stoplab "$lab" >/dev/null 2>&1 || true
  done
fi

# ---------- Ket ----------
echo ""
echo "=================================================================="
if [[ $ok -eq 1 ]]; then
  echo " SAN SANG. Nguoi hoc chay (tu terminal Labtainers):"
  echo "     labtainer soc-onboarding      # bai 1 - LAN DAU se build vai phut"
  echo "     checkwork soc-onboarding      # cham diem"
  echo "     stoplab   soc-onboarding      # dung"
  echo ""
  echo " Thu tu 13 bai:"
  echo "   1.onboarding 2.log-to-alert 3.baseline 4.ssh-defense 5.sqli-waf"
  echo "   6.webshell 7.threathunt 8.dns-exfil 9.decoder 10.alert-triage"
  echo "   11.detection-tuning 12.privesc 13.shift-capstone"
else
  echo " CHUA XONG - xem dong [X] o tren, sua roi chay lai script."
fi
echo "=================================================================="
[[ $ok -eq 1 ]]
