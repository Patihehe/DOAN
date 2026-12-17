# Bài 2 — Chặng 0: `soc-log-to-alert` — Từ Log đến Alert: Giải phẫu một cảnh báo trên Wazuh

## 1. Thông tin chung

| Thuộc tính | Nội dung |
| :--- | :--- |
| **Mã bài lab** | `soc-log-to-alert` |
| **Chặng** | Chặng 0 — Nền tảng SIEM & Phân tích cảnh báo (Bài 2 trong lộ trình *Điều tra sự cố & Kỹ nghệ phát hiện trên SIEM*) |
| **Mục tiêu năng lực** | A2 + A3 (bước đệm sang Detection Engineering) |
| **Thời lượng ước tính** | ~75 phút |
| **Độ khó** | Cơ bản |
| **Số container** | 2 (`siem` — ẩn, `defender` — hiển thị) |
| **Kỹ năng chính** | Đọc hiểu pipeline xử lý log của Wazuh (`pre-decoder` → `decoder` → `rule` → `alert`), giải phẫu cấu trúc JSON của alert trên Discover, truy vấn lọc trường (`rule.groups`, `decoder.name`, `rule.level`, `data.*`), trực quan hóa dữ liệu trên Wazuh Dashboard |
| **MITRE ATT&CK (mức khái niệm qua dữ liệu mô phỏng)** | `T1110` (Brute Force — đăng nhập SSH thất bại hàng loạt), `T1078` (Valid Accounts — đăng nhập SSH thành công), `T1595` (Active Scanning — truy cập HTTP trả về 404/403 tới các đường dẫn nhạy cảm) |

---

## 2. Mục tiêu học tập

Sau khi hoàn thành bài lab, người học có thể:

1. **Giải thích đúng pipeline xử lý sự kiện của Wazuh**: phân biệt rõ vai trò của 3 giai đoạn `pre-decoder` (tách thời gian, hostname, tên chương trình), `decoder` (bóc tách các trường có cấu trúc từ nội dung log thô vào `data.*`) và `rule` (so khớp logic, gán `rule.id`, `rule.level`, `rule.description`, `rule.groups`).
2. **Phân biệt bản chất giữa Decoder và Rule**: hiểu rằng một `decoder` duy nhất (ví dụ `sshd`) có thể dẫn tới nhiều `rule` khác nhau tùy ngữ cảnh (đăng nhập thất bại khác luật và khác mức độ so với đăng nhập thành công).
3. **Giải phẫu thành thạo một cảnh báo trên Wazuh Discover**: biết cách mở rộng bản ghi, đối chiếu `full_log` (log thô gốc) với các trường đã giải mã (`data.srcip`, `data.srcuser`, `data.id`, `data.url`) và metadata của luật (`rule.id`, `rule.level`, `rule.groups`).
4. **Nắm vững thang đánh giá mức độ nghiêm trọng (`rule.level`)**: sử dụng thang điểm từ `0` đến `15` của Wazuh để sắp xếp ưu tiên xử lý (triage) từ cảnh báo nghiêm trọng nhất trở xuống.
5. **Xây dựng trực quan hóa cơ bản trên Dashboard**: tạo và lưu biểu đồ phân bố cảnh báo theo `decoder.name` và theo `rule.level` phục vụ giám sát SOC.

---

## 3. Bối cảnh & câu chuyện tại Công ty X

Tiếp nối Bài 1 (nơi thực tập sinh SOC làm quen với việc truy vấn và đếm số lượng sự kiện trên SIEM của **Công ty X** trong mạng nội bộ `172.20.0.0/24`), ở **Bài 2**, đội SOC nhận yêu cầu nâng cấp từ kỹ năng "tìm và đếm" sang kỹ năng **"đọc hiểu sâu một cảnh báo"**.

Trong ca trực mới, hệ thống SIEM (Wazuh) của Công ty X đã lưu trữ sẵn tập cảnh báo phát sinh trong ngày hôm qua từ hai máy chủ giả lập của doanh nghiệp:
- Máy chủ ứng dụng `app-01` (ghi nhận log xác thực SSH tại `/var/log/auth.log` và các cảnh báo tương quan tấn công).
- Máy chủ web `web-01` (ghi nhận log truy cập Apache tại `/var/log/apache2/access.log`).

Trước khi có thể phân loại cảnh báo (triage) chính xác và tự viết luật phát hiện (Detection Engineering) ở các chặng sau, người học đóng vai SOC Analyst ngồi tại trạm `defender`, truy cập Wazuh Dashboard tại `https://172.20.0.20` để "giải phẫu" từng loại cảnh báo, trả lời 8 câu hỏi chuyên môn và dựng 2 biểu đồ tổng quan cho ca trực.

---

## 4. Kiến trúc hệ thống

Hệ thống chạy trên mạng ảo `SOC_NET` (`172.20.0.0/24`, gateway `172.20.0.101`) gồm 2 container, trong đó không có container `attacker` hay `target` chạy trực tiếp mà dữ liệu cảnh báo từ `app-01` và `web-01` được nạp sẵn vào Wazuh Indexer.

| Tên container | Địa chỉ IP | Vai trò | Hiển thị / Ẩn | Base image & Dịch vụ chính |
| :--- | :--- | :--- | :--- | :--- |
| `siem` | `172.20.0.20` | Máy chủ SIEM trung tâm (Wazuh) lưu trữ dữ liệu cảnh báo đã seed và cung cấp ground truth khi chấm điểm | **Ẩn** (`TERMINALS 0`) | `localhost:5000/soc-wazuh:latest`; `systemd` (`/entrypoint.sh`), `wazuh-indexer` (HTTPS `:9200`), `wazuh-dashboard` (HTTPS `:443`), `wazuh-manager`, dịch vụ oneshot `seed-lta.service` chạy `seed-data.py` |
| `defender` | `172.20.0.30` | Trạm làm việc của SOC Analyst và là container chấm điểm (`GRADE_CONTAINER`) | **Hiển thị** (`TERMINALS 1`, `X11 YES`) | `$registry/labtainer.firefox3`; `systemd`, X11 + Firefox (tự mở `https://172.20.0.20`), terminal để điền `~/answers.txt` và chạy `checkwork` |

```mermaid
flowchart LR
    subgraph SOC_NET["Mang SOC_NET 172.20.0.0/24 - Gateway 172.20.0.101"]
        subgraph DEF["Container defender - 172.20.0.30 - Hien thi / GRADE_CONTAINER"]
            FF["Firefox - X11"]
            TERM["Terminal ubuntu - answers.txt / checkwork"]
        end

        subgraph SIEM["Container siem - 172.20.0.20 - An"]
            DASH["Wazuh Dashboard - HTTPS 443"]
            IDX["Wazuh Indexer - OpenSearch 9200"]
            SEED["seed-lta.service - seed-data.py"]
            GT["File /root/.lta_answers & savedobj-count.py"]
        end
    end

    FF -- "HTTPS 172.20.0.20" --> DASH
    DASH -- "Truy van wazuh-alerts-*" --> IDX
    SEED -- "Bulk API + tao user analyst" --> IDX
    SEED -- "Ghi dap an chuan" --> GT
    TERM -. "Labtainers prestop / checkwork" .-> GT
```

---

## 5. Cơ chế tự động & luồng sự kiện

Bài lab không chạy kịch bản tấn công thời gian thực mà sử dụng cơ chế **tự động sinh và nạp dữ liệu cảnh báo (seed)** ngay khi container khởi động.

### 5.1. Quy trình khởi tạo trên `siem` (`seed-lta.service` → `siem/seed-data.py`)

1. **Khởi động dịch vụ nền**: `/entrypoint.sh` chuẩn hóa quyền thư mục cho `wazuh-indexer` và `wazuh-dashboard`, xóa các tệp trạng thái agent cũ (`/var/ossec/queue/rids/*`, `/var/ossec/etc/client.keys`, `/var/ossec/queue/agents-timestamp`) rồi khởi chạy `/sbin/init`.
2. **Đảm bảo chạy một lần (Idempotent)**: `seed-lta.service` (loại `oneshot`, `RemainAfterExit=yes`, chạy sau `wazuh-indexer.service`) gọi `seed-data.py`. Nếu tệp đánh dấu `/root/.lta_seeded` đã tồn tại, script thoát ngay.
3. **Khởi động `wazuh-manager` nền & sinh ngẫu nhiên cá nhân hóa**:
   - Gọi nền `systemctl start wazuh-manager`.
   - Khởi tạo bộ sinh số ngẫu nhiên từ 8 byte entropy hệ thống (`os.urandom(8)`).
   - Sinh ngẫu nhiên số lượng bản ghi nhiễu nền và sự kiện cho từng nhóm:
     - `FAILCOUNT` (SSH thất bại): `120`–`350` bản ghi.
     - `SUCCESS` (SSH thành công nội bộ): `5`–`9` bản ghi.
     - Web access log: `C404` (`25`–`95`), `C403` (`12`–`70`), `C200` (`150`–`260`), được xáo trộn ngẫu nhiên.
     - `ATTACK` (cảnh báo tấn công tương quan): `3`–`14` bản ghi.
   - Sinh ngẫu nhiên mức độ nghiêm trọng `LEVEL_ATTACK` trong đoạn `[10, 14]`.
   - Sinh 4 mã `rule.id` phân biệt trong đoạn `[100000, 199999]`, sắp xếp tăng dần để gán cho 4 loại luật: `RULE_SSHFAIL < RULE_SSHOK < RULE_WEB < RULE_ATTACK`.
4. **Tạo tài liệu theo mốc thời gian ngày hôm qua**:
   - Index đích có tên `wazuh-alerts-4.x-YYYY.MM.DD` ứng với ngày hôm qua (`yesterday`, múi giờ `Asia/Ho_Chi_Minh`, `+0700`).
   - Thời gian từng bản ghi phân bố ngẫu nhiên trong khung `00:00:00` đến `23:59:59` của ngày hôm qua.
5. **Chờ Wazuh Indexer sẵn sàng & nạp dữ liệu**:
   - Thăm dò `GET https://localhost:9200/_cluster/health` (dùng chứng chỉ mTLS admin, tối đa 80 lần × 5 giây).
   - Tạo thêm tài khoản nội bộ `analyst` (quyền `admin`) qua `/_plugins/_security/api/internalusers/analyst`.
   - Đẩy toàn bộ tài liệu theo từng lô 500 bản ghi (1000 dòng NDJSON) vào `/_bulk`, sau đó gọi `/_refresh`.
6. **Lưu đáp án chuẩn & đánh dấu hoàn tất**:
   - Ghi 8 đáp án chuẩn (`GT_C1`..`GT_C8`) vào `/root/.lta_answers`.
   - Ghi thông tin tổng số bản ghi và tên index vào `/root/.lta_seeded`.

### 5.2. Quy trình khởi tạo trên `defender`

- `defender/_bin/fixlocal.sh`: tạo sẵn tệp bài làm mẫu `/home/ubuntu/answers.txt` gồm 8 dòng `C1=` đến `C8=` nếu chưa tồn tại.
- `defender/_bin/student_startup.sh`: khi user thường đăng nhập, chờ socket X11 sẵn sàng (tạo symlink từ `/var/tmp/.X11-unix` sang `/tmp/.X11-unix` nếu cần) rồi tự động mở Firefox tới `https://172.20.0.20`.

### 5.3. Sơ đồ trình tự luồng sự kiện

```mermaid
sequenceDiagram
    participant SYS as systemd tren siem
    participant SEED as seed-data.py
    participant IDX as Wazuh Indexer 9200
    participant DEF as defender - Firefox & Terminal
    participant DASH as Wazuh Dashboard 443
    participant GRADE as Labtainers checkwork

    SYS->>SEED: Chay seed-lta.service sau wazuh-indexer
    SEED->>SEED: Sinh ngau nhien os.urandom - so luong, rule.id, LEVEL_ATTACK
    loop Cho cluster health toi da 80 lan
        SEED->>IDX: GET /_cluster/health voi mTLS cert
        IDX-->>SEED: status green/yellow
    end
    SEED->>IDX: PUT internalusers/analyst & POST /_bulk wazuh-alerts-4.x-YYYY.MM.DD
    SEED->>IDX: POST /<INDEX>/_refresh
    SEED->>SYS: Ghi /root/.lta_answers va /root/.lta_seeded

    Note over DEF: fixlocal.sh tao ~/answers.txt; student_startup.sh mo Firefox
    DEF->>DASH: Dang nhap & truy van Discover - Yesterday
    DASH->>IDX: Tim kiem va tong hop wazuh-alerts-*
    IDX-->>DASH: Tra ve alert co full_log, predecoder, decoder, data, rule
    DEF->>DASH: Tao va luu >= 2 bieu do ten bai2*
    DASH->>IDX: Luu Saved Objects vao .kibana / .opensearch_dashboards
    DEF->>DEF: Dien C1..C8 vao ~/answers.txt

    DEF->>GRADE: Chay checkwork / stoplab
    GRADE->>DEF: Chay defender/_bin/prestop - doc ~/answers.txt
    GRADE->>SYS: Chay siem/_bin/prestop - doc .lta_answers & chay savedobj-count.py
    GRADE-->>DEF: Cham q1..q8 va bai2_partB
```

---

## 6. Nguồn log & dấu vết (IOC) mà người học quan sát được

Tất cả dữ liệu được lưu trong index `wazuh-alerts-4.x-YYYY.MM.DD` (truy vấn qua index pattern `wazuh-alerts-*` với khung thời gian **Yesterday**).

### 6.1. Các nguồn log giả lập và đường dẫn

| Agent giả lập | `agent.id` | Đường dẫn (`location`) | Loại log / cảnh báo |
| :--- | :--- | :--- | :--- |
| `app-01` | `001` | `/var/log/auth.log` | Log xác thực SSH (`sshd` thất bại và thành công) và cảnh báo tương quan tấn công (`correlation`) |
| `web-01` | `002` | `/var/log/apache2/access.log` | Log truy cập HTTP của máy chủ web Apache (`web-accesslog`) |

### 6.2. Cấu trúc các trường Wazuh và nhóm luật

Mỗi bản ghi alert trong Discover chứa đầy đủ các lớp trường phản ánh 3 bước của pipeline:

- **Lớp log gốc & định danh**: `timestamp`, `full_log`, `location`, `manager.name` (`siem`), `agent.id`, `agent.name`.
- **Bước 1 — Pre-decoder**: `predecoder.timestamp`, `predecoder.hostname`, `predecoder.program_name`.
- **Bước 2 — Decoder & dữ liệu bóc tách**: `decoder.name` và nhánh `data.*` (`data.srcip`, `data.srcuser`, `data.id`, `data.url`, `data.protocol`).
- **Bước 3 — Rule**: `rule.id`, `rule.level`, `rule.description`, `rule.groups`, `rule.firedtimes`, `rule.mail`.

| Nhóm sự kiện | `decoder.name` | `rule.groups` | `rule.level` | `rule.id` | Trường `data.*` & Dấu vết (IOC) quan sát được |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **SSH thất bại** (nhiễu dò mật khẩu) | `sshd` | `authentication_failed`, `syslog`, `sshd` | `5` | `RULE_SSHFAIL` (ngẫu nhiên `100000`–`199999`) | `data.srcip` thuộc dải ngoài `203.0.113.2`–`254`; `data.srcuser` dạng `user<11..89>`; `full_log` chứa chuỗi `Failed password for <user> from <ip>` |
| **SSH thành công** (quản trị nội bộ) | `sshd` | `authentication_success`, `syslog`, `sshd` | `3` | `RULE_SSHOK` (ngẫu nhiên `100000`–`199999`, lớn hơn `RULE_SSHFAIL`) | `data.srcip` thuộc dải nội bộ `172.20.0.31`–`59`; `data.srcuser` là `admin`; `full_log` chứa chuỗi `Accepted password for admin from <ip>` |
| **Web access log** (nhiễu truy cập & quét đường dẫn) | `web-accesslog` | `web`, `accesslog` | `5` (với `404`/`403`) hoặc `3` (với `200`) | `RULE_WEB` (ngẫu nhiên `100000`–`199999`) | `data.srcip` thuộc `203.0.113.2`–`254`; `data.id` chứa mã trạng thái HTTP (`200`, `403`, `404`); `data.url` thuộc `{/, /index.php, /admin, /login}`; `data.protocol` là `GET`; `full_log` định dạng Apache access log |
| **Cảnh báo tấn công tương quan** (nghiêm trọng nhất) | `correlation` | `ids`, `attack` | `LEVEL_ATTACK` (ngẫu nhiên `10`–`14`) | `RULE_ATTACK` (ngẫu nhiên `100000`–`199999`, lớn nhất trong 4 luật) | `data.srcip` thuộc `203.0.113.2`–`254`; `rule.description` là `Multiple correlated events - possible attack`; `full_log` dạng `ids: correlated alert from <ip>` |

### 6.3. Ví dụ câu lệnh truy vấn KQL/Lucene gợi ý trên Discover

```text
rule.groups:attack
rule.groups:authentication_failed
rule.groups:authentication_success
decoder.name:web-accesslog
```

---

## 7. Nhiệm vụ của người học theo từng pha/phần

### Pha 0: Truy cập Wazuh Dashboard & chuẩn bị không gian điều tra

1. Sử dụng trình duyệt Firefox tự mở trên `defender` tại địa chỉ `https://172.20.0.20` và đăng nhập bằng thông tin cung cấp trong `docs/read_first.txt`.
2. Nếu xuất hiện banner `"API offline"` của `wazuh-manager`, bỏ qua vì dữ liệu đã được nạp sẵn trực tiếp vào Indexer.
3. Mở **Discover**, chọn index pattern `wazuh-alerts-*`, chuyển bộ lọc thời gian sang **Yesterday**, bấm mũi tên `>` đầu mỗi dòng để mở rộng và quan sát chi tiết JSON của cảnh báo.

### Pha 1 (Phần A): Giải phẫu cảnh báo và điền 8 câu hỏi vào `~/answers.txt`

Người học chỉnh sửa tệp `/home/ubuntu/answers.txt` trên container `defender` (đã được tạo sẵn mẫu bởi `fixlocal.sh`), điền **duy nhất 1 số nguyên** ngay sau dấu `=` cho từng câu:

```text
C1=<rule.id của alert nghiêm trọng nhất>
C2=<rule.level của alert nghiêm trọng nhất>
C3=<rule.id của alert SSH đăng nhập thất bại>
C4=<rule.id của alert SSH đăng nhập thành công>
C5=<số thứ tự phương án (1..4) chỉ tên field chứa mã HTTP từ Apache full_log>
C6=<rule.id của alert Web>
C7=<số thứ tự bước gán level và tên luật trong pipeline Wazuh (1..3)>
C8=<mức rule.level tối đa trong thang điểm Wazuh>
```

- **C1, C2**: Tìm alert có `rule.level` cao nhất (sắp xếp giảm dần theo `rule.level` hoặc lọc `rule.groups:attack`) và ghi lại `rule.id`, `rule.level`.
- **C3, C4**: So sánh 2 loại alert cùng `decoder.name: "sshd"` (`rule.groups:authentication_failed` và `rule.groups:authentication_success`) để ghi nhận hai `rule.id` khác nhau.
- **C5**: Mở một alert Web (`decoder.name:web-accesslog`), đối chiếu mã HTTP trong `full_log` với các trường đã giải mã để chọn đúng đáp án trắc nghiệm (1: `data.srcip`, 2: `data.id`, 3: `rule.level`, 4: `decoder.name`).
- **C6**: Ghi lại `rule.id` của alert Web (`decoder.name:web-accesslog`).
- **C7, C8**: Hai câu hỏi củng cố kiến thức nền tảng về thứ tự bước `rule` trong pipeline Wazuh (`pre-decoder=1`, `decoder=2`, `rule=3`) và giá trị trần của thang điểm `rule.level`.

### Pha 2 (Phần B): Dựng và lưu 2 biểu đồ trên Wazuh Dashboard

Trong mục **Visualize → Create visualization** (chọn index `wazuh-alerts-*`), tạo 2 biểu đồ, bấm **Update** để hiển thị rồi **Save** với tên bắt đầu bằng `bai2`:

1. `bai2-theo-decoder`: Biểu đồ Pie hoặc Bar, cấu hình **Buckets → Terms** theo trường `decoder.name`.
2. `bai2-theo-level`: Biểu đồ Bar, cấu hình **Buckets → Terms** theo trường `rule.level`.

### Pha 3: Kiểm tra và nộp bài

- Chạy lệnh `checkwork` trên terminal `defender` để tự kiểm tra kết quả các mục `q1`..`q8` (mục tiêu đạt ≥ 7/8) và `bai2_partB` (≥ 2 biểu đồ tên bắt đầu bằng `bai2`).
- Chạy `stoplab` khi hoàn tất để đóng lab và ghi nhận kết quả cuối cùng.

---

## 8. Cơ chế chấm điểm tự động

### 8.1. Bảng các goal trong `instr_config/goals.config`

| Tên goal | Loại kiểm tra | Điều kiện đạt | Nơi kiểm tra (trích xuất trong `results.config`) |
| :--- | :--- | :--- | :--- |
| `q1` | `matchany : integer_equal` | `_c1 == result._gt1` (`rule.id` alert nghiêm trọng nhất) | `_c1` từ `defender:prestop.stdout` (`C1\s*=\s*([0-9]+)`); `_gt1` từ `siem:prestop.stdout` (`GT_C1=([0-9]+)`) |
| `q2` | `matchany : integer_equal` | `_c2 == result._gt2` (`rule.level` alert nghiêm trọng nhất) | `_c2` từ `defender:prestop.stdout` (`C2\s*=\s*([0-9]+)`); `_gt2` từ `siem:prestop.stdout` (`GT_C2=([0-9]+)`) |
| `q3` | `matchany : integer_equal` | `_c3 == result._gt3` (`rule.id` alert SSH thất bại) | `_c3` từ `defender:prestop.stdout` (`C3\s*=\s*([0-9]+)`); `_gt3` từ `siem:prestop.stdout` (`GT_C3=([0-9]+)`) |
| `q4` | `matchany : integer_equal` | `_c4 == result._gt4` (`rule.id` alert SSH thành công) | `_c4` từ `defender:prestop.stdout` (`C4\s*=\s*([0-9]+)`); `_gt4` từ `siem:prestop.stdout` (`GT_C4=([0-9]+)`) |
| `q5` | `matchany : integer_equal` | `_c5 == result._gt5` (trường chứa mã HTTP) | `_c5` từ `defender:prestop.stdout` (`C5\s*=\s*([0-9]+)`); `_gt5` từ `siem:prestop.stdout` (`GT_C5=([0-9]+)`) |
| `q6` | `matchany : integer_equal` | `_c6 == result._gt6` (`rule.id` alert Web) | `_c6` từ `defender:prestop.stdout` (`C6\s*=\s*([0-9]+)`); `_gt6` từ `siem:prestop.stdout` (`GT_C6=([0-9]+)`) |
| `q7` | `matchany : integer_equal` | `_c7 == result._gt7` (thứ tự bước Rule trong pipeline) | `_c7` từ `defender:prestop.stdout` (`C7\s*=\s*([0-9]+)`); `_gt7` từ `siem:prestop.stdout` (`GT_C7=([0-9]+)`) |
| `q8` | `matchany : integer_equal` | `_c8 == result._gt8` (mức `rule.level` tối đa) | `_c8` từ `defender:prestop.stdout` (`C8\s*=\s*([0-9]+)`); `_gt8` từ `siem:prestop.stdout` (`GT_C8=([0-9]+)`) |
| `bai2_partB` | `boolean` | `_partb` là đúng (xuất hiện chuỗi `PARTB_PASS`) | `_partb` từ `siem:prestop.stdout` (`FILE_REGEX : PARTB_PASS`) |

### 8.2. Cách hoạt động của `prestop`, `savedobj-count.py` và `results.config`

1. Khi người học chạy `checkwork` hoặc `stoplab`, Labtainers tự động kích hoạt script `prestop` trên từng container và thu nhận `stdout` của chúng:
   - **`defender/_bin/prestop`**: xuất marker `DEFENDER_PRESTOP_MARKER` và toàn bộ nội dung `/home/ubuntu/answers.txt`.
   - **`siem/_bin/prestop`**: sử dụng `sudo -n` (được cấp phép giới hạn trong `/etc/sudoers.d/labtainer-lta`) để xuất:
     - Trạng thái seed từ `/root/.lta_seeded` (hoặc `NOT_SEEDED`).
     - Đáp án chuẩn sinh động của phiên container từ `/root/.lta_answers` (`GT_C1=...` đến `GT_C8=...`).
     - Kết quả kiểm tra Phần B từ `/usr/bin/python3 /home/ubuntu/savedobj-count.py`.
2. **`siem/savedobj-count.py`**:
   - Truy vấn trực tiếp OpenSearch (`https://localhost:9200`) bằng chứng chỉ mTLS admin tới hai index hệ thống `.kibana` và `.opensearch_dashboards` (`/_count`).
   - Sử dụng truy vấn `bool.should` với `wildcard` trên `visualization.title: "bai2*"` và `dashboard.title: "bai2*"`.
   - Lấy giá trị lớn nhất giữa hai index (`SAVEDOBJ_COUNT=<n>`). Nếu `total >= 2`, script in thêm dòng `PARTB_PASS` để `results.config` ghi nhận `_partb` đạt.
3. **`instr_config/results.config` và `goals.config`**:
   - Trích xuất 8 giá trị `_c1`..`_c8` từ bài làm sinh viên và 8 giá trị `_gt1`..`_gt8` từ ground truth, sau đó đối chiếu từng cặp bằng phép so sánh số nguyên `integer_equal`.

---

## 9. Bẫy thường gặp & điểm nhấn sư phạm

### Điểm nhấn sư phạm
- **Tách bạch khái niệm Decoder và Rule**: Thiết kế câu C3 và C4 dùng chung một `decoder.name` (`sshd`) nhưng sinh ra hai `rule.id` và hai mức `rule.level` khác nhau (`5` cho thất bại, `3` cho thành công), giúp người học không bị nhầm lẫn hai tầng xử lý quan trọng nhất khi học viết luật Wazuh sau này.
- **Đối chiếu log thô (`full_log`) với dữ liệu có cấu trúc (`data.*`)**: Câu C5 buộc người học mở chi tiết alert web và so khớp trực tiếp dòng Apache thô với trường `data.id`, tạo tư duy kiểm chứng decoder khi viết luật hoặc xử lý lỗi parse.
- **Hệ thống gợi ý phân tầng 3 cấp**: Trong `docs/read_first.txt`, bài lab cung cấp gợi ý từ mức khái niệm (Cấp 1) → bộ lọc tìm kiếm (Cấp 2) → thao tác chi tiết (Cấp 3), hỗ trợ tự học theo năng lực.

### Bẫy thường gặp của người học
1. **Không thấy dữ liệu trên Discover**: Quên chuyển bộ lọc thời gian từ mặc định (`Last 15 minutes`) sang **Yesterday** (vì `seed-data.py` nạp dữ liệu vào ngày hôm qua).
2. **Hoang mang trước banner `"API offline"`**: Tưởng lab bị lỗi do `wazuh-manager` chưa kết nối API với Dashboard, trong khi dữ liệu đã nằm sẵn trong Wazuh Indexer và mọi thao tác Discover/Visualize vẫn hoạt động bình thường.
3. **Nhầm `data.id` với `rule.id`**: Trong alert web của Wazuh, mã trạng thái HTTP (`200`, `403`, `404`) được bóc tách vào trường `data.id`, không phải `rule.id` hay `rule.level`.
4. **Sao chép số ví dụ trong tài liệu hướng dẫn**: Ghi trực tiếp con số minh họa trong `read_first.txt` vào `~/answers.txt` thay vì tra cứu trên Dashboard của phiên container mình (sẽ sai vì `rule.id` được sinh ngẫu nhiên).
5. **Lỗi lưu biểu đồ ở Phần B**:
   - Quên bấm nút **Update** ở đáy bảng cấu hình trước khi bấm **Save**.
   - Đặt tên biểu đồ sai tiền tố (ví dụ `Bai2-...` viết hoa chữ `B`, hoặc `bieu-do-2`) khiến truy vấn wildcard `bai2*` trong `savedobj-count.py` không khớp.
6. **Sai định dạng tệp `~/answers.txt`**: Xóa mất tiền tố `C1=` hoặc thêm văn bản dư thừa vào giữa `C1=` và con số khiến biểu thức chính quy `C1\s*=\s*([0-9]+)` không bắt được giá trị.

---

## 10. Cơ chế chống gian lận & cá nhân hóa

1. **Tự sinh ngẫu nhiên bằng entropy hệ thống thay cho `RAND_REPLACE`**:
   - Tệp `config/parameter.config` được để trống có chủ đích vì container `siem` dùng base image `localhost:5000/soc-wazuh:latest` khiến cơ chế boot-hook `parameterize`/`fixlocal` mặc định của Labtainers bị bỏ qua.
   - Thay vào đó, `siem/seed-data.py` gọi `random.seed(int.from_bytes(os.urandom(8), "big"))` để tạo bộ dữ liệu độc lập cho từng phiên container.
2. **Cá nhân hóa các giá trị đáp án & phân bố dữ liệu**:
   - Bốn mã `rule.id` (`RULE_SSHFAIL`, `RULE_SSHOK`, `RULE_WEB`, `RULE_ATTACK`) được chọn ngẫu nhiên không trùng lặp trong đoạn `[100000, 199999]` (vô hiệu hóa việc chép đáp án C1, C3, C4, C6 giữa các sinh viên).
   - Mức nghiêm trọng `LEVEL_ATTACK` ngẫu nhiên trong đoạn `[10, 14]` (vô hiệu hóa việc chép đáp án C2).
   - Số lượng bản ghi của từng nhóm (`FAILCOUNT`, `SUCCESS`, `C404`, `C403`, `C200`, `ATTACK`) cũng được sinh ngẫu nhiên, khiến số liệu thống kê và biểu đồ Phần B khác nhau giữa từng sinh viên.
3. **Cô lập container chứa đáp án và giới hạn đặc quyền**:
   - Container `siem` cấu hình `TERMINALS 0` (ẩn hoàn toàn terminal đối với người học).
   - Đáp án chuẩn lưu tại `/root/.lta_answers` thuộc quyền `root`; tệp `/etc/sudoers.d/labtainer-lta` (quyền `440`) chỉ cấp `NOPASSWD` cho user `ubuntu` chạy đúng các lệnh đọc phục vụ `siem/_bin/prestop` và `savedobj-count.py`.
4. **Chấm điểm đối chiếu động**:
   - `goals.config` không gắn cứng đáp án cố định cho các câu hỏi cá nhân hóa mà đối chiếu trực tiếp kết quả nộp của `defender` với ground truth sinh động của chính container `siem` trong cùng phiên làm bài.

---

## 11. Tệp mã nguồn chính của bài

Tất cả đường dẫn dưới đây tính tương đối từ thư mục `labs/soc-log-to-alert/`:

- `config/about.txt`: Mô tả tóm tắt mục tiêu năng lực (`A2+A3`), nội dung và thời lượng (~75 phút) của bài lab.
- `config/start.config`: Định nghĩa mạng `SOC_NET` (`172.20.0.0/24`), 2 container `siem` (ẩn) và `defender` (hiển thị, X11, `GRADE_CONTAINER`).
- `config/parameter.config`: Để trống có chủ đích, ghi chú lý do chuyển sang cơ chế tự random trong `seed-data.py`.
- `docs/read_first.txt`: Hướng dẫn dành cho sinh viên (sơ đồ pipeline Wazuh, thông tin đăng nhập Dashboard, 8 câu hỏi Phần A, gợi ý 3 cấp, yêu cầu Phần B và cách nộp bài).
- `instr_config/results.config`: Quy tắc regex trích xuất `_c1`..`_c8` từ `defender:prestop.stdout`, `_gt1`..`_gt8` và cờ `PARTB_PASS` từ `siem:prestop.stdout`.
- `instr_config/goals.config`: Định nghĩa 9 mục tiêu chấm điểm tự động (`q1`..`q8` và `bai2_partB`).
- `dockerfiles/Dockerfile.soc-log-to-alert.siem.student`: Đóng gói container `siem` từ `soc-wazuh:latest`, cấu hình `seed-lta.service`, `/entrypoint.sh`, `/etc/sudoers.d/labtainer-lta` và override systemd cho `wazuh-indexer`/`wazuh-manager`.
- `dockerfiles/Dockerfile.soc-log-to-alert.defender.student`: Đóng gói container `defender` từ `labtainer.firefox3` với múi giờ `Asia/Ho_Chi_Minh`.
- `siem/seed-data.py`: Script Python tự sinh ngẫu nhiên và nạp toàn bộ dữ liệu cảnh báo ngày hôm qua vào Wazuh Indexer, tạo user `analyst`, ghi `/root/.lta_answers` và `/root/.lta_seeded`.
- `siem/savedobj-count.py`: Script Python truy vấn OpenSearch (`.kibana` và `.opensearch_dashboards`) để đếm số visualization/dashboard có tên bắt đầu bằng `bai2*` và xuất cờ `PARTB_PASS` khi đạt `>= 2`.
- `siem/_bin/prestop`: Script thu thập trạng thái seed, đáp án chuẩn `/root/.lta_answers` và kết quả `savedobj-count.py` phục vụ chấm điểm.
- `siem/_bin/fixlocal.sh`: Script khởi tạo cục bộ trống trên `siem` (không dùng do base image `soc-wazuh`).
- `defender/_bin/fixlocal.sh`: Tạo sẵn tệp mẫu `/home/ubuntu/answers.txt` với 8 trường `C1=`..`C8=`.
- `defender/_bin/student_startup.sh`: Đồng bộ socket X11 và tự động mở Firefox tới `https://172.20.0.20` khi người học vào container `defender`.
- `defender/_bin/prestop`: Script xuất nội dung `/home/ubuntu/answers.txt` ra `stdout` khi chạy `checkwork` hoặc `stoplab`.
