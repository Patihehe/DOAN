# Bài 3 — Chặng 0: `soc-baseline` — Baseline & Bất thường ("Ngửi ra cái lạ")

## 1. Thông tin chung

| Thuộc tính | Chi tiết |
| :--- | :--- |
| **Mã bài lab** | `soc-baseline` |
| **Chặng** | Chặng 0 — Nền tảng phân tích SIEM (bài khép Chặng 0) |
| **Thời lượng ước tính** | ~75 phút |
| **Độ khó** | Cơ bản (chuyển từ đọc cảnh báo sang tự phân tích hành vi) |
| **Số container** | 2 (`siem` ẩn, `defender` hiển thị) |
| **Kỹ năng chính** | Phân tích đường cơ sở (Baseline), phát hiện bất thường theo hành vi (Anomaly Detection — năng lực A4), lọc & thống kê trên Wazuh Discover (Date Histogram, Top Values), trực quan hóa dữ liệu (Visualization) |
| **MITRE ATT&CK (ánh xạ hành vi)** | **T1078** (Valid Accounts — đăng nhập ngoài giờ bằng tài khoản hợp lệ, một tài khoản đăng nhập từ nhiều IP công cộng lạ); **T1041 / T1071** (hành vi kết nối outbound khối lượng lớn bất thường gợi dấu hiệu rò rỉ dữ liệu hoặc liên lạc C2). *Lưu ý: dữ liệu log mô phỏng ở mức `rule.level = 3`, không gắn sẵn trường `rule.mitre`.* |

---

## 2. Mục tiêu học tập

Sau khi hoàn thành bài lab, người học có thể:

1. **Phân biệt hai phương pháp phát hiện**: Hiểu rõ sự khác biệt giữa phát hiện theo chữ ký/dấu hiệu có sẵn (*signature-based*) và phát hiện theo hành vi lệch đường cơ sở (*baseline / anomaly-based*).
2. **Thiết lập góc nhìn dài hạn trên SIEM**: Biết điều chỉnh khung thời gian quan sát (`Last 7 days`) trên Wazuh Dashboard để nhận diện quy luật vận hành bình thường thay vì chỉ xem cảnh báo tức thời.
3. **Khai thác thống kê trực quan trong Discover**: Sử dụng **Date Histogram** để phát hiện bất thường theo trục thời gian (đăng nhập rạng sáng) và **Top Values** để phát hiện ngoại lệ theo tần suất (`data.srcuser`, `data.srcip`).
4. **Truy tìm 3 nhóm bất thường không có cảnh báo đỏ**: Tự xác định các dấu vết nghi vấn ẩn trong nền log thông tin (`rule.level = 3`) mà hệ thống không đánh dấu cảnh báo nghiêm trọng.
5. **Xây dựng biểu đồ minh chứng**: Tạo và lưu tối thiểu 2 biểu đồ cột (*Bar chart*) sử dụng tổng hợp *Date Histogram* và *Terms* trên Wazuh Dashboard để trực quan hóa phát hiện.

---

## 3. Bối cảnh & câu chuyện tại Công ty X

Tiếp nối Bài 1 (đếm số liệu) và Bài 2 (đọc hiểu cảnh báo), học viên đảm nhận vai trò **SOC Analyst** tại **Công ty X** (mạng nội bộ `172.20.0.0/24`). Khác với hai bài đầu, trong ca trực hôm nay hệ thống Wazuh **không có bất kỳ cảnh báo đỏ mức cao nào chỉ điểm sẵn**.

Người học được bàn giao kho nhật ký vận hành kéo dài **7 ngày** từ hai hệ thống của Công ty X:
- Máy chủ ứng dụng `app-01` (nhật ký xác thực SSH `/var/log/auth.log`).
- Tường lửa `fw-01` (nhật ký kết nối đi ra ngoài `/var/log/firewall.log`).

**Đường cơ sở (Baseline) bình thường của Công ty X:**
- **Đăng nhập SSH (`app-01`)**: Chỉ diễn ra trong giờ hành chính (**08:00–17:59**), xuất phát từ dải IP nội bộ quen thuộc (`172.20.0.x`), mỗi tài khoản nhân viên chỉ sử dụng từ 1 đến 2 IP cố định.
- **Kết nối ra ngoài (`fw-01`)**: Mỗi máy nội bộ chỉ phát sinh vài kết nối TCP ra bên ngoài trong suốt 7 ngày.

Nhiệm vụ của SOC Analyst là so sánh dữ liệu 7 ngày với đường cơ sở trên để tự "ngửi ra cái lạ" — phát hiện đủ **3 hành vi bất thường** được cài cắm lẫn trong nền log bình thường, ghi nhận các thông số điều tra và dựng biểu đồ minh chứng.

---

## 4. Kiến trúc hệ thống

Mạng phòng thí nghiệm `SOC_NET` sử dụng dải `172.20.0.0/24` với Gateway `172.20.0.101`. Cả hai container đều cấu hình múi giờ `Asia/Ho_Chi_Minh` (`+0700`).

| Container | IP (`SOC_NET`) | Vai trò | Hiển thị / Ẩn | Ảnh nền & Dịch vụ chính |
| :--- | :--- | :--- | :--- | :--- |
| `siem` | `172.20.0.20` | Máy chủ SIEM lưu trữ, lập chỉ mục log 7 ngày và lưu đáp án chuẩn để chấm điểm | **Ẩn** (`TERMINALS 0`) | `localhost:5000/soc-wazuh:latest`; `wazuh-indexer` (`localhost:9200`), `wazuh-dashboard` (`https://172.20.0.20`), `wazuh-manager`, systemd service `seed-baseline.service` |
| `defender` | `172.20.0.30` | Trạm làm việc của SOC Analyst và là `GRADE_CONTAINER` | **Hiển thị** (`TERMINALS 1`, `X11 YES`) | `$registry/labtainer.firefox3`; Firefox tự mở Dashboard `https://172.20.0.20`, terminal `ubuntu` soạn `~/answers.txt` và chạy `checkwork` |

> **Lưu ý kiến trúc**: Hai máy `app-01` (`agent.id: "001"`) và `fw-01` (`agent.id: "003"`) không chạy dưới dạng container độc lập trong bài này; dữ liệu log của chúng được kịch bản `siem/seed-data.py` sinh tổng hợp và nạp trực tiếp vào Wazuh Indexer.

```mermaid
flowchart LR
    subgraph SOC_NET["Mang SOC_NET (172.20.0.0/24 - GW 172.20.0.101)"]
        subgraph DEF["defender (172.20.0.30) - Hien thi / GRADE_CONTAINER"]
            FF["Firefox (X11)"]
            TERM["Terminal ubuntu (answers.txt / checkwork)"]
        end

        subgraph SIEM["siem (172.20.0.20) - An (TERMINALS 0)"]
            SEED["seed-baseline.service (seed-data.py)"]
            IDX["Wazuh Indexer (localhost:9200)"]
            DASH["Wazuh Dashboard (HTTPS 443)"]
            GT["Ground Truth (/root/.bl_answers)"]
            SO["savedobj-count.py"]
        end
    end

    SEED -->|"Bulk index log 7 ngay (app-01, fw-01)"| IDX
    SEED -->|"Ghi dap an chuan"| GT
    FF -->|"HTTPS https://172.20.0.20"| DASH
    DASH -->|"Truy van wazuh-alerts-* va luu bieu do"| IDX
    SO -->|"Dem saved objects bai3*"| IDX
    TERM -.->|"checkwork thu thap prestop"| SIEM
```

---

## 5. Cơ chế tự động & luồng sự kiện

Bài lab không dùng container attacker chạy trực tiếp theo thời gian thực. Toàn bộ dữ liệu lịch sử **7 ngày** (từ `Hôm nay - 7 ngày` đến `Hôm nay - 1 ngày`, không bao gồm ngày hiện tại) được tạo một lần duy nhất khi container `siem` khởi động thông qua unit `seed-baseline.service` (`ExecStart=/usr/bin/python3 /home/ubuntu/seed-data.py`).

### 5.1. Khởi tạo & cá nhân hóa
1. Kiểm tra file đánh dấu `/root/.bl_seeded`; nếu đã tồn tại thì dừng ngay để tránh nạp trùng dữ liệu.
2. Khởi chạy nền dịch vụ `wazuh-manager`.
3. Gieo mầm ngẫu nhiên từ `os.urandom(8)` và sinh 6 tham số bất thường riêng cho từng phiên lab:
   - `ANOM_HOUR`: giờ rạng sáng ngẫu nhiên trong khoảng `2..5`.
   - `ANOM1_IP_OCT`: octet cuối IP công cộng ngẫu nhiên trong khoảng `2..254` (tạo IP `203.0.113.<X>`).
   - `ANOM_USER_ID`: mã người dùng ngẫu nhiên trong khoảng `11..89` (tạo tài khoản `user<id>`).
   - `ANOM_IP_COUNT`: số lượng IP lạ khác nhau trong khoảng `5..8`.
   - `ANOM_HOST_OCT`: octet cuối máy nội bộ ngẫu nhiên trong khoảng `31..59` (tạo IP `172.20.0.<X>`).
   - `ANOM_OUT_COUNT`: số lượng kết nối outbound bất thường trong khoảng `40..90`.

### 5.2. Nhiễu nền (Baseline bình thường)
- **Đăng nhập SSH của nhân viên bình thường**: Chọn ngẫu nhiên 12 mã người dùng trong `11..89` (khác `ANOM_USER_ID`). Mỗi tài khoản `user<id>` được gán 1–2 IP nội bộ cố định trong dải `172.20.0.60`–`172.20.0.120` và phát sinh 3–8 lượt đăng nhập thành công rải ngẫu nhiên trong 7 ngày, khung giờ `08:00`–`17:59`.
- **Đăng nhập SSH bình thường của `admin`**: Gán 1 IP nội bộ cố định trong `172.20.0.10`–`172.20.0.20`, phát sinh 2–3 lượt đăng nhập trong khung giờ `08:00`–`17:59`.
- **Kết nối outbound bình thường**: Chọn ngẫu nhiên 15 máy nội bộ trong `172.20.0.31`–`172.20.0.59` (khác `ANOM_HOST_OCT`). Mỗi máy phát sinh 1–5 kết nối TCP ra các IP đích ngẫu nhiên trong suốt 7 ngày (rải đều 0–23 giờ).

### 5.3. Ba bất thường được cài cắm
- **Bất thường (A) — Đăng nhập ngoài giờ**: 1 sự kiện đăng nhập SSH thành công duy nhất của `admin` vào khung giờ rạng sáng `ANOM_HOUR` (`02:xx`–`05:xx`) từ địa chỉ bên ngoài `203.0.113.<ANOM1_IP_OCT>`.
- **Bất thường (B) — Một tài khoản đăng nhập từ nhiều IP lạ**: Chọn `ANOM_IP_COUNT` (5–8) giá trị octet khác nhau trong `2..254` (khác `ANOM1_IP_OCT`). Phát sinh `ANOM_IP_COUNT` lượt đăng nhập SSH thành công cho `user<ANOM_USER_ID>` trong giờ hành chính (`08:00`–`17:59`), mỗi lượt từ một IP `203.0.113.<o>` riêng biệt.
- **Bất thường (C) — Máy nội bộ gửi nhiều kết nối ra ngoài**: Phát sinh `ANOM_OUT_COUNT` (40–90) sự kiện tường lửa outbound từ `172.20.0.<ANOM_HOST_OCT>` tới các IP đích công cộng ngẫu nhiên, rải trong 7 ngày.

### 5.4. Nạp dữ liệu & khởi động trạm analyst
- `seed-data.py` chờ cụm `wazuh-indexer` (`/_cluster/health`) phản hồi (tối đa 80 lần × 5 giây), tạo thêm tài khoản nội bộ `analyst` (vai trò `admin`), đẩy toàn bộ sự kiện vào các chỉ mục theo ngày `wazuh-alerts-4.x-YYYY.MM.DD` qua `/_bulk` (500 bản ghi mỗi lô), thực hiện `_refresh`, rồi lưu đáp án chuẩn vào `/root/.bl_answers` và ghi marker `/root/.bl_seeded`.
- Phía `defender`: `fixlocal.sh` khởi tạo sẵn mẫu `/home/ubuntu/answers.txt` (`C1=` đến `C8=`); `student_startup.sh` chờ socket X11 sẵn sàng rồi tự mở Firefox tới `https://172.20.0.20`.

```mermaid
sequenceDiagram
    participant SIEM as siem (seed-data.py)
    participant IDX as Wazuh Indexer
    participant DEF as defender (Hoc vien)
    participant GRD as Labtainers checkwork

    SIEM->>SIEM: Sinh ngau nhien 6 tham so bat thuong (urandom)
    SIEM->>SIEM: Tao log baseline 7 ngay + 3 bat thuong (A, B, C)
    SIEM->>IDX: Cho /_cluster/health san sang
    SIEM->>IDX: Tao user analyst + POST /_bulk (wazuh-alerts-4.x-*) + /_refresh
    SIEM->>SIEM: Ghi /root/.bl_answers va /root/.bl_seeded

    DEF->>DEF: fixlocal.sh tao ~/answers.txt; student_startup.sh mo Firefox
    DEF->>IDX: Dang nhap Dashboard, chon Last 7 days, loc & thong ke Discover
    DEF->>IDX: Tao va luu >= 2 bieu do bat dau bang "bai3"
    DEF->>DEF: Dien C1..C8 vao ~/answers.txt

    DEF->>GRD: Chay lenh checkwork
    GRD->>DEF: Chay defender/_bin/prestop (doc ~/answers.txt)
    GRD->>SIEM: Chay siem/_bin/prestop (doc .bl_answers + savedobj-count.py)
    SIEM->>IDX: Truy van _count (.kibana / .opensearch_dashboards) cho "bai3*"
    GRD-->>DEF: Tra ket qua q1..q8 va bai3_partB
```

---

## 6. Nguồn log & dấu vết (IOC) mà người học quan sát được

Tất cả bản ghi được lưu trên index pattern **`wazuh-alerts-*`** (chỉ mục vật lý `wazuh-alerts-4.x-YYYY.MM.DD`, múi giờ `+0700`). Mọi sự kiện đều có `rule.level = 3` và `rule.id = "5503"` (`5500 + level`).

### 6.1. Hai nguồn log giả lập

| Nguồn log | `agent.id` / `agent.name` | `location` | `decoder.name` | `rule.groups` | `rule.description` | Trường chính cần đọc |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| Xác thực SSH | `001` / `app-01` | `/var/log/auth.log` | `sshd` | `authentication_success`, `syslog`, `sshd` | `sshd: Accepted password` | `timestamp`, `data.srcuser`, `data.srcip`, `full_log` |
| Tường lửa Outbound | `003` / `fw-01` | `/var/log/firewall.log` | `firewall` | `firewall`, `outbound` | `firewall: outbound connection` | `timestamp`, `data.srcip`, `data.dstip`, `full_log` |

### 6.2. Bảng dấu vết (IOC) phân biệt Baseline và 3 Bất thường

| Hạng mục | Hành vi Baseline (bình thường) | Dấu vết Bất thường (IOC) | Truy vấn KQL gợi ý trên Discover |
| :--- | :--- | :--- | :--- |
| **(A) Đăng nhập ngoài giờ** | `08:00`–`17:59`, `admin` chỉ đăng nhập từ `172.20.0.10–20` | 1 bản ghi `admin` vào khung `02:xx`–`05:xx` (cột tách biệt trên Date Histogram), `data.srcip` dạng `203.0.113.<X>` | `rule.groups: authentication_success` |
| **(B) 1 tài khoản nhiều IP lạ** | Mỗi `user<id>` chỉ dùng 1–2 IP nội bộ `172.20.0.60–120` | Một tài khoản dạng `user<id>` (`<id>` trong `11..89`) đăng nhập `5–8` lần từ `5–8` IP khác nhau thuộc `203.0.113.*` | `rule.groups: authentication_success AND data.srcip: 203.0.113.*` |
| **(C) Outbound vượt trội** | 15 máy `172.20.0.31–59`, mỗi máy chỉ `1–5` kết nối TCP | 1 máy `172.20.0.<X>` (`<X>` trong `31..59`) phát sinh `40–90` kết nối TCP ra các IP đích công cộng | `rule.groups: firewall` (hoặc `decoder.name: firewall`) |

---

## 7. Nhiệm vụ của người học theo từng pha/phần

### Pha 0 — Chuẩn bị môi trường quan sát
1. Trên cửa sổ Firefox tự mở ở `defender`, truy cập `https://172.20.0.20` và đăng nhập tài khoản `admin` (mật khẩu ghi trong `docs/read_first.txt`). Bỏ qua thông báo banner `"API offline"` nếu xuất hiện.
2. Vào **Discover**, chọn index pattern `wazuh-alerts-*`.
3. **Chuyển khung thời gian sang `Last 7 days`** ở góc trên bên phải.

### Pha 1 (Phần A) — Điều tra 3 bất thường & nộp `~/answers.txt`
Sử dụng Discover (Date Histogram + Top Values) để tìm thông số và điền **duy nhất 1 số nguyên sau dấu `=`** cho mỗi dòng trong `/home/ubuntu/answers.txt`:

| Câu hỏi | Nội dung yêu cầu | Định dạng đáp án |
| :--- | :--- | :--- |
| `C1` | Giờ (`0`–`23`) của lần đăng nhập ngoài giờ (rạng sáng) | Số nguyên trong `2..5` |
| `C2` | Octet cuối `X` của IP nguồn (`203.0.113.X`) trong lần đăng nhập ngoài giờ | Số nguyên `X` (không ghi cả IP) |
| `C3` | Phần số `<id>` của tài khoản `user<id>` đăng nhập từ nhiều IP lạ nhất | Số nguyên `<id>` (không ghi chữ `user`) |
| `C4` | Số lượng IP khác nhau mà tài khoản `user<id>` đó đã đăng nhập | Số nguyên trong `5..8` |
| `C5` | Octet cuối `X` của IP nội bộ (`172.20.0.X`) thuộc máy gửi nhiều kết nối ra ngoài nhất | Số nguyên `X` (không ghi cả IP) |
| `C6` | Tổng số kết nối đi ra ngoài của máy đó | Số nguyên trong `40..90` |
| `C7` | Tổng số hành vi bất thường phát hiện được trong bài | Số nguyên |
| `C8` | Kiểu phát hiện của bài này dựa trên: `(1)` hành vi/lệch baseline hay `(2)` chữ ký có sẵn | `1` hoặc `2` |

Ví dụ cấu trúc tệp `/home/ubuntu/answers.txt`:
```text
C1=<gio>
C2=<octet_cuoi>
C3=<id_user>
C4=<so_ip>
C5=<octet_cuoi_may>
C6=<so_ket_noi>
C7=<tong_bat_thuong>
C8=<1_hoac_2>
```

### Pha 2 (Phần B) — Trực quan hóa trên Wazuh Dashboard
Tạo và lưu (Save) tối thiểu **2 biểu đồ (Visualization hoặc Dashboard)** có **tiêu đề bắt đầu bằng `bai3`**:
1. `bai3-dangnhap-theo-gio`: Loại **Bar**, Buckets **Date Histogram** trên trường `timestamp` (lọc `rule.groups: authentication_success`) để làm nổi bật cột đăng nhập rạng sáng.
2. `bai3-outbound-theo-may`: Loại **Bar**, Buckets **Terms** trên trường `data.srcip` (lọc `rule.groups: firewall`) để làm nổi bật máy nội bộ có lượng kết nối ra ngoài vượt trội.

*(Bấm **Update** để vẽ biểu đồ rồi mới bấm **Save** với tiền tố `bai3`.)*

### Pha 3 — Kiểm tra và kết thúc
Chạy lệnh sau trên terminal của `defender`:
```bash
checkwork
```
Mục tiêu đạt các goal `q1..q8` (đề khuyến nghị `>= 7/8`) và `bai3_partB`. Sau khi hoàn tất, chạy `stoplab`.

---

## 8. Cơ chế chấm điểm tự động

### 8.1. Cách hoạt động của `prestop` và `results.config`
- Khi chạy `checkwork` hoặc `stoplab`, Labtainers thực thi script `prestop` trên từng container và thu `stdout` về máy chấm (`GRADE_CONTAINER defender`):
  - **`defender/_bin/prestop`**: In toàn bộ nội dung `/home/ubuntu/answers.txt`. Tệp `instr_config/results.config` dùng biểu thức chính quy `C<N>\s*=\s*([0-9]+)` (lấy Group 1) để trích 8 biến `_c1`..`_c8`.
  - **`siem/_bin/prestop`**: Chạy bằng `sudo -n` (được cấp quyền giới hạn trong `/etc/sudoers.d/labtainer-bl`) để:
    1. Đọc `/root/.bl_seeded` kiểm tra trạng thái seed.
    2. Đọc `/root/.bl_answers` xuất chuỗi `GT_C1=...`..`GT_C8=...`; `results.config` trích bằng `GT_C<N>=([0-9]+)` vào `_gt1`..`_gt8`.
    3. Chạy `/home/ubuntu/savedobj-count.py`: gửi truy vấn `_count` bằng client certificate tới hai chỉ mục `.kibana` và `.opensearch_dashboards` của Wazuh Indexer, tìm các đối tượng có `visualization.title` hoặc `dashboard.title` khớp wildcard `bai3*`. Lấy giá trị lớn nhất giữa hai chỉ mục; nếu `total >= 2` thì in `PARTB_PASS`, và `results.config` khớp chuỗi này bằng `FILE_REGEX` vào biến `_partb`.

### 8.2. Bảng các goal trong `instr_config/goals.config`

| Tên goal | Biểu thức / Điều kiện đạt | Nơi kiểm tra (nguồn dữ liệu) |
| :--- | :--- | :--- |
| `q1` | `matchany : integer_equal : _c1 : result._gt1` (đúng giờ đăng nhập ngoài giờ) | `defender:prestop.stdout` đối chiếu `siem:prestop.stdout` |
| `q2` | `matchany : integer_equal : _c2 : result._gt2` (đúng octet cuối IP nguồn đăng nhập ngoài giờ) | `defender:prestop.stdout` đối chiếu `siem:prestop.stdout` |
| `q3` | `matchany : integer_equal : _c3 : result._gt3` (đúng số `<id>` tài khoản nhiều IP) | `defender:prestop.stdout` đối chiếu `siem:prestop.stdout` |
| `q4` | `matchany : integer_equal : _c4 : result._gt4` (đúng số IP khác nhau của tài khoản đó) | `defender:prestop.stdout` đối chiếu `siem:prestop.stdout` |
| `q5` | `matchany : integer_equal : _c5 : result._gt5` (đúng octet cuối IP máy outbound bất thường) | `defender:prestop.stdout` đối chiếu `siem:prestop.stdout` |
| `q6` | `matchany : integer_equal : _c6 : result._gt6` (đúng số kết nối outbound của máy đó) | `defender:prestop.stdout` đối chiếu `siem:prestop.stdout` |
| `q7` | `matchany : integer_equal : _c7 : result._gt7` (đúng tổng số hành vi bất thường) | `defender:prestop.stdout` đối chiếu `siem:prestop.stdout` |
| `q8` | `matchany : integer_equal : _c8 : result._gt8` (đúng phương pháp phát hiện theo hành vi) | `defender:prestop.stdout` đối chiếu `siem:prestop.stdout` |
| `bai3_partB` | `boolean : _partb` (có chuỗi `PARTB_PASS`, tức `>= 2` visualization/dashboard bắt đầu bằng `bai3`) | `siem:prestop.stdout` (từ `savedobj-count.py`) |

---

## 9. Bẫy thường gặp & điểm nhấn sư phạm

### Bẫy thường gặp
1. **Quên chuyển khung thời gian sang `Last 7 days`**: Toàn bộ dữ liệu được seed từ 1 đến 7 ngày trước ngày hiện tại (không có log của ngày hôm nay). Nếu để mặc định `Last 15 minutes` hoặc `Last 24 hours`, học viên sẽ thấy rất ít hoặc không có log, dẫn đến đếm sai `C4`, `C6` hoặc bỏ sót `C1/C2`.
2. **Tìm kiếm theo cảnh báo mức cao (`rule.level >= 7`)**: Tất cả bản ghi đều có `rule.level = 3`; lọc theo mức cảnh báo đỏ sẽ trả về 0 kết quả.
3. **Ghi sai định dạng vào `~/answers.txt`**: Ghi nguyên IP (`203.0.113.X`, `172.20.0.X`) ở `C2`/`C5` khiến regex `([0-9]+)` bắt nhầm octet đầu tiên (`203` hoặc `172`), hoặc ghi `user<id>` ở `C3` khiến regex không khớp vì có chữ đứng trước số.
4. **Nhầm `admin` với `user<id>` khi lọc `data.srcip: 203.0.113.*`**: Dải `203.0.113.*` xuất hiện ở cả bất thường (A) của `admin` (1 lần) và bất thường (B) của `user<id>` (5–8 lần). Cần xem **Top values** của `data.srcuser` để lấy đúng tài khoản đứng đầu bảng, rồi lọc thêm `data.srcuser: user<id>` mới đọc chính xác số hits cho `C4`.
5. **Đặt sai tên biểu đồ Phần B hoặc quên lưu**: `savedobj-count.py` tìm wildcard `bai3*`. Nếu đặt tên không bắt đầu bằng `bai3` (ví dụ `Bai3-...` hoặc `bieu-do-3`) hoặc chỉ bấm *Update* mà quên bấm *Save*, `SAVEDOBJ_COUNT` sẽ không đạt ngưỡng `>= 2`.
6. **Bối rối trước banner `"API offline"`**: Bài chỉ truy vấn dữ liệu từ Wazuh Indexer thông qua Dashboard (không cần kết nối Wazuh Manager API), nên có thể bỏ qua cảnh báo này.

### Điểm nhấn sư phạm
- **Bước ngoặt tư duy ở cuối Chặng 0**: Chuyển học viên từ thói quen phụ thuộc vào cảnh báo có sẵn (*alert-driven*) sang tư duy săn tìm dựa trên đường cơ sở (*baseline-driven anomaly hunting* — năng lực A4), làm nền tảng cho các bài viết luật phát hiện và điều tra chuyên sâu ở các chặng sau.
- **Hệ thống gợi ý phân tầng 3 cấp** trong `docs/read_first.txt` (từ khái niệm biểu đồ → trường lọc → từng bước thao tác) hỗ trợ tự học mà không làm mất tính khám phá.
- **Gắn điều tra với trực quan hóa**: Yêu cầu dựng biểu đồ ở Phần B rèn kỹ năng trình bày bằng chứng trực quan — thao tác thiết yếu khi báo cáo sự cố trong SOC thực tế.

---

## 10. Cơ chế chống gian lận & cá nhân hóa

- **Cá nhân hóa độc lập theo phiên (`Self-Random Seed`)**: Tệp `config/parameter.config` được để trống có chủ đích (không dùng `RAND_REPLACE` do `siem` kế thừa image nền dùng chung `localhost:5000/soc-wazuh:latest`). Thay vào đó, `siem/seed-data.py` tự gieo mầm từ `os.urandom(8)` ngay lần chạy đầu tiên của container, làm cho **6/8 đáp án (`C1`..`C6`) thay đổi hoàn toàn giữa các sinh viên và giữa các lần khởi tạo lab**. Toàn bộ nền log (danh sách 12 user bình thường, 15 máy nội bộ bình thường, IP, thời điểm, số sự kiện) cũng được sinh ngẫu nhiên nên không thể sao chép đáp án.
- **Ẩn container chứa dữ liệu chấm & bảo vệ Ground Truth**: Container `siem` đặt `TERMINALS 0` (không mở terminal cho học viên). Đáp án chuẩn lưu tại `/root/.bl_answers` (thuộc quyền `root`). Quyền `sudo` trong `/etc/sudoers.d/labtainer-bl` áp dụng nguyên tắc đặc quyền tối thiểu, chỉ cho phép chạy không mật khẩu đúng 3 lệnh phục vụ `prestop` (`cat /root/.bl_seeded`, `cat /root/.bl_answers`, và `python3 /home/ubuntu/savedobj-count.py`).
- **Xác thực trực tiếp Phần B trên Indexer**: `savedobj-count.py` truy vấn thẳng chỉ mục hệ thống `.kibana` / `.opensearch_dashboards` trên `siem` bằng client certificate quản trị, đảm bảo học viên phải thực sự tạo và lưu biểu đồ trên Wazuh Dashboard.
- **Chống tồn dư trạng thái**: `Dockerfile.soc-baseline.siem.student` dọn sạch các file trạng thái Labtainers cũ và `/entrypoint.sh` xóa hàng đợi agent cũ trước khi khởi chạy `systemd`; file `/root/.bl_seeded` ngăn việc seed lại làm sai lệch dữ liệu giữa chừng.

---

## 11. Tệp mã nguồn chính của bài

- `labs/soc-baseline/config/start.config` — Khai báo mạng `SOC_NET` (`172.20.0.0/24`), 2 container `siem` (ẩn) và `defender` (`GRADE_CONTAINER`, X11).
- `labs/soc-baseline/config/about.txt` — Mô tả ngắn mục tiêu năng lực (A4) và thời lượng (~75 phút).
- `labs/soc-baseline/config/parameter.config` — Để trống có chủ đích, ghi chú lý do cá nhân hóa bằng cơ chế self-random trong `seed-data.py`.
- `labs/soc-baseline/docs/read_first.txt` — Đề bài cho học viên: bối cảnh baseline Công ty X, 8 câu hỏi Phần A, gợi ý 3 cấp, yêu cầu Phần B và cách nộp bài.
- `labs/soc-baseline/instr_config/goals.config` — Định nghĩa 9 goal chấm điểm (`q1`..`q8` so khớp số nguyên và `bai3_partB` kiểm tra boolean).
- `labs/soc-baseline/instr_config/results.config` — Quy tắc regex trích `_c1`..`_c8` từ `defender`, `_gt1`..`_gt8` và `_partb` từ `siem`.
- `labs/soc-baseline/dockerfiles/Dockerfile.soc-baseline.siem.student` — Cấu hình container `siem` từ `soc-wazuh:latest`, cài `seed-baseline.service`, sudoers tối thiểu, múi giờ `+0700` và `/entrypoint.sh`.
- `labs/soc-baseline/dockerfiles/Dockerfile.soc-baseline.defender.student` — Cấu hình container `defender` từ `labtainer.firefox3` và múi giờ `Asia/Ho_Chi_Minh`.
- `labs/soc-baseline/siem/seed-data.py` — Kịch bản Python tự sinh ngẫu nhiên log 7 ngày baseline + 3 bất thường, nạp vào Wazuh Indexer và ghi `/root/.bl_answers`.
- `labs/soc-baseline/siem/savedobj-count.py` — Truy vấn Wazuh Indexer (`.kibana` / `.opensearch_dashboards`) đếm số visualization/dashboard có tiêu đề `bai3*` cho Phần B.
- `labs/soc-baseline/siem/_bin/prestop` — Xuất trạng thái seed, nội dung `/root/.bl_answers` và kết quả `savedobj-count.py` phục vụ chấm điểm.
- `labs/soc-baseline/siem/_bin/fixlocal.sh` — Hook khởi tạo rỗng trên `siem` (`exit 0`).
- `labs/soc-baseline/defender/_bin/fixlocal.sh` — Tạo file mẫu `/home/ubuntu/answers.txt` (`C1=`..`C8=`) cho học viên.
- `labs/soc-baseline/defender/_bin/student_startup.sh` — Đợi X11 socket sẵn sàng rồi tự mở Firefox tới `https://172.20.0.20`.
- `labs/soc-baseline/defender/_bin/prestop` — Đọc và in `/home/ubuntu/answers.txt` ra `stdout` để Labtainers chấm điểm.
