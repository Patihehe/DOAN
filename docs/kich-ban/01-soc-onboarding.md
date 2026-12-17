# Bài 1 — Chặng 0: `soc-onboarding` — Làm quen Wazuh: "Ngày đầu đi trực"

## 1. Thông tin chung

| Thuộc tính | Chi tiết |
| :--- | :--- |
| **Chặng** | Chặng 0 — Khởi động & Làm quen nền tảng SIEM |
| **Mã bài lab** | `soc-onboarding` (Bài 1 trong lộ trình *Điều tra sự cố & Kỹ nghệ phát hiện trên SIEM*) |
| **Thời lượng ước tính** | ~60 phút |
| **Độ khó** | Cơ bản (Nhập môn SOC) |
| **Số container** | 2 container (`siem` ẩn, `defender` hiển thị) |
| **Mạng giả lập** | `SOC_NET` — `172.20.0.0/24` (Gateway `172.20.0.101`) |
| **Kỹ năng chính** | Năng lực **A1 (Sử dụng SIEM)**: thao tác Wazuh Dashboard, chọn khoảng thời gian (Time Range), lọc và truy vấn sự kiện trên Discover, đọc cấu trúc trường log (field), thống kê Top values, đọc biểu đồ tần suất (histogram), xây dựng và lưu Visualization/Dashboard |
| **MITRE ATT&CK** | Không có kịch bản tấn công trực tiếp (bài luyện đọc log). Dữ liệu log mô phỏng có chứa các dấu vết mang tính khái niệm của **T1110 (Brute Force — SSH thất bại)** và các yêu cầu web bất thường (HTTP 403/404) cùng cảnh báo tương quan mức cao (`ids`, `attack`) để người học làm quen phân loại sự kiện |

---

## 2. Mục tiêu học tập

Sau khi hoàn thành bài lab, người học có thể:

1. **Làm chủ giao diện Wazuh Dashboard**: đăng nhập, xử lý cảnh báo chứng chỉ tự ký, chọn đúng index pattern (`wazuh-alerts-*`) và thiết lập khoảng thời gian tìm kiếm phù hợp (`Yesterday` / `Last 24 hours`).
2. **Truy vấn và lọc log có cấu trúc**: sử dụng thanh tìm kiếm (Discover) để lọc sự kiện theo nhóm luật (`rule.groups`), mức độ nghiêm trọng (`rule.level`), mã trạng thái HTTP (`data.id`), người dùng (`data.srcuser`) và địa chỉ IP nguồn (`data.srcip`).
3. **Khai thác thống kê nhanh và sắp xếp dòng thời gian**: sử dụng tính năng `Top values` để xác định đối tượng nổi bật (tài khoản bị thử sai nhiều nhất, IP gửi nhiều yêu cầu web nhất), đọc biểu đồ histogram để tìm khung giờ cao điểm, và sắp xếp thời gian tăng dần để truy vết sự kiện xảy ra đầu tiên.
4. **Trực quan hóa dữ liệu trên SIEM**: tạo và lưu tối thiểu 3 biểu đồ (Visualization/Dashboard) cơ bản (biểu đồ cột, biểu đồ tròn, biểu đồ đường theo thời gian) phục vụ giám sát ca trực SOC.

---

## 3. Bối cảnh & câu chuyện tại Công ty X

Người học đóng vai một **chuyên viên phân tích SOC (SOC Analyst) mới nhận việc** trong ngày đầu tiên đi trực tại trung tâm điều hành an ninh mạng của **Công ty X** (hạ tầng mạng nội bộ `172.20.0.0/24`).

Trong ca trực khởi động này, hệ thống chưa có sự cố khẩn cấp hay cuộc tấn công trực tiếp nào đang diễn ra. Nhiệm vụ của tân binh SOC là làm quen với **"đôi mắt" của SOC — bảng điều khiển Wazuh**. Toàn bộ nhật ký hoạt động của **ngày hôm qua** từ máy chủ ứng dụng (`app-01`) và máy chủ web (`web-01`) đã được nạp sẵn vào hệ thống SIEM. Người học cần khai thác kho log này để trả lời 8 câu hỏi thống kê nhanh về tình hình hoạt động hôm qua, đồng thời dựng sẵn 3 biểu đồ giám sát cơ bản để phục vụ cho các ca trực sau.

---

## 4. Kiến trúc hệ thống

Hệ thống gồm 2 container kết nối trên mạng nội bộ `SOC_NET` (`172.20.0.0/24`), cùng cấu hình múi giờ `Asia/Ho_Chi_Minh` (`+0700`):

| Container | IP (`SOC_NET`) | Base Image | Vai trò | Hiển thị / Ẩn | Dịch vụ & Thành phần chính |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `siem` | `172.20.0.20` | `localhost:5000/soc-wazuh:latest` | Máy chủ SIEM tập trung & nạp dữ liệu log mẫu | **Ẩn** (`TERMINALS 0`) | `wazuh-indexer` (cổng `9200` nội bộ, TLS), `wazuh-dashboard` (HTTPS cổng `443`), `wazuh-manager` (khởi động nền), `seed-onboarding.service` (nạp dữ liệu cá nhân hóa) |
| `defender` | `172.20.0.30` | `$registry/labtainer.firefox3` | Trạm làm việc của SOC Analyst & nơi chấm điểm (`GRADE_CONTAINER`) | **Hiển thị** (`TERMINALS 1`, `X11 YES`) | Trình duyệt Firefox (tự động mở `https://172.20.0.20`), terminal ghi bài làm (`~/answers.txt`), công cụ `checkwork` và `stoplab` |

```mermaid
flowchart LR
    subgraph SOC_NET["Mạng nội bộ SOC_NET (172.20.0.0/24 - GW 172.20.0.101)"]
        subgraph DEF["defender (172.20.0.30 - Hiển thị)"]
            FF["Firefox (X11)"]
            TERM["Terminal Analyst (~/answers.txt, checkwork)"]
        end

        subgraph SIEM["siem (172.20.0.20 - Ẩn, TERMINALS 0)"]
            DASH["Wazuh Dashboard (HTTPS :443)"]
            IDX["Wazuh Indexer (HTTPS :9200)"]
            SEED["seed-onboarding.service (seed-data.py)"]
            GT["/root/.onboarding_answers & savedobj-count.py"]
        end
    end

    FF -- "Truy vấn Discover & lưu Visualization" --> DASH
    DASH -- "Đọc alerts & ghi Saved Objects" --> IDX
    SEED -- "Bulk API nạp log hôm qua" --> IDX
    SEED -- "Ghi đáp án chuẩn" --> GT
    TERM -. "prestop khi checkwork / stoplab" .-> GT
```

---

## 5. Cơ chế tự động & luồng sự kiện

Bài lab không có container `attacker` hay `target` chạy sinh lưu lượng trực tiếp. Thay vào đó, toàn bộ dữ liệu log "ngày hôm qua" được tạo và nạp tự động một lần duy nhất ngay khi container `siem` khởi động thông qua dịch vụ systemd `seed-onboarding.service` chạy script `siem/seed-data.py`.

### 5.1. Quá trình khởi tạo hệ thống

1. **Trên container `siem`**:
   - `/entrypoint.sh` cấp lại quyền sở hữu thư mục cho `wazuh-indexer` và `wazuh-dashboard`, dọn sạch các file khóa agent cũ (`/var/ossec/queue/rids/*`, `client.keys`, `agents-timestamp`) rồi khởi chạy `systemd`.
   - Sau khi `wazuh-indexer.service` và mạng sẵn sàng, `seed-onboarding.service` (`Type=oneshot`) thực thi `/usr/bin/python3 /home/ubuntu/seed-data.py`.
   - Script kiểm tra file đánh dấu `/root/.onboarding_seeded`; nếu đã tồn tại thì thoát ngay để tránh nạp trùng dữ liệu.
   - Script khởi chạy nền `wazuh-manager`, sau đó sinh ngẫu nhiên 8 tham số mục tiêu cá nhân hóa bằng 8 byte entropy hệ thống (`os.urandom(8)`).
   - Script chờ `wazuh-indexer` phản hồi tại `https://localhost:9200/_cluster/health` (tối đa 80 lần thử, cách nhau 5 giây), tạo thêm tài khoản nội bộ `analyst` (quyền `admin`), rồi đẩy toàn bộ tài liệu JSON vào index `wazuh-alerts-4.x-<YYYY.MM.DD>` (ngày hôm qua) qua Bulk API (từng lô 500 bản ghi) và gọi `_refresh`.
   - Cuối cùng, script ghi đáp án chuẩn vào `/root/.onboarding_answers` và ghi dấu hoàn tất vào `/root/.onboarding_seeded`.

2. **Trên container `defender`**:
   - `defender/_bin/fixlocal.sh` tạo sẵn tệp mẫu `/home/ubuntu/answers.txt` (nếu chưa có) với các tiền tố định dạng sẵn.
   - `defender/_bin/student_startup.sh` chờ socket X11 sẵn sàng rồi tự động khởi chạy Firefox mở trang `https://172.20.0.20`.

### 5.2. Thành phần dữ liệu log được sinh (mốc thời gian ngày hôm qua, `+0700`)

| Nhóm sự kiện | Phân bố thời gian | Quy mô & Quy tắc cá nhân hóa | Mục đích phục vụ câu hỏi / nhiễu nền |
| :--- | :--- | :--- | :--- |
| **SSH thành công đầu tiên** | Cố định lúc `00:03:11` | 1 bản ghi, user `admin`, `srcip` dạng `172.20.0.<octet>` (`31..59`) | Đáp án **C8** (đảm bảo luôn sớm nhất ngày) |
| **SSH thành công nhiễu nền** | Ngẫu nhiên `01:00–22:59` | 4–7 bản ghi, user `staff`, `srcip` chọn từ `{12, 15, 18, 22, 25, 28}` | Nhiễu nền cho **C8** (mọi bản ghi đều sau `00:03:11`) |
| **SSH thất bại** | Ngẫu nhiên `00:00–23:59` | Tổng `FAILCOUNT` $\in [120, 350]$ bản ghi; `srcip` ngẫu nhiên `203.0.113.2–254`. Một tài khoản mục tiêu `user<id>` (`11..89`) chiếm `40% + 1`, phần còn lại chia đều cho 6 tài khoản `user<id>` khác | Đáp án **C1** (tổng số) và **C2** (user dẫn đầu rõ rệt) |
| **HTTP Access Log** | Ngẫu nhiên `00:00–23:59` | Gồm `COUNT_404` $\in [25, 95]$ (mã `404`), `COUNT_403` $\in [12, 70]$ (mã `403`), và `150–260` bản ghi mã `200` (nhiễu nền hợp lệ). Một IP mục tiêu `203.0.113.<octet>` (`20..240`) chiếm `40% + 1` tổng số request web, phần còn lại chia đều cho 7 IP khác | Đáp án **C3** (top IP web), **C4** (số 404), **C6** (số 403) |
| **Cảnh báo tương quan mức cao** | Ngẫu nhiên `00:00–23:59` | Đúng `LEVEL_HIGH` $\in [3, 14]$ bản ghi, `rule.level` chọn ngẫu nhiên `10` hoặc `12`, `srcip` ngẫu nhiên `203.0.113.2–254` | Đáp án **C7** (số alert `rule.level >= 10`) |
| **Nhiễu nền `systemd` bù đỉnh giờ** | Tập trung vào đúng `PEAK_HOUR` $\in [8, 20]$ | Tính số sự kiện hiện có ở từng giờ `0..23`, rồi bơm thêm vừa đủ bản ghi `systemd: routine service status` sao cho tổng sự kiện tại `PEAK_HOUR` lớn hơn giờ cao thứ hai đúng **12 sự kiện** | Đáp án **C5** (đảm bảo khung giờ cao điểm duy nhất, không đồng hạng) |

### 5.3. Biểu đồ trình tự khởi tạo & tương tác

```mermaid
sequenceDiagram
    autonumber
    participant Boot as "Systemd (siem)"
    participant Seed as "seed-data.py"
    participant IDX as "Wazuh Indexer (:9200)"
    participant DASH as "Wazuh Dashboard (:443)"
    participant SV as "Analyst (defender)"

    Boot->>IDX: Khởi động wazuh-indexer & wazuh-dashboard
    Boot->>Seed: Kích hoạt seed-onboarding.service
    Seed->>Seed: Sinh 8 tham số ngẫu nhiên từ os.urandom(8)
    Seed->>Seed: Tạo log SSH, Web, IDS & bù đỉnh PEAK_HOUR
    loop Chờ Indexer sẵn sàng (tối đa 80 lần x 5s)
        Seed->>IDX: GET /_cluster/health
        IDX-->>Seed: JSON status
    end
    Seed->>IDX: PUT /_plugins/_security/api/internalusers/analyst
    Seed->>IDX: POST /_bulk (nạp vào wazuh-alerts-4.x-YYYY.MM.DD)
    Seed->>IDX: POST /<index>/_refresh
    Seed->>Seed: Ghi /root/.onboarding_answers & /root/.onboarding_seeded

    SV->>DASH: Mở Firefox tới https://172.20.0.20 (chọn Yesterday)
    DASH->>IDX: Truy vấn Discover (lọc C1..C8)
    IDX-->>DASH: Trả kết quả hits, Top values, histogram
    SV->>DASH: Tạo & lưu >= 3 Visualization tên "bai1*"
    DASH->>IDX: Ghi Saved Objects vào .kibana / .opensearch_dashboards
    SV->>SV: Ghi ~/answers.txt và chạy checkwork / stoplab
```

---

## 6. Nguồn log & dấu vết (IOC) mà người học quan sát được

Toàn bộ log nằm trong index `wazuh-alerts-4.x-<YYYY.MM.DD>` (truy vấn qua index pattern `wazuh-alerts-*` trên Discover) và được gán cho 2 agent giả lập thuộc Công ty X:

| Agent (`agent.id` / `agent.name`) | Đường dẫn log giả lập (`location`) | Decoder (`decoder.name`) | Mô tả sự kiện (`rule.description`) | `rule.groups` | `rule.level` | `rule.id` | Trường dữ liệu chính (`data.*`) |
| :--- | :--- | :--- | :--- | :--- | :---: | :---: | :--- |
| `001` / `app-01` | `/var/log/auth.log` | `sshd` | `sshd: Accepted password for admin` / `staff` | `authentication_success`, `syslog`, `sshd` | `3` | `1111` | `data.srcip` (`172.20.0.X`), `data.srcuser` (`admin` / `staff`) |
| `001` / `app-01` | `/var/log/auth.log` | `sshd` | `sshd: authentication failed` | `authentication_failed`, `syslog`, `sshd` | `5` | `1185` | `data.srcip` (`203.0.113.X`), `data.srcuser` (`user<số>`) |
| `002` / `web-01` | `/var/log/apache2/access.log` | `web-accesslog` | `apache: HTTP request 200` | `web`, `accesslog` | `3` | `1111` | `data.srcip` (`203.0.113.X`), `data.id` (`"200"`), `data.url`, `data.protocol` (`"GET"`) |
| `002` / `web-01` | `/var/log/apache2/access.log` | `web-accesslog` | `apache: HTTP request 404` / `403` | `web`, `accesslog` | `5` | `1185` | `data.srcip` (`203.0.113.X`), `data.id` (`"404"` / `"403"`), `data.url`, `data.protocol` |
| `001` / `app-01` | `/var/log/auth.log` | `correlation` | `Multiple correlated events - possible attack` | `ids`, `attack` | `10` hoặc `12` | `1370` hoặc `1444` | `data.srcip` (`203.0.113.X`) |
| `001` / `app-01` | `/var/log/auth.log` | `systemd` | `systemd: routine service status` | `syslog` | `3` | `1111` | *(Không có trường `data`)* |

> **Ghi chú kỹ thuật về `rule.id`:** Trong `seed-data.py`, `rule.id` được tính theo công thức `1000 + (level * 37) % 9000`, nên người học sẽ quan sát thấy 4 mã luật cố định (`1111`, `1185`, `1370`, `1444`) tương ứng với 4 mức độ `3`, `5`, `10`, `12`. Trường `data.url` trên `web-01` nhận các giá trị `/`, `/index.php`, `/admin`, `/login`.

---

## 7. Nhiệm vụ của người học theo từng pha/phần

### Pha 0 — Khởi động & truy cập Wazuh Dashboard
- Trên trạm `defender`, Firefox tự động mở `https://172.20.0.20` (chấp nhận ngoại lệ chứng chỉ tự ký ở lần đầu).
- Đăng nhập bằng tài khoản `admin` (mật khẩu cung cấp trong `docs/read_first.txt`).
- Vào mục **Discover** (hoặc *Threat Hunting → Events*), chọn index pattern `wazuh-alerts-*`.
- Chuyển khoảng thời gian (góc trên bên phải) sang **`Yesterday`** (hoặc `Last 24 hours`). Nếu chưa thấy dữ liệu, chờ 1–2 phút để `siem` nạp xong rồi bấm **Refresh**.

### Phần A — Truy vấn điều tra nhanh 8 câu hỏi (`~/answers.txt`)
Người học thực hiện truy vấn trên Discover và điền đáp án vào tệp `/home/ubuntu/answers.txt` trên container `defender` (bằng `nano ~/answers.txt`), giữ nguyên khóa và tiền tố đã tạo sẵn:

| Câu hỏi | Nội dung yêu cầu | Định dạng nộp trong `~/answers.txt` | Gợi ý truy vấn / thao tác trên Discover |
| :---: | :--- | :--- | :--- |
| **C1** | Tổng số lần đăng nhập SSH thất bại ngày hôm qua | `C1=<số nguyên>` | Lọc `rule.groups:authentication_failed` → đọc tổng số *hits* |
| **C2** | Tên user bị thử đăng nhập sai nhiều nhất | `C2=user<số>` | Giữ bộ lọc C1 → bấm trường `data.srcuser` → xem *Top values* |
| **C3** | Địa chỉ IP gửi nhiều HTTP request web nhất | `C3=203.0.113.<octet>` | Lọc `data.id:*` (hoặc `rule.groups:web`) → bấm `data.srcip` → xem *Top values* |
| **C4** | Số lượng request trả về mã HTTP `404` | `C4=<số nguyên>` | Lọc `data.id:404` → đọc tổng số *hits* |
| **C5** | Khung giờ (`0`–`23`) có nhiều sự kiện nhất | `C5=<giờ 0-23>` | Bỏ bộ lọc, đặt Time Range = `Yesterday` → xem cột cao nhất trên histogram |
| **C6** | Số lượng request trả về mã HTTP `403` | `C6=<số nguyên>` | Lọc `data.id:403` → đọc tổng số *hits* |
| **C7** | Số lượng cảnh báo mức độ cao (`rule.level >= 10`) | `C7=<số nguyên>` | Lọc `rule.level >= 10` → đọc tổng số *hits* |
| **C8** | IP của lần đăng nhập SSH thành công **đầu tiên** trong ngày | `C8=172.20.0.<octet>` | Lọc `rule.groups:authentication_success` → sắp xếp `Time` **tăng dần** → đọc `data.srcip` dòng đầu |

### Phần B — Dựng và lưu Dashboard gồm 3 biểu đồ
- Trên Wazuh Dashboard, vào mục **Visualize → Create** và tạo tối thiểu **3 Visualization** (hoặc Dashboard), lưu lại với **tiêu đề bắt đầu bằng `bai1`** (viết thường), ví dụ:
  - `bai1-top-ip` (biểu đồ cột: Top `data.srcip`)
  - `bai1-http-status` (biểu đồ tròn: tỷ lệ mã trạng thái `data.id`)
  - `bai1-theo-gio` (biểu đồ đường: số lượng sự kiện theo thời gian)

### Pha kết thúc — Tự kiểm tra & nộp bài
- Chạy `checkwork` trên terminal `defender` để kiểm tra tiến độ từng mục (`q1`–`q8` hướng tới đúng $\ge 7/8$ câu, và `bai1_partB = Y`).
- Chạy `stoplab` để hoàn tất và đóng gói bài nộp.

---

## 8. Cơ chế chấm điểm tự động

Hệ thống chấm điểm tự động của Labtainers sử dụng `GRADE_CONTAINER = defender`, kết hợp trích xuất dữ liệu từ cả hai container thông qua script `prestop` mỗi khi người học chạy `checkwork` hoặc `stoplab`.

### 8.1. Luồng hoạt động của `prestop` và `results.config`

1. **`defender/_bin/prestop`**: xuất nội dung tệp `/home/ubuntu/answers.txt` ra `defender:prestop.stdout`. File `instr_config/results.config` dùng các biểu thức chính quy (REGEX) để tách lấy 8 giá trị số nguyên `_c1`..`_c8`:
   - `_c1`, `_c4`, `_c5`, `_c6`, `_c7`: bắt trực tiếp chữ số sau dấu `=`.
   - `_c2`: bắt phần số ngay sau `user` (regex `C2\s*=\s*user([0-9]+)`).
   - `_c3`: bắt octet cuối sau `203.0.113.` (regex `C3\s*=\s*203\.0\.113\.([0-9]+)`).
   - `_c8`: bắt octet cuối sau `172.20.0.` (regex `C8\s*=\s*172\.20\.0\.([0-9]+)`).
2. **`siem/_bin/prestop`**: sử dụng quyền `sudo -n` được giới hạn trong `/etc/sudoers.d/labtainer-onboarding` để:
   - In trạng thái nạp dữ liệu từ `/root/.onboarding_seeded`.
   - In đáp án chuẩn (`GT_C1=...` đến `GT_C8=...`) từ `/root/.onboarding_answers` → `results.config` trích xuất thành `_gt1`..`_gt8`.
   - Gọi `/usr/bin/python3 /home/ubuntu/savedobj-count.py`: dùng chứng chỉ quản trị của Indexer truy vấn endpoint `/_count` trên cả hai index `.kibana` và `.opensearch_dashboards` với truy vấn wildcard khớp `visualization.title: "bai1*"` hoặc `dashboard.title: "bai1*"`. Lấy giá trị lớn nhất giữa hai index; nếu `total >= 3`, script in chuỗi `PARTB_PASS` → `results.config` kiểm tra bằng `FILE_REGEX : PARTB_PASS` để gán biến `_partb`.

### 8.2. Bảng toàn bộ các Goal trong `instr_config/goals.config`

| Tên Goal | Biểu thức trong `goals.config` | Điều kiện đạt | Nguồn kiểm tra (`results.config`) |
| :--- | :--- | :--- | :--- |
| `q1` | `matchany : integer_equal : _c1 : result._gt1` | Số lần SSH thất bại SV điền khớp `GT_C1` | `defender:prestop.stdout` vs `siem:prestop.stdout` |
| `q2` | `matchany : integer_equal : _c2 : result._gt2` | ID trong `user<id>` SV điền khớp `GT_C2` | `defender:prestop.stdout` vs `siem:prestop.stdout` |
| `q3` | `matchany : integer_equal : _c3 : result._gt3` | Octet cuối IP web `203.0.113.<octet>` khớp `GT_C3` | `defender:prestop.stdout` vs `siem:prestop.stdout` |
| `q4` | `matchany : integer_equal : _c4 : result._gt4` | Số request HTTP 404 SV điền khớp `GT_C4` | `defender:prestop.stdout` vs `siem:prestop.stdout` |
| `q5` | `matchany : integer_equal : _c5 : result._gt5` | Khung giờ cao điểm (`0–23`) khớp `GT_C5` | `defender:prestop.stdout` vs `siem:prestop.stdout` |
| `q6` | `matchany : integer_equal : _c6 : result._gt6` | Số request HTTP 403 SV điền khớp `GT_C6` | `defender:prestop.stdout` vs `siem:prestop.stdout` |
| `q7` | `matchany : integer_equal : _c7 : result._gt7` | Số alert `rule.level >= 10` khớp `GT_C7` | `defender:prestop.stdout` vs `siem:prestop.stdout` |
| `q8` | `matchany : integer_equal : _c8 : result._gt8` | Octet cuối IP SSH thành công đầu tiên `172.20.0.<octet>` khớp `GT_C8` | `defender:prestop.stdout` vs `siem:prestop.stdout` |
| `bai1_partB` | `boolean : _partb` | Tồn tại ít nhất 3 Visualization/Dashboard có tiêu đề khớp `bai1*` (`PARTB_PASS`) | `siem:prestop.stdout` (qua `savedobj-count.py`) |

---

## 9. Bẫy thường gặp & điểm nhấn sư phạm

### Bẫy thường gặp của người học
1. **Quên đổi khoảng thời gian (Time Range):** Mặc định Wazuh Dashboard hiển thị `Last 15 minutes`, trong khi toàn bộ log thuộc ngày **hôm qua**. Người học không chuyển sang `Yesterday` sẽ thấy màn hình Discover trống rỗng.
2. **Truy cập quá sớm khi vừa khởi động lab:** `wazuh-indexer` và `seed-data.py` cần khoảng 1–2 phút để khởi động và nạp xong dữ liệu. Cần chờ và bấm *Refresh* nếu Discover chưa có bản ghi.
3. **Hiểu nhầm thông báo "API connection ... offline":** Khi `wazuh-manager` chưa sẵn sàng hoàn toàn, giao diện có thể báo mất kết nối API manager. Tuy nhiên bài lab này chỉ cần Discover/Visualize đọc trực tiếp từ `wazuh-indexer`, nên có thể bỏ qua cảnh báo này.
4. **Lọc thiếu phạm vi ở câu C3 (Top IP web):** Nếu bấm xem `Top values` của `data.srcip` mà không lọc `data.id:*` hoặc `rule.groups:web`, thống kê sẽ gộp cả IP từ log SSH và IDS, dễ dẫn đến sai kết quả.
5. **Quên đảo chiều sắp xếp thời gian ở câu C8:** Discover mặc định sắp xếp `Time` giảm dần (mới nhất ở trên cùng). Nếu không bấm đảo sang tăng dần, người học sẽ lấy nhầm IP của lần đăng nhập thành công cuối cùng trong ngày.
6. **Xóa mất tiền tố định dạng trong `~/answers.txt`:** Vì `results.config` dùng regex bắt cố định `user`, `203.0.113.`, `172.20.0.`, nếu người học chỉ điền số trần (ví dụ `C2=45` thay vì `C2=user45`) thì bộ chấm sẽ không khớp.
7. **Đặt tên Visualization sai quy ước ở Phần B:** Tiêu đề không bắt đầu bằng `bai1` (ví dụ `b1-top-ip`, `top-ip-bai1`) sẽ không được `savedobj-count.py` đếm vào kết quả `bai1_partB`.

### Điểm nhấn sư phạm
- **Tách riêng rào cản công cụ trước khi vào nghiệp vụ điều tra:** Không có tấn công thời gian thực giúp người mới tập trung hoàn toàn vào tư duy đọc log, hiểu cấu trúc JSON trên Wazuh mà không bị áp lực xử lý sự cố.
- **Hệ thống gợi ý phân tầng 3 cấp (Scaffolding):** Trong `docs/read_first.txt`, gợi ý được chia từ Cấp 1 (định hướng thao tác) → Cấp 2 (tên field cần chú ý) → Cấp 3 (câu truy vấn gần như hoàn chỉnh), giúp người học tự điều chỉnh mức hỗ trợ phù hợp.
- **Phân tách rõ tín hiệu và nhiễu nền:** Tỷ lệ dữ liệu mục tiêu (chiếm `> 40%` ở C2, C3; vượt trội `+12` sự kiện ở C5) đảm bảo người học thấy rõ mẫu hình trên biểu đồ và bảng Top values, tránh tình huống biên gây tranh cãi.

---

## 10. Cơ chế chống gian lận & cá nhân hóa

1. **Cá nhân hóa hoàn toàn bằng entropy hệ thống thay cho `RAND_REPLACE`:**
   - Do container `siem` kế thừa ảnh nền chung `soc-wazuh:latest` (như giải thích trong `config/parameter.config`), bài lab không dùng chỉ thị `RAND_REPLACE` của Labtainers mà để `seed-data.py` tự khởi tạo bộ sinh số ngẫu nhiên từ `os.urandom(8)` mỗi lần dựng container mới.
   - Cả 8 đáp án (`C1`–`C8`) đều thay đổi độc lập giữa các sinh viên và giữa các lần khởi tạo, khiến việc sao chép tệp `~/answers.txt` giữa hai sinh viên trở nên vô nghĩa.
2. **Cách ly container chứa script sinh dữ liệu và đáp án (`TERMINALS 0`):**
   - Container `siem` được cấu hình `TERMINALS 0` trong `start.config`, nên sinh viên không được cấp terminal trên `siem` để đọc mã nguồn `seed-data.py` hay tệp đáp án `/root/.onboarding_answers`.
3. **Nguyên tắc đặc quyền tối thiểu cho tiến trình chấm điểm:**
   - Tệp `/etc/sudoers.d/labtainer-onboarding` chỉ cấp quyền `NOPASSWD` cho user `ubuntu` trên `siem` chạy đúng 3 lệnh cố định phục vụ `prestop` (đọc `.onboarding_seeded`, đọc `.onboarding_answers`, và chạy `savedobj-count.py`).
4. **Không lộ đáp án khi tự kiểm tra:**
   - Tệp đáp án chuẩn chỉ tồn tại trên `siem`; khi sinh viên chạy `checkwork` trên `defender`, hệ thống chỉ phản hồi trạng thái đạt/chưa đạt (`Y`/`N`) của từng goal mà không tiết lộ giá trị `GT_C*`.
5. **Đảm bảo tính bất biến trong suốt phiên làm bài (Idempotency):**
   - Marker `/root/.onboarding_seeded` ngăn `seed-data.py` chạy lại nếu dịch vụ bị khởi động lại, giữ nguyên bộ dữ liệu và đáp án nhất quán trong suốt quá trình làm bài.

---

## 11. Tệp mã nguồn chính của bài

Tất cả đường dẫn dưới đây tính tương đối từ thư mục `labs/soc-onboarding/`:

| Đường dẫn tương đối | Mô tả ngắn |
| :--- | :--- |
| `config/about.txt` | Tóm tắt mục tiêu, năng lực A1 và thời lượng dự kiến của bài lab |
| `config/start.config` | Cấu hình mạng `SOC_NET`, định nghĩa 2 container `siem` (ẩn) và `defender` (hiển thị, X11), chỉ định `GRADE_CONTAINER` |
| `config/parameter.config` | Ghi chú lý do không dùng `RAND_REPLACE` và chuyển sang cơ chế tự random trong `seed-data.py` |
| `docs/read_first.txt` | Hướng dẫn dành cho người học: đăng nhập Dashboard, đề bài Phần A (8 câu) + gợi ý 3 cấp, yêu cầu Phần B (3 biểu đồ) và cách nộp bài |
| `dockerfiles/Dockerfile.soc-onboarding.siem.student` | Định nghĩa ảnh container `siem` từ `soc-wazuh:latest`, cài dịch vụ systemd `seed-onboarding.service`, cấu hình `sudoers`, múi giờ và `/entrypoint.sh` |
| `dockerfiles/Dockerfile.soc-onboarding.defender.student` | Định nghĩa ảnh container `defender` từ `labtainer.firefox3` với múi giờ `Asia/Ho_Chi_Minh` |
| `siem/seed-data.py` | Script Python sinh dữ liệu log cá nhân hóa cho "ngày hôm qua", nạp vào Wazuh Indexer qua Bulk API, tạo user `analyst`, ghi `/root/.onboarding_answers` và `/root/.onboarding_seeded` |
| `siem/savedobj-count.py` | Script kiểm tra Phần B: đếm số Visualization/Dashboard có tiêu đề `bai1*` trong `.kibana` và `.opensearch_dashboards`, in `PARTB_PASS` nếu $\ge 3$ |
| `siem/_bin/prestop` | Hook chạy khi chấm điểm trên `siem`: xuất trạng thái seed, đáp án chuẩn (`GT_C1`–`GT_C8`) và kết quả kiểm tra Phần B |
| `siem/_bin/fixlocal.sh` | Script khởi tạo cục bộ trống trên `siem` (việc nạp dữ liệu do systemd `seed-onboarding.service` đảm nhiệm) |
| `defender/_bin/fixlocal.sh` | Tạo tệp mẫu `/home/ubuntu/answers.txt` sẵn định dạng cho sinh viên điền đáp án Phần A |
| `defender/_bin/student_startup.sh` | Tự động đợi socket X11 và mở Firefox trỏ thẳng tới `https://172.20.0.20` |
| `defender/_bin/prestop` | Hook chạy khi chấm điểm trên `defender`: in nội dung `/home/ubuntu/answers.txt` ra stdout để bộ chấm trích xuất |
| `instr_config/results.config` | Định nghĩa các biểu thức chính quy trích xuất `_c1`..`_c8` (từ `defender`), `_gt1`..`_gt8` và `_partb` (từ `siem`) |
| `instr_config/goals.config` | Định nghĩa 9 tiêu chí chấm điểm tự động (`q1`–`q8` và `bai1_partB`) |
