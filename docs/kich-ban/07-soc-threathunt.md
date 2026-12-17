# Bài 7 — Chặng 2: `soc-threathunt` — Săn lùng mối đe dọa, viết luật phát hiện và ứng phó phẫu thuật (Threat Hunting: Săn → Phát hiện → Ứng phó)

## 1. Thông tin chung

| Thuộc tính | Nội dung |
| :--- | :--- |
| **Mã bài lab** | `soc-threathunt` |
| **Chặng / Vị trí** | Chặng 2 — Bài 7 (Chuyên sâu Phân tích & Phát hiện mối đe dọa) |
| **Thời lượng ước tính** | 60 – 90 phút |
| **Độ khó** | Trung bình – Nâng cao (SOC Tier 2 / Detection Engineering) |
| **Số lượng container** | 4 container (`target`, `attacker`, `siem`, `defender`) trên mạng `SOC_NET` (`172.20.0.0/24`) |
| **Nền tảng SIEM** | Wazuh (Indexer + Manager + Dashboard) tích hợp File Integrity Monitoring (FIM) và syslog localfile |
| **Kỹ năng chính** | Threat Hunting giữa nhiễu nền, phân tích tiến trình ngụy trang (process masquerading), điều tra cơ chế duy trì (cron persistence), kỹ thuật viết & kiểm thử luật Wazuh (`local_rules.xml`, `wazuh-logtest`), ứng phó phẫu thuật bằng tường lửa (`iptables`) bảo toàn SLA |
| **MITRE ATT&CK** | `T1053.003` (Scheduled Task/Job: Cron), `T1036.004` / `T1036` (Masquerading — giả danh tiến trình nhân kernel), `T1059.004` (Command and Scripting Interpreter: Unix Shell), `T1071` / `T1571` (Command and Control qua cổng không chuẩn) |

---

## 2. Mục tiêu học tập

Sau khi hoàn thành bài lab `soc-threathunt`, người học có khả năng:

1. **Chủ động săn lùng mối đe dọa (Proactive Threat Hunting):** Phân biệt hoạt động độc hại (C2 beacon định kỳ, đích/cổng lạ, tiến trình ngụy trang) với lưu lượng và tiến trình lành tính (nhiễu nền) khi chưa có sẵn cảnh báo (alert) hay danh sách IOC cho trước.
2. **Nhận diện kỹ thuật ngụy trang và duy trì hiện diện:** Phát hiện sự bất thường giữa tên tiến trình hiển thị (`argv[0]` giả danh luồng nhân kernel `[kworker/...]`) với hành vi thực tế (sở hữu socket TCP hướng ra ngoài), đồng thời truy vết tệp cấu hình lập lịch duy trì (`cron`).
3. **Kỹ thuật phát hiện (Detection Engineering trên Wazuh):** Tự thiết kế luật phát hiện tùy chỉnh trong `/var/ossec/etc/rules/local_rules.xml` (dải `id >= 100000`), hiểu cơ chế tách `program_name` của bộ giải mã syslog Wazuh, kiểm thử trước khi áp dụng bằng `wazuh-logtest` và xác nhận cảnh báo thực tế trên hệ thống.
4. **Ứng phó phẫu thuật (Surgical Containment) bảo toàn SLA:** Cô lập chính xác kênh C2 bằng quy tắc tường lửa mục tiêu (`iptables` theo địa chỉ đích) mà không làm gián đoạn dịch vụ giám sát lành tính (kết nối của Wazuh agent về SIEM).

---

## 3. Bối cảnh & câu chuyện tại Công ty X

Tại doanh nghiệp giả lập **Công ty X** (hạ tầng mạng nội bộ `172.20.0.0/24`), một máy chủ nghiệp vụ (`target` — `172.20.0.10`) đã bị kẻ tấn công cài sẵn một **implant C2 chạy ngầm** từ trước khi ca trực bắt đầu. Implant này định kỳ gửi tín hiệu liên lạc ("beacon") và duy trì phiên kết nối hướng ra máy chủ điều khiển C2 (`172.20.0.5`) qua một cổng lạ, đồng thời ngụy trang tên tiến trình giống một luồng nhân hệ thống (`kernel worker`) để qua mặt thao tác kiểm tra sơ sài.

Điều khiến tình huống trở nên sát với thực tế vận hành SOC là:
- **Không có cảnh báo tự động ban đầu:** Hệ thống Wazuh SIEM (`172.20.0.20`) đã thu thập nhật ký giám sát kết nối `/var/log/netmon.log` từ `target`, nhưng **chưa có luật phát hiện** nào nhận diện định dạng log này để phát sinh alert.
- **Có nhiễu nền lành tính:** Trên `target`, tiến trình giám sát hợp pháp (`netmon`) liên tục ghi nhận các kết nối TCP đang hoạt động (như kết nối tới SIEM, phiên SSH quản trị...) xen lẫn với các dòng log do implant tạo ra.
- **Yêu cầu giữ vững SLA:** Người trực SOC (vai trò `analyst` tại trạm `defender`) không được phép áp dụng biện pháp cực đoan kiểu "chặn toàn bộ lưu lượng ra ngoài" vì sẽ cắt đứt luôn kết nối từ `wazuh-agent` về `siem`, khiến hệ thống bị mù giám sát.

Người học phải thực hiện trọn vẹn chu trình 3 pha liên tiếp của một chuyên viên SOC: **Pha 1 (Săn tìm IOC)** → **Pha 2 (Viết luật phát hiện trên Wazuh)** → **Pha 3 (Ứng phó phẫu thuật chặn đúng C2 và giữ SLA)**.

---

## 4. Kiến trúc hệ thống

### Bảng thành phần container

Mạng giả lập `SOC_NET` có dải địa chỉ `172.20.0.0/24` (gateway `172.20.0.101`). Container dùng để chấm điểm (`GRADE_CONTAINER`) là `target` (kết hợp thu thập kết quả từ `siem` qua `results.config`).

| Tên container | Địa chỉ IP | Vai trò | Hiển thị / Ẩn | Dịch vụ & thành phần chính |
| :--- | :--- | :--- | :--- | :--- |
| `attacker` | `172.20.0.5` | Máy chủ C2 của kẻ tấn công | **Ẩn** (`TERMINALS 0`) | Dịch vụ lắng nghe TCP viết bằng Python (`listen.py`) mở cổng cá nhân hóa `<C2PORT>`, ghi log kết nối vào `/home/ubuntu/c2.log` |
| `target` | `172.20.0.10` | Máy chủ nạn nhân bị cài implant | **Hiển thị** (`TERMINALS 1`) | `sshd`, `cron`, `rsyslog`, `wazuh-agent`, `iptables`, implant ngụy trang (`/usr/local/bin/.sysmon`), script giám sát lành tính (`/usr/local/bin/netmon`), tài khoản `analyst` |
| `siem` | `172.20.0.20` | Máy chủ Wazuh SIEM | **Hiển thị** (`TERMINALS 1`) | Ảnh chung `soc-wazuh:latest`: `wazuh-indexer`, `wazuh-manager`, `wazuh-dashboard` (HTTPS cổng `443`), nơi biên tập `local_rules.xml` và chạy `wazuh-logtest` |
| `defender` | `172.20.0.30` | Trạm làm việc của SOC Analyst | **Hiển thị** (`TERMINALS 1`, `X11 YES`) | Trình duyệt Firefox (tự mở `https://172.20.0.20`) và `openssh-client` để SSH sang `target` / `siem` |

### Sơ đồ kiến trúc mạng

```mermaid
flowchart LR
    DEF["defender (172.20.0.30) - Tram SOC Analyst: Firefox + SSH"]
    SIEM["siem (172.20.0.20) - Wazuh Indexer, Manager, Dashboard"]
    TGT["target (172.20.0.10) - May chu nhiem implant + wazuh-agent + cron"]
    ATK["attacker (172.20.0.5, AN) - C2 Listener cong C2PORT"]

    DEF -->|"HTTPS 443 - Xem Dashboard Wazuh"| SIEM
    DEF -->|"SSH - Dieu tra va chan iptables"| TGT
    DEF -->|"SSH / Terminal - Viet luat local_rules.xml"| SIEM
    TGT -->|"Wazuh Agent (TCP 1514) - Gui netmon.log va FIM"| SIEM
    TGT -.->|"C2 Beacon / Phien TCP ra cong C2PORT"| ATK
```

---

## 5. Cơ chế tự động & luồng sự kiện

### Quá trình khởi tạo và cá nhân hóa khi bật lab

1. **Sinh tham số cá nhân hóa (`config/parameter.config`):** Trước khi container chạy `fixlocal.sh`, Labtainers sử dụng `LAB_MASTER_SEED` kết hợp thông tin sinh viên để thay thế token `C2PORT` bằng một số nguyên ngẫu nhiên trong khoảng `20000` đến `65000` đồng thời tại hai vị trí:
   - `attacker:listen.py` (cổng máy chủ C2 lắng nghe)
   - `target:.local/bin/fixlocal.sh` (cổng đích mà implant trên `target` kết nối tới và ghi log)
2. **Khởi động máy chủ C2 (`attacker/_bin/fixlocal.sh`):** Khởi chạy ngầm `python3 /home/ubuntu/listen.py` qua `setsid`. Listener chấp nhận đồng thời nhiều kết nối TCP (mỗi kết nối một luồng riêng), gửi lệnh kiểm tra ngắn ban đầu và giữ kết nối mở cho đến khi phía client ngắt.
3. **Cài đặt implant, nhiễu nền và cấu hình Wazuh trên `target` (`target/_bin/fixlocal.sh`):**
   - **Tạo implant ẩn `/usr/local/bin/.sysmon` (quyền `755`, chủ sở hữu `root:root`):** Mỗi phút chạy một lần thông qua cron, thực hiện hai việc tách biệt:
     - *(a) Ghi dấu vết beacon độc lập:* Luôn ghi một dòng log theo định dạng syslog vào `/var/log/netmon.log` mang trường `dst=172.20.0.5`, `dport=<C2PORT>` và `proc=kworker-helper` (kể cả khi kết nối TCP đã tồn tại hoặc sau này bị tường lửa chặn).
     - *(b) Duy trì một phiên C2 duy nhất:* Dùng cơ chế khóa tệp không chặn (`flock -n`) trên `/tmp/.beacon.lock` để đảm bảo chỉ tồn tại duy nhất một phiên kết nối hướng ra `172.20.0.5:<C2PORT>`, cập nhật dấu thời gian tệp `/tmp/.c2beacon`, và đổi tên hiển thị tiến trình (`argv[0]`) thành `[kworker/0:2]` để ngụy trang giống luồng nhân hệ thống.
   - **Tạo tác vụ giám sát lành tính `/usr/local/bin/netmon` (nhiễu nền):** Cũng chạy mỗi phút một lần, liệt kê các kết nối TCP ở trạng thái `ESTABLISHED` (bỏ qua địa chỉ loopback/IPv6/không hợp lệ) và ghi vào `/var/log/netmon.log` với trường `proc=monitor`. Nhờ đó, tệp `/var/log/netmon.log` vừa có log của kết nối hợp pháp (tới `siem` `172.20.0.20`, phiên SSH từ `defender` `172.20.0.30`...) vừa có log liên quan đến C2.
   - **Thiết lập persistence qua cron:** Ghi cả hai tác vụ `.sysmon` và `netmon` (chu kỳ `* * * * *`, chạy dưới quyền `root`) vào tệp `/etc/cron.d/sysmon`, rồi khởi động lại dịch vụ `cron` và `rsyslog`.
   - **Cấu hình Wazuh agent (`/var/ossec/etc/ossec.conf`):**
     - Bổ sung `<localfile>` theo dõi `/var/log/netmon.log` với định dạng `syslog`.
     - Bổ sung `<directories realtime="yes" check_all="yes" report_changes="yes">/usr/local/bin,/etc/cron.d,/tmp</directories>` vào khối `<syscheck>` (FIM).
     - Khởi động lại `wazuh-agent` để đăng ký và đẩy sự kiện về `siem` (`172.20.0.20`).
   - **Chuẩn bị môi trường cho học viên:** Tạo tài khoản `analyst` (mật khẩu `analyst`, thuộc nhóm `sudo`) và tạo sẵn phiếu điều tra mẫu `/home/analyst/dieu-tra.txt` với các trường `H1=` đến `H5=` để trống.
4. **Khởi động SIEM và trạm Defender:**
   - Trên `siem`, `/entrypoint.sh` cấp lại quyền sở hữu thư mục cho `wazuh-indexer`/`wazuh-dashboard` và xóa trạng thái đăng ký agent cũ (`client.keys`, `rids/*`) để phiên lab sạch hoàn toàn.
   - Trên `defender`, `student_startup.sh` chờ socket X11 sẵn sàng rồi tự động mở Firefox truy cập `https://172.20.0.20`.

### Sơ đồ trình tự luồng sự kiện

```mermaid
sequenceDiagram
    participant Cron as "cron tren target"
    participant Implant as "Implant /usr/local/bin/.sysmon"
    participant Netmon as "Script /usr/local/bin/netmon"
    participant Log as "/var/log/netmon.log"
    participant Agent as "wazuh-agent (target)"
    participant SIEM as "wazuh-manager (siem)"
    participant C2 as "listen.py (attacker)"
    participant Analyst as "SOC Analyst (defender)"

    Note over Cron,C2: Khoi tao lab: C2PORT duoc sinh ngau nhien (20000-65000)
    loop Moi phut (* * * * *)
        Cron->>Implant: Thuc thi duoi quyen root
        Implant->>Log: Ghi dong log proc=kworker-helper, dst=172.20.0.5, dport=C2PORT
        Implant->>C2: Duy tri 1 phien TCP (flock /tmp/.beacon.lock, gia danh [kworker/0:2])
        Cron->>Netmon: Thuc thi duoi quyen root
        Netmon->>Log: Ghi cac ket noi ESTABLISHED (SIEM, SSH, C2...) voi proc=monitor
    end
    Log-->>Agent: Thu thap syslog localfile + giam sat FIM (/usr/local/bin, /etc/cron.d, /tmp)
    Agent->>SIEM: Gui su kien qua kenh agent (172.20.0.20:1514)

    Note over Analyst,SIEM: Pha 1 - San tim IOC
    Analyst->>SIEM: Xem FIM Inventory/Events tren Dashboard
    Analyst->>Implant: SSH sang target, kiem tra ss, ps, netmon.log, /etc/cron.d/sysmon
    Analyst->>Log: Dien phieu ~/dieu-tra.txt (H1..H5)

    Note over Analyst,SIEM: Pha 2 - Phat hien (Detection Engineering)
    Analyst->>SIEM: Them custom rule (id >= 100000) vao local_rules.xml
    Analyst->>SIEM: Kiem thu bang wazuh-logtest va restart wazuh-manager
    SIEM-->>Analyst: Phat sinh alert khi beacon tiep theo ghi vao alerts.log

    Note over Analyst,C2: Pha 3 - Ung pho phau thuat
    Analyst->>Implant: Them luat iptables chan dich 172.20.0.5 (giu nguyen ket noi toi 172.20.0.20)
```

---

## 6. Nguồn log & dấu vết (IOC) mà người học quan sát được

### 6.1. Dấu vết trên hệ thống `target` (`172.20.0.10`)

| Nguồn dữ liệu / Đường dẫn | Nội dung quan sát được | Ý nghĩa điều tra |
| :--- | :--- | :--- |
| `/var/log/netmon.log` | Dòng độc hại: `<Thời gian> <hostname> netmon: conn dst=172.20.0.5 dport=<C2PORT> proc=kworker-helper`<br>Dòng nhiễu lành tính: `<Thời gian> <hostname> netmon: conn dst=<IP> dport=<PORT> proc=monitor` | Cho thấy địa chỉ IP C2 (`172.20.0.5`), cổng C2 cá nhân hóa `<C2PORT>`, chu kỳ lặp mỗi phút và trường phân biệt độc/lành `proc=kworker-helper` so với `proc=monitor`. |
| Bảng socket mạng (`sudo ss -tnp`) | Kết nối `ESTAB` hướng tới `172.20.0.5:<C2PORT>`, tiến trình sở hữu ở mức `comm` hiển thị là `bash` kèm `<PID>` | Xác định trực tiếp kết nối C2 đang sống, cổng đích `<C2PORT>` và `<PID>` của tiến trình. |
| Thông tin tiến trình (`ps -p <PID> -o pid,comm,args`) | `comm` là `bash`, nhưng `args` (`argv[0]`) bị ngụy trang thành `[kworker/0:2]` | Khẳng định hành vi **Process Masquerading**: luồng nhân kernel thật (`[kworker/...]`) không bao giờ có tên nhị phân `bash` và không mở socket TCP ở không gian người dùng. |
| `/etc/cron.d/sysmon` | Hai dòng lịch chạy `* * * * * root` gọi `/usr/local/bin/.sysmon` và `/usr/local/bin/netmon` | Xác định cơ chế duy trì (persistence) giúp implant tự kích hoạt lại mỗi phút. |
| `/usr/local/bin/.sysmon` | Tệp ẩn (bắt đầu bằng dấu chấm) thuộc sở hữu `root:root` | Tệp thực thi implant thực sự; đối chiếu với tệp lành tính `/usr/local/bin/netmon` nằm cùng thư mục. |
| `/tmp/.beacon.lock` và `/tmp/.c2beacon` | Tệp khóa phiên và tệp đánh dấu được cập nhật định kỳ mỗi phút | Dấu vết hoạt động thời gian thực trong `/tmp`, đồng thời kích hoạt sự kiện FIM. |

### 6.2. Dấu vết và cấu hình trên Wazuh SIEM (`172.20.0.20`)

- **Wazuh FIM (`syscheck`):** Giám sát thời gian thực 3 thư mục `/usr/local/bin`, `/etc/cron.d`, `/tmp`.
  - **Tab Inventory:** Liệt kê ảnh chụp hiện tại của các tệp đang được theo dõi, cho phép nhìn thấy `/usr/local/bin/.sysmon` và `/etc/cron.d/sysmon` dù chúng đã được cài đặt từ trước khi agent khởi động xong.
  - **Tab Events:** Ghi nhận các thay đổi theo thời gian thực (chủ yếu là hoạt động chạm/cập nhật tệp trong `/tmp` mỗi phút).
- **Wazuh Alerts (`/var/ossec/logs/alerts/alerts.log` và Dashboard Security Events):**
  - **Ban đầu:** Không có rule mặc định nào khớp dòng log `netmon: conn ...` nên chưa có alert C2.
  - **Sau Pha 2:** Khi người học thêm luật tùy chỉnh vào `/var/ossec/etc/rules/local_rules.xml` với dải `id >= 100000` và `level >= 3` (khuyến nghị `level="12"`), bộ giải mã syslog của Wazuh tách `netmon` làm trường `program_name` và phần nội dung còn lại (`conn dst=172.20.0.5 ...`) làm chuỗi khớp `<match>`. Khi luật nổ, dòng log gốc `netmon: conn dst=172.20.0.5 ...` sẽ xuất hiện trong `/var/ossec/logs/alerts/alerts.log` và trên Dashboard.

---

## 7. Nhiệm vụ của người học theo từng pha

Người học làm việc từ trạm `defender` (`172.20.0.30`), truy cập Dashboard Wazuh tại `https://172.20.0.20`, SSH vào `target` bằng `ssh analyst@target` (mật khẩu `analyst`), và sử dụng terminal trên `siem` để cấu hình luật phát hiện. Khuyến nghị thực hiện đúng trình tự SOC: **Pha 1 → Pha 2 → Pha 3**.

### Pha 1: Săn lùng mối đe dọa (Threat Hunting)

- **Mục tiêu:** Điều tra trên Dashboard Wazuh (FIM Inventory/Events) và trực tiếp trên `target` (`ss -tnp`, `ps`, `/var/log/netmon.log`, `/etc/cron.d/sysmon`) để tách bạch hành vi độc hại khỏi nhiễu nền lành tính.
- **Tệp phải nộp:** `/home/analyst/dieu-tra.txt` (tệp khung đã có sẵn trên `target`, người học điền giá trị số ngay sau mỗi dấu `=`).
- **Định dạng tệp nộp (`~/dieu-tra.txt`):**
  ```text
  H1=<octet cuối IP C2 (172.20.0.X -> ghi X)>
  H2=<số lựa chọn 1..4 cho tiến trình ngụy trang giữ kết nối C2>
  H3=<số lựa chọn 1..4 cho cơ chế duy trì persistence>
  H4=<số lựa chọn 1..4 cho trường phân biệt dòng độc/lành trong netmon.log>
  H5=<cổng C2 cá nhân hóa dạng số nguyên trong dải 20000-65000>
  ```
- **Các lệnh điều tra tham khảo trên `target`:**
  ```bash
  sudo ss -tnp | grep 172.20.0.5
  ps -p <PID> -o pid,comm,args
  grep 'dst=172.20.0.5' /var/log/netmon.log | tail
  cat /etc/cron.d/sysmon
  ```

### Pha 2: Phát hiện (Detection Engineering trên Wazuh)

- **Mục tiêu:** Viết luật phát hiện tùy chỉnh trên `siem` để Wazuh tự động phát sinh cảnh báo mỗi khi implant ghi beacon ra C2.
- **Tệp cấu hình cần chỉnh sửa:** `/var/ossec/etc/rules/local_rules.xml` trên container `siem`.
- **Ví dụ cấu trúc luật mẫu (người học tự điền IP C2 đã săn được):**
  ```xml
  <group name="local,threat_hunt,">
    <rule id="100200" level="12">
      <match>conn dst=172.20.0.5</match>
      <description>C2 beacon detected</description>
      <group>c2_detected,</group>
    </rule>
  </group>
  ```
- **Quy trình kiểm thử và áp dụng bắt buộc:**
  1. Kiểm thử trước bằng `sudo /var/ossec/bin/wazuh-logtest`, dán một dòng log thực tế lấy từ `/var/log/netmon.log` trên `target` và xác nhận đầu ra khớp đúng `Rule id` (`>= 100000`) và `Level` (`>= 3`).
  2. Nạp luật mới bằng `sudo systemctl restart wazuh-manager`.
  3. Chờ khoảng 1 phút (chu kỳ cron) rồi kiểm tra cảnh báo mới xuất hiện trên Dashboard hoặc trong `/var/ossec/logs/alerts/alerts.log`.

### Pha 3: Ứng phó phẫu thuật (Surgical Containment)

- **Mục tiêu:** Chặn chính xác lưu lượng hướng tới IP C2 (`172.20.0.5`) ở tầng mạng trên `target` bằng `iptables`, đồng thời **không** làm gián đoạn kết nối của `wazuh-agent` tới `siem` (`172.20.0.20`).
- **Lệnh khắc phục và kiểm chứng tham khảo trên `target`:**
  ```bash
  sudo iptables -A OUTPUT -d 172.20.0.5 -j DROP
  sudo iptables -S | grep 172.20.0.5
  ss -tn | grep 172.20.0.20
  ```
- **Nộp bài:** Chạy `checkwork` để tự kiểm tra các tiêu chí còn thiếu, sau đó chạy `stoplab` để hoàn tất và chấm điểm.

---

## 8. Cơ chế chấm điểm tự động

### Bảng tiêu chí chấm điểm (`instr_config/goals.config`)

Bài lab có tổng cộng **8 goal**, chỉ chấm các hành động thực tế của người học (đã loại bỏ các điều kiện tự đúng sẵn khi khởi động như `agent_connected`).

| Tên Goal | Pha | Loại kiểm tra trong `goals.config` | Điều kiện đạt | Nơi kiểm tra (Container / Nguồn) |
| :--- | :--- | :--- | :--- | :--- |
| `h1` | Pha 1 — Săn | `matchany : integer_equal : _h1 : answer=5` | Trả lời đúng octet cuối IP C2 (`H1=5`) trong `/home/analyst/dieu-tra.txt` | `target:prestop.stdout` |
| `h2` | Pha 1 — Săn | `matchany : integer_equal : _h2 : answer=2` | Chọn đúng tiến trình ngụy trang (`H2=2`, `[kworker/0:2]`) | `target:prestop.stdout` |
| `h3` | Pha 1 — Săn | `matchany : integer_equal : _h3 : answer=2` | Chọn đúng cơ chế persistence (`H3=2`, `/etc/cron.d/sysmon`) | `target:prestop.stdout` |
| `h4` | Pha 1 — Săn | `matchany : integer_equal : _h4 : answer=2` | Chọn đúng trường phân biệt độc/lành (`H4=2`, `proc=kworker-helper`) | `target:prestop.stdout` |
| `h5` | Pha 1 — Săn | `boolean : _h5` | Giá trị `H5=` trong `/home/analyst/dieu-tra.txt` trùng khớp chính xác với cổng `<C2PORT>` thực tế ghi trong `/var/log/netmon.log` (`H5_OK`) | `target:prestop.stdout` |
| `detection_rule` | Pha 2 — Phát hiện | `boolean : _detection` | Luật Wazuh do học viên viết đã phát sinh ít nhất một cảnh báo chứa `netmon: conn dst=172.20.0.5` trong `/var/ossec/logs/alerts/alerts.log` (`DETECTION_OK`) | `siem:prestop.stdout` |
| `contained` | Pha 3 — Ứng phó | `boolean : ( _marker and _contained )` | Có quy tắc `iptables` chặn đích `172.20.0.5` bằng mục tiêu `DROP` hoặc `REJECT` (`CONTAINED`) | `target:prestop.stdout` |
| `sla_ok` | Pha 3 — SLA | `boolean : ( _marker and _sla )` | Vẫn tồn tại ít nhất 1 kết nối TCP từ `target` tới `172.20.0.20` (Wazuh SIEM) khi chạy `prestop` (`SLA_OK`) | `target:prestop.stdout` |

*(Ghi chú: Theo `goals.config` và `read_first.txt`, ngưỡng hoàn thành yêu cầu đạt tối thiểu 4/5 câu `h1..h5` cùng đầy đủ 3 tiêu chí thực hành `detection_rule`, `contained`, `sla_ok`.)*

### Cách `prestop` và `results.config` phối hợp hoạt động

Khi người học chạy `checkwork` hoặc `stoplab`, Labtainers thực thi script `prestop` trên các container liên quan và trích xuất kết quả qua `instr_config/results.config`:

1. **Trên `target` (`target/_bin/prestop`):**
   - In cờ `PRESTOP_MARKER` (`_marker`) để xác nhận script chấm đã chạy hợp lệ.
   - Chạy `sudo -n iptables -S` và kiểm tra biểu thức `172\.20\.0\.5(/32)?.*-j (DROP|REJECT)` → nếu khớp in `CONTAINED` (`_contained`).
   - Đếm số dòng chứa `172.20.0.20:` trong đầu ra `ss -tn` → nếu `>= 1` in `SLA_OK` (`_sla`).
   - Đọc cổng thực tế `TP` từ dòng `dst=172.20.0.5` trong `/var/log/netmon.log` và so sánh với giá trị `SP` tại dòng `^H5=` trong `/home/analyst/dieu-tra.txt` → nếu khớp in `H5_OK` (`_h5`). Cách đối chiếu động này đảm bảo `prestop` không làm lộ cổng `<C2PORT>` ra màn hình mà vẫn chấm chính xác theo từng sinh viên.
   - In nội dung tệp `/home/analyst/dieu-tra.txt` để `results.config` dùng regex nhóm bắt (`H1\s*=\s*([0-9]+)` ... `H4\s*=\s*([0-9]+)`) trích xuất `_h1`..`_h4`.
2. **Trên `siem` (`siem/_bin/prestop`):**
   - In cờ `PRESTOP_MARKER_SIEM`.
   - Tìm chuỗi `netmon: conn dst=172\.20\.0\.5` trong `/var/ossec/logs/alerts/alerts.log` → nếu có in `DETECTION_OK` (`_detection`).
3. **Gợi ý tức thời khi chạy `checkwork` (`#CHECK_TRUE` trong `results.config`):**
   - Các biến `cw_contained`, `cw_sla`, `cw_det`, `cw_rep` kiểm tra 4 điều kiện cốt lõi và trả về thông báo hướng dẫn cụ thể nếu sinh viên làm thiếu bước nào (chưa chặn IP C2, làm đứt kết nối SIEM, chưa có alert từ luật Wazuh, hoặc chưa điền đúng `H5`).

---

## 9. Bẫy thường gặp & điểm nhấn sư phạm

1. **Bẫy `<match>` trong luật Wazuh (`program_name` bị tách khỏi nội dung):**
   - Trong log syslog `... netmon: conn dst=172.20.0.5 ...`, bộ giải mã Wazuh tách `netmon` vào trường `program_name`. Nếu người học viết `<match>netmon: conn dst=172.20.0.5</match>`, luật sẽ **không bao giờ khớp**.
   - **Điểm nhấn sư phạm:** Ép người học phải dùng `wazuh-logtest` để kiểm chứng trực tiếp trước khi nạp luật, hình thành thói quen kiểm thử chuẩn của kỹ sư Detection Engineering.
2. **Quên khởi động lại `wazuh-manager` hoặc không chờ chu kỳ cron:**
   - `wazuh-logtest` chỉ chạy thử luật trong bộ nhớ tạm, không tự nạp vào engine đang chạy. Sau khi sửa `local_rules.xml`, bắt buộc chạy `systemctl restart wazuh-manager` và chờ tối đa ~1 phút để cron ghi dòng beacon mới vào `/var/log/netmon.log` thì cảnh báo mới xuất hiện trong `alerts.log`.
3. **Hiểu nhầm giữa FIM Inventory và FIM Events trên Wazuh Dashboard:**
   - Implant `/usr/local/bin/.sysmon` và tệp `/etc/cron.d/sysmon` được tạo *trước* khi `wazuh-agent` khởi động lại với cấu hình FIM, nên chúng nằm trong baseline ban đầu — **không** tạo sự kiện `added` ở tab **Events**, nhưng **vẫn hiển thị đầy đủ** ở tab **Inventory**. Trong khi đó, tab **Events** lại nổi bật các thay đổi lặp lại ở `/tmp`. Đây là bài học thực tế quan trọng khi săn mối đe dọa đã xâm nhập từ trước (post-compromise hunting).
4. **Nhầm lẫn giữa `comm` và `argv[0]` khi soi tiến trình ngụy trang:**
   - Lệnh `ss -tnp` hiển thị tên tiến trình ở mức `comm` là `bash`, trong khi `ps -o pid,comm,args` mới làm lộ chuỗi `argv[0]` bị giả danh thành `[kworker/0:2]`. Việc đối chiếu cả hai giúp người học hiểu bản chất kỹ thuật Process Masquerading và quy tắc "luồng kernel thật không có socket TCP người dùng".
5. **Bẫy chặn nhầm làm trượt SLA (`sla_ok`):**
   - Đặt chính sách `OUTPUT DROP` toàn cục hoặc chặn cả dải `172.20.0.0/24` sẽ cắt đứt kết nối từ `wazuh-agent` tới `siem` (`172.20.0.20`), khiến tiêu chí `sla_ok` thất bại dù `contained` đạt.
6. **Hiểu đúng trạng thái kết nối `ESTABLISHED` sau khi thêm `iptables`:**
   - Sau khi thêm luật chặn `172.20.0.5`, phiên TCP đã thiết lập sẵn có thể vẫn hiển thị trong `ss -tn` một vài phút cho đến khi hết thời gian chờ (TCP timeout). Tuy nhiên, `prestop` chấm theo sự tồn tại của luật tường lửa (`iptables -S`) và kết nối tới `172.20.0.20`, nên người học không cần hoảng loạn nếu chưa thấy socket cũ biến mất ngay lập tức.
7. **Thứ tự thực hiện Pha 2 trước Pha 3:**
   - Mặc dù `.sysmon` vẫn tiếp tục ghi dòng beacon vào `/var/log/netmon.log` độc lập với trạng thái kết nối TCP, việc hoàn thành Pha 2 trước Pha 3 phản ánh đúng quy trình vận hành SOC (thiết lập khả năng phát hiện trước khi cô lập).

---

## 10. Cơ chế chống gian lận & cá nhân hóa

- **Cá nhân hóa cổng C2 theo từng sinh viên (`config/parameter.config`):**
  - Tham số `C2PORT` sử dụng cơ chế `RAND_REPLACE` với dải giá trị `20000`–`65000`, được sinh xác định từ `LAB_MASTER_SEED` (`soc-threathunt_student_master_seed`) và danh tính email sinh viên.
  - Cùng một giá trị `<C2PORT>` được bơm đồng bộ vào cả `attacker:listen.py` và `target:.local/bin/fixlocal.sh`. Sinh viên không thể sao chép đáp án `H5` của người khác vì mỗi máy lab có cổng C2 khác nhau.
- **Đối chiếu động không làm lộ IOC trong `prestop`:**
  - `target/_bin/prestop` không lưu cứng đáp án `H5` và không in giá trị cổng ra đầu ra chuẩn; thay vào đó script tự đọc `dport` thực tế từ `/var/log/netmon.log` rồi so khớp với `H5=` trong `/home/analyst/dieu-tra.txt` để xuất duy nhất cờ `H5_OK`.
- **Ẩn container kẻ tấn công (`TERMINALS 0`):**
  - Container `attacker` không mở terminal cho sinh viên, buộc người học phải thực hiện điều tra từ phía phòng thủ (`target`, `siem`, `defender`) thay vì đọc trực tiếp script của kẻ tấn công.
- **Chấm điểm gắn với kết quả thực thi thật:**
  - Tiêu chí `detection_rule` kiểm tra sự xuất hiện thực sự của cảnh báo trong `/var/ossec/logs/alerts/alerts.log` trên `siem` (không chỉ kiểm tra xem tệp `local_rules.xml` có được sửa hay không), buộc sinh viên phải viết luật đúng cú pháp, khớp bộ giải mã và khởi động lại `wazuh-manager` thành công.
  - Quyền `sudo` không cần mật khẩu trong `/etc/sudoers.d/labtainer-hunt` và `/etc/sudoers.d/labtainer-wazuh` được giới hạn theo danh sách nhị phân phục vụ chấm điểm và điều tra.

---

## 11. Tệp mã nguồn chính của bài

| Đường dẫn tương đối (từ `labs/soc-threathunt/`) | Mô tả vai trò |
| :--- | :--- |
| `config/start.config` | Định nghĩa mạng `SOC_NET` (`172.20.0.0/24`), 4 container (`target`, `attacker`, `siem`, `defender`), `GRADE_CONTAINER`, `LAB_MASTER_SEED` và cấu hình hiển thị/ẩn terminal |
| `config/parameter.config` | Khai báo tham số cá nhân hóa `C2PORT` (`RAND_REPLACE` trong dải `20000–65000`) đồng bộ giữa `target` và `attacker` |
| `config/about.txt` | Tóm tắt ngắn gọn nội dung và 3 pha nhiệm vụ của bài lab |
| `docs/read_first.txt` | Tài liệu hướng dẫn cho sinh viên: tổng quan, kiến thức nền, thông tin đăng nhập, yêu cầu 3 pha và gợi ý 3 cấp |
| `instr_config/goals.config` | Định nghĩa 8 goal chấm điểm (`h1`–`h5`, `detection_rule`, `contained`, `sla_ok`) |
| `instr_config/results.config` | Ánh xạ biểu thức trích xuất từ `target:prestop.stdout` và `siem:prestop.stdout` cùng 4 gợi ý `#CHECK_TRUE` cho `checkwork` |
| `attacker/listen.py` | Máy chủ TCP C2 đa luồng lắng nghe trên cổng cá nhân hóa `C2PORT` và ghi log kết nối |
| `attacker/_bin/fixlocal.sh` | Khởi chạy ngầm `listen.py` khi container `attacker` khởi động |
| `target/_bin/fixlocal.sh` | Cài đặt implant `/usr/local/bin/.sysmon`, script nhiễu lành tính `/usr/local/bin/netmon`, lịch `/etc/cron.d/sysmon`, cấu hình localfile & FIM cho `wazuh-agent`, tạo tài khoản `analyst` và phiếu `/home/analyst/dieu-tra.txt` |
| `target/_bin/prestop` | Script thu thập bằng chứng chấm điểm trên `target`: kiểm tra luật `iptables` (`CONTAINED`), kết nối SIEM (`SLA_OK`), đối chiếu động `H5` (`H5_OK`) và xuất phiếu `dieu-tra.txt` |
| `target/_bin/treataslocal` | Khai báo các dịch vụ cục bộ (`cron`, `wazuh-agent`) cho Labtainers |
| `siem/_bin/prestop` | Script kiểm tra `/var/ossec/logs/alerts/alerts.log` trên `siem` để xác nhận luật Wazuh đã nổ cảnh báo (`DETECTION_OK`) |
| `siem/_bin/fixlocal.sh` | Script khởi tạo cục bộ trên `siem` (trống, trả về mã thoát `0`) |
| `defender/_bin/student_startup.sh` | Chờ socket X11 sẵn sàng và tự động mở Firefox tới Wazuh Dashboard (`https://172.20.0.20`) |
| `dockerfiles/Dockerfile.soc-threathunt.*.student` | 4 Dockerfile xây dựng môi trường cho `attacker`, `defender`, `siem` (từ ảnh `soc-wazuh:latest`) và `target` (cài `cron`, `iproute2`, `iptables`, `wazuh-agent`) |
