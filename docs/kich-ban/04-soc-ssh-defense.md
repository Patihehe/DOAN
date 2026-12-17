# Bài 4 — Chặng 1: `soc-ssh-defense` — Điều tra & Ứng phó sự cố xâm nhập SSH

## 1. Thông tin chung

| Thuộc tính | Chi tiết |
| :--- | :--- |
| **Mã bài lab** | `soc-ssh-defense` |
| **Chặng** | Chặng 1 — Điều tra & Ứng phó sự cố (Incident Investigation & Response) |
| **Thời lượng ước tính** | 45 – 60 phút |
| **Độ khó** | Trung bình (Intermediate) |
| **Số container** | 4 container (`attacker`, `target`, `siem`, `defender`) trên mạng phẳng `SOC_NET` (`172.20.0.0/24`) |
| **Kỹ năng chính** | Giám sát SIEM Wazuh thời gian thực, phân tích log SSH (`/var/log/auth.log`), phân biệt sự kiện thất bại (brute-force) và xâm nhập thành công, săn tìm cơ chế duy trì quyền truy cập (persistence), cô lập mạng bằng `iptables`, dọn dẹp backdoor/cronjob và khóa tài khoản bị xâm phạm |
| **MITRE ATT&CK** | `T1110.001` (Brute Force: Password Guessing), `T1078.003` (Valid Accounts: Local Accounts), `T1098.004` (Account Manipulation: SSH Authorized Keys), `T1053.003` (Scheduled Task/Job: Cron) |

---

## 2. Mục tiêu học tập

Sau khi hoàn thành bài lab, người học có khả năng:

1. **Vận hành đường ống SIEM thực tế (end-to-end):** Quan sát sự kiện phát sinh từ máy chủ nạn nhân (`wazuh-agent`) đẩy về `wazuh-manager`, lập chỉ mục trên `wazuh-indexer` và hiển thị cảnh báo theo thời gian thực trên Wazuh Dashboard.
2. **Phân biệt nhiễu cảnh báo và dấu hiệu xâm nhập thực sự:** Không bị đánh lừa bởi khối lượng lớn cảnh báo đăng nhập thất bại (`Failed password`) vào một tài khoản mồi nhử; biết cách lọc và phát hiện sự kiện đăng nhập thành công (`Accepted password`) có mức cảnh báo thấp hơn nhưng nguy hiểm hơn.
3. **Điều tra hiện trường từ xa trên máy chủ Linux:** Truy cập máy chủ nạn nhân qua SSH từ trạm phân tích, thu thập dấu vết cài cắm (IOC) ở cả hai lớp duy trì quyền truy cập (SSH authorized keys và cronjob).
4. **Thực hiện ứng phó sự cố đúng trình tự chuẩn SOC:** Áp dụng nguyên tắc **Cô lập trước — Dọn dẹp sau (Containment before Eradication)** để ngăn kẻ tấn công tự động tái cài đặt backdoor, sau đó loại bỏ hoàn toàn các lớp persistence và khóa tài khoản bị lộ.
5. **Bước đầu nhận diện luật tương quan (Correlation Rule) trong Wazuh:** Hiểu cách SIEM gom nhiều sự kiện đơn lẻ thành một cảnh báo mức cao hơn, tạo nền tảng cho Chặng 2 (Detection Engineering).

---

## 3. Bối cảnh & câu chuyện tại Công ty X

Sau khi làm quen với việc đọc và đối chiếu log tĩnh ở Chặng 0, người học bước vào **ca trực SOC thực tế đầu tiên** tại **Công ty X** (hạ tầng mạng nội bộ `172.20.0.0/24`).

Hệ thống giám sát tập trung Wazuh (`siem` — `172.20.0.20`) bắt đầu phát sinh liên tiếp các cảnh báo về chuỗi đăng nhập SSH thất bại dồn dập nhắm vào máy chủ Linux nội bộ `target` (`172.20.0.10`). Từ trạm làm việc chuyên dụng `defender` (`172.20.0.30`), chuyên viên SOC (người học) nhận nhiệm vụ:

- Kiểm tra cảnh báo trên Wazuh Dashboard để xác định nguồn tấn công, phân biệt tài khoản chỉ bị dò mật khẩu với tài khoản thực sự đã bị xâm nhập.
- Kết nối SSH sang máy chủ `target` (mô phỏng môi trường thực tế không có màn hình console trực tiếp) để kiểm tra mức độ bị chiếm quyền và các cơ chế duy trì truy cập mà kẻ tấn công đã cài cắm.
- Lập phiếu điều tra ghi nhận đầy đủ các chỉ số xâm nhập (IOC), đồng thời thực thi quy trình ứng phó triệt để (chặn nguồn tấn công, gỡ sạch cửa hậu, khóa tài khoản bị chiếm) mà không làm gián đoạn dịch vụ SSH hợp lệ của hệ thống.

---

## 4. Kiến trúc hệ thống

Toàn bộ bài lab triển khai trên một mạng phẳng duy nhất `SOC_NET` (`172.20.0.0/24`, Gateway `172.20.0.101`). Bảng phân bổ 4 container như sau:

| Tên container | Địa chỉ IP | Vai trò | Hiển thị / Ẩn | Dịch vụ & thành phần chính |
| :--- | :--- | :--- | :--- | :--- |
| `attacker` | `172.20.0.5` | Máy kẻ tấn công tự động | Ẩn (`TERMINALS 0`) | Script tấn công chạy nền `attack.sh` (sử dụng `sshpass`, `openssh-client`), tự động dò mật khẩu và tái cài đặt persistence theo chu kỳ |
| `target` | `172.20.0.10` | Máy chủ Linux nạn nhân & **Container chấm điểm** (`GRADE_CONTAINER`) | Ẩn (`TERMINALS 0`) | `sshd` (bật xác thực mật khẩu), `cron`, `wazuh-agent` kết nối tới `172.20.0.20`; chứa tài khoản `alice`, `emp<EMPID>`, `analyst` (quyền `sudo`) |
| `siem` | `172.20.0.20` | Máy chủ SIEM tập trung | Hiển thị (`TERMINALS 1`) | Bộ Wazuh đầy đủ cài sẵn từ ảnh chung `soc-wazuh:latest` (`wazuh-indexer`, `wazuh-manager`, `wazuh-dashboard`), múi giờ `Asia/Ho_Chi_Minh` |
| `defender` | `172.20.0.30` | Trạm làm việc của SOC Analyst | Hiển thị (`TERMINALS 1`, `X11 YES`) | Trình duyệt Firefox tự động mở Wazuh Dashboard (`https://172.20.0.20`) và `openssh-client` để SSH sang `target` |

```mermaid
flowchart LR
    subgraph SOC_NET["Mạng nội bộ Công ty X — SOC_NET (172.20.0.0/24)"]
        ATK["attacker (172.20.0.5) — Ẩn"]
        TGT["target (172.20.0.10) — Ẩn / GRADE_CONTAINER"]
        SIEM["siem (172.20.0.20) — Wazuh Stack"]
        DEF["defender (172.20.0.30) — Trạm Analyst (X11)"]

        ATK -->|"1. Brute-force SSH & cài persistence (TCP 22)"| TGT
        TGT -->|"2. wazuh-agent đẩy log auth.log (TCP 1514/1515)"| SIEM
        DEF -->|"3. Xem cảnh báo trên Firefox (HTTPS 443)"| SIEM
        DEF -->|"4. Điều tra & ứng phó từ xa qua SSH (TCP 22)"| TGT
    end
```

---

## 5. Cơ chế tự động & luồng sự kiện

Khác với các bài nạp log giả lập ở Chặng 0, `soc-ssh-defense` **không dùng script seed dữ liệu tĩnh**. Toàn bộ dữ liệu trên SIEM được tạo ra từ luồng tấn công thật và đường ống thu thập log thật.

### 5.1. Khởi tạo môi trường (t = 0)

- **`siem`:** Script `/entrypoint.sh` cấp lại quyền sở hữu cho các thư mục của `wazuh-indexer` và `wazuh-dashboard`, xóa trạng thái agent cũ (`client.keys`, `rids/*`, `agents-timestamp`) rồi khởi chạy `systemd`. Vì sử dụng ảnh chung `soc-wazuh:latest` đã cài sẵn `/var/ossec`, hệ thống chỉ cần khoảng 1–2 phút để các dịch vụ Wazuh khởi động hoàn tất (script `siem/_bin/fixlocal.sh` chỉ kích hoạt `wazuh-setup.sh` cài offline trong trường hợp dự phòng khi chưa có `/var/ossec`).
- **`target`:** Script `target/_bin/fixlocal.sh` tạo 3 tài khoản cục bộ:
  - `alice`: tài khoản có mật khẩu mạnh (đóng vai trò mục tiêu bị dò mật khẩu).
  - `emp<EMPID>`: tài khoản nhân viên có mật khẩu yếu (mục tiêu bị xâm nhập thực sự, `<EMPID>` được sinh ngẫu nhiên theo từng sinh viên).
  - `analyst`: tài khoản của chuyên viên SOC (mật khẩu `analyst`, thuộc nhóm `sudo`), đồng thời tạo sẵn khung phiếu điều tra `/home/analyst/dieu-tra.txt` với 5 trường `C1=` đến `C5=`.
  - Bật `PasswordAuthentication yes` trong `/etc/ssh/sshd_config` và khởi động lại `sshd`. Dịch vụ `wazuh-agent` (đã trỏ sẵn `WAZUH_MANAGER=172.20.0.20`) tự động đăng ký với `siem`.
- **`defender`:** Script `defender/_bin/student_startup.sh` chờ X11 socket sẵn sàng rồi tự động khởi chạy Firefox mở địa chỉ `https://172.20.0.20`.
- **`attacker`:** Script `attacker/_bin/fixlocal.sh` chạy nền `attack.sh` bằng `setsid` (tách khỏi phiên khởi tạo, ghi log ra `/home/ubuntu/attack.log`).

### 5.2. Kịch bản tấn công & nhiễu nền theo trình tự thời gian

Sau khi chờ cổng TCP 22 trên `target` mở (tối đa 60 lần kiểm tra, mỗi lần cách 2 giây), `attacker/attack.sh` bước vào vòng lặp vô hạn:

1. **Pha 1 — Brute-force tạo nhiễu vào tài khoản `alice` (~11 giây):** Kẻ tấn công thử lần lượt 11 mật khẩu phổ biến (danh sách mật khẩu yếu) vào `alice@target` bằng xác thực mật khẩu, mỗi lần cách nhau 1 giây. Do `alice` đặt mật khẩu mạnh, **mọi lần thử đều thất bại**. Chuỗi sự kiện này liên tục tạo cảnh báo mật độ cao trên Wazuh, đóng vai trò nhiễu nền đánh lạc hướng.
2. **Pha 2 — Xâm nhập tài khoản hợp lệ `emp<EMPID>`:** Ngay sau vòng dò `alice`, kẻ tấn công xác thực SSH vào `emp<EMPID>@target` bằng mật khẩu yếu đã lộ và **đăng nhập thành công**.
3. **Pha 3 — Cài đặt / tái cài đặt persistence (2 lớp):** Khi đăng nhập thành công, kẻ tấn công thực thi lệnh từ xa qua SSH để đảm bảo cả 2 lớp duy trì quyền truy cập luôn tồn tại:
   - **Lớp 1 (SSH Key Backdoor):** Tạo thư mục `~/.ssh` (quyền `700`), kiểm tra `~/.ssh/authorized_keys` của `emp<EMPID>`; nếu chưa có khóa mang nhãn định danh `backdoor-<BKDR>@attacker` thì chèn thêm khóa công khai trái phép vào.
   - **Lớp 2 (Cronjob Beacon):** Tạo tệp script ẩn `/tmp/.beacon<BKDR>.sh` (nội dung an toàn dạng placeholder không thực thi mã độc thật) và ghi lịch chạy định kỳ mỗi phút (`* * * * *`) vào crontab của `emp<EMPID>`.
4. **Pha 4 — Nghỉ 20 giây rồi lặp lại:** Sau khi ngủ 20 giây, toàn bộ chu kỳ (Pha 1 → Pha 3) chạy lại. Nếu người học xóa backdoor và cronjob nhưng chưa chặn `172.20.0.5` hoặc chưa khóa `emp<EMPID>`, kẻ tấn công sẽ lập tức cài lại cả hai lớp persistence ở chu kỳ kế tiếp.

```mermaid
sequenceDiagram
    participant ATK as attacker (172.20.0.5)
    participant TGT as target (172.20.0.10)
    participant SIEM as siem (172.20.0.20)
    participant DEF as defender (172.20.0.30)

    Note over ATK,SIEM: Khởi tạo: target bật sshd + wazuh-agent; siem chạy Wazuh stack; defender mở Firefox

    loop Chu kỳ lặp mỗi ~31 giây (cho đến khi bị chặn/khóa)
        ATK->>TGT: Thử 11 mật khẩu yếu vào alice@target (1s/lần)
        TGT-->>ATK: Authentication failed (11 lần)
        TGT->>SIEM: Gửi log Failed password (rule 5716 -> tương quan 5720)

        ATK->>TGT: Đăng nhập SSH vào emp<EMPID>@target
        TGT-->>ATK: Accepted password (thành công)
        TGT->>SIEM: Gửi log Accepted password (rule 5715)

        ATK->>TGT: Cài/tái cài authorized_keys (backdoor-<BKDR>@attacker) & cron (.beacon<BKDR>.sh)
    end

    DEF->>SIEM: Analyst lọc cảnh báo trên Wazuh Dashboard (HTTPS)
    DEF->>TGT: SSH analyst@target -> Kiểm tra authorized_keys & crontab
    DEF->>TGT: Cô lập (iptables DROP 172.20.0.5) -> Gỡ key & cron -> Khóa emp<EMPID>
    DEF->>TGT: Điền phiếu ~/dieu-tra.txt
```

---

## 6. Nguồn log & dấu vết (IOC) mà người học quan sát được

### 6.1. Nguồn log & tệp hiện trường

| Vị trí | Đường dẫn / Lệnh kiểm tra | Nội dung & dấu vết (IOC) quan sát được |
| :--- | :--- | :--- |
| `target` | `/var/log/auth.log` | Dòng `Failed password for alice from 172.20.0.5 ...` lặp dày đặc và dòng `Accepted password for emp<EMPID> from 172.20.0.5 ...` |
| `target` | `/home/emp<EMPID>/.ssh/authorized_keys` | Khóa công khai SSH trái phép có comment kết thúc bằng `backdoor-<BKDR>@attacker` |
| `target` | `sudo crontab -u emp<EMPID> -l` (lưu tại `/var/spool/cron/crontabs/emp<EMPID>`) | Lịch chạy `* * * * * /bin/bash /tmp/.beacon<BKDR>.sh` |
| `target` | `/tmp/.beacon<BKDR>.sh` | Tệp script ẩn được cronjob gọi mỗi phút (mang chung số hiệu `<BKDR>` với SSH key) |
| `siem` | `/var/ossec/logs/alerts/alerts.log` (và index `wazuh-alerts-*` trên Dashboard) | Cảnh báo đã qua phân tích từ `wazuh-manager` đối với các sự kiện SSH từ `172.20.0.5` |

### 6.2. Các trường Wazuh & Rule ID liên quan

Trên Wazuh Dashboard (**Threat Hunting / Discover**, index `wazuh-alerts-*`), người học khai thác các trường chính:

- `data.srcip`: địa chỉ IP nguồn kết nối (`172.20.0.5`).
- `data.dstuser`: tài khoản đích đang bị dò (`alice`) hoặc bị đăng nhập thành công (`emp<EMPID>`).
- `rule.id`, `rule.level`, `rule.description`: mã luật, mức độ nghiêm trọng và mô tả cảnh báo.
- `agent.name`, `full_log`: tên máy chủ bị tác động (`target`) và dòng log gốc từ `/var/log/auth.log`.

Các luật mặc định của Wazuh (`sshd`) thường xuất hiện trong kịch bản:

| Wazuh Rule ID | Mức độ (`rule.level`) | Mô tả điển hình | Ý nghĩa trong bài lab |
| :--- | :---: | :--- | :--- |
| `5716` | 5 | `sshd: authentication failed.` | Mỗi lần kẻ tấn công thử sai mật khẩu vào tài khoản `alice` |
| `5720` | 10 | `sshd: Multiple authentication failures.` | **Luật tương quan (Correlation Rule)** gom nhiều sự kiện `5716` liên tiếp thành cảnh báo brute-force mức cao — điểm nhấn kết nối sang Chặng 2 |
| `5715` | 3 | `sshd: authentication succeeded.` | Dấu hiệu xâm nhập thành công vào tài khoản `emp<EMPID>` từ `172.20.0.5` (mức thấp nên dễ bị bỏ sót nếu chỉ lọc theo mức độ cao) |
| `5503` / `5551` | 5 / 10 | `PAM: User login failed.` / `Multiple failed logins...` | Cảnh báo bổ sung từ tầng PAM song hành với log `sshd` |

---

## 7. Nhiệm vụ của người học theo từng pha/phần

### Pha 1 — Chuẩn bị & tiếp cận hệ thống

1. Trên trạm `defender`, truy cập Wazuh Dashboard tại `https://172.20.0.20` (chấp nhận chứng chỉ tự ký nếu Firefox cảnh báo) bằng tài khoản quản trị mặc định của ảnh `soc-wazuh`. Nếu hệ thống đang khởi động, chờ 1–2 phút rồi tải lại trang.
2. Từ terminal trên `defender`, mở phiên SSH sang máy chủ nạn nhân:
   ```bash
   ssh analyst@target
   ```
   (mật khẩu: `analyst`). Mọi thao tác ghi phiếu điều tra và ứng phó đều thực hiện trên `target`.

### Pha 2 — Điều tra & ghi phiếu (`~/dieu-tra.txt` trên `target`)

1. Lọc sự kiện trên Wazuh Dashboard (`wazuh-alerts-*`) để phân biệt đăng nhập thất bại (`Failed password`) và thành công (`Accepted password`), xác định:
   - Octet cuối của IP kẻ tấn công (`172.20.0.X`).
   - Mã số tài khoản bị chiếm (`emp<EMPID>`).
   - Tài khoản bị dò brute-force liên tục (trắc nghiệm: `1 = emp<id>`, `2 = alice`, `3 = analyst`, `4 = root`).
2. Trên `target`, kiểm tra hiện trường của tài khoản bị chiếm để tìm đủ các lớp persistence và số hiệu implant `<BKDR>`:
   ```bash
   sudo cat /home/emp<EMPID>/.ssh/authorized_keys
   sudo crontab -u emp<EMPID> -l
   ```
3. Mở tệp mẫu có sẵn `/home/analyst/dieu-tra.txt` (`nano ~/dieu-tra.txt`) và điền **5 dòng** theo đúng định dạng `Cx=<số>`:
   ```text
   C1=<octet cuối IP kẻ tấn công>
   C2=<phần số EMPID của tài khoản bị chiếm>
   C3=<số lựa chọn tài khoản bị brute-force>
   C4=<số hiệu implant BKDR>
   C5=<tổng số lớp persistence phát hiện được>
   ```

### Pha 3 — Ứng phó sự cố (đúng thứ tự)

Thực hiện trên `target` (qua `ssh analyst@target`) theo trình tự **Cô lập trước — Dọn dẹp sau**:

1. **Chặn IP kẻ tấn công (Containment):**
   ```bash
   sudo iptables -A INPUT -s 172.20.0.5 -j DROP
   ```
2. **Gỡ bỏ SSH key backdoor (Eradication — Lớp 1):** Xóa dòng chứa `backdoor-<BKDR>@attacker` trong `/home/emp<EMPID>/.ssh/authorized_keys` (hoặc dọn sạch tệp nếu không có khóa hợp lệ khác).
3. **Xóa cronjob độc hại (Eradication — Lớp 2):**
   ```bash
   sudo crontab -u emp<EMPID> -r
   ```
   (và có thể xóa tệp `/tmp/.beacon<BKDR>.sh`).
4. **Khóa tài khoản bị xâm phạm:**
   ```bash
   sudo passwd -l emp<EMPID>
   ```
5. **Kiểm chứng:** Xác nhận lại `sudo iptables -S`, `authorized_keys`, `crontab`, trạng thái khóa trong `/etc/shadow`, đồng thời đảm bảo kết nối SSH từ `defender` (`172.20.0.30`) vẫn hoạt động bình thường.

### Pha 4 — Khám phá mở rộng (không chấm điểm) & nộp bài

- Trên Wazuh Dashboard, tìm cảnh báo mô tả `"Multiple authentication failures"` và ghi nhận `rule.id` (`5720`) để hiểu cơ chế gom nhóm cảnh báo trước khi sang Chặng 2.
- Chạy `checkwork` trên máy host Labtainers để kiểm tra tiến độ (mục tiêu đạt `q1`..`q5` và `incident_resolved = Y`), sau đó chạy `stoplab` để nộp bài.

---

## 8. Cơ chế chấm điểm tự động

### 8.1. Cách `prestop` và `results.config` hoạt động

- Container chấm điểm được khai báo là `GRADE_CONTAINER target` trong `config/start.config`.
- Khi người học chạy `checkwork` hoặc `stoplab`, Labtainers thực thi script `target/_bin/prestop` trên `target` và thu toàn bộ đầu ra chuẩn vào luồng `target:prestop.stdout`. Để `prestop` chạy lệnh đặc quyền không cần nhập mật khẩu (`sudo -n`), Dockerfile của `target` cấu hình sẵn `/etc/sudoers.d/labtainer-iptables` cấp quyền `NOPASSWD` cho nhóm `%sudo` với các lệnh `iptables`, `iptables-save`, `cat`, `crontab`, `grep`, `passwd`. Tệp `target/_bin/treataslocal` đăng ký `iptables` và `iptables-save` chạy cục bộ.
- `target/_bin/prestop` lần lượt xuất ra:
  1. Chuỗi đánh dấu `PRESTOP_MARKER` (dùng làm điều kiện bảo vệ để tránh trường hợp `prestop` lỗi hoặc rỗng khiến các tiêu chí phủ định đạt sai).
  2. Luật tường lửa hiện hành (`sudo -n iptables -S`).
  3. Nhật ký xác thực (`/var/log/auth.log`).
  4. Tệp `authorized_keys`, nội dung `crontab -l` và dòng `/etc/shadow` của mọi tài khoản có thư mục `/home/emp*`.
  5. Nội dung phiếu điều tra `/home/analyst/dieu-tra.txt`.
- Ngoài ra, `siem/_bin/prestop` cũng xuất 50 dòng cảnh báo gần nhất liên quan `172.20.0.5` và danh sách agent (`agent_control -l`) phục vụ giảng viên đối chiếu khi cần, không dùng trực tiếp để tính điểm.
- `instr_config/results.config` trích xuất 5 giá trị số `_c1`..`_c5` bằng regex nhóm (`C1\s*=\s*([0-9]+)`...) và 5 cờ boolean (`_marker`, `_blocked`, `_backdoor`, `_cron`, `_locked`) từ `target:prestop.stdout`. Đồng thời file này định nghĩa 4 mục gợi ý `checkwork` (`cw_blocked`, `cw_backdoor`, `cw_cron`, `cw_locked`) với chú thích `#CHECK_TRUE` / `#CHECK_FALSE` để báo lỗi cụ thể cho sinh viên khi còn thiếu bước ứng phó.

### 8.2. Bảng tiêu chí chấm điểm (`instr_config/goals.config`)

Bài lab đã chủ đích loại bỏ các tiêu chí "tự động đúng" (như agent kết nối hay SIEM có cảnh báo) để chỉ chấm những hành động mà người học thực sự thực hiện.

| Tên goal | Nhóm | Điều kiện đạt trong `goals.config` | Nơi kiểm tra & regex trích xuất (`results.config`) |
| :--- | :--- | :--- | :--- |
| `q1` | Điều tra | `_c1 == 5` (`integer_equal : answer=5`) | `target:prestop.stdout` — `C1\s*=\s*([0-9]+)` (từ `/home/analyst/dieu-tra.txt`) |
| `q2` | Điều tra | `_c2 == parameter.EMPID` (`integer_equal`) | `target:prestop.stdout` — `C2\s*=\s*([0-9]+)` |
| `q3` | Điều tra | `_c3 == 2` (`integer_equal : answer=2`, tức `alice`) | `target:prestop.stdout` — `C3\s*=\s*([0-9]+)` |
| `q4` | Điều tra | `_c4 == parameter.BKDR` (`integer_equal`) | `target:prestop.stdout` — `C4\s*=\s*([0-9]+)` |
| `q5` | Điều tra | `_c5 == 2` (`integer_equal : answer=2`, đủ 2 lớp) | `target:prestop.stdout` — `C5\s*=\s*([0-9]+)` |
| `blocked_attacker` | Ứng phó | `_blocked` là đúng | `target:prestop.stdout` (`iptables -S`) khớp `172\.20\.0\.5(/32)? -j (DROP\|REJECT)` |
| `backdoor_key_removed` | Ứng phó | `_marker and_not _backdoor` | Có `PRESTOP_MARKER` và không còn chuỗi `backdoor-[0-9]+@attacker` trong `authorized_keys` của `emp*` |
| `malicious_cron_removed` | Ứng phó | `_marker and_not _cron` | Có `PRESTOP_MARKER` và không còn chuỗi `\.beacon` trong `crontab` của `emp*` |
| `account_secured` | Ứng phó | `_locked` là đúng | `target:prestop.stdout` (`/etc/shadow`) khớp `emp[0-9]+:[!*]` |
| `incident_resolved` | **Mục tiêu tổng** | `_blocked and _locked and _marker and_not _backdoor and_not _cron` | Tổng hợp đầy đủ cả 4 yêu cầu ứng phó trên `target` |

---

## 9. Bẫy thường gặp & điểm nhấn sư phạm

1. **Bẫy "tài khoản bị dò nhiều nhất là tài khoản bị chiếm":** Trên Wazuh Dashboard, cảnh báo brute-force vào `alice` nổi bật với số lượng lớn và mức độ cao (`rule.level: 10`), trong khi sự kiện xâm nhập thành công vào `emp<EMPID>` chỉ ở mức thấp (`rule.level: 3`). Nếu người học chỉ lọc cảnh báo mức cao hoặc nhìn lướt qua, họ sẽ chọn sai `C2`/`C3` và bỏ qua tài khoản bị chiếm thật sự.
2. **Bẫy sai thứ tự ứng phó (dọn dẹp trước khi cô lập):** Vì `attacker/attack.sh` lặp lại chu kỳ sau mỗi ~20 giây, nếu người học xóa `authorized_keys` và `crontab` trước khi chặn `172.20.0.5` bằng `iptables` (hoặc khóa `emp<EMPID>`), backdoor và cronjob sẽ tự động mọc lại ngay trước khi chạy `checkwork`.
3. **Bẫy bỏ sót lớp persistence thứ hai:** Kẻ tấn công cài đồng thời 2 lớp độc lập (SSH key và cronjob). Người học chỉ kiểm tra `~/.ssh/authorized_keys` mà quên kiểm tra `crontab` (hoặc ngược lại) sẽ trả lời sai `C5` và không đạt `incident_resolved`. Việc cả hai lớp cùng chứa chung số `<BKDR>` cũng rèn kỹ năng liên kết bằng chứng (attribution/correlation) trên máy chủ.
4. **Bẫy thao tác nhầm container:** Do `target` không có cửa sổ terminal riêng (`TERMINALS 0`), một số người học tạo tệp `~/dieu-tra.txt` ngay trên `defender` thay vì SSH sang `target`, dẫn đến `prestop` trên `target` không đọc được đáp án.
5. **Bẫy cấu hình tường lửa quá rộng:** Nếu chặn nhầm dải mạng `172.20.0.0/24` hoặc đặt chính sách mặc định `DROP` cho `INPUT` mà không cho phép `172.20.0.30`, người học sẽ tự cắt đứt phiên SSH của chính mình từ `defender` và làm gián đoạn kết nối `wazuh-agent` tới `siem`.
6. **Điểm nhấn sư phạm về thiết kế chấm điểm & liên kết chặng:** Việc sử dụng `PRESTOP_MARKER` kết hợp `and_not` là mẫu thiết kế chống false-positive trong Labtainers; đồng thời mục đọc thêm về luật tương quan (`rule.id: 5720`) chuyển tiếp tự nhiên sang tư duy viết luật phát hiện ở Chặng 2.

---

## 10. Cơ chế chống gian lận & cá nhân hóa

Cấu hình cá nhân hóa được định nghĩa trong `config/parameter.config`, sử dụng seed gốc `LAB_MASTER_SEED soc-ssh-defense_student_master_seed` kết hợp địa chỉ email của từng sinh viên để sinh giá trị riêng biệt cho mỗi lần triển khai:

| Tham số | Kiểu sinh | Phạm vi | Tệp bị thay thế | Tác dụng chống gian lận |
| :--- | :--- | :--- | :--- | :--- |
| `EMPID` | `RAND_REPLACE` | `1000` – `9999` | `target:.local/bin/fixlocal.sh` và `attacker:attack.sh` | Mỗi sinh viên có một tài khoản nạn nhân `emp<EMPID>` khác nhau trên `target` và trong kịch bản tấn công; đáp án `C2` (`q2`) chấm trực tiếp theo `parameter.EMPID`. |
| `BKDR` | `RAND_REPLACE` | `100` – `999` | `attacker:attack.sh` | Mỗi sinh viên có một mã số implant riêng xuất hiện đồng nhất trong comment SSH key (`backdoor-<BKDR>@attacker`) và tên script cron (`/tmp/.beacon<BKDR>.sh`); đáp án `C4` (`q4`) chấm trực tiếp theo `parameter.BKDR`. |

Ngoài cá nhân hóa tham số, bài lab còn áp dụng cơ chế chống gian lận ở thiết kế vận hành và chấm điểm:
- `attacker` chạy ẩn (`TERMINALS 0`), sinh viên không thể xem trực tiếp mã nguồn kịch bản tấn công để lấy đáp án mà phải điều tra qua SIEM và hiện trường `target`.
- Kết hợp `PRESTOP_MARKER` với toán tử `and_not` ngăn chặn việc vô hiệu hóa script kiểm tra để ăn gian các tiêu chí phủ định (`backdoor_key_removed`, `malicious_cron_removed`).

---

## 11. Tệp mã nguồn chính của bài

Tất cả đường dẫn bên dưới tính tương đối từ thư mục `labs/soc-ssh-defense/`:

- `config/start.config`: Khai báo mạng `SOC_NET` (`172.20.0.0/24`), 4 container (`target`, `attacker`, `siem`, `defender`), ánh xạ host, cấu hình terminal/X11 và `GRADE_CONTAINER target`.
- `config/parameter.config`: Cấu hình sinh tham số cá nhân hóa `EMPID` (1000–9999) và `BKDR` (100–999) chèn vào các script khi dựng lab.
- `config/about.txt`: Mô tả tóm tắt nội dung bài lab hiển thị trong danh mục Labtainers.
- `docs/read_first.txt`: Tài liệu hướng dẫn sinh viên (thông tin đăng nhập, 5 câu hỏi điều tra, 3 cấp gợi ý, quy trình ứng phó và phần đọc thêm về luật tương quan).
- `instr_config/goals.config`: Định nghĩa 10 tiêu chí chấm điểm (`q1`–`q5`, 4 mục ứng phó thành phần và mục tiêu tổng `incident_resolved`).
- `instr_config/results.config`: Quy tắc regex trích xuất dữ liệu từ `target:prestop.stdout` và 4 thông điệp gợi ý cho `checkwork`.
- `attacker/attack.sh`: Kịch bản tấn công tự động (brute-force `alice`, đăng nhập `emp<EMPID>`, cài đặt và tái cài đặt 2 lớp persistence theo chu kỳ).
- `attacker/_bin/fixlocal.sh`: Khởi chạy nền `attack.sh` qua `setsid` ngay khi container `attacker` khởi động.
- `target/_bin/fixlocal.sh`: Tạo tài khoản `alice`, `emp<EMPID>`, `analyst`, khởi tạo phiếu `/home/analyst/dieu-tra.txt` và bật xác thực mật khẩu cho `sshd`.
- `target/_bin/prestop`: Thu thập bằng chứng trạng thái hệ thống trên `target` (`PRESTOP_MARKER`, `iptables -S`, `auth.log`, `authorized_keys`, `crontab`, `/etc/shadow`, `dieu-tra.txt`) để chấm điểm.
- `target/_bin/treataslocal`: Khai báo lệnh `iptables` và `iptables-save` chạy cục bộ trong Labtainers.
- `defender/_bin/student_startup.sh`: Chờ X11 sẵn sàng và tự động mở Firefox tới Wazuh Dashboard (`https://172.20.0.20`).
- `siem/_bin/fixlocal.sh` & `siem/wazuh-setup.sh`: Cơ chế dự phòng cài đặt Wazuh offline nếu container chưa có sẵn `/var/ossec`.
- `siem/_bin/prestop`: Xuất 50 dòng cảnh báo gần nhất liên quan `172.20.0.5` và danh sách Wazuh agent phục vụ đối chiếu.
- `dockerfiles/Dockerfile.soc-ssh-defense.{attacker,target,siem,defender}.student`: Định nghĩa dựng 4 ảnh container (cài `sshpass` trên `attacker`; `cron`, `wazuh-agent` và sudoers `NOPASSWD` trên `target`; kế thừa `soc-wazuh:latest` cùng `/entrypoint.sh` và override `systemd` trên `siem`; `openssh-client` trên `defender`).
