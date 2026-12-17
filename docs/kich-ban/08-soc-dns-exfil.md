# Bài 8 — Chặng 2: `soc-dns-exfil` — Phòng thủ DNS Tunneling & Rò rỉ dữ liệu qua DNS

## 1. Thông tin chung

| Thuộc tính | Chi tiết |
| :--- | :--- |
| **Mã bài lab** | `soc-dns-exfil` (tên nội bộ cũ: SOC Lab 5) |
| **Chặng** | Chặng 2 — Giám sát SIEM, Điều tra & Ứng phó sự cố (Incident Response) |
| **Thời lượng ước tính** | 45 – 60 phút |
| **Độ khó** | Trung bình (Intermediate) |
| **Số container** | 4 container (`target`, `attacker`, `siem`, `defender`) trên mạng `172.20.0.0/24` |
| **Kỹ năng chính** | Threat Hunting trên Wazuh SIEM; phân tích log DNS bất thường & giải mã Base64; truy tìm tiến trình ẩn và cơ chế persistence (`cron`); cô lập kênh C2 bằng `iptables`; siết quyền tệp dữ liệu nhạy cảm (`chmod`/`chown`); viết luật phát hiện Wazuh (Detection Engineering) |
| **MITRE ATT&CK** | `T1048.003` (Exfiltration Over Unencrypted Non-C2 Protocol), `T1071.004` (Application Layer Protocol: DNS), `T1132.001` (Data Encoding: Standard Encoding), `T1053.003` (Scheduled Task/Job: Cron), `T1005` (Data from Local System) |

---

## 2. Mục tiêu học tập

Sau khi hoàn thành bài lab, người học có khả năng:

1. **Nhận diện dấu hiệu DNS Tunneling / Data Exfiltration trên SIEM**: Phát hiện lưu lượng truy vấn DNS bất thường (tần suất cao, nhãn subdomain dài chứa chuỗi mã hóa Base64 gửi tới một máy chủ DNS lạ) thông qua Wazuh Dashboard và tệp log giám sát trên máy chủ.
2. **Điều tra & trích xuất IOC**: Xác định chính xác địa chỉ IP máy chủ DNS C2 giả mạo, tên miền rò rỉ dữ liệu cá nhân hóa, đường dẫn mã độc ẩn, tác vụ duy trì bền bỉ (`cron`) và giải mã dữ liệu bị đánh cắp.
3. **Ứng phó & cô lập sự cố (Containment & Eradication)**:
   - Chặn lưu lượng DNS đi ra máy chủ C2 bằng `iptables` mà không làm gián đoạn kết nối giám sát tới SIEM.
   - Gỡ bỏ hoàn toàn cơ chế tự hồi sinh (`cron`) trước hoặc đồng thời với việc tiêu diệt tiến trình và xóa tệp mã độc ẩn.
4. **Khắc phục lỗ hổng phân quyền (Recovery & Hardening)**: Thu hồi quyền đọc công khai (`world-readable`) trên tệp chứa bí mật của doanh nghiệp để ngăn tái diễn việc đọc trộm dữ liệu.
5. **Xây dựng luật phát hiện (Detection Engineering — mở rộng)**: Viết luật Wazuh tùy chỉnh cho nhật ký truy vấn DNS nhằm phát hiện chính xác hành vi rò rỉ dữ liệu qua DNS mà không gây báo động giả (False Positive) với các tên miền hợp lệ.

---

## 3. Bối cảnh & câu chuyện tại Công ty X

Tại hạ tầng mạng nội bộ `172.20.0.0/24` của **Công ty X**, tường lửa biên đã được cấu hình chặt chẽ để ngăn các máy chủ nội bộ tự ý mở kết nối HTTP/HTTPS hoặc SSH ra ngoài Internet. Tuy nhiên, giao thức phân giải tên miền **DNS (cổng 53 UDP/TCP)** vẫn được phép lưu thông nhằm phục vụ hoạt động bình thường của hệ thống.

Trên máy chủ nội bộ `target` (`172.20.0.10`), một kho dữ liệu nhạy cảm lưu tại `/opt/company/secret_vault.txt` (chứa mã bí mật nội bộ, dữ liệu thẻ khách hàng và khóa API dịch vụ) vô tình bị đặt quyền đọc công khai (`644`). Một đoạn mã độc chạy ngầm đã xâm nhập vào máy chủ này, định kỳ đọc nội dung kho dữ liệu mật và một phần tệp `/etc/passwd`, mã hóa từng dòng sang Base64 rồi nhúng vào tên miền phụ (subdomain) để gửi lén ra máy chủ DNS giả mạo của kẻ tấn công tại `172.20.0.5`.

Với vai trò **Chuyên viên phân tích SOC (SOC Analyst)** làm việc trên máy trạm `defender` (`172.20.0.30`), người học cần phối hợp giữa **Wazuh SIEM** (`172.20.0.20`) và thao tác điều tra trực tiếp qua SSH sang `target` để:
- Truy vết kênh rò rỉ dữ liệu DNS.
- Cắt đứt liên lạc tới DNS C2.
- Tiêu diệt triệt để mã độc cùng cơ chế tự khởi động lại.
- Khóa chặt quyền truy cập kho dữ liệu mật của Công ty X.

---

## 4. Kiến trúc hệ thống

Mạng giả lập `SOC_NET` sử dụng dải địa chỉ `172.20.0.0/24` (Gateway `172.20.0.101`) với 4 container:

| Container | Địa chỉ IP | Vai trò | Hiển thị / Ẩn | Dịch vụ & thành phần chính |
| :--- | :--- | :--- | :--- | :--- |
| `target` | `172.20.0.10` | Máy chủ nạn nhân (`GRADE_CONTAINER`) | Hiển thị (`TERMINALS 1`) | `sshd`, `cron`, `wazuh-agent` (kết nối `172.20.0.20`), tệp nhạy cảm `/opt/company/secret_vault.txt`, log `/var/log/dns-queries.log`, tiến trình mã độc ẩn |
| `attacker` | `172.20.0.5` | Máy chủ DNS C2 giả mạo (Rogue DNS Receiver) | Ẩn (`TERMINALS 0`) | `dnsmasq` lắng nghe cổng 53, phân giải mọi `*.attacker.com` về `127.0.0.1` và ghi dữ liệu thu thập vào `/var/log/exfiltrated_data.log` |
| `siem` | `172.20.0.20` | Máy chủ Wazuh SIEM All-in-One | Hiển thị (`TERMINALS 1`) | `wazuh-manager`, `wazuh-indexer`, `filebeat`, `wazuh-dashboard` (HTTPS `https://172.20.0.20`), ảnh dựng sẵn `soc-wazuh:latest` |
| `defender` | `172.20.0.30` | Trạm làm việc của SOC Analyst | Hiển thị (`TERMINALS 1`, `X11 YES`) | Trình duyệt Firefox (tự động mở Wazuh Dashboard qua `student_startup.sh`), `openssh-client` để SSH sang `target` |

```mermaid
flowchart LR
    subgraph SOC_NET["Mang noi bo Cong ty X (172.20.0.0/24)"]
        defender["defender (172.20.0.30) - Tram SOC Analyst"]
        siem["siem (172.20.0.20) - Wazuh All-in-One"]
        target["target (172.20.0.10) - May chu nan nhan"]
        attacker["attacker (172.20.0.5) - Rogue DNS C2 (An)"]
    end

    defender -->|"HTTPS 443 (Wazuh Dashboard)"| siem
    defender -->|"SSH 22 (analyst@target)"| target
    target -->|"Wazuh Agent (1514/1515 TCP)"| siem
    target -->|"DNS Query UDP/TCP 53 (Base64 Subdomain)"| attacker
```

---

## 5. Cơ chế tự động & luồng sự kiện

### 5.1. Khởi tạo & gieo dữ liệu (Seeding)

Khi bài lab khởi động, các script khởi tạo tự động thực thi theo từng container:

1. **Trên `attacker` (`attacker/_bin/fixlocal.sh` -> `attacker/attack.sh`)**:
   - Dừng `systemd-resolved` và các tiến trình `dnsmasq` cũ (nếu có).
   - Tạo tệp `/etc/dnsmasq.conf` cấu hình `dnsmasq` lắng nghe trên cổng `53`, bật ghi nhật ký truy vấn (`log-queries`) ra `/var/log/exfiltrated_data.log`, và trả về `127.0.0.1` cho toàn bộ truy vấn thuộc vùng `*.attacker.com`.
   - Khởi chạy `dnsmasq` ở chế độ nền để đóng vai trò máy chủ thu nhận dữ liệu bị rò rỉ.

2. **Trên `target` (`target/_bin/fixlocal.sh`)**:
   - Tạo tài khoản `analyst` (mật khẩu `analyst`, thuộc nhóm `sudo`, kết hợp cấu hình `NOPASSWD: ALL` cho nhóm `sudo` trong `/etc/sudoers.d/labtainer-dnsexfil`) để người học đăng nhập SSH từ `defender`.
   - Tạo thư mục `/opt/company` và tệp `/opt/company/secret_vault.txt` với quyền `644` (ai cũng đọc được), chứa các dòng dữ liệu mật giả lập (cờ bí mật `FLAG_SECRET`, thông tin thẻ khách hàng giả lập và khóa API giả lập).
   - Triển khai tệp mã độc ẩn tại `/usr/local/bin/.dns_exfil.sh` và thiết lập tác vụ định kỳ `/etc/cron.d/dns-sync` chạy mỗi phút dưới quyền người dùng `ubuntu` để kiểm tra và tự khởi động lại tiến trình mã độc nếu bị dừng.
   - Tạo tệp log `/var/log/dns-queries.log` và bổ sung cấu hình `<localfile>` (định dạng `syslog`) vào `/var/ossec/etc/ossec.conf` để `wazuh-agent` thu thập log truy vấn DNS gửi về `siem`.
   - Khởi động lại dịch vụ `cron`, `wazuh-agent` và kích hoạt tiến trình rò rỉ dữ liệu chạy ngầm.

3. **Trên `siem` (`Dockerfile.soc-dns-exfil.siem.student` & `siem/_bin/fixlocal.sh`)**:
   - Sử dụng ảnh dựng sẵn `localhost:5000/soc-wazuh:latest`; `/entrypoint.sh` khôi phục quyền sở hữu cho `wazuh-indexer`/`wazuh-dashboard`, dọn `client.keys` cũ và khởi chạy toàn bộ cụm dịch vụ Wazuh qua `systemd`.

4. **Trên `defender` (`defender/_bin/student_startup.sh`)**:
   - Khi mở phiên terminal người dùng `ubuntu`, tự động khởi chạy Firefox trong subshell nền và mở giao diện Wazuh Dashboard tại `https://172.20.0.20`.

### 5.2. Trình tự sự kiện tấn công & nhiễu nền

- **Chu kỳ rò rỉ dữ liệu**: Tiến trình ẩn trên `target` chạy vòng lặp liên tục:
  1. Đọc lần lượt từng dòng trong `/opt/company/secret_vault.txt` (khi tệp còn quyền đọc).
  2. Đọc tiếp 3 dòng đầu của `/etc/passwd`.
  3. Mã hóa từng dòng bằng Base64 (loại bỏ ký tự đệm `=` và ký tự xuống dòng), ghép vào tên miền con dạng `<base64_chunk>.exfil-<EXID>.attacker.com`.
  4. Ghi một dòng nhật ký định dạng syslog vào `/var/log/dns-queries.log` và gửi truy vấn DNS bản ghi `A` tới máy chủ C2 `172.20.0.5` (giãn cách 1 giây giữa từng dòng và 8 giây giữa các chu kỳ).
- **Cơ chế tự hồi sinh (Persistence)**: Mỗi phút, dịch vụ `cron` thực thi `/etc/cron.d/dns-sync`. Nếu người học chỉ kill tiến trình mà quên xóa tệp cron hoặc xóa tệp script ẩn, mã độc sẽ tự động chạy lại sau tối đa 60 giây.
- **Nhiễu nền (Background Noise)**: Trong phần nhận xét mã nguồn (`target/_bin/fixlocal.sh` và `siem/_bin/prestop`), bài lab có định hướng kiểm tra chống báo động giả trên 5 tên miền lành tính (`update.ubuntu.com`, `api.company-x.vn`, `packages.wazuh.com`, `pool.ntp.org`, `security.debian.org`). Tuy nhiên, **ở bản mã nguồn hiện tại của `target/_bin/fixlocal.sh` chưa triển khai luồng sinh truy vấn DNS lành tính**; log `/var/log/dns-queries.log` hiện chỉ chứa lưu lượng truy vấn rò rỉ tới `exfil-<EXID>.attacker.com`.

### 5.3. Cá nhân hóa theo sinh viên

Thông qua `config/parameter.config`, Labtainers thay thế ngẫu nhiên mã định danh `EXID` thành một số nguyên 4 chữ số trong khoảng `1000` – `9999` trước khi dựng container cho từng sinh viên. Nhờ đó, mỗi sinh viên sẽ gặp một tên miền C2 riêng biệt có dạng `exfil-<EXID>.attacker.com`.

```mermaid
sequenceDiagram
    participant Cron as Cron (/etc/cron.d/dns-sync)
    participant Mal as Tien trinh an (.dns_exfil.sh)
    participant Vault as /opt/company/secret_vault.txt
    participant Log as /var/log/dns-queries.log
    participant Agent as Wazuh Agent (target)
    participant SIEM as Wazuh SIEM (172.20.0.20)
    participant C2 as Rogue DNS C2 (172.20.0.5)
    participant Analyst as SOC Analyst (defender)

    Cron->>Mal: Kiem tra moi phut va tu khoi dong lai neu bi tat
    loop Moi chu ky (cach nhau 8 giay)
        Mal->>Vault: Doc tung dong du lieu mat (quyen 644)
        Mal->>Log: Ghi ban ghi syslog query[A] <b64>.exfil-<EXID>.attacker.com
        Mal->>C2: Gui truy van DNS UDP 53 toi 172.20.0.5
        C2-->>Mal: Tra ve 127.0.0.1 va luu vao /var/log/exfiltrated_data.log
    end
    Agent->>Log: Thu thap log dinh dang syslog
    Agent->>SIEM: Gui su kien ve Wazuh Manager
    Analyst->>SIEM: Quan sat Dashboard / Threat Hunting
    Analyst->>Mal: SSH sang target -> Chan iptables, xoa cron & diet ma doc
    Analyst->>Vault: Siet quyen chmod 600 & chown root:root
```

---

## 6. Nguồn log & dấu vết (IOC) mà người học quan sát được

### 6.1. Nguồn log chính

| Máy chủ | Đường dẫn log / nguồn dữ liệu | Mô tả nội dung |
| :--- | :--- | :--- |
| `target` | `/var/log/dns-queries.log` | Nhật ký truy vấn DNS định dạng syslog do tiến trình trên `target` ghi ra; được `wazuh-agent` theo dõi trực tiếp qua `<localfile>` trong `/var/ossec/etc/ossec.conf`. |
| `siem` | `/var/ossec/logs/alerts/alerts.log` (và Wazuh Dashboard tại `https://172.20.0.20`) | Nơi lưu cảnh báo của Wazuh Manager. Lưu ý: mật khẩu tài khoản `admin` của Dashboard nằm trong `/root/wazuh-admin-credentials.txt` trên máy `siem`. |
| `siem` | `/var/ossec/logs/archives/archives.log` (nếu bật `logall`) | Lưu toàn bộ sự kiện thô gửi từ `wazuh-agent` ngay cả khi chưa có rule nào khớp. |
| `attacker` (ẩn) | `/var/log/exfiltrated_data.log` | Nhật ký của `dnsmasq` phía kẻ tấn công (người học không truy cập được trong lúc làm bài; chỉ dùng để giảng viên đối chiếu). |

### 6.2. Cấu trúc log & dấu vết (IOC)

Mẫu bản ghi trong `/var/log/dns-queries.log` trên `target`:

```text
<Thang> <Ngay> <Gio:Phut:Giay> target dns-client[<PID>]: query[A] <chuoi_Base64>.exfil-<EXID>.attacker.com from 172.20.0.10 to 172.20.0.5
```

Các dấu vết (IOC) chính người học cần nhận diện:
- **IP máy chủ DNS C2**: `172.20.0.5` (cổng `53` UDP/TCP).
- **Tên miền C2 cá nhân hóa**: `exfil-<EXID>.attacker.com` (với `<EXID>` là 4 chữ số riêng của từng sinh viên).
- **Bất thường tên miền phụ**: Subdomain dài, chứa chuỗi ký tự Base64 (đã bỏ dấu `=`), lặp lại liên tục mỗi giây.
- **Tệp mã độc ẩn trên `target`**: `/usr/local/bin/.dns_exfil.sh` (tệp ẩn bắt đầu bằng dấu `.`).
- **Cơ chế duy trì bền bỉ (Persistence)**: `/etc/cron.d/dns-sync` (tác vụ cron chạy mỗi phút dưới quyền `ubuntu`).
- **Tài nguyên bị rò rỉ**: `/opt/company/secret_vault.txt` (bị đặt quyền `644`) và 3 dòng đầu `/etc/passwd`.

### 6.3. Trường Wazuh & Rule ID liên quan

- `wazuh-agent` trên `target` gửi sự kiện với `location: /var/log/dns-queries.log`, `agent.name: target`, `full_log` chứa toàn bộ dòng syslog của `dns-client`.
- **Điểm cần lưu ý về Rule ID**: Bộ luật mặc định (built-in rules) của Wazuh **không có sẵn rule chuyên biệt cho định dạng `dns-client` trong `/var/log/dns-queries.log`**. Do đó, để cảnh báo xuất hiện trên Wazuh Dashboard (và phục vụ mục tiêu Detection Engineering ở `siem/_bin/prestop`), người học hoặc quản trị viên có thể bổ sung luật tùy chỉnh trong `/var/ossec/etc/rules/local_rules.xml` trên `siem` (dải Rule ID `100000` – `120000`), ví dụ:

```xml
<group name="dns,exfiltration,">
  <rule id="100501" level="10">
    <location>/var/log/dns-queries.log</location>
    <regex>query\[A\] [A-Za-z0-9+/]{16,}\.exfil-\d+\.attacker\.com</regex>
    <description>Phat hien nghi van DNS Tunneling / Data Exfiltration qua subdomain Base64</description>
    <mitre>
      <id>T1048.003</id>
      <id>T1071.004</id>
    </mitre>
  </rule>
</group>
```

---

## 7. Nhiệm vụ của người học theo từng pha/phần

### Pha 1: Giám sát & Điều tra (Detection & Investigation)

1. Mở trình duyệt Firefox trên `defender` truy cập Wazuh Dashboard tại `https://172.20.0.20` (đăng nhập bằng tài khoản `admin`, xem mật khẩu tại `/root/wazuh-admin-credentials.txt` trên `siem`).
2. SSH từ `defender` sang `target`:
   ```bash
   ssh analyst@target
   ```
   (mật khẩu: `analyst`).
3. Kiểm tra nhật ký truy vấn DNS và phân tích mẫu subdomain:
   ```bash
   tail -n 30 /var/log/dns-queries.log
   ```
   Xác định IP DNS C2 (`172.20.0.5`), tên miền `exfil-<EXID>.attacker.com` và thử giải mã Base64 phần subdomain (bổ sung đệm `=` nếu cần) để xác nhận dữ liệu bị rò rỉ.
4. Truy tìm tiến trình ngầm và cơ chế persistence trên `target`:
   ```bash
   ps aux | grep dns
   ls -la /usr/local/bin/ /etc/cron.d/
   cat /etc/cron.d/dns-sync
   ```

### Pha 2: Ứng phó, Cô lập & Khắc phục (Containment, Eradication & Hardening)

1. **Chặn máy chủ DNS C2 bằng `iptables`** (cả UDP và TCP cổng 53, hoặc chặn toàn bộ lưu lượng đi tới `172.20.0.5`, đồng thời không chặn kết nối tới `172.20.0.20`):
   ```bash
   sudo iptables -A OUTPUT -d 172.20.0.5 -p udp --dport 53 -j DROP
   sudo iptables -A OUTPUT -d 172.20.0.5 -p tcp --dport 53 -j DROP
   ```
   *(Hoặc chặn toàn bộ kết nối tới IP C2: `sudo iptables -A OUTPUT -d 172.20.0.5 -j DROP`)*
2. **Gỡ bỏ persistence và tiêu diệt mã độc** (xóa cron trước hoặc đồng thời với xóa script và kill tiến trình để tránh tự hồi sinh):
   ```bash
   sudo rm -f /etc/cron.d/dns-sync /usr/local/bin/.dns_exfil.sh
   sudo pkill -f .dns_exfil.sh
   ```
3. **Bảo vệ tệp dữ liệu nhạy cảm** (đổi chủ sở hữu về `root:root` và thu hồi quyền đọc của nhóm/người dùng khác):
   ```bash
   sudo chown root:root /opt/company/secret_vault.txt
   sudo chmod 600 /opt/company/secret_vault.txt
   ```

### Pha 3: Kiểm chứng & Nộp kết quả

1. Kiểm tra lại toàn bộ trạng thái khắc phục trên `target`:
   ```bash
   sudo iptables -S OUTPUT
   pgrep -af dns_exfil
   ls -la /opt/company/secret_vault.txt /etc/cron.d/dns-sync /usr/local/bin/.dns_exfil.sh
   ```
2. **Tệp báo cáo điều tra (tùy chọn theo cơ chế `prestop` mở rộng)**:
   Trong `docs/read_first.txt` hiện không bắt buộc nộp tệp văn bản riêng, nhưng `target/_bin/prestop` đã tích hợp sẵn bộ kiểm tra tệp `/home/analyst/findings.txt` theo định dạng `KEY=VALUE`:
   ```text
   DNS_C2_IP=172.20.0.5
   EXFIL_DOMAIN=exfil-<EXID>.attacker.com
   LEAKED_SECRET=PTIT_VAULT_<gia_tri>
   MAL_SCRIPT=/usr/local/bin/.dns_exfil.sh
   PERSIST_CRON=/etc/cron.d/dns-sync
   ```
3. Chạy `checkwork` để tự kiểm tra kết quả và `stoplab` để hoàn tất nộp bài.

---

## 8. Cơ chế chấm điểm tự động

### 8.1. Bảng tiêu chí trong `instr_config/goals.config`

| Tên goal | Điều kiện đạt (`goals.config`) | Biểu thức kiểm tra trong `results.config` | Nơi kiểm tra |
| :--- | :--- | :--- | :--- |
| `dns_c2_blocked` | `boolean : _dns_blocked` | `FILE_REGEX : 172\.20\.0\.5(/32)?.*(DROP\|REJECT)` | `target:prestop.stdout` |
| `malware_eliminated` | `boolean : ( _exfil_stopped and _persist_removed )` | `_exfil_stopped`: `EXFIL_PROC_STOPPED`<br>`_persist_removed`: `EXFIL_PERSISTENCE_REMOVED` | `target:prestop.stdout` |
| `data_protected` | `boolean : _vault_secured` | `FILE_REGEX : VAULT_PERM:(600\|400\|000)` | `target:prestop.stdout` |
| `tunnel_detected` | `boolean : _dns_logged` | `FILE_REGEX : attacker\.com` | `target:prestop.stdout` |
| `incident_resolved` | `boolean : ( dns_c2_blocked and malware_eliminated and data_protected and _marker )` | Kết hợp 3 goal ứng phó chính và `_marker` (`PRESTOP_MARKER`) | `target:prestop.stdout` |

*(Ngoài ra, `results.config` còn có 4 luật gợi ý `checkwork`: `cw_dns_blocked`, `cw_exfil_stopped`, `cw_persist_removed`, `cw_vault_secured` để hiển thị hướng dẫn sửa lỗi khi sinh viên chạy `checkwork`.)*

### 8.2. Cách hoạt động của `prestop` và `results.config`

Khi người học chạy `checkwork` hoặc `stoplab`, Labtainers tự động thực thi script `prestop` trên các container tương ứng, ghi kết quả đầu ra chuẩn vào `prestop.stdout`, sau đó đối chiếu với các quy tắc `FILE_REGEX` trong `instr_config/results.config` và đánh giá biểu thức logic trong `instr_config/goals.config` (chấm trên `GRADE_CONTAINER target`).

**Lưu ý kỹ thuật quan trọng từ mã nguồn hiện tại**:
Trong phiên bản mã nguồn đang khảo sát, các script `prestop` đã được nâng cấp theo chuẩn mới (chỉ in cờ trạng thái nhằm tránh lộ IOC thật trong `prestop.stdout`), tạo ra **một số điểm chưa đồng bộ** với `results.config` hiện hành:

1. **Chặn DNS C2**: `target/_bin/prestop` kiểm tra `iptables -S` và in cờ `CONTAINED`, trong khi `results.config` đang tìm chuỗi `172\.20\.0\.5(/32)?.*(DROP|REJECT)`.
2. **Khóa quyền kho dữ liệu**: `target/_bin/prestop` kiểm tra quyền `/opt/company/secret_vault.txt` (chấp nhận `600|400|000|640|440` hoặc đã xóa/mã hóa bản rõ) và in cờ `VAULT_SECURED`, trong khi `results.config` đang tìm `VAULT_PERM:(600|400|000)`.
3. **Các cờ kiểm tra mở rộng trong `target/_bin/prestop`**: Script đã kiểm tra thêm `SLA_OK` (kết nối TCP từ `target` tới `172.20.0.20` vẫn duy trì) và 5 cờ đối chiếu báo cáo điều tra `/home/analyst/findings.txt` (`REP_C2_OK`, `REP_DOMAIN_OK`, `REP_SECRET_OK`, `REP_SCRIPT_OK`, `REP_CRON_OK`), đồng thời in nội dung `findings.txt` ra cuối `prestop.stdout`.
4. **Chấm Detection Engineering trên `siem` (`siem/_bin/prestop`)**: Script này kiểm tra `/var/ossec/logs/alerts/alerts.log` để in `PRESTOP_MARKER_SIEM`, `DETECTION_OK` (có alert khớp `attacker.com`) và `FP_DETECTED` (báo động giả trên 5 tên miền lành tính), nhưng hiện chưa được khai báo kết nối vào `results.config` và `goals.config`.

Giảng viên hoặc người bảo trì bài lab cần đồng bộ lại các regex trong `instr_config/results.config` (khớp `CONTAINED`, `VAULT_SECURED`, các cờ `REP_*`, `SLA_OK` và `siem:prestop.stdout`) trước khi triển khai chấm điểm tự động hàng loạt.

---

## 9. Bẫy thường gặp & điểm nhấn sư phạm

1. **Chỉ kill tiến trình mà quên xóa cronjob (Persistence Trap)**:
   - Nếu người học chỉ chạy `pkill -f .dns_exfil.sh` mà không xóa `/etc/cron.d/dns-sync`, hệ thống `cron` sẽ tự động khởi động lại mã độc sau tối đa 1 phút. Khi chạy `checkwork`, tiến trình đã hồi sinh trở lại và goal `malware_eliminated` bị đánh trượt.
   - **Điểm nhấn sư phạm**: Rèn luyện quy trình chuẩn trong Incident Response — luôn vô hiệu hóa cơ chế persistence trước hoặc đồng thời với việc tiêu diệt tiến trình và xóa tệp thực thi.
2. **Không phát hiện tệp ẩn bắt đầu bằng dấu chấm (`.dns_exfil.sh`)**:
   - Lệnh `ls /usr/local/bin` thông thường sẽ bỏ qua tệp ẩn; người học phải dùng `ls -la` hoặc kiểm tra từ tệp cron và `ps aux`.
3. **Chặn nhầm hoặc chặn quá rộng trên `iptables` làm đứt kết nối SIEM (SLA Impact)**:
   - Nếu người học đặt chính sách chặn toàn bộ `OUTPUT` (`iptables -P OUTPUT DROP`) hoặc chặn cả dải `172.20.0.0/24`, kết nối từ `wazuh-agent` tới `siem` (`172.20.0.20`) và phiên SSH từ `defender` (`172.20.0.30`) sẽ bị cắt đứt, vi phạm tính sẵn sàng dịch vụ (`SLA_OK`).
4. **Chỉ chặn UDP 53 mà bỏ sót TCP 53 (hoặc ngược lại)**:
   - Giao thức DNS hoạt động trên cả UDP và TCP cổng 53; khuyến nghị chặn cả hai giao thức hoặc chặn toàn bộ lưu lượng đi tới IP máy chủ C2 `172.20.0.5`.
5. **Chưa khóa quyền tệp dữ liệu mật hoặc chỉ đổi `chmod` mà giữ chủ sở hữu không phù hợp**:
   - Cần đồng thời đặt chủ sở hữu `root:root` và quyền `600` cho `/opt/company/secret_vault.txt` để ngăn tài khoản thường (`ubuntu`, `analyst` hoặc tiến trình bị chiếm quyền) tiếp tục đọc dữ liệu.
6. **Giải mã chuỗi Base64 bị cắt bỏ padding `=`**:
   - Script mã độc đã loại bỏ ký tự `=` khỏi chuỗi Base64 để hợp lệ với cú pháp nhãn tên miền DNS. Khi giải mã bằng công cụ dòng lệnh (`base64 -d`), người học cần hiểu nguyên lý bổ sung padding `=` sao cho độ dài chuỗi chia hết cho 4.

---

## 10. Cơ chế chống gian lận & cá nhân hóa

1. **Cá nhân hóa tên miền C2 bằng `RAND_REPLACE` (`config/parameter.config`)**:
   - Tham số `EXID` được sinh ngẫu nhiên trong khoảng `1000` – `9999` dựa trên `LAB_MASTER_SEED` và email sinh viên, sau đó tự động thay thế đồng bộ vào 3 vị trí: `target:.local/bin/fixlocal.sh`, `attacker:attack.sh` và `docs/read_first.txt`.
   - Nhờ vậy, tên miền `exfil-<EXID>.attacker.com` là duy nhất cho từng sinh viên; không thể chép nguyên văn tên miền hoặc luật phát hiện cứng tên miền của người khác.
   - *(Ghi chú mã nguồn: `target/_bin/fixlocal.sh` có chuẩn bị sẵn placeholder `PTIT_VAULT_SECRETVAL` với ý định cá nhân hóa độc lập token `SECRETVAL` so với `EXID`, nhưng hiện `parameter.config` chưa khai báo dòng `RAND_REPLACE` cho `SECRETVAL`.)*
2. **Ẩn container `attacker` (`TERMINALS 0`)**:
   - Sinh viên không có terminal truy cập trực tiếp vào máy chủ DNS C2 `172.20.0.5`, buộc phải điều tra từ phía phòng thủ (`siem` và `target`).
3. **Chống đọc trộm đáp án từ `prestop.stdout`**:
   - `target/_bin/prestop` được thiết kế chỉ in ra các nhãn cờ trạng thái (`CONTAINED`, `VAULT_SECURED`, `REP_*_OK`) thay vì in trực tiếp IOC hoặc nội dung bí mật của hệ thống.
4. **Ghi nhận hành vi thao tác cục bộ (`target/_bin/treataslocal`)**:
   - Tệp `treataslocal` đăng ký các lệnh `iptables`, `chmod`, `chown`, `pkill`, `kill`, `rm` để Labtainers theo dõi trực tiếp lịch sử thực thi lệnh ứng phó của người học trên `target`.

---

## 11. Tệp mã nguồn chính của bài

Danh sách các tệp mã nguồn quan trọng trong thư mục `labs/soc-dns-exfil/`:

- `config/start.config` — Khai báo mạng `SOC_NET` (`172.20.0.0/24`), 4 container (`target`, `attacker`, `siem`, `defender`), `LAB_MASTER_SEED` và `GRADE_CONTAINER target`.
- `config/parameter.config` — Cấu hình cá nhân hóa `RAND_REPLACE` cho tham số `EXID` (`1000` – `9999`).
- `config/about.txt` — Mô tả tóm tắt bài lab.
- `docs/read_first.txt` — Tài liệu hướng dẫn nhiệm vụ dành cho sinh viên.
- `instr_config/goals.config` — Định nghĩa 5 tiêu chí chấm điểm (`dns_c2_blocked`, `malware_eliminated`, `data_protected`, `tunnel_detected`, `incident_resolved`).
- `instr_config/results.config` — Các quy tắc `FILE_REGEX` trích xuất kết quả chấm điểm và thông báo gợi ý `checkwork` từ `target:prestop.stdout`.
- `attacker/attack.sh` — Cấu hình và khởi chạy `dnsmasq` đóng vai trò Rogue DNS C2 Listener trên cổng `53`, ghi log vào `/var/log/exfiltrated_data.log`.
- `attacker/_bin/fixlocal.sh` — Kích hoạt `attack.sh` chạy nền khi khởi động container `attacker`.
- `target/_bin/fixlocal.sh` — Tạo tài khoản `analyst`, gieo tệp mật `/opt/company/secret_vault.txt`, triển khai script mã độc ẩn và cronjob `/etc/cron.d/dns-sync`, cấu hình `wazuh-agent` giám sát `/var/log/dns-queries.log`.
- `target/_bin/prestop` — Thu thập trạng thái tường lửa, SLA, tiến trình, persistence, quyền tệp mật và đối chiếu báo cáo điều tra `/home/analyst/findings.txt` khi chấm điểm.
- `target/_bin/treataslocal` — Danh sách lệnh ứng phó (`iptables`, `chmod`, `chown`, `pkill`, `kill`, `rm`) được Labtainers giám sát cục bộ.
- `siem/_bin/fixlocal.sh` — Script khởi tạo trên `siem` (dùng ảnh dựng sẵn `soc-wazuh:latest`).
- `siem/_bin/prestop` — Kiểm tra cảnh báo phát hiện DNS Exfiltration (`DETECTION_OK`) và cảnh báo giả (`FP_DETECTED`) trong `/var/ossec/logs/alerts/alerts.log`.
- `siem/wazuh-setup.sh` — Script cài đặt Wazuh offline dự phòng (khi không dùng ảnh dựng sẵn).
- `defender/_bin/student_startup.sh` — Tự động mở Firefox truy cập Wazuh Dashboard (`https://172.20.0.20`) trên trạm `defender`.
- `dockerfiles/Dockerfile.soc-dns-exfil.{attacker,defender,siem,target}.student` — Các Dockerfile dựng 4 container của bài lab.
