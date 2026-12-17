# Lộ trình đào tạo SOC: 13 bài lab (Labtainers + Wazuh)

Hướng dẫn chi tiết dành cho sinh viên cài đặt và làm trọn bộ **13 bài lab** (Labtainers + Wazuh SIEM) trên máy ảo (VM) Labtainers mới. Thực hiện lần lượt từ **mục 0** đến **mục 5**. Khi gặp lỗi, tra cứu nhanh tại [mục 7](#7-lỗi-hay-gặp).

---

## 0. Yêu cầu hệ thống

| Thành phần | Yêu cầu |
|---|---|
| **Máy ảo (VM)** | VM Labtainers chính thức (hướng dẫn này minh họa trên VMware; VirtualBox tương tự) |
| **Ổ đĩa máy ảo** | **Khuyến nghị 80 GB** (tối thiểu 70 GB) |
| **RAM máy ảo** | **8 GB** trở lên; mỗi lần chỉ chạy **1 bài lab** |
| **Kết nối mạng** | Có Internet (cần tải ảnh nền ~4,6–6 GB cho lần cài đầu tiên) |
| **Thời gian cài** | Khoảng 40–90 phút, tùy tốc độ mạng và tốc độ ổ đĩa (SSD nhanh hơn đáng kể) |

> **Lưu ý:** Nên tắt chế độ *Sleep / Hibernate* trên máy thật trong suốt quá trình tải và nạp ảnh Docker để tránh bị ngắt giữa chừng.

---

## 1. Kiểm tra và mở rộng ổ đĩa

Thực hiện bước này **trước khi tải ảnh nền**, để tránh lỗi đầy đĩa (`no space left on device`) giữa chừng.

```bash
df -h /
```

Cột `Avail` cần còn **từ 45 GB trở lên** (đủ chỗ cho file nén ~5 GB + file giải nén tạm ~15 GB + ảnh Docker sau khi nạp ~16 GB + không gian build lab). Nếu dung lượng trống chưa đủ, mở rộng ổ đĩa như sau:

1. Tắt hẳn máy ảo:
   ```bash
   sudo poweroff
   ```
2. Trong **VMware**: mở **VM → Settings → Hard Disk → Expand**, nhập **`80`** (GB) rồi bấm **Expand**.
   *(Nếu nút Expand bị mờ, hãy mở Snapshot Manager và xóa các snapshot cũ trước).*
3. Bật lại máy ảo và kiểm tra bảng phân vùng:
   ```bash
   lsblk
   ```
4. Nếu phân vùng gắn vào `/` là `sda2` và nằm **ở vị trí cuối cùng** trên đĩa `sda`, chạy lần lượt:
   ```bash
   sudo apt update
   sudo apt install -y cloud-guest-utils
   sudo growpart /dev/sda 2
   sudo resize2fs /dev/sda2
   df -h /
   ```

> **Cảnh báo:** Nếu kết quả `lsblk` có cấu trúc khác (ví dụ còn phân vùng `sda3` hoặc swap nằm phía sau `sda2`), **dừng lại** và báo giảng viên hỗ trợ trước khi thao tác phân vùng.

---

## 2. Cài công cụ tải ảnh nền (`gdown`)

Cài đặt `git`, `python3-pip` và đúng phiên bản `gdown==5.2.0` để script tải ảnh nền từ Google Drive ổn định:

```bash
sudo apt update
sudo apt install -y python3-pip git
python3 -m pip install --user --break-system-packages "gdown==5.2.0"
export PATH="$HOME/.local/bin:$PATH"
```

- **Bắt buộc dùng đúng `gdown==5.2.0`**: phiên bản cũ hơn có thể gây lỗi `download() got an unexpected keyword argument 'fuzzy'`.
- Cờ `--break-system-packages` cần cho Ubuntu dùng Python 3.12+. Nếu máy ảo dùng Ubuntu/Python cũ hơn và báo không nhận cờ này, hãy bỏ `--break-system-packages` đi và chạy lại.

---

## 3. Tải mã nguồn về máy ảo

```bash
git clone https://github.com/Patihehe/DOAN ~/THI_DOAN
```

---

## 4. Chạy script cài đặt tự động

Mở **terminal Labtainers** (để có sẵn biến môi trường `$LABTAINER_DIR`), rồi chạy:

```bash
cd ~/THI_DOAN
bash setup-newvm.sh
```

Script `setup-newvm.sh` sẽ tự động thực hiện 4 bước:
1. Tải ảnh nền `soc-wazuh.tar.gz` từ Google Drive (khoảng 4,6–6 GB).
2. Giải nén (tệp `.tar` tạm khoảng 15 GB) và nạp vào Docker (`docker load`, ảnh khoảng 16 GB).
3. Khởi động local Docker registry (cổng `5000`), đẩy ảnh `localhost:5000/soc-wazuh:latest`, chép 12 bài lab và sinh bài 11 (`soc-detection-tuning`) vào `$LABTAINER_DIR/labs`.
4. Tự kiểm tra toàn bộ thành phần và in thông báo **`SAN SANG`**.

> **Quan trọng:** Hai giai đoạn giải nén (`inflating`) và nạp layer (`Loading layer`) mất khá nhiều thời gian và trông như đứng yên. **Tuyệt đối không bấm `Ctrl+C`.**
> Muốn theo dõi tiến độ thực tế, mở một cửa sổ terminal khác và chạy:
> ```bash
> watch -n 5 'ls -lh ~/THI_DOAN/tmp.*/ ; df -h /'
> ```

### Trường hợp đã có sẵn file ảnh nền
Nếu bạn đã tải sẵn file `soc-wazuh.tar.gz` (hoặc chép từ máy khác / thư mục chia sẻ VM), truyền trực tiếp đường dẫn để bỏ qua bước tải mạng:

```bash
bash setup-newvm.sh --image ~/THI_DOAN/soc-wazuh.tar.gz
```
*(Script cũng tự động dò tìm file `soc-wazuh.tar.gz` / `.tar` / `.zip` tại `~/THI_DOAN/`, `~/`, `~/Downloads/`, `/media/sf_*/`, `/mnt/hgfs/*/`).*

### Kiểm tra sau khi cài đặt xong

```bash
docker images | grep -E "soc|registry"   # phải thấy soc-wazuh, localhost:5000/soc-wazuh và registry
docker ps | grep registry                # container registry phải ở trạng thái Up
```

---

## 5. Làm bài và chấm điểm

Chuyển vào thư mục làm bài của sinh viên:

```bash
cd ~/labtainer/labtainer-student
```

### Lần đầu tiên mở một bài lab
Cần build ảnh cho bài đó bằng `rebuild` (mất khoảng 2–5 phút; build xong bài sẽ tự động khởi động):

```bash
~/labtainer/trunk/scripts/labtainer-student/bin/rebuild soc-onboarding
```

### Từ lần mở thứ hai trở đi

```bash
labtainer soc-onboarding      # mở bài lab
checkwork soc-onboarding      # tự kiểm tra & chấm điểm
stoplab   soc-onboarding      # dừng bài và đóng gói kết quả
```

> **Lưu ý:** Sau khi làm xong một bài, luôn chạy `stoplab <tên_bài>` để giải phóng RAM trước khi mở bài tiếp theo.

### Danh sách & thứ tự 13 bài trong lộ trình

| # | Tên bài lab | # | Tên bài lab |
|:-:|---|:-:|---|
| 1 | `soc-onboarding` | 8 | `soc-dns-exfil` |
| 2 | `soc-log-to-alert` | 9 | `soc-decoder` |
| 3 | `soc-baseline` | 10 | `soc-alert-triage` |
| 4 | `soc-ssh-defense` | 11 | `soc-detection-tuning` |
| 5 | `soc-sqli-waf` | 12 | `soc-privesc` |
| 6 | `soc-webshell` | 13 | `soc-shift-capstone` |
| 7 | `soc-threathunt` | | |

### Truy cập Wazuh Dashboard
1. Đọc kỹ đề bài trong tệp `read_first.txt` (tự động hiển thị trên terminal host khi khởi động bài).
2. Trên máy `defender`, mở Firefox và truy cập `https://172.20.0.20` (bỏ qua cảnh báo chứng chỉ tự ký nếu có).
3. Đăng nhập bằng tài khoản `admin` và mật khẩu được ghi trong `read_first.txt`.

---

## 6. Các tùy chọn của `setup-newvm.sh`

| Tùy chọn | Công dụng |
|---|---|
| `--url <link>` | Tải ảnh nền từ đường dẫn khác (Google Drive hoặc link tải trực tiếp HTTP/HTTPS) |
| `--image <đường_dẫn>` | Chỉ định trực tiếp tệp ảnh nền `.tar.gz` / `.tar` / `.zip` có sẵn trên máy |
| `--symlink` | Tạo symlink thay vì copy thư mục lab để tiết kiệm đĩa (nếu build lỗi, chạy lại bỏ tùy chọn này) |
| `--prebuild` | Build sẵn toàn bộ 13 bài ngay sau khi cài (mất 20–40 phút, tốn thêm đĩa, cần chạy trong phiên desktop) |
| `-h` / `--help` | Hiển thị hướng dẫn cú pháp lệnh |

---

## 7. Lỗi hay gặp và cách khắc phục

| Thông báo / Hiện tượng | Cách xử lý |
|---|---|
| `No module named pip` hoặc `pip3: command not found` | Chạy `sudo apt update && sudo apt install -y python3-pip` |
| `externally-managed-environment` khi chạy `pip` | Thêm cờ `--break-system-packages` vào lệnh cài `gdown` như ở mục 2 |
| `download() got an unexpected keyword argument 'fuzzy'` | Cài lại đúng phiên bản: `python3 -m pip install --user --break-system-packages "gdown==5.2.0"` |
| `setup-newvm.sh: No such file or directory` | Chưa vào đúng thư mục chứa mã nguồn; chạy `cd ~/THI_DOAN` trước |
| Script báo không tìm thấy `LABTAINER_DIR` | Mở terminal Labtainers hoặc truyền biến trực tiếp: `LABTAINER_DIR=~/labtainer/trunk bash setup-newvm.sh` |
| Tải từ Google Drive bị lỗi hoặc `quota exceeded` | Tải tệp bằng trình duyệt, lưu vào `~/THI_DOAN/soc-wazuh.tar.gz`, rồi chạy lại với `--image ~/THI_DOAN/soc-wazuh.tar.gz` |
| `no space left on device` | Đợi script dừng hẳn, xóa thư mục tạm `rm -rf ~/THI_DOAN/tmp.*`, mở rộng ổ đĩa theo mục 1 rồi chạy lại với `--image` |
| `Unable to reach DockerHub` / `Could not find image info for siem` | Bài lab chưa được build lần đầu. Chạy lệnh `rebuild` ở mục 5 (`labtainer -r` **không** tự build ảnh mới) |
| `image not found: localhost:5000/soc-wazuh` | Ảnh nền chưa nạp xong hoặc registry chưa chạy. Chạy lại `bash setup-newvm.sh` |
| `ping registry-1.docker.io` mất 100% gói tin | DockerHub chặn ICMP ping nên không đồng nghĩa mất mạng. Kiểm tra bằng `curl -I https://registry-1.docker.io/v2/`; trả về HTTP `401` là kết nối bình thường |
| Đăng nhập Wazuh Dashboard báo sai mật khẩu | Kiểm tra lại mật khẩu trong `read_first.txt` của bài. Bắt buộc dùng đúng ảnh `soc-wazuh` do nhóm cung cấp |
| Agent trên Dashboard báo `Disconnected` | Chờ 1–2 phút để agent tự kết nối lại. Nếu vẫn không lên, làm mới bài bằng `labtainer -r <tên_bài>` (lưu ý: trạng thái làm bài sẽ đặt lại từ đầu) |
| Build lỗi khi dùng `--symlink` | Phiên bản Labtainers hiện tại không hỗ trợ symlink cho lab; chạy lại `bash setup-newvm.sh` không kèm `--symlink` |

### Lưu ý quan trọng
- **Sau mỗi bài lab nên ** chạy `docker system prune -a` hoặc `docker image prune -a`, để dọn dẹp disk phát sinh từ các image của bài trước 
- Nên lưu dự phòng một bản `soc-wazuh.tar.gz` trên máy thật hoặc USB để tái sử dụng nếu cần cài lại máy ảo.
