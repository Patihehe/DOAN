# Cài lộ trình SOC (13 bài) lên một VM Labtainers mới

Hướng dẫn cho **người nhận** để chạy trọn lộ trình 13 bài (Labtainers + Wazuh) trên VM của mình. Sau khi làm xong, chỉ việc gõ `labtainer <tên_bài>` để làm từng bài.

---

## 1. Chuẩn bị (3 thứ)

| Thứ cần có | Ghi chú |
|---|---|
| **VM Labtainers** (bản đầy đủ) | Đã cài Labtainers chính thức, có lệnh `labtainer` / `checkwork` / `stoplab` và biến `$LABTAINER_DIR`. Docker chạy được. Trống ~20–30 GB. |
| **Mã nguồn** (repo này) | `git clone https://github.com/Patihehe/DOAN ~/THI_DOAN` |
| **Ảnh nền `soc-wazuh.tar.gz`** (~6 GB) | Do người đã dùng lab gửi (qua USB / ổ mạng / Drive). Thả vào **home (`~`)** hoặc thư mục **`~/THI_DOAN`** — script tự tìm. |

> **Vì sao cần file ảnh riêng?** Container `siem` của mọi bài dùng chung ảnh nền `soc-wazuh` để tiết kiệm đĩa. Ảnh Docker **không đi theo git**, nên phải chuyển tay một lần. File tạo bằng:
> ```bash
> docker save soc-wazuh:latest | gzip > soc-wazuh.tar.gz
> ```

---

## 2. Cài đặt (một lệnh)

Mở **terminal Labtainers** (để `$LABTAINER_DIR` được set). Thả `soc-wazuh.tar.gz` vào home (`~`) hoặc thư mục `~/THI_DOAN`, rồi chạy **đúng 2 lệnh**:

```bash
cd ~/THI_DOAN
bash setup-newvm.sh
```

Script **tự tìm** `soc-wazuh.tar.gz` ở: thư mục repo, thư mục hiện tại, `~`, `~/Downloads`, và thư mục chia sẻ VirtualBox `/media/sf_*`. Sau đó tự động: nạp ảnh `soc-wazuh` + bật registry → chép 12 bài vào `labs/` → sinh bài 11 → kiểm tra và in **"SAN SANG"**.

Tuỳ chọn:
- Nếu để ảnh ở chỗ khác: `bash setup-newvm.sh --image /chỗ/khác/soc-wazuh.tar.gz`
- `bash setup-newvm.sh --symlink` — dùng symlink thay vì copy (gọn ổ; nếu build lỗi thì bỏ cờ này).
- `bash setup-newvm.sh --prebuild` — dựng sẵn cả 13 bài luôn (lâu ~20–40', cần phiên desktop) để người học bấm là vào ngay.

---

## 3. Làm bài

Từ terminal Labtainers (thư mục `labtainer-student`):

```bash
labtainer soc-onboarding      # bài 1  — LẦN ĐẦU mỗi bài sẽ BUILD vài phút rồi mới mở
checkwork soc-onboarding      # chấm điểm
stoplab   soc-onboarding      # dừng bài
```

**Thứ tự 13 bài:**

| # | Lệnh | | # | Lệnh |
|:-:|---|---|:-:|---|
| 1 | `labtainer soc-onboarding` | | 8 | `labtainer soc-dns-exfil` |
| 2 | `labtainer soc-log-to-alert` | | 9 | `labtainer soc-decoder` |
| 3 | `labtainer soc-baseline` | | 10 | `labtainer soc-alert-triage` |
| 4 | `labtainer soc-ssh-defense` | | 11 | `labtainer soc-detection-tuning` |
| 5 | `labtainer soc-sqli-waf` | | 12 | `labtainer soc-privesc` |
| 6 | `labtainer soc-webshell` | | 13 | `labtainer soc-shift-capstone` |
| 7 | `labtainer soc-threathunt` | | | |

**Đăng nhập Wazuh Dashboard:** mở Firefox trên máy `defender` → `https://172.20.0.20` → **admin / (mật khẩu ghi trong `read_first.txt` của bài)**. Mỗi bài khi khởi động sẽ hiện `read_first.txt` (đề bài) ở cửa sổ host.

---

## 4. Lỗi hay gặp

| Triệu chứng | Nguyên nhân & cách xử lý |
|---|---|
| Build `siem` báo *"image not found: localhost:5000/soc-wazuh"* | Chưa nạp ảnh nền. Chạy lại `setup-newvm.sh` (nó lo bước này). |
| Đăng nhập dashboard sai mật khẩu | Dùng **đúng ảnh `soc-wazuh` của nhóm** (mật khẩu admin đã "nướng" cố định khớp `read_first.txt`). Đừng tự dựng ảnh khác. |
| Agent trên dashboard **Disconnected** | Đợi 1–2' cho agent enroll lại; nếu vẫn lỗi, rebuild bài: `labtainer -r <tên_bài>`. |
| Build lỗi khi dùng `--symlink` | Bản Labtainers này không ưa symlink → chạy lại **không** có `--symlink` (mặc định là copy). |
| `setup-newvm.sh` báo thiếu `LABTAINER_DIR` | Mở terminal Labtainers, hoặc chạy `LABTAINER_DIR=~/labtainer/trunk bash setup-newvm.sh`. |

---

## 5. Ghi chú

- Lần **đầu** mỗi bài phải chờ `labtainer` **build** (vài phút); từ lần 2 mở nhanh. Muốn khỏi chờ: cài bằng `--prebuild`.
- Sửa Dockerfile/cấu hình rồi muốn build lại sạch: `labtainer -r <tên_bài>`.
- Ảnh Docker nằm **cục bộ từng VM** — mỗi VM phải nạp `soc-wazuh` một lần. Git chỉ mang **code**.
