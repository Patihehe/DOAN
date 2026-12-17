# Bài mở rộng 1: `soc-ddos` — Phòng thủ TCP SYN Flood & Rate Limiting với Wazuh SIEM

## 1. Thông tin chung

| Thuộc tính | Nội dung |
| :--- | :--- |
| **Chặng** | Bài mở rộng 1 (Mở rộng sau nhóm phòng thủ mạng/ứng dụng; mã nội bộ `KB2` / `SOC Lab 2`) |
| **Thời lượng ước tính** | 30 – 45 phút |
| **Độ khó** | Cơ bản – Trung bình |
| **Số container** | 4 (`target`, `attacker`, `siem`, `defender`) trên mạng `SOC_NET` (`172.20.0.0/24`) |
| **Kỹ năng chính** | Giám sát cảnh báo trên Wazuh SIEM, điều tra kết nối TCP bán mở (half-open), cấu hình tường lửa `iptables` Rate Limiting (`-m limit` / `-m hashlimit`), gia cố kernel Linux với TCP Syncookies (`sysctl`), kiểm chứng tính sẵn sàng dịch vụ Web |
| **MITRE ATT&CK** | `T1498` (Network Denial of Service) — `T1498.001` (Direct Network Flood), `T1499` (Endpoint Denial of Service) |

---

## 2. Mục tiêu học tập

Sau khi hoàn thành bài lab `soc-ddos`, người học có khả năng:

1. **Phát hiện bất thường lưu lượng tầng vận chuyển (Layer 4) trên SIEM:** Sử dụng giao diện Wazuh Dashboard (mục Threat Hunting / Security Events) để nhận diện nguồn phát sinh lưu lượng TCP SYN bất thường nhắm vào máy chủ Web.
2. **Phân biệt hành vi tấn công tầng mạng với tầng ứng dụng:** Hiểu cơ chế cạn kiệt hàng đợi kết nối bán mở (SYN backlog) trong bắt tay 3 bước TCP (TCP 3-way handshake) và lý do lưu lượng SYN Flood thường không hiển thị như các yêu cầu HTTP hoàn chỉnh trong access log thông thường.
3. **Triển khai biện pháp giảm thiểu (Mitigation) đa lớp trên Linux:**
   - Cấu hình giới hạn tốc độ (Rate Limiting) cho gói tin khởi tạo kết nối TCP SYN bằng `iptables` (`-m limit` hoặc `-m hashlimit`) kết hợp luật loại bỏ lưu lượng vượt ngưỡng.
   - Kích hoạt cơ chế bảo vệ nhân Linux `net.ipv4.tcp_syncookies=1` qua `sysctl` nhằm ngăn tràn hàng đợi SYN backlog.
   - Nắm rõ phạm vi hiệu quả và hạn chế của việc chặn tĩnh theo địa chỉ IP nguồn so với Rate Limiting và Syncookies.
4. **Đảm bảo tính sẵn sàng dịch vụ (Availability):** Kiểm chứng dịch vụ Web (HTTP/80) vẫn hoạt động ổn định, không tự khóa kết nối hợp lệ hoặc giao diện loopback (`localhost`) khi áp dụng chính sách tường lửa.

---

## 3. Bối cảnh & câu chuyện tại Công ty X

Tại **Công ty X** (hạ tầng mạng nội bộ giả lập `172.20.0.0/24`), hệ thống Web cổng thông tin nội bộ được triển khai trên máy chủ `target` (`172.20.0.10`, cổng `80/TCP`) và được giám sát tập trung bởi máy chủ **Wazuh SIEM** (`172.20.0.20`).

Trong ca trực SOC, bộ phận vận hành nhận thấy máy chủ Web phản hồi chậm bất thường và có dấu hiệu cạn kiệt socket. Hệ thống phát hiện lưu lượng gói tin TCP SYN tăng vọt liên tục xuất phát từ một nút mạng lạ (`172.20.0.5`) nhắm thẳng vào cổng `80/TCP` của máy chủ `target`. Đây là dấu hiệu điển hình của tấn công từ chối dịch vụ kiểu **TCP SYN Flood**, nhằm làm đầy hàng đợi kết nối bán mở và ngăn người dùng hợp lệ truy cập dịch vụ Web.

Người học vào vai **SOC Analyst** ngồi tại trạm `defender` (`172.20.0.30`), có nhiệm vụ:
- Xác minh sự cố và địa chỉ IP nguồn tấn công trên Wazuh Dashboard.
- Truy cập từ xa qua SSH sang máy chủ `target` bằng tài khoản ứng cứu sự cố (`analyst`).
- Triển khai biện pháp giảm thiểu phù hợp (Rate Limiting và/hoặc TCP Syncookies) để cắt đứt tác động của luồng SYN Flood trong khi vẫn duy trì dịch vụ Web hoạt động bình thường.

---

## 4. Kiến trúc hệ thống

Toàn bộ 4 container nằm trong mạng ảo `SOC_NET` (`172.20.0.0/24`, Gateway `172.20.0.101`). Container chấm điểm chính (`GRADE_CONTAINER`) là `target`.

| Tên container | Địa chỉ IP | Vai trò | Hiển thị / Ẩn | Dịch vụ & thành phần chính |
| :--- | :--- | :--- | :--- | :--- |
| `target` | `172.20.0.10` | Máy chủ Web nạn nhân (`GRADE_CONTAINER`) | Hiển thị (`TERMINALS 1`) | Nginx HTTP/80 (dự phòng `python3 -m http.server 80`), `wazuh-agent` (trỏ về `172.20.0.20`), `sshd`, tài khoản ứng cứu `analyst` (nhóm `sudo`) |
| `attacker` | `172.20.0.5` | Nguồn phát sinh tấn công tự động | Ẩn (`TERMINALS 0`) | Tác vụ tự động sinh lưu lượng TCP SYN Flood nhắm vào `172.20.0.10:80` |
| `siem` | `172.20.0.20` | Máy chủ Wazuh All-in-One SIEM | Hiển thị (`TERMINALS 1`) | `wazuh-manager`, `wazuh-indexer`, `wazuh-dashboard` (HTTPS `443`), lưu thông tin đăng nhập tại `/root/wazuh-admin-credentials.txt` |
| `defender` | `172.20.0.30` | Trạm làm việc SOC Analyst | Hiển thị (`TERMINALS 1`, `X11 YES`) | Trình duyệt Firefox GUI (tự động mở `https://172.20.0.20`), `openssh-client` để SSH sang `target` |

```mermaid
flowchart LR
    attacker["attacker (172.20.0.5) - An"] -->|"Luu luong TCP SYN Flood (port 80)"| target["target (172.20.0.10) - Web HTTP/80 + Wazuh Agent"]
    target -->|"Gui log va canh bao (Wazuh Agent)"| siem["siem (172.20.0.20) - Wazuh All-in-One"]
    defender["defender (172.20.0.30) - Tram Analyst"] -->|"Giam sat Dashboard HTTPS (443)"| siem
    defender -->|"SSH analyst@target + Ung pho iptables/sysctl"| target
```

---

## 5. Cơ chế tự động & luồng sự kiện

### 5.1. Khởi tạo, seed dữ liệu & cá nhân hóa
- **Hạt giống chính (Master Seed):** `LAB_MASTER_SEED soc-ddos_student_master_seed` trong `config/start.config` kết hợp với định danh người học trong Labtainers để tạo bản thể bài lab riêng.
- **Cá nhân hóa tham số (`config/parameter.config`):** Biến `BURST_VAL` được sinh ngẫu nhiên trong khoảng nguyên `[10, 30]` và tự động thay thế vào hướng dẫn bài làm `docs/read_first.txt` (cũng như khai báo đường dẫn đích `target:.local/bin/fixlocal.sh`), giúp mỗi sinh viên nhận một giá trị ngưỡng burst gợi ý khác nhau cho cấu hình Rate Limiting.
- **Khởi tạo dịch vụ tự động:**
  - `siem`: Khởi chạy bộ dịch vụ Wazuh All-in-One từ image dựng sẵn `localhost:5000/soc-wazuh:latest` (có kịch bản `siem/_bin/fixlocal.sh` và `siem/wazuh-setup.sh` dự phòng cài đặt offline nếu thư mục `/var/ossec` chưa tồn tại, đồng thời trích xuất mật khẩu `admin` ra `/root/wazuh-admin-credentials.txt`).
  - `target`: `target/_bin/fixlocal.sh` tạo tài khoản `analyst` (mật khẩu `analyst`, thuộc nhóm `sudo`), khởi động dịch vụ Web Nginx trên cổng `80` (nếu Nginx không chạy sẽ tự động bật dự phòng `python3 -m http.server 80`), đồng thời `wazuh-agent` kết nối về Manager `172.20.0.20`.
  - `defender`: `defender/_bin/student_startup.sh` tự động mở Firefox truy cập thẳng vào Wazuh Dashboard tại `https://172.20.0.20`.
  - `attacker`: Chạy ẩn hoàn toàn (`TERMINALS 0`), tự động phát luồng TCP SYN Flood hướng tới `target:80`.

### 5.2. Nhiễu nền
Bài lab tập trung trực diện vào kịch bản phát hiện và ứng phó SYN Flood nên không triển khai kịch bản tạo nhiễu nền đa tác nhân phức tạp. Lưu lượng nền trên mạng chủ yếu bao gồm kết nối quản trị của Wazuh Agent (`target` -> `siem`), phiên SSH của học viên (`defender` -> `target`) và các yêu cầu kiểm tra dịch vụ Web cục bộ (`localhost:80`).

### 5.3. Luồng kịch bản theo trình tự thời gian

```mermaid
sequenceDiagram
    participant Attacker as attacker (172.20.0.5)
    participant Target as target (172.20.0.10)
    participant SIEM as siem (172.20.0.20)
    participant Analyst as defender (172.20.0.30)

    Note over Target,SIEM: Khoi tao Lab: Web (80), Wazuh Agent, Wazuh All-in-One, Firefox GUI
    loop Tan cong tu dong lien tuc
        Attacker->>Target: Gui luong lon goi tin TCP SYN toi cong 80
        Target->>SIEM: Wazuh Agent day su kien log ve Manager
    end
    Analyst->>SIEM: Truy cap Wazuh Dashboard (https://172.20.0.20)
    SIEM-->>Analyst: Hien thi canh bao bat thuong tu IP 172.20.0.5
    Analyst->>Target: SSH analyst@target va dieu tra trang thai ket noi/dich vu
    Analyst->>Target: Ap dung iptables Rate Limiting va/hoac sysctl tcp_syncookies=1
    Analyst->>Target: Kiem chung dich vu Web (curl -I http://localhost:80)
    Note over Target,SIEM: Khi chay checkwork/stoplab: prestop chup trang thai target va alerts tren siem
```

---

## 6. Nguồn log & dấu vết (IOC) mà người học quan sát được

### 6.1. Dấu vết xâm nhập / bất thường (IOC)
- **Địa chỉ IP nguồn tấn công:** `172.20.0.5` (`attacker`).
- **Đích bị tấn công:** `172.20.0.10`, cổng `80/TCP` (dịch vụ HTTP).
- **Dấu hiệu hành vi mạng:** Số lượng kết nối ở trạng thái bán mở (`SYN-RECV`) trên cổng `80` tăng đột biến; hàng đợi SYN backlog chịu áp lực lớn; thời gian phản hồi HTTP suy giảm hoặc gián đoạn nếu không có biện pháp kiểm soát.

### 6.2. Đường dẫn log & nguồn quan sát chính

| Máy chủ | Đường dẫn / Lệnh kiểm tra | Nội dung quan sát được |
| :--- | :--- | :--- |
| `siem` | `/var/ossec/logs/alerts/alerts.log` và `alerts.json` | Bản ghi cảnh báo hợp nhất của Wazuh; `siem/_bin/prestop` lọc trực tiếp các sự kiện có chứa `172.20.0.5`. |
| `siem` | `https://172.20.0.20` (Wazuh Dashboard -> Threat Hunting) | Biểu đồ tăng đột biến sự kiện từ `172.20.0.5` nhắm vào agent `target`. |
| `siem` | `/var/ossec/bin/agent_control -l` | Xác nhận trạng thái kết nối `Active` của agent trên `target`. |
| `target` | `/var/log/syslog`, `/var/log/kern.log` | Thông điệp từ nhân Linux liên quan đến áp lực SYN queue / tường lửa (nếu có ghi log kernel). |
| `target` | `/var/log/nginx/access.log`, `/var/log/nginx/error.log` | Nhật ký tầng ứng dụng HTTP (hữu ích để đối chiếu sự khác biệt giữa lưu lượng HTTP hợp lệ và SYN Flood tầng TCP). |
| `target` | `ss -tan state syn-recv`, `sudo iptables -S`, `sysctl net.ipv4.tcp_syncookies` | Trạng thái socket bán mở theo thời gian thực, danh sách luật tường lửa hiện hành và cấu hình bảo vệ nhân TCP. |

### 6.3. Trường Wazuh & nhóm Rule ID liên quan
- **Các trường Wazuh cần chú ý khi lọc trên Dashboard:**
  - `agent.name` / `agent.ip`: `target` (`172.20.0.10`)
  - `data.srcip`: `172.20.0.5`
  - `data.dstport`: `80`
  - `rule.id`, `rule.level`, `rule.description`, `full_log`
- **Nhóm Rule ID Wazuh liên quan (theo bộ luật chuẩn Wazuh/OSSEC):**
  - Nhóm **Syslog / Kernel** (ví dụ `1002` cho các thông điệp cảnh báo/lỗi hệ thống có từ khóa bất thường như flooding/dropped).
  - Nhóm **Firewall / Netfilter** (`4100` – `4199`) khi hệ thống ghi nhận các sự kiện tường lửa/chặn kết nối.
  - Nhóm **Web / Nginx** (`31100` – `31199`) nếu có các kết nối lỗi hoặc bất thường chạm tới tầng máy chủ Web.

---

## 7. Nhiệm vụ của người học theo từng pha/phần

Bài lab này chấm điểm hoàn toàn theo **trạng thái vận hành thực tế của hệ thống** (không yêu cầu người học tự tạo hay nộp file báo cáo văn bản riêng). Quy trình thực hiện gồm 3 pha:

### Pha 1: Giám sát & Xác định sự cố trên Wazuh SIEM
1. Từ trạm `defender`, sử dụng cửa sổ Firefox đã mở sẵn tại `https://172.20.0.20` (bỏ qua cảnh báo chứng chỉ tự ký của môi trường lab).
2. Đăng nhập bằng tài khoản `admin` (lấy mật khẩu từ tệp `/root/wazuh-admin-credentials.txt` trên container `siem`).
3. Vào mục **Threat Hunting** / **Security Events**, kiểm tra các cảnh báo gắn với máy `target` (`172.20.0.10`) để xác nhận địa chỉ nguồn tấn công `172.20.0.5` và cổng mục tiêu `80/TCP`.

### Pha 2: Điều tra & Ứng phó trên máy chủ `target`
1. Từ terminal của `defender`, kết nối SSH sang `target`:
   - Lệnh: `ssh analyst@target` (mật khẩu: `analyst`, có quyền `sudo`).
2. Kiểm tra nhanh tình trạng kết nối TCP bán mở và trạng thái dịch vụ Web trên cổng `80`.
3. Triển khai biện pháp giảm thiểu (khuyến nghị kết hợp cả hai phương án dưới đây để đạt hiệu quả phòng thủ theo chiều sâu):
   - **Phương án A — Cấu hình Rate Limiting bằng `iptables` (Khuyến nghị):** Cho phép gói tin TCP SYN tới cổng `80` trong ngưỡng giới hạn tốc độ và burst theo giá trị `BURST_VAL` được cấp trong `docs/read_first.txt` (`-m limit --limit 5/s --limit-burst <BURST_VAL> -j ACCEPT` hoặc sử dụng `-m hashlimit`), sau đó đặt luật loại bỏ (`-j DROP`) đối với các gói SYN tới cổng `80` vượt quá ngưỡng.
   - **Phương án B — Kích hoạt TCP Syncookies ở nhân Linux:** Chạy `sudo sysctl -w net.ipv4.tcp_syncookies=1` để bảo vệ hàng đợi SYN backlog khi bị ngập kết nối bán mở.
   - *(Bổ sung tùy chọn)* Chặn trực tiếp nguồn tấn công `172.20.0.5` bằng luật `DROP` hoặc `REJECT` trên `iptables`.

### Pha 3: Kiểm chứng dịch vụ & Nộp bài
1. Kiểm tra lại khả năng phản hồi của dịch vụ Web trên `target`:
   - Lệnh: `curl -I http://localhost:80` (kỳ vọng trả về mã trạng thái HTTP `200 OK` nhanh chóng).
2. Kiểm tra lại bộ luật tường lửa (`sudo iptables -S`) và tham số nhân (`sysctl net.ipv4.tcp_syncookies`).
3. Chạy `checkwork` trên máy host Labtainers để tự đánh giá tiến độ (xem gợi ý nếu còn tiêu chí chưa đạt), sau đó chạy `stoplab` để hoàn tất và nộp bài.

### Tệp nộp bài & định dạng
- **Không yêu cầu tạo file báo cáo thủ công.**
- Khi chạy `checkwork` hoặc `stoplab`, Labtainers tự động đóng gói dữ liệu chấm điểm (gồm `prestop.stdout` của `target` và `siem` cùng lịch sử thực thi lệnh cục bộ `iptables`, `sysctl`) vào gói nộp bài chuẩn của Labtainers.

---

## 8. Cơ chế chấm điểm tự động

### 8.1. Bảng các mục tiêu chấm điểm (`instr_config/goals.config`)

| Tên Goal | Kiểu | Điều kiện đạt (`goals.config`) | Nơi kiểm tra & biểu thức (`results.config`) | Ý nghĩa đánh giá |
| :--- | :--- | :--- | :--- | :--- |
| `mitigation_applied` | `boolean` | `_rate_limit or _syncookies or _blocked` | `target:prestop.stdout` khớp ít nhất một trong các mẫu:<br>- `_rate_limit`: `-m (limit|hashlimit)`<br>- `_syncookies`: `net\.ipv4\.tcp_syncookies = 1`<br>- `_blocked`: `172\.20\.0\.5.*(DROP|REJECT)` | Xác nhận người học đã triển khai thành công ít nhất một biện pháp ngăn chặn SYN Flood trên `target`. |
| `service_available` | `boolean` | `_web_alive` | `target:prestop.stdout` khớp `WEB_SERVICE_ALIVE_OK` | Xác nhận dịch vụ Web cổng `80` trên `target` vẫn sống và phản hồi bình thường trong vòng 2 giây. |
| `siem_detected` | `boolean` | `_siem_detected` | `siem:prestop.stdout` khớp `172\.20\.0\.5` | Xác nhận Wazuh SIEM đã ghi nhận cảnh báo liên quan đến IP tấn công `172.20.0.5`. |
| **`incident_resolved`** *(Mục tiêu tổng)* | `boolean` | `mitigation_applied and service_available and _marker` | Kết hợp `mitigation_applied`, `service_available`, và `_marker` (`target:prestop.stdout` khớp `PRESTOP_MARKER`) | **Tiêu chí đạt bài:** Đã giảm thiểu SYN Flood thành công, dịch vụ Web vẫn hoạt động tốt, và tiến trình thu thập `prestop` chạy hợp lệ. |

### 8.2. Cơ chế hoạt động của `prestop`, `results.config` và `checkwork`
1. **Thu thập trạng thái trên `target` (`target/_bin/prestop`):**
   - Khi người học chạy `checkwork` hoặc `stoplab`, Labtainers kích hoạt script `prestop` trên `target` và ghi toàn bộ đầu ra chuẩn vào `target:prestop.stdout`.
   - Script lần lượt in dấu hiệu xác thực `PRESTOP_MARKER`, xuất toàn bộ luật tường lửa hiện hành (`sudo -n iptables -S`), kiểm tra tham số nhân (`sudo -n sysctl net.ipv4.tcp_syncookies`), và gửi yêu cầu HTTP cục bộ (`curl -s -m 2 http://localhost:80`) để in `WEB_SERVICE_ALIVE_OK` hoặc `WEB_SERVICE_DOWN`.
   - Quyền thực thi không mật khẩu (`sudo -n`) cho `iptables`, `sysctl`, `curl`, `cat` đã được cấu hình sẵn trong `/etc/sudoers.d/labtainer-ddos` lúc build image `target`.
2. **Thu thập bằng chứng SIEM (`siem/_bin/prestop`):**
   - Trên container `siem`, script `prestop` trích xuất 50 dòng cảnh báo gần nhất có chứa `172.20.0.5` từ `/var/ossec/logs/alerts/alerts.log` và liệt kê danh sách agent bằng `/var/ossec/bin/agent_control -l`.
3. **Phản hồi tức thời khi chạy `checkwork` (`results.config`):**
   - `cw_mitigation` (`#CHECK_TRUE`): Nếu chưa khớp bất kỳ mẫu phòng thủ nào, hệ thống nhắc người học cấu hình Rate Limiting (`iptables -m limit`) hoặc bật TCP Syncookies (`sysctl -w net.ipv4.tcp_syncookies=1`).
   - `cw_web_alive` (`#CHECK_TRUE`): Nếu không thấy `WEB_SERVICE_ALIVE_OK`, hệ thống cảnh báo dịch vụ Web trên `target` đang không phản hồi (có thể bị treo hoặc bị `iptables` chặn nhầm cả `localhost`).

---

## 9. Bẫy thường gặp & điểm nhấn sư phạm

### 9.1. Các bẫy thường gặp
1. **Sai thứ tự luật `iptables` (Rule Ordering):**
   - `iptables` duyệt luật tuần tự từ trên xuống dưới theo nguyên tắc khớp đầu tiên (first-match). Nếu người học thêm luật `DROP` cho `--syn --dport 80` *trước* luật `ACCEPT` có `-m limit`, mọi kết nối mới (kể cả kết nối kiểm tra từ `localhost`) sẽ bị chặn sạch, dẫn đến `WEB_SERVICE_DOWN` và không đạt `service_available`.
2. **Chặn nhầm giao diện loopback (`lo`) hoặc đặt ngưỡng quá chặt:**
   - Khi thiết lập chính sách tường lửa mặc định `DROP` hoặc chặn rộng trên cổng `80` mà quên cho phép giao diện `lo` (`-i lo -j ACCEPT`), lệnh `curl -s -m 2 http://localhost:80` trong `prestop` sẽ thất bại.
3. **Tìm dấu vết SYN Flood nhầm chỗ (chỉ xem Web `access.log`):**
   - Người mới học SOC thường chỉ kiểm tra `/var/log/nginx/access.log` rồi kết luận không thấy tấn công. Do SYN Flood dừng ở gói tin SYN (chưa hoàn tất bắt tay 3 bước TCP), Nginx ở tầng ứng dụng (Layer 7) thường không ghi nhận các kết nối bán mở này.
4. **Chưa chờ Wazuh khởi động hoàn tất:**
   - Ngay sau khi khởi động lab, `wazuh-indexer` và `wazuh-manager` có thể cần 1 – 3 phút để sẵn sàng (Dockerfile đặt `TimeoutStartSec=300`). Truy cập Dashboard quá sớm có thể gặp lỗi tạm thời chưa kết nối được Indexer.
5. **Quên dùng `sudo` khi thực thi `iptables` hoặc `sysctl`:**
   - Tài khoản `analyst` thuộc nhóm `sudo` nhưng vẫn cần tiền tố `sudo` để thay đổi cấu hình tường lửa và tham số kernel.

### 9.2. Điểm nhấn sư phạm
- **So sánh tư duy phòng thủ DoS vs. DDoS:** Dù mục tiêu `mitigation_applied` chấp nhận cả chặn IP tĩnh (`172.20.0.5`), giảng viên nên nhấn mạnh rằng chặn một IP chỉ hiệu quả với tấn công đơn nguồn (DoS). Trong thực tế DDoS nhiều nguồn hoặc giả mạo địa chỉ nguồn (IP spoofing), **Rate Limiting** (đặc biệt `-m hashlimit` theo từng IP nguồn) kết hợp **TCP Syncookies** (`net.ipv4.tcp_syncookies=1`) mới là giải pháp phòng thủ bền vững.
- **Cân bằng giữa Bảo mật và Sẵn sàng (Security vs. Availability):** Mục tiêu tổng `incident_resolved` buộc phải thỏa mãn đồng thời cả `mitigation_applied` và `service_available`, giúp học viên hình thành thói quen kiểm chứng lại dịch vụ sau mọi thay đổi tường lửa trên hệ thống production.

---

## 10. Cơ chế chống gian lận & cá nhân hóa

1. **Hạt giống cá nhân hóa theo sinh viên:** `config/start.config` khai báo `LAB_MASTER_SEED soc-ddos_student_master_seed`. Kết hợp với email sinh viên, Labtainers sinh giá trị `BURST_VAL` ngẫu nhiên trong khoảng `[10, 30]` (định nghĩa tại `config/parameter.config`) và điền vào `docs/read_first.txt`.
2. **Ẩn nguồn tấn công (`TERMINALS 0`):** Container `attacker` không mở terminal tương tác cho người học, ngăn hành vi gian lận bằng cách truy cập máy tấn công để tắt dịch vụ phát lưu lượng thay vì cấu hình phòng thủ trên `target`.
3. **Xác thực trạng thái thực thi qua `prestop` & `PRESTOP_MARKER`:**
   - Điểm số được chấm dựa trên đầu ra trực tiếp từ nhân hệ điều hành (`iptables -S`, `sysctl`), phép thử HTTP sống (`curl -s -m 2 http://localhost:80`) và dấu hiệu `PRESTOP_MARKER` tại thời điểm nộp bài, hạn chế việc chỉnh sửa file kết quả tĩnh.
4. **Ghi vết lệnh cục bộ (`target/_bin/treataslocal`):**
   - Tệp `treataslocal` đăng ký `iptables` và `sysctl` để Labtainers ghi lại bằng chứng thực thi kèm dấu thời gian (timestamp) trong gói nộp bài, giúp giảng viên đối chiếu quá trình thao tác thực tế của sinh viên.
5. **Lưu ý kỹ thuật cho giảng viên:** Hiện tại `results.config` kiểm tra sự hiện diện của biểu thức `-m (limit|hashlimit)` chứ chưa ràng buộc chính xác con số `BURST_VAL` đã sinh theo từng sinh viên. Nếu muốn tăng mức độ chống sao chép cấu hình giữa các sinh viên, có thể mở rộng `results.config` để đối chiếu trực tiếp `--limit-burst BURST_VAL` cùng tham số trong `parameter.config`.

---

## 11. Tệp mã nguồn chính của bài

Các đường dẫn dưới đây tính tương đối từ thư mục bài lab `labs/soc-ddos/`:

- `config/start.config`: Cấu hình mạng `SOC_NET` (`172.20.0.0/24`), 4 container (`target`, `attacker`, `siem`, `defender`), ánh xạ host, `GRADE_CONTAINER`, và `LAB_MASTER_SEED`.
- `config/parameter.config`: Cấu hình cá nhân hóa biến `BURST_VAL` (ngẫu nhiên trong `[10, 30]`) thay thế vào `docs/read_first.txt` và mục tiêu `target:.local/bin/fixlocal.sh`.
- `config/about.txt`: Mô tả tóm tắt mục tiêu bài lab hiển thị trong danh sách Labtainers.
- `docs/read_first.txt`: Tài liệu hướng dẫn nhanh cho học viên (thông tin Dashboard SIEM, tài khoản SSH `analyst`, gợi ý cấu hình Rate Limiting với `BURST_VAL` và TCP Syncookies, lệnh kiểm chứng).
- `instr_config/goals.config`: Định nghĩa các tiêu chí chấm điểm boolean (`mitigation_applied`, `service_available`, `siem_detected`, `incident_resolved`).
- `instr_config/results.config`: Quy tắc regex trích xuất kết quả từ `target:prestop.stdout` và `siem:prestop.stdout`, kèm thông báo gợi ý `checkwork` (`cw_mitigation`, `cw_web_alive`).
- `target/_bin/fixlocal.sh`: Kịch bản khởi tạo lần đầu trên `target` (tạo user `analyst`, bật Nginx cổng 80 hoặc dự phòng Python HTTP Server).
- `target/_bin/prestop`: Kịch bản chụp trạng thái `target` lúc `checkwork`/`stoplab` (`PRESTOP_MARKER`, `iptables -S`, `sysctl net.ipv4.tcp_syncookies`, kiểm tra sống HTTP `localhost:80`).
- `target/_bin/treataslocal`: Khai báo các lệnh cục bộ (`iptables`, `sysctl`) cần Labtainers ghi nhận khi học viên thao tác.
- `siem/_bin/fixlocal.sh` và `siem/wazuh-setup.sh`: Kịch bản khởi động/cài đặt dự phòng Wazuh All-in-One offline và xuất thông tin đăng nhập `/root/wazuh-admin-credentials.txt`.
- `siem/_bin/prestop`: Kịch bản thu thập bằng chứng cảnh báo chứa `172.20.0.5` trong `/var/ossec/logs/alerts/alerts.log` và danh sách agent Wazuh.
- `defender/_bin/student_startup.sh`: Kịch bản tự động mở Firefox tới Wazuh Dashboard (`https://172.20.0.20`) khi khởi chạy terminal `defender`.
- `dockerfiles/Dockerfile.soc-ddos.{target,siem,defender,attacker}.student`: Các tệp đóng gói image cho 4 container (cấu hình Nginx, `wazuh-agent`, sudoers cho `prestop`, `soc-wazuh`, Firefox + `openssh-client`, và thành phần mô phỏng tấn công ẩn trong `attacker/`).
