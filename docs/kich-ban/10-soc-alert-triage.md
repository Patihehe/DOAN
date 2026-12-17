# Bài 10 — Chặng 3: `soc-alert-triage` — Triage Hàng Đợi Cảnh Báo SOC (Phân loại TP/BTP/FP, Xếp ưu tiên & Xử lý P1 Chen Ngang)

## 1. Thông tin chung

| Thuộc tính | Nội dung |
| :--- | :--- |
| **Mã bài lab** | `soc-alert-triage` |
| **Chặng** | Chặng 3 — Vận hành SOC, Điều tra & Ứng phó sự cố |
| **Thời lượng ước tính** | 60–75 phút (~5 phút/ticket cho hàng đợi 12 cảnh báo + xử lý P1 chen ngang & đề xuất tinh chỉnh luật) |
| **Độ khó** | Trung bình – Nâng cao (SOC Analyst Tier 1 / Tier 1.5) |
| **Số lượng container** | 2 container (`siem` ẩn, `defender` hiển thị & chấm điểm) |
| **Kỹ năng chính** | Triage hàng đợi cảnh báo SIEM (Wazuh); phân biệt TP / BTP / FP; đối chiếu ngữ cảnh doanh nghiệp (CMDB/SVC, Change Ticket, On-Call, Nghỉ phép); pivot log thô trên nhiều máy chủ; xếp hạng ưu tiên theo ma trận Tài sản × Giai đoạn; tương quan chuỗi sự cố APT; xử lý P1 chen ngang & bảo toàn bằng chứng số; viết yêu cầu tinh chỉnh luật (Alert Tuning) |
| **MITRE ATT&CK liên quan** | `T1110` (Brute Force), `T1190` (Exploit Public-Facing Application), `T1505` (Server Software Component / Web Shell), `T1048` (Exfiltration Over Alternative Protocol — DNS), `T1078` (Valid Accounts), `T1055` (Process Injection / Masquerading), `T1070` (Indicator Removal), `T1071` (Application Layer Protocol — C2 qua HTTPS/443) |

---

## 2. Mục tiêu học tập

Sau khi hoàn thành bài lab, người học có khả năng:

1. **Vận hành quy trình Triage chuẩn (SOP)**: Tiếp nhận hàng đợi cảnh báo đầu ca trên Wazuh Dashboard, không vội vàng kết luận chỉ dựa vào tiêu đề cảnh báo mà luôn kiểm chứng chéo từ ít nhất 2 nguồn độc lập (log thô tại máy chủ đích và hồ sơ ngữ cảnh doanh nghiệp).
2. **Phân loại chính xác 3 nhóm kết luận (`TP` / `BTP` / `FP`)**:
   - Nhận diện **True Positive (TP)** — hoạt động độc hại có thật, không được phê duyệt.
   - Nhận diện **Benign True Positive (BTP)** — hành vi kích hoạt luật có thật nhưng nằm trong phạm vi được phê duyệt hợp lệ (phiếu thay đổi `CHG`, lịch trực `OC`).
   - Nhận diện **False Positive (FP)** — luật phát hiện kích hoạt nhầm trên dịch vụ nền hợp lệ đã duyệt (`SVC`).
3. **Áp dụng nguyên tắc khớp ngữ cảnh nghiêm ngặt**: Kiểm tra đủ 4 điều kiện (đúng máy chủ, đúng chủ thể, còn hiệu lực, nằm trong khung thời gian) trước khi đóng cảnh báo; phát hiện các "phiếu lệch" đã hết hạn hoặc sai phạm vi.
4. **Xếp hạng ưu tiên theo Ma trận Rủi ro**: Đánh giá đúng mức độ quan trọng của tài sản (`Cao / TB / Thấp`) kết hợp giai đoạn tiến triển cao nhất của sự cố (`A — Đang tác động`, `B — Đã truy cập`, `C — Chỉ thử`) để ấn định mức ưu tiên `P1..P4`.
5. **Ứng phó sự cố P1 chen ngang & tương quan đa cảnh báo**: Tạm dừng hàng đợi thường khi có cảnh báo nghiêm trọng (`INC-113`), truy vết quan hệ cha–con giữa tiến trình và phiên đăng nhập (`ppid` ↔ `sshd`) để ghép nối với sự cố trước đó (`INC-109`), lập phiếu leo thang đầy đủ IOC và chọn hành động ngăn chặn không làm mất bằng chứng số (tránh tắt nguồn, xóa tệp sớm hoặc đóng ticket vội).
6. **Cải tiến chất lượng phát hiện (Alert Tuning)**: Đề xuất phương án tinh chỉnh luật SIEM cho các trường hợp báo giả (`FP`) để giảm nhiễu cho các ca trực tiếp theo.

---

## 3. Bối cảnh & câu chuyện tại Công ty X

Vào đầu ca sáng tại trung tâm vận hành an ninh mạng (SOC) của **Công ty X** (hạ tầng mạng nội bộ `172.20.0.0/24`), hàng đợi trên hệ thống **Wazuh SIEM** đang tồn đọng **12 ticket chưa xử lý** (`INC-101` đến `INC-112`) phát sinh trong suốt ca đêm (từ khoảng 01:40 đến 03:00 sáng ngày 18/11).

Đêm qua, hạ tầng Công ty X diễn ra đồng thời nhiều hoạt động vận hành bình thường:
- Hệ thống quét lỗ hổng nội bộ chạy định kỳ.
- Đối tác pentest thuê ngoài kiểm thử bảo mật máy chủ web theo phiếu thay đổi.
- Hệ thống CI/CD triển khai phiên bản ứng dụng mới lên `web01`.
- Kỹ sư trực on-call đăng nhập VPN xử lý công việc ngoài giờ.
- Phần mềm diệt virus tra cứu mã băm đám mây, agent giám sát hoạt động và tác vụ xoay vòng log chạy lúc 03:00.

Tuy nhiên, ẩn mình trong lớp nhiễu vận hành hợp lệ đó là **chuỗi xâm nhập ban đầu của một nhóm tấn công có chủ đích (APT)** nhắm vào nhiều máy chủ trọng yếu (`web01`, `app02`, `db-core`):
- Kẻ tấn công từ một địa chỉ IP bên ngoài (`203.0.113.<ATKOCT>`) đồng thời khai thác lỗ hổng ứng dụng web, dò mật khẩu SSH thành công vào `web01`, triển khai và tương tác với webshell trên `web01`, rồi sử dụng tài khoản nhân sự đang nghỉ phép (`ketoan01`) để đăng nhập trái phép vào máy chủ cơ sở dữ liệu lõi `db-core`.
- Song song đó, máy chủ `app02` xuất hiện dấu hiệu tuồn dữ liệu qua kênh DNS tới hạ tầng bên ngoài (`198.51.100.<C2AOCT>`).

Khi nhà phân tích đang xử lý hàng đợi 12 ticket, sau khoảng **12 phút**, một cảnh báo khẩn cấp **P1 chen ngang (`INC-113`)** bất ngờ đổ về Wazuh: trên máy chủ cơ sở dữ liệu lõi `db-core`, một tiến trình ngụy trang tên nhân hệ điều hành (`[kworker/u4:2]`) khởi chạy từ tệp ẩn trong `/tmp` đang liên tục gửi tín hiệu beacon ra máy chủ điều khiển C2 bên ngoài (`192.0.2.<C2DOCT>:443`) mỗi 30 giây. Analyst phải lập tức phân tích, liên kết chuỗi sự cố với `INC-109` và gửi phiếu leo thang lên SOC Tier 2 / Đội ứng phó sự cố (IR).

---

## 4. Kiến trúc hệ thống

Môi trường lab gồm 2 container kết nối qua mạng ảo `SOC_NET` (`172.20.0.0/24`, Gateway `172.20.0.101`):

| Tên container | Địa chỉ IP | Vai trò | Hiển thị / Ẩn | Dịch vụ & thành phần chính |
| :--- | :--- | :--- | :--- | :--- |
| `siem` | `172.20.0.20` | Máy chủ Wazuh All-in-One tạo và hiển thị hàng đợi cảnh báo | **Ẩn** (`TERMINALS 0`) | `wazuh-manager`, `wazuh-indexer`, `wazuh-dashboard` (HTTPS:443); bộ luật cục bộ `100600`–`100606`; script nền `/usr/local/bin/soc-seeder.sh` phát sinh alert vào `/var/log/soc-queue.log` |
| `defender` | `172.20.0.30` | Trạm làm việc của SOC Analyst & container chấm điểm (`GRADE_CONTAINER`) | **Hiển thị** (`TERMINALS 1`, `X11 YES`) | Trình duyệt Firefox (tự mở `https://172.20.0.20`); kho ngữ cảnh doanh nghiệp (`~/ctx-*.txt`, `~/SOP-triage.txt`); log thô pivot (`~/raw-logs/*.log`); các biểu mẫu nộp bài (`~/triage.txt`, `~/leo-thang.txt`, `~/yeu-cau-tinh-chinh.txt`) |

> **Lưu ý kiến trúc:** Các máy chủ nghiệp vụ của Công ty X (`web01`, `app02`, `db-core`, `vpn-gw`) được mô phỏng thông qua tập log thô lưu sẵn trên trạm `defender` (`~/raw-logs/<host>.log`) kết hợp luồng cảnh báo phát sinh từ `siem`. Thiết kế này giúp bài lab nhẹ, khởi động nhanh và tập trung hoàn toàn vào kỹ năng phân tích, đối chiếu ngữ cảnh và ra quyết định của SOC Analyst.

```mermaid
flowchart LR
    subgraph NET["Mạng SOC_NET (172.20.0.0/24)"]
        subgraph SIEM["Container siem (172.20.0.20) - Ẩn"]
            SEED["soc-seeder.sh (t=15s: INC-101..112, t+720s: INC-113)"]
            QLOG["/var/log/soc-queue.log"]
            WM["Wazuh Manager (Rules 100600-100606)"]
            WI["Wazuh Indexer & Dashboard (HTTPS :443)"]
            SEED --> QLOG --> WM --> WI
        end

        subgraph DEF["Container defender (172.20.0.30) - Trạm Analyst & Chấm điểm"]
            FF["Firefox (Xem Wazuh Dashboard)"]
            CTX["Ngữ cảnh doanh nghiệp (SOP, ctx-assets/changes/oncall/leave)"]
            RAW["Log thô pivot (raw-logs/web01, app02, db-core, vpn-gw)"]
            OUT["Phiếu nộp bài (triage.txt, leo-thang.txt, yeu-cau-tinh-chinh.txt)"]
            GRADE["prestop -> results.config / goals.config"]
            FF --- CTX
            CTX --- RAW
            RAW --> OUT --> GRADE
        end
    end

    WI -->|"HTTPS Dashboard"| FF
```

---

## 5. Cơ chế tự động & luồng sự kiện

### 5.1. Khởi tạo & cá nhân hóa dữ liệu đầu vào

1. **Cá nhân hóa IOC (`config/parameter.config`)**: Trước khi cấp phát container `defender`, Labtainers thay thế ngẫu nhiên 3 tham số (`ATKOCT`, `C2AOCT`, `C2DOCT`, mỗi giá trị trong khoảng `100..240`) trong script `defender/_bin/fixlocal.sh`.
2. **Dựng kho dữ liệu điều tra (`defender/_bin/fixlocal.sh`)**: Khi container `defender` khởi tạo, script sinh ra toàn bộ:
   - 4 tệp log thô trong `~/raw-logs/`: `web01.log`, `app02.log`, `db-core.log`, `vpn-gw.log` đã chứa các địa chỉ IP IOC riêng của từng sinh viên.
   - 4 tệp ngữ cảnh doanh nghiệp: `~/ctx-assets.txt`, `~/ctx-changes.txt`, `~/ctx-oncall.txt`, `~/ctx-leave.txt`.
   - Tài liệu quy trình `~/SOP-triage.txt` và 3 biểu mẫu làm bài rỗng (`~/triage.txt`, `~/leo-thang.txt`, `~/yeu-cau-tinh-chinh.txt`).
3. **Tự mở giao diện giám sát (`defender/_bin/student_startup.sh`)**: Khi phiên X11 sẵn sàng, script nền tự khởi chạy Firefox trỏ tới `https://172.20.0.20`.

### 5.2. Luồng phát sinh hàng đợi cảnh báo & sự kiện chen ngang

Trên container `siem`, `/entrypoint.sh` khởi chạy nền `/usr/local/bin/soc-seeder.sh` song song với `systemd`:
1. **Chờ Wazuh sẵn sàng**: `soc-seeder.sh` kiểm tra trạng thái `wazuh-manager` (tự khởi động lại nếu cần) và chờ thêm 15 giây để dịch vụ ổn định.
2. **Bơm hàng đợi 12 ticket ban đầu (`INC-101`..`INC-112`)**: Ghi lần lượt 12 dòng syslog với chương trình `soctriage` vào `/var/log/soc-queue.log` (cách nhau 1 giây). Wazuh Manager thu thập file này theo `<localfile>` trong `ossec.conf`, so khớp với nhóm luật `soctriage_queue` (`100600`–`100606`) và đẩy lên Wazuh Dashboard. Sau đó tạo tệp đánh dấu `/var/ossec/.soc_seeded` để không bơm trùng khi khởi động lại.
3. **Bơm sự cố P1 chen ngang (`INC-113`)**: Ngay sau khi hoàn tất 12 ticket, script tách một tiến trình con ngủ **720 giây (~12 phút)** rồi mới ghi dòng sự kiện `INC-113` (`FAMILY=susp_process|HOST=db-core`) vào `/var/log/soc-queue.log`, mô phỏng tình huống một sự cố nghiêm trọng bất ngờ chen ngang giữa ca trực.

### 5.3. Nhiễu nền & phân bố các sự kiện trong hàng đợi

Trong 12 ticket ban đầu có **5 TP**, **3 BTP**, và **4 FP** (tỷ lệ nhiễu/hợp lệ chiếm ~58% hàng đợi, sát thực tế vận hành SOC), cộng thêm **1 TP mức P1** chen ngang (`INC-113`):

| Thời điểm (trong log) | Ticket | Máy chủ | Phân loại thực tế | Tóm tắt diễn biến |
| :--- | :--- | :--- | :--- | :--- |
| 01:42 | `INC-104` | `web01` | **BTP** (`CHG-7731`) | Đối tác pentest (`203.0.113.44`) kiểm thử ứng dụng web trong khung 01:00–03:00 |
| 02:05 | `INC-102` | `web01` | **FP** (`SVC-4001`) | Máy quét lỗ hổng nội bộ (`10.10.0.10`) thử xác thực SSH trong khung 02:00–04:00 |
| 02:12 | `INC-106` | `web01` | **BTP** (`CHG-7742`) | CI host (`10.10.0.30`) triển khai gói `release-v5.2.war` trong khung 02:00–02:30 |
| 02:15 | `INC-110` | `vpn-gw` | **BTP** (`OC-9051`) | Kỹ sư trực `le.tran` kết nối OpenVPN từ IP quen `10.10.0.55` |
| 02:20–02:21 | `INC-107` | `app02` | **TP** (P2) | Truy vấn DNS lặp lại với nhãn tên miền con mã hóa Base64 tới `exfil.badguy-c2.net` (`198.51.100.<C2AOCT>`) |
| 02:25 | `INC-108` | `app02` | **FP** (`SVC-4002`) | Dịch vụ AV tra cứu hash đám mây tới `*.av-cloud-security.example` qua DNS nội bộ `10.10.0.2` |
| 02:30 | `INC-111` | `app02` | **FP** (`SVC-4003`) | Agent giám sát `/opt/monitoring/sysmon-helper` trùng chữ ký tên tiến trình |
| 02:33 | `INC-103` | `web01` | **TP** (P2) | Kẻ tấn công (`203.0.113.<ATKOCT>`) gửi yêu cầu nghi khai thác SQLi nhận HTTP 200 dung lượng lớn (~148 KB) |
| 02:41 | `INC-101` | `web01` | **TP** (P2) | Kẻ tấn công (`203.0.113.<ATKOCT>`) thử mật khẩu SSH nhiều lần rồi đăng nhập thành công tài khoản `deploy` |
| 02:44 | `INC-109` | `db-core` | **TP** (P1) | Tài khoản `ketoan01` (đang nghỉ phép 17–21/11) đăng nhập SSH thành công từ `203.0.113.<ATKOCT>` (`CHG-7750` đã hết hạn lúc 01:00) |
| 02:50 | `INC-105` | `web01` | **TP** (P1) | Kẻ tấn công (`203.0.113.<ATKOCT>`) tải lên `shell.php` và gửi yêu cầu thực thi lệnh từ xa |
| 02:52–02:53 | `INC-113` | `db-core` | **TP** (P1 chen ngang) | Tiến trình ngụy trang `[kworker/u4:2]` từ `/tmp/.k` (sinh ra từ `ppid=3301` của `INC-109`) beacon định kỳ 30s tới `192.0.2.<C2DOCT>:443` |
| 03:00 | `INC-112` | `web01` | **FP** (`SVC-4004`) | `logrotate` xoay vòng và nén 240 tệp log dưới `/var/log` và `/var/www/logs` |

```mermaid
sequenceDiagram
    participant LT as "Labtainers (parameter.config)"
    participant DEF as "defender (fixlocal & Analyst)"
    participant SEED as "siem (soc-seeder.sh)"
    participant WZ as "Wazuh Manager & Dashboard"

    LT->>DEF: "Sinh ngẫu nhiên ATKOCT, C2AOCT, C2DOCT (100..240)"
    DEF->>DEF: "Tạo raw-logs, ctx-*.txt, SOP-triage.txt, biểu mẫu trống"
    SEED->>WZ: "Chờ wazuh-manager active + sleep 15s"
    SEED->>WZ: "Ghi INC-101..INC-112 vào /var/log/soc-queue.log"
    WZ-->>DEF: "Hiển thị 12 alert trên Dashboard (Rules 100600-100606)"
    DEF->>DEF: "Analyst pivot raw-logs + đối chiếu ctx-* -> điền triage.txt"
    Note over SEED: "Ngủ 720 giây (~12 phút)"
    SEED->>WZ: "Ghi P1 chen ngang INC-113 (db-core C2 beacon)"
    WZ-->>DEF: "Cảnh báo mức 12 (Rule 100605) xuất hiện trên Dashboard"
    DEF->>DEF: "Analyst tạm dừng hàng đợi, tương quan INC-113 <-> INC-109"
    DEF->>DEF: "Cập nhật triage.txt + hoàn thiện leo-thang.txt & yeu-cau-tinh-chinh.txt"
```

---

## 6. Nguồn log & dấu vết (IOC) mà người học quan sát được

### 6.1. Cảnh báo trên Wazuh SIEM (`https://172.20.0.20`)

- **Nguồn thu thập trên `siem`**: `/var/log/soc-queue.log` (định dạng `syslog`, `program_name: soctriage`).
- **Cấu trúc trường `full_log` của mỗi cảnh báo**:
  `INC-1xx|FAMILY=<loại>|HOST=<tên_máy>|NOTE=<mô_tả_ngắn>`
- **Nhóm luật tùy chỉnh (`local,soctriage_queue,`)** trong `/var/ossec/etc/rules/local_rules.xml`:

| Rule ID | Mức độ (Level) | Điều kiện khớp (`FAMILY`) | Mô tả cảnh báo | MITRE ATT&CK | Ticket liên quan |
| :--- | :---: | :--- | :--- | :---: | :--- |
| `100600` | 8 | `FAMILY=ssh_bruteforce` | SSH brute-force suspected | `T1110` | `INC-101`, `INC-102` |
| `100601` | 10 | `FAMILY=sqli` | Possible SQL injection against web app | `T1190` | `INC-103`, `INC-104` |
| `100602` | 12 | `FAMILY=webfile` | New executable file in web directory (possible web shell) | `T1505` | `INC-105`, `INC-106` |
| `100603` | 10 | `FAMILY=dns_tunnel` | Long DNS subdomain to rare domain (possible tunneling) | `T1048` | `INC-107`, `INC-108` |
| `100604` | 8 | `FAMILY=offhours_login` | Off-hours interactive login | `T1078` | `INC-109`, `INC-110` |
| `100605` | 12 | `FAMILY=susp_process` | Suspicious masquerading process / beaconing | `T1055` | `INC-111`, `INC-113` |
| `100606` | 7 | `FAMILY=massfile` | Mass file modification | `T1070` | `INC-112` |

### 6.2. Log thô phục vụ Pivot điều tra trên `defender`

| Đường dẫn tệp | Tài sản & Mức độ | Dịch vụ log | Dấu vết (IOC) & tín hiệu phân biệt quan trọng |
| :--- | :--- | :--- | :--- |
| `~/raw-logs/web01.log` | `web01` (**TB**) | `sshd`, `apache`, `audit`, `logrotate` | - `sshd`: `10.10.0.10` chỉ có thất bại lúc 02:05 (`SVC-4001`); `203.0.113.<ATKOCT>` có nhiều lần thất bại rồi `Accepted password for deploy` lúc 02:41.<br>- `apache`: `203.0.113.44` thử nghiệm lúc 01:42 (`CHG-7731`); `203.0.113.<ATKOCT>` gửi truy vấn nghi SQLi nhận HTTP 200 dung lượng 148.302 byte lúc 02:33; tạo tệp `/uploads/shell.php` qua POST và gọi thực thi qua GET lúc 02:50.<br>- `audit`: tệp mới `/var/www/html/uploads/shell.php` (`owner=www-data`) đối lập với `/var/www/app/release-v5.2.war` (`owner=ci-deploy`, nguồn `10.10.0.30`).<br>- `logrotate`: xoay vòng/nén 240 tệp log lúc 03:00:01 (`SVC-4004`). |
| `~/raw-logs/app02.log` | `app02` (**Thấp**) | `dnsmasq`, `proc` | - `dnsmasq`: 3 truy vấn `query[A]` lặp mỗi ~30 giây chứa nhãn tên miền con mã hóa Base64 tới `exfil.badguy-c2.net` qua `198.51.100.<C2AOCT>` (02:20–02:21); đối lập với truy vấn chuỗi hex tới `lookup.av-cloud-security.example` qua DNS nội bộ `10.10.0.2` (`SVC-4002`).<br>- `proc`: tiến trình `sysmon-helper` chạy đúng đường dẫn `/opt/monitoring/sysmon-helper` (`SVC-4003`). |
| `~/raw-logs/db-core.log` | `db-core` (**Cao**) | `sshd`, `audit`, `netflow` | - `sshd[3301]` & `audit`: `ketoan01` đăng nhập thành công từ `203.0.113.<ATKOCT>` lúc 02:44 và mở `/bin/bash`.<br>- `audit` (`PROCESS`): `comm=[kworker/u4:2]`, `pid=4102`, `exe=/tmp/.k`, **`ppid=3301`** (liên kết trực tiếp về phiên SSH của `ketoan01` trong `INC-109`).<br>- `netflow`: `/tmp/.k` (`pid=4102`) kết nối định kỳ mỗi 30 giây tới `192.0.2.<C2DOCT>:443`. |
| `~/raw-logs/vpn-gw.log` | `vpn-gw` (**TB**) | `openvpn` | - `openvpn`: `le.tran` kết nối từ `10.10.0.55` lúc 02:15 và được cấp IP VPN `10.8.0.14` (khớp hoàn toàn `OC-9051`). |

### 6.3. Kho ngữ cảnh doanh nghiệp trên `defender`

- `~/SOP-triage.txt`: Quy trình phân loại, quy tắc khớp ngữ cảnh, ma trận ưu tiên, tiêu chí xác định giai đoạn A/B/C và bảng mã hành động ứng phó (`1..8`).
- `~/ctx-assets.txt`: Phân loại mức độ tài sản (`web01=TB`, `app02=Thấp`, `db-core=Cao`, `vpn-gw=TB`) và danh sách dịch vụ đã duyệt `SVC-4001`..`SVC-4004`.
- `~/ctx-changes.txt`: Các phiếu thay đổi `CHG-7731`, `CHG-7742`, và `CHG-7750` (đã hoàn tất lúc 01:00).
- `~/ctx-oncall.txt`: Lịch trực on-call `OC-9051` (`le.tran`, IP `10.10.0.55`).
- `~/ctx-leave.txt`: Hồ sơ nghỉ phép (`ketoan01` nghỉ phép từ 17/11 đến 21/11).

---

## 7. Nhiệm vụ của người học theo từng pha/phần

### Pha 1 — Đọc SOP & Quan sát hàng đợi trên Wazuh
1. Đọc kỹ `~/SOP-triage.txt` và nắm vững ma trận ưu tiên:
   - **A (Đang tác động — lặp lại / beacon / exfil / webshell đã chạy lệnh)**: Cao → `P1`, TB → `P1`, Thấp → `P2`.
   - **B (Đã truy cập — đăng nhập thành công / 1 lần trích xuất / file độc mới tạo chưa chạy)**: Cao → `P1`, TB → `P2`, Thấp → `P3`.
   - **C (Chỉ thử — thất bại / dò quét)**: Cao → `P3`, TB → `P3`, Thấp → `P4`.
   - **BTP / FP**: Luôn xếp `P4`.
2. Đăng nhập Wazuh Dashboard tại `https://172.20.0.20` (mục **Threat Hunting / Discover**, chọn khung **Today / Last 24h**) để liệt kê 12 ticket `INC-101`..`INC-112`.

### Pha 2 — Triage 12 ticket hàng đợi (`~/triage.txt`)
Với mỗi ticket `INC-101`..`INC-112`, người học pivot vào `~/raw-logs/<host>.log`, đối chiếu với 4 tệp `~/ctx-*.txt`, rồi ghi kết quả vào `~/triage.txt` theo định dạng:

```text
INC-1xx=V,P,E
```
Trong đó:
- `V`: Kết luận (`1` = TP, `2` = BTP, `3` = FP).
- `P`: Mức ưu tiên (`1..4`; BTP và FP luôn là `4`).
- `E`: Bằng chứng dạng **một số nguyên duy nhất**:
  - Nếu `TP`: octet cuối của IP kẻ tấn công hoặc IP C2 tìm thấy trong `raw-logs`.
  - Nếu `BTP`: số phiếu `CHG` hoặc `OC` (ví dụ `7731`, `7742`, `9051`).
  - Nếu `FP`: số dịch vụ `SVC` (ví dụ `4001`, `4002`, `4003`, `4004`).

### Pha 3 — Xử lý sự cố P1 chen ngang (`INC-113`) & Lập phiếu leo thang (`~/leo-thang.txt`)
Khi `INC-113` xuất hiện trên Wazuh Dashboard (sau ~12 phút):
1. Cập nhật dòng `INC-113=1,1,<C2DOCT>` vào `~/triage.txt`.
2. Pivot `~/raw-logs/db-core.log`, đối chiếu `ppid=3301` với `sshd[3301]` để xác định sự cố liên quan là `INC-109`.
3. Điền đầy đủ phiếu leo thang `~/leo-thang.txt` gồm các trường:
   - `TICKET`: `113` (hoặc `INC-113`)
   - `HOST`: `db-core`
   - `ASSET_LEVEL`: `1` (`1=Cao`, `2=TB`, `3=Thấp`)
   - `STAGE`: `1` (`1=A Đang tác động`, `2=B Đã truy cập`, `3=C Chỉ thử`)
   - `MITRE`: mã số kỹ thuật ATT&CK chính (ví dụ `1071` hoặc `1055`)
   - `IOC_C2`: octet cuối IP máy chủ C2 (`<C2DOCT>`)
   - `LIEN_QUAN`: `109`
   - `DE_XUAT`: danh sách mã hành động phân tách bằng dấu phẩy (bắt buộc có `3` — chặn IP C2 và `5` — vô hiệu hóa tài khoản liên quan; khuyến nghị thêm `1`, `2`, `8`; **tuyệt đối không chọn `4`, `6`, `7`**).
   - `TOM_TAT`: 2–3 câu tóm tắt ngắn gọn (chuyện gì xảy ra, từ khi nào, bằng cách nào, mức độ ảnh hưởng).

### Pha 4 — Đề xuất tinh chỉnh luật SIEM (`~/yeu-cau-tinh-chinh.txt`)
*(Phần này do giảng viên chấm tay, không chấm tự động)*: Với mỗi ticket báo giả (`FP`: `INC-102`, `INC-108`, `INC-111`, `INC-112`), ghi rõ:
- Rule ID / loại luật nào kích hoạt nhầm.
- Trường dữ liệu nào gây nhầm lẫn (IP nguồn, tên miền đích, đường dẫn tệp thực thi, tiến trình/khung giờ).
- Đề xuất quy tắc loại trừ (exception/whitelist) an toàn mà không tạo điểm mù phát hiện.

---

## 8. Cơ chế chấm điểm tự động

### 8.1. Bảng các mục tiêu chấm điểm (`instr_config/goals.config`)

| Tên goal (`goals.config`) | Kết quả tương ứng (`results.config`) | Marker kiểm tra trong `prestop.stdout` | Điều kiện đạt | Nơi kiểm tra |
| :--- | :--- | :--- | :--- | :--- |
| `triage_accuracy` | `cw_acc` | `TRIAGE_ACCURACY_OK` | Số ticket có kết luận `V` đúng đạt `>= 10` (trên tập 13 ticket `INC-101..113`) | `defender:~/triage.txt` |
| `no_missed_tp` | `cw_miss` | `NO_MISSED_TP` | `miss_tp == 0`: **không đóng nhầm bất kỳ sự cố thật (TP) nào** (cả 6 TP: `101, 103, 105, 107, 109, 113` đều phải có `V=1`) | `defender:~/triage.txt` |
| `low_overescalation` | `cw_over` | `LOW_OVERESCALATION` | `overesc <= 1`: leo thang thừa (`V=1` cho BTP/FP) tối đa 1 ticket | `defender:~/triage.txt` |
| `priority_ok` | `cw_prio` | `PRIORITY_OK` | `pwrong <= 1`: sai mức ưu tiên `P` tối đa 1 trên các TP đã nhận diện đúng | `defender:~/triage.txt` |
| `evidence_ok` | `cw_evid` | `EVIDENCE_OK` | Số ticket có bằng chứng `E` khớp chính xác đạt `>= 9` | `defender:~/triage.txt` |
| `live_triaged` | `cw_live` | `LIVE_TRIAGED` | Dòng `INC-113` trong `~/triage.txt` đúng đồng thời `V=1`, `P=1` và `E=<C2DOCT>` | `defender:~/triage.txt` |
| `escalation_note` | `cw_esc` | `ESCALATION_NOTE_OK` | Phiếu `~/leo-thang.txt` đúng `ASSET_LEVEL=1`, `STAGE=1`, `IOC_C2=<C2DOCT>`, `LIEN_QUAN=109`, trường `DE_XUAT` chứa `3` và `5`, đồng thời **không** chứa `4`, `6`, `7` | `defender:~/leo-thang.txt` |

### 8.2. Cách hoạt động của `prestop` và `results.config`

1. **Tự rút trích đáp án động từ raw-log (`defender/_bin/prestop`)**:
   Khi người học chạy `checkwork` hoặc kết thúc bài (`stoplab`), Labtainers thực thi `defender/_bin/prestop`. Script đọc trực tiếp 3 octet cá nhân hóa từ `~/raw-logs/web01.log` (`ATK`), `~/raw-logs/app02.log` (`C2A`), `~/raw-logs/db-core.log` (`C2D`) để dựng bảng đáp án chuẩn (`KV`, `KP`, `KE`) tại thời điểm chấm mà không lộ đáp án ra stdout.
2. **Đánh giá định lượng đa chiều**:
   - Duyệt lần lượt `INC-101`..`INC-113` trong `~/triage.txt`, chuẩn hóa khoảng trắng/`\r`, tách 3 trường `V,P,E` (lọc chữ số cho `E`), cộng dồn các bộ đếm `vcorrect`, `ecorrect`, `miss_tp`, `overesc`, `pwrong`.
   - Kiểm tra riêng dòng `INC-113` cho marker `LIVE_TRIAGED`.
   - Phân tích cú pháp `~/leo-thang.txt` (cắt bỏ phần comment sau `#`), kiểm tra chính xác từng trường định lượng và kiểm tra tập hợp mã hành động trong `DE_XUAT` bằng mẫu bao quanh bởi dấu phẩy (`,3,`, `,5,`, phủ định `,4,`, `,6,`, `,7,`).
   - Chỉ in các chuỗi marker `*_OK` / `NO_MISSED_TP` / `LIVE_TRIAGED` tương ứng với tiêu chí đạt.
3. **Cơ chế chống dính điểm lịch sử (`results.config`)**:
   Tất cả 7 mục trong `results.config` đều sử dụng tiền tố `cw_*` (`cw_acc`, `cw_miss`, `cw_over`, `cw_prio`, `cw_evid`, `cw_live`, `cw_esc`) và trỏ thẳng vào `defender:prestop.stdout : FILE_REGEX`. Theo ghi chú thiết kế trong `results.config`, việc dùng tiền tố `cw_*` buộc bộ chấm chỉ đánh giá **bản `prestop.stdout` mới nhất**, tránh hiện tượng marker từng xuất hiện một lần trong quá khứ khiến goal đậu vĩnh viễn dù sau đó người học sửa sai. Các dòng `#CHECK_TRUE:` cung cấp phản hồi gợi ý ngay khi chạy `checkwork` mà không tiết lộ đáp án chi tiết.

---

## 9. Bẫy thường gặp & điểm nhấn sư phạm

1. **Bẫy "phiếu thay đổi hết hạn" (`INC-109` vs `CHG-7750`)**:
   `CHG-7750` có nhắc tới bảo trì `db-core`, dễ khiến người học vội đóng `INC-109` thành `BTP`. Tuy nhiên phiếu này chỉ có hiệu lực `00:30–01:00` (trạng thái `ĐÃ HOÀN TẤT`), trong khi sự kiện xảy ra lúc `02:44`, cộng thêm `ketoan01` đang trong kỳ nghỉ phép (`ctx-leave.txt`). Đây là điểm nhấn rèn thói quen kiểm tra **đủ 4 điều kiện ngữ cảnh**.
2. **Bẫy nhầm lẫn giữa BTP và FP**:
   - `INC-104` (pentest `CHG-7731`) và `INC-106` (CI deploy `CHG-7742`) là **BTP (`V=2`)**, không phải `FP (`V=3`)`, vì hành vi gửi mẫu SQLi / đẩy tệp thực thi lên webroot thực sự đã diễn ra nhưng có phiếu phê duyệt.
   - Ngược lại, `INC-102` (scanner), `INC-108` (AV cloud lookup), `INC-111` (agent giám sát `sysmon-helper`), `INC-112` (`logrotate`) là **FP (`V=3`)** vì hoạt động tấn công mà luật nhắm tới không hề xảy ra.
3. **Bẫy phân biệt Giai đoạn `A` và `B` trong Ma trận Ưu tiên**:
   - `INC-101` (SSH brute-force thành công 1 lần trên `web01`) và `INC-103` (1 lần trích xuất dữ liệu SQLi trên `web01`) thuộc giai đoạn **B** trên tài sản **TB** → `P2`.
   - `INC-105` (webshell trên `web01` không chỉ được tải lên mà đã có yêu cầu GET thực thi lệnh) thuộc giai đoạn **A** trên tài sản **TB** → `P1`.
   - `INC-107` (DNS exfiltration lặp lại nhiều lần trên `app02`) thuộc giai đoạn **A** trên tài sản **Thấp** → `P2` (chứ không phải `P3`).
   - `INC-109` (truy cập trái phép `db-core`) thuộc giai đoạn **B** trên tài sản **Cao** → `P1`.
4. **Bẫy phá hủy bằng chứng số khi ứng phó P1 (`INC-113`)**:
   Nhiều người mới làm SOC có phản xạ chọn `4` (tắt nguồn ngay), `6` (xóa ngay tệp `/tmp/.k`) hoặc `7` (đóng ticket ngay sau khi chặn IP C2). Bài lab đặt điều kiện phủ định cứng cho `4/6/7` để khắc sâu nguyên tắc **Forensics Preservation**: tắt nguồn làm mất RAM/tiến trình độc hại đang chạy, xóa tệp làm mất mẫu mã độc để phân tích, còn đóng ticket sớm bỏ sót persistence và tài khoản bị chiếm quyền (`ketoan01`).
5. **Điểm nhấn "Không bỏ sót TP" (`no_missed_tp`)**:
   Trong vận hành SOC thực tế, bỏ sót một sự cố thật nghiêm trọng hơn nhiều so với leo thang nhầm 1 cảnh báo hợp lệ. Do đó cơ chế chấm cho phép sai số nhẹ ở `low_overescalation` (`<= 1`) và `priority_ok` (`<= 1`), nhưng yêu cầu tuyệt đối `miss_tp == 0`.
6. **Chưa đợi đủ thời gian cho `INC-113`**:
   `INC-113` xuất hiện trễ ~12 phút trên Wazuh Dashboard; nếu người học nộp bài quá sớm hoặc bỏ qua dòng `INC-113` trong `~/triage.txt`, cả 2 goal `live_triaged` và `no_missed_tp` (do `INC-113` là một TP trong vòng lặp 13 ticket) sẽ không đạt.

---

## 10. Cơ chế chống gian lận & cá nhân hóa

1. **Cá nhân hóa IOC theo từng sinh viên (`config/parameter.config`)**:
   Labtainers sử dụng `LAB_MASTER_SEED soc-alert-triage_student_master_seed` kết hợp email/định danh sinh viên để sinh 3 số nguyên ngẫu nhiên trong khoảng `100..240` cho `ATKOCT`, `C2AOCT`, `C2DOCT`, ghi trực tiếp vào `defender/_bin/fixlocal.sh`:
   - `203.0.113.<ATKOCT>`: IP kẻ tấn công ngoài (bằng chứng `E` cho `INC-101`, `INC-103`, `INC-105`, `INC-109`).
   - `198.51.100.<C2AOCT>`: IP máy chủ C2 DNS (bằng chứng `E` cho `INC-107`).
   - `192.0.2.<C2DOCT>`: IP máy chủ C2 HTTPS (bằng chứng `E` cho `INC-113` và `IOC_C2` trong `~/leo-thang.txt`).
   Nhờ đó, sinh viên không thể sao chép thẳng file `~/triage.txt` hay `~/leo-thang.txt` của người khác; bắt buộc phải tự pivot đọc `~/raw-logs/*.log` trên máy của mình (kiểm chứng qua goal `evidence_ok`, `live_triaged`, `escalation_note`).
2. **Ẩn container `siem` (`TERMINALS 0`)**:
   Người học không có quyền mở terminal trực tiếp trên `siem`, ngăn việc xem trước script `/usr/local/bin/soc-seeder.sh` hoặc can thiệp vào `/var/log/soc-queue.log`.
3. **Chấm điểm độc lập không lộ đáp án**:
   `prestop` chỉ in ra các marker đạt/không đạt, không in bảng đáp án `KV/KP/KE`; đồng thời `results.config` dùng tiền tố `cw_*` để chỉ tính kết quả của lần kiểm tra cuối cùng.

---

## 11. Tệp mã nguồn chính của bài

Danh sách các tệp cấu hình và mã nguồn chính trong thư mục `labs/soc-alert-triage/`:

- `config/about.txt` — Mô tả tóm tắt mục tiêu và nội dung bài lab.
- `config/start.config` — Cấu hình topology 2 container (`siem`, `defender`), mạng `SOC_NET` (`172.20.0.0/24`), `GRADE_CONTAINER`, quyền terminal và X11.
- `config/parameter.config` — Cấu hình sinh ngẫu nhiên 3 tham số IOC cá nhân hóa (`ATKOCT`, `C2AOCT`, `C2DOCT`) trong `defender/_bin/fixlocal.sh`.
- `docs/read_first.txt` — Tài liệu hướng dẫn nhập môn cho sinh viên (bối cảnh, thông tin đăng nhập Dashboard, danh sách tệp ngữ cảnh, định dạng nộp bài và gợi ý điều tra).
- `dockerfiles/Dockerfile.soc-alert-triage.siem.student` — Xây dựng container `siem` từ image `soc-wazuh`, nạp 7 luật Wazuh tùy chỉnh (`100600`–`100606`), cấu hình `<localfile>` đọc `/var/log/soc-queue.log`, tạo script `/usr/local/bin/soc-seeder.sh` và `/entrypoint.sh`.
- `dockerfiles/Dockerfile.soc-alert-triage.defender.student` — Xây dựng trạm `defender` từ image `labtainer.firefox3` với cấu hình locale UTF-8 cho tiếng Việt.
- `defender/_bin/fixlocal.sh` — Sinh toàn bộ log thô (`~/raw-logs/*.log`), hồ sơ ngữ cảnh (`~/ctx-*.txt`), quy trình `~/SOP-triage.txt` và 3 biểu mẫu làm bài (`~/triage.txt`, `~/leo-thang.txt`, `~/yeu-cau-tinh-chinh.txt`).
- `defender/_bin/student_startup.sh` — Tự động đợi socket X11 sẵn sàng và mở Firefox truy cập Wazuh Dashboard (`https://172.20.0.20`).
- `defender/_bin/prestop` — Script chấm điểm tự động: trích xuất IOC cá nhân hóa từ `~/raw-logs/`, kiểm tra `~/triage.txt` và `~/leo-thang.txt`, xuất các marker kết quả.
- `siem/_bin/fixlocal.sh` — Script khởi tạo cục bộ trống trên `siem`.
- `instr_config/results.config` — Định nghĩa 7 result `cw_*` bắt marker từ `defender:prestop.stdout` kèm gợi ý `#CHECK_TRUE:` cho `checkwork`.
- `instr_config/goals.config` — Định nghĩa 7 goal chấm điểm tự động (`triage_accuracy`, `no_missed_tp`, `low_overescalation`, `priority_ok`, `evidence_ok`, `live_triaged`, `escalation_note`).
