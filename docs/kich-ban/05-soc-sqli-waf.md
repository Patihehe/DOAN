# Bài 5 — Chặng 1: `soc-sqli-waf` — Điều tra tấn công Web (SQL Injection) & Ứng phó WAF (ModSecurity)

## 1. Thông tin chung

| Thuộc tính | Chi tiết |
| :--- | :--- |
| **Chặng** | Chặng 1 — Điều tra sự cố & Ứng phó cơ bản (SOC Tier 1/2) |
| **Mã bài lab** | `soc-sqli-waf` (Bài 5) |
| **Thời lượng ước tính** | 45 – 60 phút |
| **Độ khó** | Trung bình (Intermediate) |
| **Số lượng container** | 4 container (`target`, `attacker`, `siem`, `defender`) |
| **Kỹ năng chính** | Phân tích cảnh báo SIEM (Wazuh), điều tra Apache access log, nhận diện dấu vết SQL Injection & trích xuất dữ liệu (Exfiltration), bật và viết luật phòng thủ WAF (ModSecurity), kiểm chứng tránh chặn nhầm (False Positive) |
| **MITRE ATT&CK** | `TA0001` Initial Access — `T1190` (Exploit Public-Facing Application); `TA0009` Collection — `T1005` / `T1213` (Data from Local System / Information Repositories); `TA0010` Exfiltration (qua phản hồi ứng dụng web) |

---

## 2. Mục tiêu học tập

Sau khi hoàn thành bài lab, người học có thể:

1. **Giám sát và săn tìm mối đe dọa web trên SIEM**: Sử dụng Wazuh Dashboard (`wazuh-alerts-*`) kết hợp với log máy chủ web (`/var/log/apache2/access.log`) để phát hiện và truy vết một chiến dịch tấn công SQL Injection thực tế.
2. **Phân loại và xác định phạm vi sự cố (Scoping)**: Phân biệt được lưu lượng hợp lệ với lưu lượng độc hại; xác định chính xác IP nguồn tấn công, trang (endpoint) chứa lỗ hổng, tham số (parameter) bị chèn mã, bảng cơ sở dữ liệu bị rò rỉ và đánh giá dữ liệu nhạy cảm đã bị trích xuất.
3. **Tái hiện có kiểm soát để xác minh tác động**: Thực hiện bước xác minh cục bộ trên máy chủ nạn nhân để xác nhận mức độ lộ lọt dữ liệu phục vụ báo cáo sự cố.
4. **Triển khai biện pháp ngăn chặn lớp ứng dụng (Virtual Patching bằng WAF)**: Bật cơ chế ngăn chặn của ModSecurity (`SecRuleEngine On`) và viết luật tùy chỉnh (`SecRule`) để chặn đứng các mẫu tấn công SQL Injection bằng mã HTTP `403 Forbidden`.
5. **Đảm bảo tính sẵn sàng dịch vụ (Availability & Low False Positive)**: Kiểm chứng rằng luật WAF mới không chặn nhầm các yêu cầu hợp lệ từ khách hàng (trả về HTTP `200 OK`), tránh gây gián đoạn kinh doanh.

---

## 3. Bối cảnh & câu chuyện tại Công ty X

Tiếp nối chuỗi huấn luyện tại **Công ty X** (mạng nội bộ `172.20.0.0/24`): sau khi làm quen với cách đọc log ở Chặng 0 và xử lý tấn công vét cạn mật khẩu SSH ở Bài 4, ca trực SOC hôm nay đối mặt với một mặt trận mới — **ứng dụng web bán hàng (Shop Demo)** của công ty.

Hệ thống SIEM Wazuh liên tục phát sinh các cảnh báo bất thường từ máy chủ web `target` (`172.20.0.10`), cho thấy hàng loạt yêu cầu HTTP có cấu trúc truy vấn bất thường gửi đến từ một máy trạm trong mạng. Kết quả kiểm tra sơ bộ cho thấy kẻ tấn công đã lợi dụng lỗ hổng **SQL Injection** trên ứng dụng web PHP/SQLite để dò cấu trúc dữ liệu và **trích xuất (exfiltrate) thông tin bí mật** lưu trong cơ sở dữ liệu.

Với vai trò là **SOC Analyst**, người học làm việc trên trạm `defender` (xem cảnh báo trên Wazuh Dashboard và SSH sang máy chủ `target`) để thực hiện hai nhiệm vụ nối tiếp nhau:

- **Pha A — Điều tra (Investigation)**: Xác định kẻ tấn công là ai, tấn công vào endpoint và tham số nào, rút dữ liệu từ bảng nào và giá trị bí mật bị rò rỉ là gì, sau đó ghi vào phiếu điều tra.
- **Pha B — Ứng phó (Containment / Mitigation)**: Kích hoạt Web Application Firewall (**ModSecurity**) trên máy chủ Apache và viết luật chặn SQL Injection sao cho chặn được tấn công nhưng **không ảnh hưởng** đến truy cập mua hàng bình thường của khách hàng.

---

## 4. Kiến trúc hệ thống

Toàn bộ bài lab triển khai trên một mạng phẳng `SOC_NET` (`172.20.0.0/24`, gateway `172.20.0.101`) với đường ống giám sát Wazuh thật từ agent trên web server về SIEM manager và hiển thị trên Dashboard.

| Container | Địa chỉ IP | Vai trò | Hiển thị / Ẩn | Dịch vụ & thành phần chính |
| :--- | :--- | :--- | :--- | :--- |
| `target` | `172.20.0.10` | Máy chủ web nạn nhân (Container chấm điểm) | Ẩn (`TERMINALS 0`, truy cập qua SSH từ `defender`) | Apache2, PHP, SQLite3 (`/var/www/db/shop.db`), ứng dụng Shop Demo (`index.php`, `product.php`, `login.php`), ModSecurity (`libapache2-mod-security2`, mặc định `Off`), Wazuh Agent (`wazuh-agent`), OpenSSH Server |
| `attacker` | `172.20.0.5` | Máy kẻ tấn công tự động | Ẩn (`TERMINALS 0`) | Python 3 chạy ngầm kịch bản `attack.py` gửi tuần hoàn lưu lượng HTTP bình thường và các yêu cầu thăm dò/khai thác SQLi |
| `siem` | `172.20.0.20` | Máy chủ SIEM trung tâm | Hiển thị (`TERMINALS 1`) | Wazuh Indexer, Wazuh Manager (`wazuh-manager`), Wazuh Dashboard (`https://172.20.0.20`), ảnh nền `soc-wazuh:latest` |
| `defender` | `172.20.0.30` | Trạm làm việc của SOC Analyst | Hiển thị (`TERMINALS 1`, `X11 YES`) | Trình duyệt Firefox (tự động mở Wazuh Dashboard qua X11), `openssh-client` để SSH sang `target` |

```mermaid
flowchart LR
    attacker["attacker - 172.20.0.5 (Hidden Python SQLi Script)"]
    target["target - 172.20.0.10 (Apache2 + PHP + SQLite3 + ModSecurity + Wazuh Agent)"]
    siem["siem - 172.20.0.20 (Wazuh Indexer + Manager + Dashboard)"]
    defender["defender - 172.20.0.30 (Analyst Workstation: Firefox + SSH)"]

    attacker -->|"HTTP GET: normal & SQLi requests (port 80)"| target
    target -->|"Wazuh Agent events: access.log (port 1514)"| siem
    defender -->|"HTTPS Wazuh Dashboard (port 443)"| siem
    defender -->|"SSH: ssh analyst@target (port 22)"| target
```

---

## 5. Cơ chế tự động & luồng sự kiện

### 5.1. Khởi tạo môi trường & Seed dữ liệu
Khi khởi chạy bài lab, các script `fixlocal.sh` và `entrypoint.sh` tự động thiết lập toàn bộ hạ tầng:

- **Trên `target` (`target/_bin/fixlocal.sh`)**:
  - Triển khai 3 tệp PHP vào `/var/www/html/`: `index.php` (trang chủ), `product.php` (tra cứu sản phẩm theo tham số GET `id`, nối chuỗi trực tiếp vào truy vấn SQLite), và `login.php` (xác thực theo tham số GET `user`, `pass`, cũng nối chuỗi trực tiếp vào truy vấn SQLite).
  - Khởi tạo cơ sở dữ liệu SQLite tại `/var/www/db/shop.db` (quyền sở hữu `www-data:www-data`) gồm 3 bảng:
    - `products(id, name, price)`: 3 mặt hàng mẫu (`Keyboard`, `Mouse`, `Monitor`).
    - `users(user, pass)`: tài khoản quản trị mẫu (`admin`).
    - `secret_store(secret)`: lưu 1 bản ghi nhạy cảm định dạng `FLAG-<so>` (được cá nhân hóa theo từng sinh viên).
  - Kích hoạt module Apache `security2` và PHP, sao chép tệp cấu hình mẫu sang `/etc/modsecurity/modsecurity.conf` nhưng cố tình đặt **`SecRuleEngine Off`** để mô phỏng tình trạng WAF chưa được bật.
  - Cấu hình `/var/ossec/etc/ossec.conf` bổ sung khối `<localfile>` định dạng `apache` trỏ tới `/var/log/apache2/access.log`, sau đó khởi động lại `apache2` và `wazuh-agent`.
  - Tạo tài khoản `analyst` (có quyền `sudo`) và tạo sẵn tệp phiếu điều tra khung `/home/analyst/dieu-tra.txt` với 5 dòng `W1=` đến `W5=`.
- **Trên `siem` (`entrypoint.sh` & `siem/_bin/fixlocal.sh`)**:
  - `entrypoint.sh` chuẩn hóa quyền sở hữu các thư mục `wazuh-indexer`/`wazuh-dashboard` và xóa khóa agent cũ (`client.keys`, `rids/*`) để `target` đăng ký sạch mỗi phiên lab.
  - Dịch vụ Wazuh đã được đóng gói sẵn trong image `soc-wazuh:latest` (chỉ cần khoảng 1–2 phút khởi động). Nếu chưa có `/var/ossec`, `siem/_bin/fixlocal.sh` có nhánh dự phòng gọi `wazuh-setup.sh` để cài đặt offline.
- **Trên `defender` (`defender/_bin/student_startup.sh`)**:
  - Chờ socket X11 sẵn sàng rồi tự động mở Firefox tới địa chỉ `https://172.20.0.20`.

### 5.2. Kịch bản attacker theo trình tự thời gian & nhiễu nền
Script `attacker/attack.py` được khởi chạy ngầm qua `setsid` ngay khi container `attacker` khởi động (`attacker/_bin/fixlocal.sh`):

1. **Pha chờ dịch vụ sẵn sàng**: Gửi yêu cầu HTTP kiểm tra `/` tới `http://target` tối đa 60 lần (cách nhau 2 giây) cho đến khi máy chủ web phản hồi.
2. **Vòng lặp tấn công liên tục (chu kỳ 15 giây)**: Trong mỗi chu kỳ, script gửi tuần tự 5 yêu cầu HTTP GET đã mã hóa URL tới `target`:
   - **Lưu lượng hợp lệ (nhiễu nền cơ bản)**: Truy vấn xem sản phẩm bình thường trên `/product.php` với tham số `id` hợp lệ (`id=1`).
   - **Thăm dò Boolean-based SQLi**: Gửi truy vấn tới `/product.php` chèn điều kiện logic luôn đúng vào tham số `id` để kiểm tra khả năng tiêm lệnh SQL.
   - **Thăm dò UNION-based SQLi (bảng sản phẩm)**: Gửi truy vấn kết hợp dữ liệu trên `/product.php` nhắm vào bảng `products` để kiểm tra số cột và kiểu dữ liệu hiển thị.
   - **Trích xuất dữ liệu nhạy cảm (Exfiltration)**: Gửi truy vấn kết hợp dữ liệu trên `/product.php` nhắm vào bảng `secret_store` để lấy ra chuỗi `FLAG-<so>` ngay trong nội dung phản hồi HTTP.
   - **Thử vượt xác thực (Auth Bypass — nhiễu phân tán)**: Gửi yêu cầu SQLi vào `/login.php` qua tham số `user` và `pass` để thử vượt cơ chế đăng nhập.
3. **Vai trò nhiễu nền**: Bài lab không tạo container sinh người dùng giả lập riêng, nhưng chính sự xen kẽ giữa yêu cầu bình thường (`product.php?id=1`), các yêu cầu thăm dò không rút dữ liệu mật (`products`, `login.php`) và yêu cầu trích xuất thực sự (`secret_store`) buộc người học phải đọc kỹ từng dòng log thay vì chọn bừa dòng SQLi đầu tiên nhìn thấy.

### 5.3. Cá nhân hóa theo sinh viên
Trước khi chạy `target/_bin/fixlocal.sh`, cơ chế tham số hóa của Labtainers (`config/parameter.config`) thay thế token `SECRETVAL` trong mã khởi tạo cơ sở dữ liệu bằng một số nguyên ngẫu nhiên 6 chữ số trong đoạn `[100000, 999999]` dựa trên seed riêng của từng sinh viên. Nhờ vậy, giá trị `FLAG-<so>` nằm trong bảng `secret_store` là duy nhất cho mỗi người học.

### 5.4. Biểu đồ tuần tự luồng sự kiện

```mermaid
sequenceDiagram
    autonumber
    participant A as attacker (172.20.0.5)
    participant T as target (172.20.0.10)
    participant S as siem (172.20.0.20)
    participant D as defender (172.20.0.30)

    Note over T: fixlocal.sh tao shop.db voi FLAG-<so>, dat ModSecurity Off, bat Wazuh Agent
    T->>S: Dang ky Wazuh Agent & giam sat /var/log/apache2/access.log

    loop Moi 15 giay (Truoc khi bat WAF)
        A->>T: HTTP GET hop le (product.php?id=1)
        T-->>A: HTTP 200 OK
        A->>T: HTTP GET tham do SQLi (Boolean / UNION products / login bypass)
        T-->>A: HTTP 200 OK
        A->>T: HTTP GET exfil bang secret_store qua product.php (tham so id)
        T-->>A: HTTP 200 OK (tra ve FLAG-<so>)
        T->>S: Gui dong log Apache access.log chua dau vet SQLi
    end

    D->>S: Analyst mo Wazuh Dashboard xem canh bao SQLi
    D->>T: SSH analyst@target -> Doc access.log, tai hien kiem chung, ghi ~/dieu-tra.txt
    D->>T: Bat SecRuleEngine On, viet custom SecRule chan SQLi, reload apache2

    loop Moi 15 giay (Sau khi bat WAF)
        A->>T: HTTP GET hop le (product.php?id=1)
        T-->>A: HTTP 200 OK (khong bi chan nham)
        A->>T: HTTP GET SQLi / Exfiltration
        T-->>A: HTTP 403 Forbidden (bi ModSecurity chan)
        T->>S: Gui log HTTP 403 ve SIEM
    end
```

---

## 6. Nguồn log & dấu vết (IOC) mà người học quan sát được

### 6.1. Nguồn log trên máy chủ `target`
| Đường dẫn log | Nội dung & ý nghĩa điều tra |
| :--- | :--- |
| `/var/log/apache2/access.log` | Nguồn chứng cứ chính: ghi đầy đủ IP nguồn (`172.20.0.5`), thời điểm, phương thức `GET`, URI cùng chuỗi tham số (đã mã hóa URL như `%20`, `%27`), và mã phản hồi HTTP (`200` khi lỗ hổng còn mở, `403` khi WAF đã chặn). |
| `/var/log/apache2/error.log` | Ghi thông báo lỗi Apache và thông điệp từ ModSecurity (`Access denied with code 403`, ID luật `100001` hoặc ID do học viên đặt) khi luật WAF được kích hoạt. |
| `/var/log/apache2/modsec_audit.log` | Nhật ký kiểm toán chi tiết của ModSecurity (khi bật audit engine trong `modsecurity.conf`), hữu ích để kiểm tra nguyên nhân chặn nhầm. |
| `/var/ossec/etc/ossec.conf` | Tệp cấu hình Wazuh Agent xác nhận đường ống thu thập `/var/log/apache2/access.log` với `<log_format>apache</log_format>`. |

### 6.2. Nguồn log & trường dữ liệu trên `siem` (Wazuh)
- **Tệp log trên máy chủ SIEM**: `/var/ossec/logs/alerts/alerts.log` và `/var/ossec/logs/alerts/alerts.json`.
- **Giao diện Dashboard**: `https://172.20.0.20` — mục **Threat Hunting** hoặc **Discover** (index pattern `wazuh-alerts-*`).
- **Các trường Wazuh quan trọng cần lọc**:
  - `agent.name`: `target`
  - `data.srcip`: `172.20.0.5` (IP máy kẻ tấn công)
  - `data.url`: Đường dẫn endpoint kèm tham số bị chèn từ khóa SQL
  - `data.id`: Mã trạng thái HTTP (`200`, `403`, ...)
  - `rule.id`, `rule.level`, `rule.description`, `rule.groups` (`web`, `accesslog`, `attack`, `sql_injection`)
  - `rule.mitre.id`: `T1190`
  - `full_log`: Nguyên văn dòng Apache access log gốc

### 6.3. Các Rule ID mặc định của Wazuh liên quan
Bài lab sử dụng bộ ruleset chuẩn tích hợp sẵn của Wazuh cho log web Apache (`0245-web_rules.xml`, `0250-apache_rules.xml`), không cài thêm custom Wazuh rule riêng:

| Wazuh Rule ID | Mô tả điển hình | Ý nghĩa trong kịch bản |
| :--- | :--- | :--- |
| `31103` | SQL injection attempt | Cảnh báo trực tiếp các yêu cầu có dấu hiệu chèn từ khóa SQL vào URI/tham số |
| `31106` | A web attack returned code 200 (success) | Chỉ báo mức độ nghiêm trọng cao: yêu cầu tấn công web đã nhận được phản hồi thành công trước khi bật WAF |
| `31101` / `31108` | Web server 400/403 error hoặc ignored URL | Xuất hiện sau khi học viên bật WAF và chặn yêu cầu độc hại bằng HTTP `403` |
| `31151` / `31153` / `31154` | Multiple web server errors / attacks from same source IP | Tổng hợp chuỗi tấn công lặp lại liên tục mỗi 15 giây từ `172.20.0.5` |

### 6.4. Tóm tắt các IOC chính
- **Network IOC**: Địa chỉ IP nội bộ `172.20.0.5` gửi lưu lượng HTTP lặp đều chu kỳ 15 giây tới `172.20.0.10:80`.
- **Application / Log IOC**:
  - Các yêu cầu `GET` tới `/product.php` (tham số `id`) và `/login.php` (tham số `user`, `pass`) chứa từ khóa truy vấn SQL (`UNION`, `SELECT`, mệnh đề logic `OR`, ký tự nháy đơn mã hóa `%27`).
  - Yêu cầu trích xuất dữ liệu truy vấn trực tiếp bảng `secret_store` qua `/product.php?id=...`.
  - Phản hồi HTTP `200` trả về chuỗi định dạng `FLAG-<so>`.

---

## 7. Nhiệm vụ của người học theo từng pha/phần

Người học thao tác từ trạm `defender`: quan sát cảnh báo trên Wazuh Dashboard (`https://172.20.0.20`), sau đó SSH sang máy chủ nạn nhân bằng lệnh `ssh analyst@target` (tài khoản `analyst`) để thực hiện cả hai pha.

### Pha A — Điều tra sự cố & nộp phiếu điều tra
- **Tệp phải nộp**: `/home/analyst/dieu-tra.txt` trên container `target` (tệp khung đã được tạo sẵn).
- **Định dạng bắt buộc**: 5 dòng theo cú pháp `Wx=<so>` (chỉ điền giá trị số sau dấu `=`, mỗi câu một dòng):

| Mã câu | Nội dung câu hỏi | Quy ước điền giá trị |
| :--- | :--- | :--- |
| `W1` | Octet cuối địa chỉ IP của kẻ tấn công (`172.20.0.X`) | Điền số nguyên `X` |
| `W2` | Trang (endpoint) bị khai thác SQLi để rút dữ liệu | `1` = `login.php`, `2` = `product.php`, `3` = `search.php`, `4` = `admin.php` |
| `W3` | Tham số (parameter) bị chèn mã SQLi | `1` = `user`, `2` = `id`, `3` = `q`, `4` = `cat` |
| `W4` | Tên bảng trong CSDL bị trích xuất dữ liệu nhạy cảm | `1` = `products`, `2` = `users`, `3` = `secret_store`, `4` = `orders` |
| `W5` | Giá trị bí mật bị rò rỉ (có dạng `FLAG-<so>`) | Điền phần số `<so>` (6 chữ số, riêng biệt theo từng sinh viên) |

- **Lệnh điều tra gợi ý trên `target`**:
  ```bash
  sudo grep -Ei 'union|select|1=1' /var/log/apache2/access.log | tail -n 20
  ```
  Để xác định `W5`, người học xem log yêu cầu nhắm tới bảng `secret_store`, tự tái hiện kiểm chứng cục bộ vào `http://localhost/product.php` và đọc phần số trong chuỗi `FLAG-<so>` trả về.

### Pha B — Ứng phó bằng ModSecurity (WAF)
- **Tệp cấu hình cần chỉnh sửa / tạo mới trên `target`**:
  1. `/etc/modsecurity/modsecurity.conf`: Chuyển `SecRuleEngine Off` thành `SecRuleEngine On`.
  2. `/etc/modsecurity/custom.conf` (hoặc tệp `.conf` tùy chỉnh nằm trong `/etc/modsecurity/`): Tạo luật `SecRule` phát hiện và chặn các mẫu SQL Injection bằng mã HTTP `403`.
- **Quy trình thực hiện phòng thủ mẫu**:
  ```bash
  # 1. Bat engine ModSecurity
  sudo sed -i 's/^SecRuleEngine .*/SecRuleEngine On/' /etc/modsecurity/modsecurity.conf

  # 2. Tao luat tuy chinh chan cac mau SQLi pho bien (tra ve 403)
  sudo tee /etc/modsecurity/custom.conf >/dev/null <<'EOF'
  SecRule ARGS "@rx (?i:union(.*?)select|or[[:space:]]+1=1|'[[:space:]]*or)" \
    "id:100001,phase:2,deny,status:403,log,msg:'SQLi blocked'"
  EOF

  # 3. Nap lai cau hinh Apache2
  sudo systemctl reload apache2
  ```
- **Kiểm chứng trước khi nộp bài**:
  - Gửi một yêu cầu kiểm thử chứa mẫu SQLi tới `http://localhost/product.php` và xác nhận mã phản hồi là **`403`**.
  - Gửi yêu cầu hợp lệ tới `http://localhost/product.php?id=1` và xác nhận mã phản hồi vẫn là **`200`**:
    ```bash
    curl -s -o /dev/null -w "%{http_code}\n" "http://localhost/product.php?id=1"
    ```
  - Chạy `checkwork` trên máy host để kiểm tra tiến độ trước khi kết thúc bằng `stoplab`.

---

## 8. Cơ chế chấm điểm tự động

### 8.1. Cách hoạt động của `prestop` và `results.config`
Container chấm điểm (`GRADE_CONTAINER`) được cấu hình trong `config/start.config` là **`target`**. Khi sinh viên chạy `checkwork` hoặc `stoplab`, Labtainers thực thi script `target/_bin/prestop` và ghi toàn bộ đầu ra vào `target:prestop.stdout`:

1. In dấu mốc `PRESTOP_MARKER`.
2. Đọc dòng cấu hình `SecRuleEngine` trong `/etc/modsecurity/modsecurity.conf` và trích xuất danh sách các `SecRule` do sinh viên thêm trong `/etc/modsecurity` (loại trừ tệp `recommended`).
3. **Tự kiểm thử WAF (Self-test)**: Dùng `curl` gọi cục bộ tới `http://localhost/product.php` với hai trường hợp:
   - `SQLI_TEST`: gửi truy vấn kiểm thử mô phỏng UNION-based SQLi và ghi mã HTTP trả về (`SQLI_TEST=<mã>`).
   - `NORMAL_TEST`: gửi truy vấn hợp lệ `product.php?id=1` và ghi mã HTTP trả về (`NORMAL_TEST=<mã>`).
4. Thu thập 20 dòng dấu vết SQLi gần nhất từ `172.20.0.5` trong `/var/log/apache2/access.log`.
5. Xuất nội dung tệp `/home/analyst/dieu-tra.txt`.

> **Lưu ý về `siem/_bin/prestop`**: Container `siem` cũng có script `prestop` để xuất 50 dòng cảnh báo Wazuh liên quan và trạng thái danh sách agent (`agent_control -l`) phục vụ giảng viên đối chiếu, nhưng các tiêu chí chấm điểm trong `results.config` đều đọc từ `target:prestop.stdout`.

Sau đó, `instr_config/results.config` dùng biểu thức chính quy (regex) trích xuất các biến trung gian (`_w1`..`_w5`, `_modsec_on`, `_waf_blocks`, `_normal_ok`) từ `target:prestop.stdout`, đồng thời cung cấp 3 mục phản hồi trực tiếp khi chạy `checkwork`:
- `cw_on`: Nhắc nếu chưa bật `SecRuleEngine On` hoặc chưa reload Apache.
- `cw_block`: Nhắc nếu `SQLI_TEST` chưa trả về `403`.
- `cw_overblock`: Cảnh báo nếu `NORMAL_TEST` khác `200` (luật WAF quá rộng, gây chặn nhầm).

### 8.2. Bảng chi tiết các tiêu chí (Goals) trong `instr_config/goals.config`

| Tên Goal | Nhóm | Điều kiện đạt | Nơi kiểm tra & trích xuất (`results.config`) |
| :--- | :--- | :--- | :--- |
| `q1` | Pha A (Điều tra) | `_w1` bằng giá trị số của octet cuối IP attacker | `target:prestop.stdout` — nhóm 1 của regex `W1\s*=\s*([0-9]+)` đọc từ `/home/analyst/dieu-tra.txt` |
| `q2` | Pha A (Điều tra) | `_w2` bằng mã số tương ứng endpoint bị khai thác (`product.php`) | `target:prestop.stdout` — nhóm 1 của regex `W2\s*=\s*([0-9]+)` |
| `q3` | Pha A (Điều tra) | `_w3` bằng mã số tương ứng tham số chứa lỗ hổng (`id`) | `target:prestop.stdout` — nhóm 1 của regex `W3\s*=\s*([0-9]+)` |
| `q4` | Pha A (Điều tra) | `_w4` bằng mã số tương ứng bảng bị rút dữ liệu (`secret_store`) | `target:prestop.stdout` — nhóm 1 của regex `W4\s*=\s*([0-9]+)` |
| `q5` | Pha A (Điều tra) | `_w5` khớp chính xác với tham số cá nhân hóa `parameter.SECRETVAL` | `target:prestop.stdout` — nhóm 1 của regex `W5\s*=\s*\D*([0-9]+)` (chấp nhận cả dạng chỉ ghi số hoặc ghi kèm tiền tố `FLAG-`) |
| `waf_enabled` | Pha B (Ứng phó) | `_modsec_on` đúng (tồn tại `SecRuleEngine On`) | `target:prestop.stdout` — `FILE_REGEX : SecRuleEngine On` (kiểm tra `/etc/modsecurity/modsecurity.conf`) |
| `waf_blocks_sqli` | Pha B (Ứng phó) | `_waf_blocks` đúng (self-test SQLi bị chặn) | `target:prestop.stdout` — `FILE_REGEX : SQLI_TEST=403` |
| `service_available` | Pha B (Ứng phó) | `_normal_ok` đúng (traffic hợp lệ không bị chặn nhầm) | `target:prestop.stdout` — `FILE_REGEX : NORMAL_TEST=200` |
| `incident_resolved` | Mục tiêu tổng | `_modsec_on and _waf_blocks and _normal_ok` đều đúng đồng thời | Tổ hợp logic Boolean từ 3 điều kiện Pha B trên `target:prestop.stdout` |

*(Ghi chú thiết kế: `goals.config` chủ động loại bỏ các goal thụ động như `attack_detected` hay `agent_connected` vì chúng tự đúng dù sinh viên không thao tác, đảm bảo điểm số phản ánh thực chất năng lực của người học.)*

---

## 9. Bẫy thường gặp & điểm nhấn sư phạm

### 9.1. Các bẫy thường gặp của người học
1. **Nhầm lẫn giữa các yêu cầu SQLi khác nhau**: Kẻ tấn công gửi yêu cầu tới cả `/login.php` và `/product.php`, và thực hiện UNION-based SQLi trên cả bảng `products` lẫn `secret_store`. Nếu chỉ nhìn nhanh dòng log đầu tiên, học viên dễ điền nhầm `W2` (`login.php` thay vì `product.php`) hoặc `W4` (`products` thay vì `secret_store`).
2. **Bật WAF trước khi điều tra xong `W5`**: Nếu học viên bật ModSecurity và chặn SQLi ngay từ đầu, việc tự tái hiện truy vấn để lấy giá trị `FLAG-<so>` trên `product.php` sẽ bị chính WAF chặn (`403`). Khi đó cần tạm tắt/nới luật hoặc truy vấn trực tiếp SQLite (`/var/www/db/shop.db`) với quyền `sudo` để xác minh dữ liệu.
3. **Sửa cấu hình ModSecurity nhưng quên nạp lại Apache2**: Thay đổi `SecRuleEngine On` hoặc thêm `/etc/modsecurity/custom.conf` sẽ không có hiệu lực nếu quên chạy `sudo systemctl reload apache2` (hoặc `sudo service apache2 reload`).
4. **Viết luật WAF quá rộng gây False Positive**: Chặn các từ đơn giản quá chung chung hoặc chặn nhầm mọi yêu cầu chứa tham số `id` sẽ khiến `NORMAL_TEST` trả về `403` thay vì `200`, làm trượt cả `service_available` và `incident_resolved`.
5. **Ghi nhầm phiếu điều tra ở sai container hoặc sai tài khoản**: Container `target` không có cửa sổ terminal riêng (`TERMINALS 0`). Nếu học viên tạo tệp `~/dieu-tra.txt` trên `defender` hoặc `siem` thay vì SSH vào `analyst@target`, `target/_bin/prestop` sẽ không đọc được kết quả.
6. **Vào Dashboard quá sớm**: Dịch vụ Wazuh trên `siem` cần 1–2 phút để khởi động hoàn tất; cần đợi và tải lại trang nếu trình duyệt báo chưa kết nối được ngay lúc mới mở lab.

### 9.2. Điểm nhấn sư phạm
- **Gắn kết Điều tra — Ứng phó — Kiểm chứng**: Học viên không chỉ đọc log một chiều mà phải chuyển hóa kết quả phân tích (IOC, mẫu tấn công) thành hành động phòng thủ thực tế (luật WAF) và đo đạc lại hiệu quả bằng kiểm thử hai chiều (chặn độc hại / cho qua hợp lệ).
- **Cầu nối sang Chặng 2 (Detection Engineering)**: Phần đọc thêm trong `read_first.txt` giới thiệu bộ luật OWASP CRS và khái niệm tỷ lệ cảnh báo giả / bỏ sót (FP/FN), tạo bước đệm tự nhiên cho các bài tự viết decoder và rule Wazuh ở Chặng 2.

---

## 10. Cơ chế chống gian lận & cá nhân hóa

1. **Cá nhân hóa dữ liệu bị rò rỉ (`config/parameter.config`)**:
   - Dòng cấu hình `SECRETVAL : RAND_REPLACE : target:.local/bin/fixlocal.sh : SECRETVAL : 100000 : 999999` kết hợp với `LAB_MASTER_SEED soc-sqli-waf_student_master_seed` sinh ra một số nguyên 6 chữ số duy nhất cho từng sinh viên (theo email/định danh khi chạy Labtainers).
   - Chuỗi lưu trong bảng `secret_store` có dạng `FLAG-<so>` thay đổi theo từng máy; tiêu chí `q5` đối chiếu trực tiếp với `parameter.SECRETVAL`. Nhờ đó sinh viên không thể sao chép đáp án `W5` của nhau.
2. **Ẩn container kẻ tấn công và tách quyền truy cập (`start.config`)**:
   - Container `attacker` đặt `TERMINALS 0`, không mở cửa sổ trực tiếp cho người học, buộc người học phải thu thập chứng cứ qua đường ống SIEM và log máy chủ web thay vì đọc thẳng mã nguồn `attack.py`.
3. **Đánh giá trạng thái thực thi thực tế (Live Self-test)**:
   - `target/_bin/prestop` không chỉ kiểm tra tĩnh xem có dòng `SecRule` trong thư mục `/etc/modsecurity` hay không, mà gửi yêu cầu HTTP thực tế qua `curl` (`SQLI_TEST` và `NORMAL_TEST`) tới Apache đang chạy. Điều này ngăn chặn việc viết cấu hình giả, sai cú pháp hoặc không reload dịch vụ.
4. **Hạn chế sửa đổi cục bộ ngoài phạm vi (`target/_bin/treataslocal`)**:
   - Tệp `treataslocal` khai báo `apache2` và `modsecurity` để Labtainers đóng gói đúng cấu hình dịch vụ phục vụ kiểm tra.

---

## 11. Tệp mã nguồn chính của bài

Danh sách các tệp cốt lõi trong thư mục `labs/soc-sqli-waf/`:

- `docs/read_first.txt`: Tài liệu hướng dẫn sinh viên (bối cảnh, thông tin đăng nhập, 3 cấp gợi ý điều tra, hướng dẫn bật ModSecurity và tiêu chí nộp bài).
- `config/about.txt`: Mô tả tóm tắt mục tiêu và kịch bản của bài lab.
- `config/start.config`: Định nghĩa cấu trúc mạng `SOC_NET` (`172.20.0.0/24`), 4 container (`target`, `attacker`, `siem`, `defender`), chế độ hiển thị terminal và `GRADE_CONTAINER target`.
- `config/parameter.config`: Cấu hình cá nhân hóa tham số `SECRETVAL` (`100000`–`999999`) vào `target/.local/bin/fixlocal.sh`.
- `instr_config/goals.config`: Định nghĩa 9 tiêu chí chấm điểm (`q1`–`q5`, `waf_enabled`, `waf_blocks_sqli`, `service_available`, `incident_resolved`).
- `instr_config/results.config`: Các quy tắc regex trích xuất dữ liệu từ `target:prestop.stdout` và 3 gợi ý `checkwork` (`cw_on`, `cw_block`, `cw_overblock`).
- `attacker/attack.py`: Kịch bản Python gửi lặp lại mỗi 15 giây các yêu cầu HTTP hợp lệ và các yêu cầu thăm dò/khai thác SQLi tới `target`.
- `attacker/_bin/fixlocal.sh`: Khởi chạy ngầm `attack.py` bằng `setsid` khi container `attacker` bắt đầu.
- `target/_bin/fixlocal.sh`: Dựng ứng dụng web PHP (`index.php`, `product.php`, `login.php`), tạo CSDL SQLite `shop.db` chứa `FLAG-SECRETVAL`, đặt ModSecurity ở trạng thái `Off`, cấu hình Wazuh Agent đọc `access.log` và tạo tài khoản `analyst` kèm phiếu `/home/analyst/dieu-tra.txt`.
- `target/_bin/prestop`: Script thu thập bằng chứng chấm điểm (trạng thái `SecRuleEngine`, danh sách `SecRule`, self-test `SQLI_TEST`/`NORMAL_TEST`, trích đoạn `access.log` và phiếu `dieu-tra.txt`).
- `target/_bin/treataslocal`: Khai báo các dịch vụ cục bộ (`apache2`, `modsecurity`) cho Labtainers.
- `siem/_bin/fixlocal.sh` & `siem/wazuh-setup.sh`: Cơ chế kiểm tra và cài đặt dự phòng Wazuh offline nếu chưa có `/var/ossec`.
- `siem/_bin/prestop`: Thu thập log cảnh báo Wazuh liên quan đến SQLi/web và danh sách agent kết nối.
- `defender/_bin/student_startup.sh`: Tự động chờ X11 và mở Firefox trỏ tới Wazuh Dashboard (`https://172.20.0.20`).
- `dockerfiles/Dockerfile.soc-sqli-waf.{target,attacker,siem,defender}.student`: Các Dockerfile dựng 4 container của bài lab (cài đặt Apache/PHP/SQLite/ModSecurity/Wazuh Agent trên `target`, Python3 trên `attacker`, tùy biến `soc-wazuh:latest` trên `siem`, Firefox + OpenSSH Client trên `defender`).
