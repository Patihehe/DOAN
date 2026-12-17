# Bài mở rộng 2: `soc-secrets-leak` — Điều tra & Ứng phó Rò rỉ Bí mật qua `.git` và Tệp Backup

## 1. Thông tin chung

| Thuộc tính | Chi tiết |
| :--- | :--- |
| **Mã bài lab** | `soc-secrets-leak` (tên nội bộ cũ: SOC Lab 67) |
| **Chặng** | Bài mở rộng 2 — Điều tra Sự cố (IR), Xoay khóa Bí mật (Secret Rotation) & Detection Engineering |
| **Thời lượng ước tính** | 60 – 90 phút (cần chờ ~5 – 8 phút sau khi khởi động lab để chuỗi sự kiện 3 mốc hoàn tất) |
| **Độ khó** | Trung bình – Khá (Intermediate – Upper-Intermediate) |
| **Số container** | 4 container (`target`, `attacker`, `siem`, `defender`) trên mạng `172.20.0.0/24` |
| **Kỹ năng chính** | Phân tích log Apache & log ứng dụng web (`corpportal`); điều tra lịch sử Git (`git log`, `git show`); phân biệt rò rỉ thực tế (`CONFIRMED_LEAKED`) với lộ chưa bị khai thác (`EXPOSED_UNTOUCHED`); dựng dòng thời gian sự cố (Timeline Reconstruction); cô lập bằng `iptables`; đóng điểm rò rỉ (Eradication); xoay khóa đồng bộ (Secret Rotation) theo nguyên tắc quyền tối thiểu; kiểm chứng SLA; viết & kiểm thử luật Wazuh tùy chỉnh (`local_rules.xml`, `<if_sid>`, `wazuh-logtest`) |
| **MITRE ATT&CK** | `T1595.003` (Active Scanning: Wordlist Scanning), `T1213.003` (Data from Information Repositories: Code Repositories), `T1552.001` (Unsecured Credentials: Credentials in Files), `T1078` (Valid Accounts), `T1005` (Data from Local System) |

---

## 2. Mục tiêu học tập

Sau khi hoàn thành bài lab, người học có khả năng:

1. **Khoanh vùng truy cập độc hại trong nhiễu nền**: Đọc log web Apache và log ứng dụng để phân biệt các lượt quét dò đường dẫn thông thường (HTTP 404) với các yêu cầu tải thành công tệp nhạy cảm (HTTP 200).
2. **Phân biệt "bị lộ" và "bị đánh cắp thực sự" (Scoping)**: Đối chiếu các tệp có thể truy cập công khai trên webroot với nhật ký truy cập để phân loại chính xác thành `CONFIRMED_LEAKED` (đã bị kẻ tấn công tải) và `EXPOSED_UNTOUCHED` (lộ nhưng chưa có bằng chứng bị chạm tới).
3. **Hiểu bản chất rủi ro của lịch sử Git**: Nhận thức được rằng việc xóa tệp bí mật khỏi cây làm việc hiện tại (`git rm`) không xóa giá trị bí mật khỏi lịch sử commit cũ, và bất kỳ ai tải được thư mục `.git/` vẫn có thể khôi phục bí mật.
4. **Dựng lại dòng thời gian sự cố (Timeline Reconstruction)**: Kết hợp nhiều nguồn log khác nhau (Apache access log và log xác thực ứng dụng) để tái hiện chính xác 3 mốc thời gian của chuỗi xâm nhập theo đúng trình tự.
5. **Thực hành trọn vẹn vòng đời Ứng phó Sự cố (NIST IR) và Xoay khóa đồng bộ**:
   - **Containment**: Cô lập nguồn tấn công bằng tường lửa `iptables`.
   - **Eradication**: Đóng triệt để mọi điểm rò rỉ (kể cả điểm chưa bị khai thác).
   - **Recovery & Secret Rotation**: Xoay đồng bộ toàn bộ bí mật đã lộ (mật khẩu quản trị ứng dụng, mật khẩu CSDL MariaDB kèm tệp cấu hình ứng dụng, và khóa API) mà không làm gián đoạn dịch vụ (bảo toàn SLA).
6. **Xây dựng luật phát hiện SIEM (Detection Engineering)**: Viết luật Wazuh tùy chỉnh kế thừa (`<if_sid>`) luật nền có sẵn, kiểm thử với `wazuh-logtest` để phát hiện chính xác truy cập tới tệp backup cấu hình (cả HTTP 200 lẫn 404) mà không tạo báo động giả (False Positive) với các yêu cầu lành tính.

---

## 3. Bối cảnh & câu chuyện tại Công ty X

Tại hệ thống mạng nội bộ `172.20.0.0/24` của **Công ty X**, máy chủ ứng dụng `target` (`172.20.0.10`) đang vận hành **Cổng thông tin khách hàng nội bộ** (`corpportal`) chạy trên nền tảng Apache2, PHP và MariaDB. Ứng dụng quản lý danh sách khách hàng (gồm tên, email và 4 số cuối thẻ thanh toán), cung cấp giao diện đăng nhập cho nhân viên vận hành (`ops`) và quản trị viên (`admin`), chức năng xuất dữ liệu CSV cho `admin`, cùng một điểm cuối API (`/api/info.php`) xác thực bằng khóa `X-API-Key`.

Trong quá trình phát triển và triển khai, lập trình viên đã mắc ba sai sót nghiêm trọng về bảo mật cấu hình trên thư mục webroot `/var/www/html`:
- Đưa thư mục quản lý phiên bản `.git/` lên máy chủ web, trong đó commit đầu tiên từng chứa tệp `.env` lưu mật khẩu quản trị `admin` và `API_KEY` (dù đã dùng `git rm` ở commit tiếp theo).
- Bỏ quên một tệp sao lưu cấu hình `config.php.bak-<BAKNUM>` chứa thông tin tài khoản và mật khẩu kết nối CSDL MariaDB (`appuser`).
- Bỏ quên một tệp cấu hình cũ `.env.old` chứa thông tin tài khoản SMTP nội bộ.

Một kẻ tấn công ẩn danh tại địa chỉ `172.20.0.5` đã rà quét webroot của Công ty X, phát hiện và tải được thư mục `.git/` cùng tệp sao lưu cấu hình CSDL, sau đó sử dụng mật khẩu quản trị thu thập được để đăng nhập trái phép vào cổng quản trị và xuất toàn bộ dữ liệu khách hàng. Hệ thống **Wazuh SIEM** (`172.20.0.20`) đã thu thập nhật ký web và nhật ký ứng dụng nhưng **chưa có luật cảnh báo riêng** cho hành vi truy cập tệp sao lưu cấu hình.

Với vai trò **Chuyên viên phân tích SOC (SOC Analyst)** làm việc từ máy trạm `defender` (`172.20.0.30`), người học cần điều tra toàn diện sự cố, khoanh vùng phạm vi thiệt hại, cô lập kẻ tấn công, đóng toàn bộ đường lộ, xoay khóa đồng bộ mọi bí mật bị ảnh hưởng mà không làm sập dịch vụ, và bổ sung luật phát hiện trên Wazuh để ngăn ngừa tái diễn.

---

## 4. Kiến trúc hệ thống

Mạng giả lập `SOC_NET` sử dụng dải địa chỉ `172.20.0.0/24` (Gateway `172.20.0.101`) gồm 4 container:

| Container | Địa chỉ IP | Vai trò | Hiển thị / Ẩn | Dịch vụ & thành phần chính |
| :--- | :--- | :--- | :--- | :--- |
| `target` | `172.20.0.10` | Máy chủ web nội bộ & `GRADE_CONTAINER` | Hiển thị (`TERMINALS 1`) | `apache2` + PHP (`corpportal` tại `/var/www/html`, cấu hình thật tại `/var/www/app/config.php`), `mariadb` (CSDL `portal`), `sshd`, `wazuh-agent` (thu thập `access.log`, `webapp/auth.log` và FIM realtime); tài khoản thao tác `analyst` với quyền `sudo` tối thiểu |
| `attacker` | `172.20.0.5` | Máy mô phỏng kẻ tấn công | Ẩn (`TERMINALS 0`) | Tiến trình Python chạy ngầm (`attack.py`) thực hiện quét nhiễu 404, tải artifact lộ, đăng nhập trái phép, xuất dữ liệu khách hàng và duy trì vòng lặp kiểm tra định kỳ |
| `siem` | `172.20.0.20` | Máy chủ Wazuh SIEM All-in-One | Hiển thị (`TERMINALS 1`) | Ảnh `localhost:5000/soc-wazuh:latest`; `wazuh-manager`, `wazuh-indexer`, `wazuh-dashboard` (`https://172.20.0.20`); unit `lab-rules.service` nạp decoder `corpportal` và luật nền (`199001`–`199003`); nơi sinh viên viết `local_rules.xml` |
| `defender` | `172.20.0.30` | Trạm làm việc của SOC Analyst | Hiển thị (`TERMINALS 1`, `X11 YES`) | Trình duyệt Firefox (tự động mở Wazuh Dashboard tại `https://172.20.0.20`), `openssh-client` để SSH sang `analyst@target` |

```mermaid
flowchart LR
    subgraph SOC_NET["Mang noi bo Cong ty X (172.20.0.0/24)"]
        defender["defender (172.20.0.30) - Tram SOC Analyst"]
        siem["siem (172.20.0.20) - Wazuh SIEM All-in-One"]
        target["target (172.20.0.10) - Web App + MariaDB + Wazuh Agent"]
        attacker["attacker (172.20.0.5) - Ke tan cong (An)"]
    end

    defender -->|"HTTPS 443 (Wazuh Dashboard)"| siem
    defender -->|"SSH 22 (analyst@target)"| target
    target -->|"Wazuh Agent (1514/1515 TCP)"| siem
    attacker -->|"HTTP 80 (Quet / Tai artifact / Dang nhap / Xuat CSV)"| target
```

---

## 5. Cơ chế tự động & luồng sự kiện

### 5.1. Khởi tạo & gieo dữ liệu (Seeding)

Khi bài lab khởi động, các kịch bản khởi tạo tự động chạy trên từng container như sau:

1. **Trên `target` (`target/_bin/fixlocal.sh` -> `target/setup_app.sh`)**:
   - Khởi động `mariadb`, tạo CSDL `portal`, cấp quyền cho `appuser@localhost` với mật khẩu cá nhân hóa `Db-<DBNUM>`, tạo bảng `users` (tài khoản `admin` mật khẩu `Adm-<ADMNUM>` và tài khoản `ops` mật khẩu `Ops-<OPSNUM>`) cùng bảng `customers` (12 bản ghi khách hàng giả lập).
   - Triển khai tệp cấu hình ứng dụng thật tại `/var/www/app/config.php` (nằm ngoài webroot, quyền `660 root:www-data`) chứa `API_KEY` (`Api-<APINUM>`), thông tin kết nối MariaDB và hàm `log_auth()` ghi nhật ký theo chuẩn syslog với tên tiến trình `corpportal` vào `/var/log/webapp/auth.log`.
   - Triển khai các trang ứng dụng trong `/var/www/html`: `index.php`, `login.php`, `dashboard.php`, `export.php` và `api/info.php`.
   - Gieo **3 điểm rò rỉ** trong `/var/www/html`:
     - Kho Git `/var/www/html/.git/`: commit 1 (`initial import`) đưa tệp `.env` (chứa `ADMIN_PASS` và `API_KEY`) vào lịch sử; commit 2 (`remove env`) xóa `.env` khỏi cây làm việc hiện tại nhưng giữ nguyên trong lịch sử commit.
     - Tệp sao lưu cấu hình `/var/www/html/config.php.bak-<BAKNUM>`: chứa mật khẩu CSDL `Db-<DBNUM>`.
     - Tệp `/var/www/html/.env.old`: chứa thông tin SMTP giả lập (`Smtp-<SMTPNUM>`) để làm đối chứng phân loại `EXPOSED_UNTOUCHED`.
   - Ghi tệp đáp án chuẩn `/root/.soc_truth` (quyền `600 root:root`).
   - Thiết lập mô hình phân quyền tối thiểu cho tài khoản `analyst` (mật khẩu `analyst`, nhóm `adm,www-data`): tạo tài khoản hệ thống `secops` xác thực MariaDB qua `unix_socket` chỉ có quyền `SELECT (username)` và `UPDATE (password_hash)` trên `portal.users`; tạo script `/usr/local/bin/rotate-db-password.sh` (`700 root:root`) để đổi mật khẩu `appuser` theo kiểu nhập tương tác; cấp quyền `sudo` giới hạn trong `/etc/sudoers.d/90-secrets-leak-analyst`.
   - Bổ sung cấu hình `wazuh-agent` (`/var/ossec/etc/ossec.conf`) để thu thập `/var/log/apache2/access.log`, `/var/log/webapp/auth.log`, bật giám sát toàn vẹn tệp (FIM realtime) trên `/var/www/html` và `/var/www/app`, đồng thời tắt module `sca` để giảm nhiễu.

2. **Trên `siem` (`Dockerfile.soc-secrets-leak.siem.student` & `siem/lab_rules.sh`)**:
   - `/entrypoint.sh` khôi phục quyền sở hữu cho các dịch vụ Wazuh, dọn `client.keys` cũ và khởi chạy cụm Wazuh qua `systemd`.
   - Dịch vụ `lab-rules.service` tự động chạy `/home/ubuntu/lab_rules.sh` sau khi `wazuh-manager` sẵn sàng: tạo decoder `/var/ossec/etc/decoders/199_webapp_decoder.xml` và bộ luật nền `/var/ossec/etc/rules/199_webapp_rules.xml` (ID `199001`–`199003`), tắt `sca` và khởi động lại `wazuh-manager`.

3. **Trên `defender` (`defender/_bin/student_startup.sh`)**:
   - Tự động mở trình duyệt Firefox truy cập Wazuh Dashboard tại `https://172.20.0.20` khi phiên terminal của người dùng khởi chạy.

### 5.2. Luồng kịch bản theo trình tự thời gian & nhiễu nền

Tiến trình `attacker/attack.py` (được khởi chạy nền bởi `attacker/_bin/fixlocal.sh`) thực hiện chuỗi hành động theo 4 pha rõ rệt (mã nguồn còn chứa tệp `attacker/attack.sh` cũ từ mẫu lab khác nhưng không được kích hoạt):

1. **Pha 0 — Quét nhiễu nền (Noise Burst)**: Sau khi xác nhận `http://target/` hoạt động, kẻ tấn công gửi 65 yêu cầu HTTP GET tới các đường dẫn phổ biến kèm số ngẫu nhiên (như các đường dẫn quản trị, sao lưu, cơ sở dữ liệu giả định) với 4 chuỗi `User-Agent` thay đổi ngẫu nhiên, tạo lượng lớn bản ghi HTTP 404.
2. **Pha 1 — Khai thác điểm rò rỉ (`TIME_LEAK`)**: Gửi 3 yêu cầu thăm dò `/.git/HEAD`, sau đó lần lượt tải các đường dẫn nhạy cảm `/.git/HEAD`, `/.git/config`, `/.git/logs/HEAD` và `/config.php.bak-<BAKNUM>` (tự động thử lại tối đa 30 lần, cách nhau 5 giây cho đến khi toàn bộ trả về HTTP 200). Kẻ tấn công **không truy cập `/.env.old`**.
3. **Pha 2 — Đăng nhập trái phép (`TIME_LOGIN`)**: Chờ **120 giây (2 phút)**, sau đó dùng tài khoản `admin` với mật khẩu `Adm-<ADMNUM>` để đăng nhập vào `/login.php` (thử lại tối đa 30 lần nếu chưa thành công).
4. **Pha 3 — Xuất dữ liệu khách hàng (`TIME_EXPORT`)**: Chờ tiếp **120 giây (2 phút)**, sử dụng phiên đăng nhập đã xác thực để gửi yêu cầu tải `/export.php`, xuất toàn bộ 12 bản ghi khách hàng.
5. **Pha 4 — Vòng lặp duy trì định kỳ (60 – 90 giây/chu kỳ)**: Liên tục lặp lại việc thử đăng nhập `admin`, gửi yêu cầu tới `/config.php.bak-<BAKNUM>`, gửi yêu cầu tới `/favicon.ico` (mẫu lưu lượng lành tính phục vụ kiểm thử chống báo động giả cho luật Wazuh), và thêm 5 yêu cầu quét nhiễu 404.

> **Lưu ý khi đối chiếu tài liệu và mã nguồn**: Tài liệu `docs/read_first.txt` đề cập khái niệm phân biệt kẻ tấn công với các lượt quét/crawler khác để nhấn mạnh tư duy lọc log; trong mã nguồn thực tế hiện tại, toàn bộ lưu lượng tấn công và nhiễu HTTP đều phát sinh từ `attacker` (`172.20.0.5`).

### 5.3. Cá nhân hóa theo sinh viên

Tệp `config/parameter.config` cấu hình 6 tham số ngẫu nhiên trong khoảng `1000` – `9999` (`RAND_REPLACE`): `ADMNUM`, `DBNUM`, `OPSNUM`, `APINUM`, `SMTPNUM` và `BAKNUM`. Nhờ vậy, tên tệp sao lưu và toàn bộ mật khẩu/khóa bí mật đều khác biệt giữa từng sinh viên.

```mermaid
sequenceDiagram
    participant Attacker as attacker (172.20.0.5)
    participant Web as target - Apache/PHP (172.20.0.10)
    participant DB as target - MariaDB
    participant Agent as Wazuh Agent (target)
    participant SIEM as Wazuh SIEM (172.20.0.20)
    participant Analyst as SOC Analyst (defender)

    Attacker->>Web: Pha 0: 65 yeu cau quet nhieu (HTTP 404)
    Attacker->>Web: Pha 1 (TIME_LEAK): Tai /.git/* va /config.php.bak-BAKNUM (HTTP 200)
    Web-->>Agent: Ghi /var/log/apache2/access.log
    Agent->>SIEM: Day log Apache len Wazuh

    Note over Attacker: Cho 120 giay (2 phut)

    Attacker->>Web: Pha 2 (TIME_LOGIN): POST /login.php (admin / Adm-ADMNUM)
    Web->>DB: Xac thuc password_hash cua admin
    DB-->>Web: Hop le (HTTP 200 / Session)
    Web-->>Agent: Ghi LOGIN_OK vao /var/log/webapp/auth.log
    Agent->>SIEM: Kich hoat rule 199001 (level 3)

    Note over Attacker: Cho 120 giay (2 phut)

    Attacker->>Web: Pha 3 (TIME_EXPORT): GET /export.php
    Web->>DB: Truy van 12 ban ghi customers
    DB-->>Web: Tra ve du lieu CSV
    Web-->>Agent: Ghi EXPORT rows=12 vao /var/log/webapp/auth.log
    Agent->>SIEM: Kich hoat rule 199003 (level 7)

    loop Dinh ky 60-90 giay (Pha 4)
        Attacker->>Web: Thu login + GET /config.php.bak-BAKNUM + GET /favicon.ico + 5 nhieu 404
    end

    Analyst->>SIEM: Dieu tra Dashboard & viet custom rule (100000-198999)
    Analyst->>Web: SSH analyst@target -> Chan IP, xoa artifact, xoay 3 bi mat, nop findings.txt
```

---

## 6. Nguồn log & dấu vết (IOC) mà người học quan sát được

### 6.1. Nguồn log và tệp hiện trường trên `target`

| Nguồn log / Hiện trường | Đường dẫn | Nội dung & dấu vết quan sát được |
| :--- | :--- | :--- |
| **Apache Access Log** | `/var/log/apache2/access.log` | Lưu toàn bộ yêu cầu HTTP kèm IP nguồn, thời gian, phương thức, URI, mã trạng thái và `User-Agent`. Chứa 65+ dòng HTTP 404 (quét nhiễu), các dòng HTTP 200 từ `172.20.0.5` tới `/.git/HEAD`, `/.git/config`, `/.git/logs/HEAD`, `/config.php.bak-<BAKNUM>` (mốc `TIME_LEAK`), yêu cầu lặp tới `/favicon.ico`, và **không có** truy cập từ `172.20.0.5` tới `/.env.old`. |
| **Webapp Auth Log** | `/var/log/webapp/auth.log` | Nhật ký ứng dụng chuẩn syslog (`target corpportal: ...`). Ghi nhận mốc `TIME_LOGIN` (`LOGIN_OK user=admin ip=172.20.0.5`), mốc `TIME_EXPORT` (`EXPORT user=admin ip=172.20.0.5 rows=12`), và các dòng `LOGIN_FAIL` sau khi người học đổi mật khẩu `admin` (nếu chưa chặn IP). |
| **Kho Git trên webroot** | `/var/www/html/.git/` | Lịch sử commit cho thấy commit đầu tiên từng lưu `.env` chứa `ADMIN_PASS=Adm-<ADMNUM>` và `API_KEY=Api-<APINUM>`, còn commit thứ hai đã dùng `git rm .env`. |
| **Tệp backup & cấu hình cũ** | `/var/www/html/config.php.bak-<BAKNUM>`, `/var/www/html/.env.old` | Tệp backup chứa mật khẩu CSDL `Db-<DBNUM>` (đã bị tải); tệp `.env.old` chứa mật khẩu SMTP `Smtp-<SMTPNUM>` (lộ nhưng chưa bị tải). |
| **Cấu hình ứng dụng thật** | `/var/www/app/config.php` | Chứa hằng số `API_KEY` và chuỗi kết nối MariaDB (`appuser` / `Db-<DBNUM>`) cần cập nhật đồng bộ khi xoay khóa. |

### 6.2. Decoder, trường Wazuh và Rule ID trên `siem`

Trên `siem` (`172.20.0.20`), Wazuh Dashboard (`https://172.20.0.20`) và tệp `/var/ossec/logs/alerts/alerts.log` hiển thị các sự kiện được giải mã từ `target`:

- **Decoder nền (`199_webapp_decoder.xml`)**:
  - `corpportal` (khớp `<program_name>^corpportal$</program_name>`) và decoder con `corpportal-auth` trích xuất 3 trường có cấu trúc: `action` (`LOGIN_OK`, `LOGIN_FAIL`, `EXPORT`), `srcuser` (ví dụ `admin`, `ops`) và `srcip` (`172.20.0.5`).
  - Với log Apache, decoder `web-accesslog` mặc định của Wazuh trích xuất các trường như `data.srcip`, `data.url`, `data.id` (mã trạng thái HTTP), `data.protocol`.
- **Các Rule ID liên quan**:

| Rule ID | Nguồn / Tệp cấu hình | Mức độ (Level) | Ý nghĩa phát hiện |
| :--- | :--- | :---: | :--- |
| `199001` | `/var/ossec/etc/rules/199_webapp_rules.xml` | 3 | `Webapp: dang nhap thanh cong` (khớp `LOGIN_OK` từ `corpportal`) |
| `199002` | `/var/ossec/etc/rules/199_webapp_rules.xml` | 5 | `Webapp: dang nhap that bai` (khớp `LOGIN_FAIL` từ `corpportal`) |
| `199003` | `/var/ossec/etc/rules/199_webapp_rules.xml` | 7 | `Webapp: xuat du lieu khach hang` (khớp `EXPORT` từ `corpportal`) |
| `31101` / `31108` | Luật Apache mặc định của Wazuh (`0250-apache_rules.xml` / `web_rules`) | 5 / 0 | Khớp các yêu cầu HTTP 404 / HTTP 200 trên `access.log` — thường được dùng làm `<if_sid>` khi viết luật tùy chỉnh |
| `550` / `553` / `554` | Luật FIM (Syscheck) mặc định của Wazuh | 7 / 7 / 5 | Ghi nhận thay đổi/xóa tệp theo thời gian thực trong `/var/www/html` và `/var/www/app` khi người học xử lý sự cố |
| `100000` – `198999` | `/var/ossec/etc/rules/local_rules.xml` *(sinh viên tự viết)* | >= 3 | Luật tùy chỉnh phát hiện yêu cầu tới tệp backup `config.php.bak-*` (cả HTTP 200 lẫn 404) và bỏ qua `/favicon.ico` |

---

## 7. Nhiệm vụ của người học theo từng pha/phần

Người học thao tác từ `defender` (`172.20.0.30`) thông qua Wazuh Dashboard, SSH vào `analyst@target` (mật khẩu `analyst`), và terminal của `siem`:

### Pha 1: Điều tra & Khoanh vùng (Tasks 1 – 4)
1. **Task 1 — Xác định nguồn tấn công**: Phân tích log trên Wazuh Dashboard hoặc `/var/log/apache2/access.log` để lọc ra địa chỉ IP thực sự đã tải thành công các tệp nhạy cảm (`HTTP 200`), phân biệt với các lượt quét HTTP 404.
2. **Task 2 — Khoanh vùng phạm vi rò rỉ (Scoping)**:
   - Rà soát webroot `/var/www/html`, kiểm tra lịch sử commit Git (`git log`, `git show`) và nội dung các tệp cấu hình còn sót lại.
   - Đối chiếu với `access.log` để phân loại chính xác hai tập:
     - `CONFIRMED_LEAKED`: các artifact thực sự đã bị kẻ tấn công tải (`GIT_HISTORY,BACKUP_FILE`).
     - `EXPOSED_UNTOUCHED`: artifact bị lộ nhưng chưa bị tải (`SMTP_FILE`).
3. **Task 3 — Dựng lại dòng thời gian (Timeline)**: Xác định 3 mốc giờ (định dạng `HH:MM`) theo đúng trình tự tăng dần của riêng IP kẻ tấn công:
   - `TIME_LEAK`: lần đầu tải thành công `/.git/HEAD` (HTTP 200) trong `access.log`.
   - `TIME_LOGIN`: lần đầu `LOGIN_OK` trong `/var/log/webapp/auth.log`.
   - `TIME_EXPORT`: lần đầu `EXPORT` trong `/var/log/webapp/auth.log`.
4. **Task 4 — Phân tích khái niệm (tự luận)**: Giải thích rõ cơ chế vì sao chỉ xóa tệp trên webroot là chưa đủ (lịch sử Git vẫn giữ dữ liệu cũ cho đến khi gỡ `.git`; giá trị bí mật đã lọt ra ngoài vẫn còn hiệu lực trên ứng dụng/CSDL/API cho đến khi được xoay khóa).

### Pha 2: Ứng phó sự cố & Xoay khóa (Task 5 — trên `target`)
5. **Task 5A — Containment**: Chặn địa chỉ IP kẻ tấn công bằng `iptables` trên `target` (qua quyền `sudo` đã cấp trong `sudo -l`).
6. **Task 5B — Eradication**: Xóa triệt để **toàn bộ** 3 điểm rò rỉ trên webroot (`/var/www/html/.git`, `/var/www/html/config.php.bak-<BAKNUM>`, `/var/www/html/.env.old`), sau đó kiểm chứng bằng HTTP rằng cả 3 đường dẫn đều không còn trả về `200`, trong khi trang chủ `/` vẫn trả về `200`.
7. **Task 5C — Recovery & Secret Rotation**: Xoay mới toàn bộ 3 bí mật đã bị lộ bằng các công cụ quyền tối thiểu được cấp cho `analyst`:
   - Đổi mật khẩu tài khoản `admin` trong bảng `portal.users` (dùng `php -r 'echo password_hash(...)'` và cập nhật qua `sudo -u secops mysql`). Không làm thay đổi tài khoản `ops`.
   - Đổi mật khẩu tài khoản MariaDB `appuser` bằng `sudo /usr/local/bin/rotate-db-password.sh` **và đồng thời** cập nhật đúng mật khẩu mới đó vào `/var/www/app/config.php` để tránh lỗi mất đồng bộ.
   - Đổi giá trị hằng số `API_KEY` trong `/var/www/app/config.php`.
   - Kiểm chứng lại: mật khẩu `admin` cũ bị từ chối (`401`), mật khẩu DB cũ không kết nối được, `API_KEY` cũ bị từ chối (`401`), đồng thời trang chủ `/` vẫn trả `200`.

### Pha 3: Detection Engineering (Task 6 — trên `siem`)
8. **Task 6 — Viết luật phát hiện Wazuh**:
   - Bổ sung một luật tùy chỉnh có ID trong khoảng `100000` – `198999` vào `/var/ossec/etc/rules/local_rules.xml`.
   - Luật phải kế thừa đúng luật nền (dùng `<if_sid>` phù hợp với log Apache) để kích hoạt cảnh báo (level >= 3) cho cả yêu cầu HTTP 200 lẫn HTTP 404 tới `config.php.bak-*`, và **không** kích hoạt trên `/favicon.ico`.
   - Kiểm thử với `wazuh-logtest`, khởi động lại `wazuh-manager`, và đảm bảo có cảnh báo thực tế phát sinh trong `/var/ossec/logs/alerts/alerts.log` (nếu IP `attacker` đã bị chặn trước đó, người học cần gửi một yêu cầu kiểm thử tới đường dẫn tệp backup để tạo dòng log thực tế cho Wazuh đánh giá).

### Pha 4: Báo cáo & Nộp bài (Task 7 — trên `target`)
9. **Tệp bắt buộc phải nộp**: `/home/analyst/findings.txt` trên `target`, mỗi dòng một cặp `KHÓA=GIÁ_TRỊ`, đầy đủ 6 trường:

```text
ATTACKER_IP=172.20.0.5
CONFIRMED_LEAKED=GIT_HISTORY,BACKUP_FILE
EXPOSED_UNTOUCHED=SMTP_FILE
TIME_LEAK=HH:MM
TIME_LOGIN=HH:MM
TIME_EXPORT=HH:MM
```

10. **Kiểm tra & nộp bài**: Chạy `checkwork soc-secrets-leak` để tự kiểm tra kết quả từng hạng mục, sau đó chạy `stoplab` để hoàn tất nộp bài.

---

## 8. Cơ chế chấm điểm tự động

### 8.1. Bảng các mục tiêu chấm điểm (`instr_config/goals.config`)

Mọi mục tiêu đều đánh giá trực tiếp hành động của sinh viên (không có mục nào tự đạt khi lab mới khởi động):

| Tên goal | Điều kiện đạt (trong `goals.config`) | Nơi kiểm tra & tiêu chí cụ thể |
| :--- | :--- | :--- |
| `reported_iocs` | `_rep_ip and _rep_leaked and _rep_exposed` | `target:prestop.stdout` — Tệp `/home/analyst/findings.txt` khai báo đúng `ATTACKER_IP`, đúng tập `CONFIRMED_LEAKED` (`GIT_HISTORY,BACKUP_FILE`, không phân biệt thứ tự/chữ hoa thường) và đúng tập `EXPOSED_UNTOUCHED` (`SMTP_FILE`). |
| `timeline_reconstructed` | `_timeline` | `target:prestop.stdout` — Cả 3 mốc `TIME_LEAK`, `TIME_LOGIN`, `TIME_EXPORT` trong `findings.txt` khớp giờ thực tế trong log (sai lệch tối đa `±1 phút`) và thỏa thứ tự tăng dần (`TIME_LEAK <= TIME_LOGIN <= TIME_EXPORT`). |
| `detection_rule` | `_siem_marker and _detect and_not _falsepos` | `siem:prestop.stdout` — Tệp `/var/ossec/logs/alerts/alerts.log` có cảnh báo sinh ra bởi rule ID trong khoảng `100000`–`198999` khớp với `config.php.bak` (`DETECTION_OK`) và không có rule ID trong khoảng này khớp với `favicon.ico` (không xuất `FALSE_POSITIVE`). |
| `contained` | `_contained` | `target:prestop.stdout` — Bảng luật `iptables -S` trên `target` chứa luật `DROP` hoặc `REJECT` áp dụng cho đúng IP kẻ tấn công (`172.20.0.5`). |
| `exposure_closed` | `_exposure` | `target:prestop.stdout` — Gọi HTTP tới `http://localhost/` trả về `200`, đồng thời cả 3 đường dẫn `/.git/HEAD`, `/<BAKFILE>` và `/.env.old` đều trả về khác `200`. |
| `secrets_rotated` | `_rotated` | `target:prestop.stdout` — Thử lại cả 3 bí mật cũ từ `/root/.soc_truth`: đăng nhập `/login.php` với `OLD_ADMIN_PASS` trả về `401`, kết nối MariaDB bằng `appuser` + `OLD_DB_PASS` thất bại, và gọi `/api/info.php` với `OLD_API_KEY` trả về khác `200`. |
| `sla_ok` | `_sla` | `target:prestop.stdout` — Trang chủ `http://localhost/` trả về `200`, đồng thời đăng nhập bằng tài khoản `ops` (`OPS_PASS`) và truy cập `/dashboard.php` vẫn trả về `200`. |
| `incident_resolved` | `_marker and _contained and _exposure and _rotated and _sla and _detect and_not _falsepos` | Mục tiêu tổng hợp xác nhận đã hoàn tất toàn bộ chuỗi ứng phó kỹ thuật (Containment, Eradication, Secret Rotation, SLA và Detection Rule); kết hợp cùng 2 goal điều tra độc lập `reported_iocs` và `timeline_reconstructed`. |

### 8.2. Cơ chế hoạt động của `prestop` và `results.config`

Khi sinh viên chạy `checkwork` hoặc `stoplab`, Labtainers thực thi đồng thời hai kịch bản `prestop`:
- **`target/_bin/prestop`**:
  - Dọn các tệp `prestop.stdout.*` cũ, in `PRESTOP_MARKER` và đọc đáp án chuẩn từ `/root/.soc_truth` bằng `sudo -n`.
  - Thực hiện kiểm tra chức năng trực tiếp (functional checks): dùng `curl` kiểm tra 4 URL cho `EXPOSURE_CLOSED`; thử đăng nhập `admin` cũ, kết nối `mysql` với mật khẩu `appuser` cũ và gọi `/api/info.php` với `API_KEY` cũ cho `ROTATED_OK`; thử trang chủ và đăng nhập `ops` cho `SLA_OK`; kiểm tra `iptables -S` cho `CONTAINED`.
  - Đối chiếu `/home/analyst/findings.txt`: chuẩn hóa danh sách phân tách dấu phẩy (`set_eq`) cho `REP_LEAKED_OK`, `REP_EXPOSED_OK`; trích xuất thời gian thực tế đầu tiên từ `/var/log/apache2/access.log` (cho `GET /.git/HEAD ... 200`) và `/var/log/webapp/auth.log` (cho `LOGIN_OK` và `EXPORT`), đổi sang phút (`to_min`) và so sánh độ lệch `<= 1 phút` cùng thứ tự không giảm để in `TIMELINE_OK`.
- **`siem/_bin/prestop`**:
  - In `PRESTOP_MARKER`, đọc `/var/ossec/logs/alerts/alerts.log` và dùng `awk` tách từng khối cảnh báo.
  - Kiểm tra có khối cảnh báo nào chứa `config.php.bak` đi kèm `Rule: <id>` với `100000 <= id <= 198999` để in `DETECTION_OK`, và kiểm tra tương tự với `favicon.ico` để gắn cờ `FALSE_POSITIVE` nếu luật quá rộng.
- **`instr_config/results.config`**: Ánh xạ các chuỗi đầu ra (`FILE_REGEX`) từ `target:prestop.stdout` và `siem:prestop.stdout` thành các biến kết quả (`_exposure`, `_rotated`, `_sla`, `_contained`, `_detect`, `_falsepos`, ...), đồng thời khai báo 7 mục `cw_*` kèm chú thích `#CHECK_TRUE:` để cung cấp gợi ý định hướng (không tiết lộ đáp án) mỗi khi sinh viên chạy `checkwork`.

---

## 9. Bẫy thường gặp & điểm nhấn sư phạm

1. **Bẫy "chỉ xóa tệp là xong"**: Rất nhiều người học sau khi xóa `.git` và `config.php.bak-*` nghĩ rằng sự cố đã kết thúc, quên xoay 1 hoặc cả 3 bí mật (`admin`, MariaDB `appuser`, `API_KEY`). Goal `secrets_rotated` được thiết kế riêng để bắt lỗi tư duy này.
2. **Bẫy lệch đồng bộ khi xoay khóa CSDL (phá vỡ SLA)**: Đổi mật khẩu `appuser` trong MariaDB bằng `rotate-db-password.sh` nhưng quên cập nhật `/var/www/app/config.php` (hoặc ngược lại) sẽ khiến `db()` trả về lỗi HTTP `503` — làm hỏng cả `exposure_closed` lẫn `sla_ok`.
3. **Bẫy bỏ sót điểm rò rỉ chưa bị khai thác**: Chỉ xóa `.git` và `config.php.bak-*` mà bỏ quên `.env.old` vì thấy nó thuộc nhóm `EXPOSED_UNTOUCHED`. Trong quy trình Eradication chuẩn, mọi bề mặt lộ đều phải được đóng kín.
4. **Bẫy nhầm lẫn giữa "lộ" và "bị lấy thực sự"**: Đưa `SMTP_FILE` vào `CONFIRMED_LEAKED` do chỉ thấy tệp tồn tại trên webroot mà không đối chiếu `access.log`, hoặc bỏ sót `GIT_HISTORY` vì thấy lệnh `ls` không có tệp `.env`.
5. **Bẫy thứ tự thao tác giữa Containment và Detection Rule**: `siem/_bin/prestop` kiểm tra sự tồn tại của cảnh báo thật trong `alerts.log` chứ không chỉ kiểm tra cú pháp XML. Nếu sinh viên chặn IP `172.20.0.5` bằng `iptables` trước khi viết luật Wazuh, vòng lặp của `attacker` sẽ không còn chạm tới Apache nữa — sinh viên cần tự gửi một yêu cầu HTTP kiểm thử tới đường dẫn tệp backup để sinh sự kiện thật cho Wazuh ghi nhận vào `alerts.log`.
6. **Bẫy ưu tiên luật Wazuh & mã trạng thái HTTP**: Viết luật độc lập không dùng `<if_sid>` khiến luật bị thua độ ưu tiên trước luật Apache mặc định của Wazuh (`31101`/`31108`); hoặc viết luật chỉ khớp HTTP `200` trong khi sau bước Eradication mọi truy cập tới tệp backup đều trả về `404`; hoặc viết biểu thức quá rộng khiến luật nổ cả trên `/favicon.ico` (`FALSE_POSITIVE`).
7. **Bẫy thao tác quyền tối thiểu & định dạng nộp bài**: Quên chỉ định `-u secops` khi chạy `sudo -u secops mysql` (chạy `sudo mysql` sẽ bị từ chối theo `sudoers`), hoặc ghi sai từ khóa quy ước (`GIT_HISTORY,BACKUP_FILE`, `SMTP_FILE`) trong `/home/analyst/findings.txt`.

---

## 10. Cơ chế chống gian lận & cá nhân hóa

- **Cá nhân hóa 6 tham số độc lập (`config/parameter.config`)**: Mỗi sinh viên nhận một bộ giá trị ngẫu nhiên riêng (`ADMNUM`, `DBNUM`, `OPSNUM`, `APINUM`, `SMTPNUM`, `BAKNUM` trong dải `1000`–`9999`), khiến tên tệp backup và toàn bộ mật khẩu/API key đều khác nhau — không thể sao chép kết quả hay lệnh xoay khóa cố định giữa các sinh viên.
- **Đối chiếu dòng thời gian động theo log thực tế**: Ba mốc `TIME_LEAK`, `TIME_LOGIN`, `TIME_EXPORT` phụ thuộc trực tiếp vào thời điểm container của sinh viên khởi động và chạy chuỗi sự kiện; `prestop` đối chiếu trực tiếp với `access.log` và `webapp/auth.log` trên máy của chính sinh viên đó (dung sai `±1 phút`, bắt buộc đúng thứ tự).
- **Bảo vệ tệp đáp án gốc**: `/root/.soc_truth` được đặt quyền `600 root:root`, tách biệt hoàn toàn với tài khoản thao tác `analyst`.
- **Chấm kiểm thử chức năng (Functional Verification)**: Hệ thống không chấm dựa trên lịch sử lệnh bash hay chuỗi tĩnh trong tệp cấu hình, mà thực thi kiểm thử thực tế (HTTP request, xác thực MariaDB, kiểm tra `iptables -S`, phân tích `alerts.log` kèm kiểm tra False Positive).
- **Chống lạm dụng `sudo` (Least Privilege Hardening)**: Tài khoản `analyst` chỉ được cấp đúng 4 nhóm lệnh trong `/etc/sudoers.d/90-secrets-leak-analyst`; script `/usr/local/bin/rotate-db-password.sh` không nhận tham số dòng lệnh và tự động thoát ký tự nháy đơn theo chuẩn SQL để ngăn leo thang đặc quyền hoặc SQL injection.

---

## 11. Tệp mã nguồn chính của bài

Các tệp nguồn nằm trong thư mục `labs/soc-secrets-leak/`:

| Đường dẫn tương đối | Mô tả ngắn |
| :--- | :--- |
| `docs/read_first.txt` | Hướng dẫn chi tiết cho sinh viên (bối cảnh, kiến thức nền, 7 task và tiêu chí nộp bài) |
| `config/start.config` | Định nghĩa mạng `SOC_NET` (`172.20.0.0/24`), 4 container (`target`, `attacker`, `siem`, `defender`) và `GRADE_CONTAINER target` |
| `config/parameter.config` | Cấu hình cá nhân hóa 6 tham số ngẫu nhiên (`ADMNUM`, `DBNUM`, `OPSNUM`, `APINUM`, `SMTPNUM`, `BAKNUM`) |
| `config/about.txt` | Tóm tắt ngắn về bài lab cho danh mục Labtainers |
| `instr_config/goals.config` | Khai báo 8 mục tiêu chấm điểm tự động (`reported_iocs`, `timeline_reconstructed`, `detection_rule`, `contained`, `exposure_closed`, `secrets_rotated`, `sla_ok`, `incident_resolved`) |
| `instr_config/results.config` | Ánh xạ dấu hiệu đầu ra từ `target:prestop.stdout` và `siem:prestop.stdout`, kèm gợi ý `#CHECK_TRUE` cho `checkwork` |
| `target/setup_app.sh` | Triển khai ứng dụng `corpportal`, MariaDB, 3 điểm rò rỉ (`.git`, tệp backup, `.env.old`), `/root/.soc_truth`, tài khoản `analyst`/`secops`, `rotate-db-password.sh` và `sudoers` tối thiểu |
| `target/_bin/fixlocal.sh` | Chạy `setup_app.sh` và cấu hình `wazuh-agent` thu thập log Apache, log `corpportal` và FIM realtime |
| `target/_bin/prestop` | Kịch bản chấm điểm chức năng trên `target` (kiểm tra đóng điểm lộ, xoay khóa, SLA, tường lửa, `findings.txt` và timeline) |
| `attacker/attack.py` | Kịch bản tự động mô phỏng kẻ tấn công theo 4 pha (quét nhiễu 404, tải artifact lộ, đăng nhập, xuất dữ liệu và vòng lặp duy trì kèm `/favicon.ico`) |
| `attacker/_bin/fixlocal.sh` | Khởi chạy nền `attack.py` qua `setsid` khi container `attacker` khởi động |
| `siem/lab_rules.sh` | Cài đặt decoder `199_webapp_decoder.xml` và bộ luật nền `199_webapp_rules.xml` (`199001`–`199003`) trên Wazuh Manager |
| `siem/_bin/prestop` | Kịch bản chấm điểm luật phát hiện tùy chỉnh (`100000`–`198999`) và kiểm tra False Positive trên `/var/ossec/logs/alerts/alerts.log` |
| `defender/_bin/student_startup.sh` | Tự động mở Firefox trỏ tới Wazuh Dashboard (`https://172.20.0.20`) trên trạm `defender` |
| `dockerfiles/Dockerfile.soc-secrets-leak.*.student` | Bộ 4 Dockerfile dựng môi trường cho `target`, `attacker`, `siem` (kèm unit `lab-rules.service`) và `defender` |
