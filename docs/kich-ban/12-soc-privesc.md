# Bài 12 — Chặng 4 (Flagship IR): `soc-privesc` — Điều tra sự cố đa giai đoạn, Lấp lỗ hổng phát hiện & Hardening

## 1. Thông tin chung

| Thuộc tính | Chi tiết |
| :--- | :--- |
| **Mã bài lab** | `soc-privesc` (tên nội bộ lộ trình mở rộng: Bài 17) |
| **Chặng** | Chặng 4 — Flagship Incident Response (Tổng hợp điều tra, ứng phó, phát hiện & gia cố) |
| **Thời lượng ước tính** | ~145 – 150 phút (có thể chia 2 buổi: Pha 1–2 và Pha 3–5; chưa tính ~22–28 phút chờ hệ thống khởi tạo và hoàn tất chuỗi sự kiện tự động) |
| **Độ khó** | Khó nhất (Advanced / Flagship) |
| **Số container** | 4 container (`target`, `attacker`, `siem`, `defender`) trên mạng `SOC_NET` (`172.20.0.0/24`) |
| **Kỹ năng chính** | Điều tra sự cố hai chiều từ một cảnh báo đơn lẻ; dựng timeline toàn cảnh 7 giai đoạn; ứng phó theo vòng đời NIST SP 800-61 (cách ly mạng, gỡ bỏ đa lớp persistence, dọn tạo tác); lập bản đồ phủ phát hiện (Detection Coverage Map); viết và kiểm thử 3 luật Wazuh (tần suất cửa sổ dài, CDB list, ngoại lệ theo cặp user–lệnh); hardening chủ động (Linux capabilities, `sudoers`, `sshd`); viết báo cáo IR cho ban giám đốc |
| **MITRE ATT&CK** | `T1110` (Brute Force / Password Spraying), `T1078` (Valid Accounts), `T1548` (Abuse Elevation Control Mechanism — SUID & Sudo), `T1003` (OS Credential Dumping), `T1136` / `T1136.001` (Create Account: Local Account), `T1098` (Account Manipulation — SSH Authorized Keys), `T1053` (Scheduled Task/Job: Cron), `T1021` (Remote Services — SSH) |

---

## 2. Mục tiêu học tập

Sau khi hoàn thành bài lab, người học có khả năng:

1. **Điều tra hai chiều và dựng timeline toàn cảnh 7 giai đoạn**: Từ một cảnh báo mức cao duy nhất trên Wazuh, biết lùi về trước để tìm điểm xâm nhập ban đầu (dò mật khẩu rải chậm, truy cập hợp lệ, trinh sát quyền) và tiến về sau để xác định kẻ tấn công đã đánh cắp dữ liệu gì, đã quay lại sử dụng cửa sau hay chưa.
2. **Ánh xạ hành vi sự cố sang khung MITRE ATT&CK**: Gán đúng mã kỹ thuật chính cho từng giai đoạn trong chuỗi xâm nhập.
3. **Ứng phó sự cố đúng trình tự vòng đời NIST SP 800-61**: Thực hiện cách ly mạng (`Containment`) trước khi tiến hành gỡ bỏ (`Eradication`) 2 đường leo thang đặc quyền, toàn bộ 4 lớp duy trì quyền truy cập (persistence), khóa tài khoản foothold và dọn sạch tạo tác dữ liệu nhạy cảm bị sao chép.
4. **Lập bản đồ phủ phát hiện (Detection Coverage Map)**: Đối chiếu từng giai đoạn của sự cố với bộ luật Wazuh nguyên trạng để chỉ ra chính xác các điểm mù của SIEM.
5. **Viết và kiểm chứng luật phát hiện lấp lỗ hổng (Detection Engineering)**: Xây dựng 3 luật Wazuh (`L1`, `L2`, `L3`) kèm CDB list và luật ngoại lệ có căn cứ, đạt recall 100% và kiểm soát báo động giả (False Positive) trên cả tập phát triển lẫn tập kiểm tra ẩn.
6. **Thực hiện hardening chủ động (Variant Analysis)**: Rà soát và đóng các đường leo quyền/duy trì cùng loại mà kẻ tấn công **chưa** kịp khai thác (Linux capabilities ngoài SUID, cấu hình `sudo` dư thừa trên tài khoản khác, cấu hình đăng nhập `root` từ xa của `sshd`) mà không làm hỏng quyền vận hành hợp lệ.
7. **Soạn thảo báo cáo IR hoàn chỉnh**: Trình bày báo cáo sự cố theo khung rút gọn NIST SP 800-61 phục vụ cả ban giám đốc lẫn đội ngũ kỹ thuật.

---

## 3. Bối cảnh & câu chuyện tại Công ty X

Vào sáng thứ Hai tại **Công ty X** (hạ tầng mạng nội bộ `172.20.0.0/24`), một máy chủ nội bộ (`172.20.0.5`) đã bị nhóm APT kiểm soát từ trước mà không gây ra cảnh báo nào. Trong dịp cuối tuần, kẻ tấn công từ máy này đã nhắm vào máy chủ SSH `target` (`172.20.0.10`), thực hiện một chuỗi tấn công 7 giai đoạn hoàn chỉnh để chiếm quyền `root`, sao chép tệp thông tin xác thực hệ thống, cài đặt nhiều lớp cửa sau và quay lại lấy dữ liệu.

Khi ca trực bắt đầu, hệ thống giám sát **Wazuh SIEM** (`172.20.0.20`) chỉ phát sinh **một cảnh báo mức cao duy nhất**: phát hiện tài khoản mới có `UID=0` (tương đương `root`) vừa được tạo trên máy `target`. Toàn bộ 6 giai đoạn còn lại — từ trước khi leo quyền cho tới lúc kẻ tấn công quay lại trích xuất dữ liệu — đều lọt qua ngưỡng cảnh báo mức cao của bộ luật mặc định.

Với vai trò **Chuyên viên phụ trách ứng phó sự cố (Incident Responder)** tại máy trạm `defender` (`172.20.0.30`), người học nhận nhiệm vụ từ Trưởng nhóm IR:
- Dựng lại bức tranh toàn cảnh 7 giai đoạn của vụ việc, xác định kẻ tấn công vào bằng cách nào, đã lấy đi những gì và đã dùng cửa sau chưa.
- Cách ly nguồn tấn công trước khi gỡ sạch toàn bộ đường leo quyền, 4 lớp persistence và tệp tạo tác.
- Lập bản đồ phủ phát hiện và viết 3 luật Wazuh mới để lấp các lỗ hổng giám sát mà sự cố đã phơi bày.
- Rà soát chủ động để gia cố các điểm yếu tiềm ẩn cùng loại chưa bị khai thác, sau đó hoàn thiện báo cáo IR cho ban giám đốc.

---

## 4. Kiến trúc hệ thống

Mạng phòng lab `SOC_NET` sử dụng dải `172.20.0.0/24` (Gateway `172.20.0.101`) gồm 4 container:

| Container | Địa chỉ IP | Vai trò | Hiển thị / Ẩn | Dịch vụ & thành phần chính |
| :--- | :--- | :--- | :--- | :--- |
| `target` | `172.20.0.10` | Máy chủ SSH nạn nhân (`GRADE_CONTAINER`) | Hiển thị (`TERMINALS 1`) | `sshd`, `rsyslog`, `cron`, `wazuh-agent` (kết nối `172.20.0.20`) có bật FIM realtime; tài khoản `analyst` (nhóm `sudo`) để người học SSH vào điều tra và xử lý; chứa nhiễu nền vận hành (`ops-healthcheck`), các lỗ hổng bị khai thác và 3 điểm yếu hardening tiềm ẩn |
| `attacker` | `172.20.0.5` | Máy nội bộ bị chiếm quyền thực thi kịch bản tấn công | Ẩn (`TERMINALS 0`) | `openssh-client`, `sshpass`, `curl`; chạy nền `attack.sh` thực hiện chuỗi 7 giai đoạn và triển khai `plant.sh` |
| `siem` | `172.20.0.20` | Máy chủ Wazuh SIEM All-in-One & chấm luật ẩn | Ẩn (`TERMINALS 0`) | Ảnh dùng chung `localhost:5000/soc-wazuh:latest` (`wazuh-manager`, `wazuh-indexer`, `wazuh-dashboard` HTTPS 443, Wazuh API 55000); chạy các dịch vụ `systemd` `seed-bai17.service`, `grade-bai17.path` và `grade-bai17.service` để nạp luật sản xuất `100300`, mở rộng decoder `sudo.program`, sinh tập kiểm tra ẩn và tự động chấm luật |
| `defender` | `172.20.0.30` | Trạm làm việc của SOC Analyst | Hiển thị (`TERMINALS 1`, `X11 YES`) | Trình duyệt Firefox (tự mở `https://172.20.0.20`), `openssh-client` để SSH sang `target`; bộ công cụ CLI `thu-dong`, `kiem-thu-luat`, `goi-y`; danh mục tham chiếu (`sudo-da-duyet.csv`, `admin-hosts.csv`, `tai-lieu/gtfobins-sudo.txt`), tập phát triển `~/dev/dev.jsonl` và các biểu mẫu bài nộp |

```mermaid
flowchart LR
    subgraph SOC_NET["Mang noi bo Cong ty X (172.20.0.0/24)"]
        defender["defender (172.20.0.30) - Tram SOC Analyst"]
        siem["siem (172.20.0.20) - Wazuh SIEM + Grader (An)"]
        target["target (172.20.0.10) - May chu SSH nan nhan"]
        attacker["attacker (172.20.0.5) - May noi bo bi chiem (An)"]
    end

    defender -->|"HTTPS 443 (Wazuh Dashboard)"| siem
    defender -->|"HTTPS 55000 (Wazuh API: thu-dong, kiem-thu-luat)"| siem
    defender -->|"SSH 22 (analyst@target)"| target
    target -->|"Wazuh Agent (1514/1515 TCP: auth.log + FIM)"| siem
    attacker -->|"SSH 22 (Chuoi su co 7 giai doan)"| target
    attacker -.->|"HTTPS 55000 (Kiem tra SIEM san sang)"| siem
```

---

## 5. Cơ chế tự động & luồng sự kiện

### 5.1. Khởi tạo & gieo dữ liệu (Seeding)

1. **Trên `siem` (`seed-bai17.service` -> `siem/bai17/seed17.py`)**:
   - Đọc thông tin đăng nhập API từ `wazuh.yml`, chờ Wazuh API khởi động xong.
   - Cài đặt luật sản xuất `bai17_prod_rules.xml` (`id="100300"`, `level="12"`, MITRE `T1136.001`) vào `/var/ossec/etc/rules/`.
   - Sao chép `0320-sudo_decoders.xml` sang `/var/ossec/etc/decoders/`, chỉnh sửa biểu thức trích xuất `COMMAND` để tách thêm trường `sudo.program` (đường dẫn chương trình không kèm tham số) và loại trừ tệp decoder gốc bằng `<decoder_exclude>`.
   - Khai báo 3 CDB list trống (`gtfo-shell`, `sudo-approved`, `admin-hosts`) trong `/var/ossec/etc/ossec.conf`, nâng `request_timeout` của API lên 60 giây, kiểm tra cấu hình bằng `wazuh-analysisd -t` và khởi động lại `wazuh-manager`.
   - Tạo tài khoản API `soc-tool` để các công cụ trên `defender` và bộ chấm điểm sử dụng.
   - Chạy `gen17.py --set hidden` sinh tập kiểm tra ẩn `/root/.bai17/hidden.jsonl` (ngẫu nhiên theo từng phiên chạy lab) và tự kiểm chứng decoder `sudo.program` qua API `logtest`.

2. **Trên `target` (`target/_bin/fixlocal.sh`)**:
   - Tạo tài khoản nạn nhân cá nhân hóa `emp<EMPNUM>` và danh sách `NSPRAY - 1` tài khoản nhân viên mồi (`emp*`) có mật khẩu mạnh ngẫu nhiên.
   - Thiết lập 2 lỗ hổng leo thang đặc quyền sẽ bị khai thác: bật bit SUID trên `/usr/bin/find` và cấp quyền `sudo NOPASSWD` tới `/usr/bin/awk` cho `emp<EMPNUM>`.
   - Thiết lập 3 điểm yếu hardening tiềm ẩn chưa bị khai thác:
     - **H1**: Bản sao trình thông dịch (`/usr/local/bin/py-report` hoặc `/usr/local/bin/perl-report` tùy biến `HVAR`) mang Linux capability `cap_setuid+ep`.
     - **H2**: Tài khoản `deploy` có quyền `sudo NOPASSWD` hợp lệ để khởi động lại `nginx` và `cron`, kèm theo một dòng `sudo NOPASSWD` nguy hiểm tới trình soạn thảo/trình xem tệp (`vim`, `nano` hoặc `less` tùy biến `EDVAR`).
     - **H3**: Cấu hình `sshd` vẫn cho phép đăng nhập `root` bằng khóa công khai (`PubkeyAuthentication yes`, mặc định chưa đặt `PermitRootLogin no`).
   - Cấu hình FIM realtime trong `/var/ossec/etc/ossec.conf` cho `/etc/passwd`, `/etc/sudoers.d`, `/etc/cron.d`, `/root`, `/tmp`, `/usr/local/bin` và khởi động lại `wazuh-agent`.
   - Tạo tài khoản `analyst` (mật khẩu `analyst`, nhóm `sudo`) và tạo mẫu phiếu `/home/analyst/findings.txt` gồm cả khối gốc lẫn khối mở rộng.
   - Cài tác vụ định kỳ `/etc/cron.d/ops-healthcheck` chạy mỗi 3 phút thực thi `ops-noise.sh` tạo nhiễu vận hành hợp lệ.

3. **Trên `defender` (`defender/_bin/fixlocal.sh` & `student_startup.sh`)**:
   - Cài đặt bộ công cụ `/usr/local/bin/kiem-thu-luat`, `thu-dong`, `goi-y` và cấu hình `/etc/soc-tools/lab.json`.
   - Sinh tập phát triển có nhãn `~/dev/dev.jsonl` bằng `gen17.py --set dev`.
   - Chuẩn bị các tài liệu tham chiếu (`~/sudo-da-duyet.csv`, `~/admin-hosts.csv`, `~/tai-lieu/gtfobins-sudo.txt`), thư mục luật `~/luat/` và các tệp mẫu (`du-doan.txt`, `khao-sat.txt`, `hardening.txt`, `bao-cao-ir.md`, `phan-tu.txt`).
   - Lưu thông tin đăng nhập Wazuh Dashboard tại `/etc/soc-tools/dashboard.txt` (trích xuất từ ảnh `soc-wazuh` lúc build, không ghi cứng mật khẩu) và tự động mở Firefox tới `https://172.20.0.20`.

4. **Trên `attacker` (`attacker/_bin/fixlocal.sh` -> `attacker/attack.sh`)**:
   - Sinh cặp khóa SSH Ed25519 thật cho cửa sau và cập nhật khóa công khai vào `plant.sh`.
   - Chạy nền `attack.sh`: chờ API trên `siem` sẵn sàng (đảm bảo `seed17.py` đã hoàn tất), nghỉ thêm 2 phút rồi thực thi tuần tự 7 giai đoạn cách nhau mỗi giai đoạn ~2 phút.

### 5.2. Luồng kịch bản 7 giai đoạn & nhiễu nền

| Giai đoạn | Tên giai đoạn | Mô tả hành vi (mức khái niệm) | Thời gian / Khoảng cách |
| :--- | :--- | :--- | :--- |
| **0** | Dò mật khẩu rải chậm (Password Spraying) | Thử cùng một mật khẩu phổ biến lên `NSPRAY - 1` tài khoản mồi tồn tại trên hệ thống, mỗi lần cách nhau 25–35 giây để né ngưỡng brute-force cửa sổ ngắn của Wazuh | Kéo dài ~5–7 phút |
| **1** | Truy cập ban đầu (Initial Access) | Đăng nhập SSH thành công vào tài khoản mục tiêu `emp<EMPNUM>` | Ngay sau đợt dò |
| **2** | Trinh sát quyền (Privilege Discovery) | Liệt kê quyền `sudo` của tài khoản hiện tại và tìm các tệp có bit SUID trên hệ thống | Cách giai đoạn 1 ~2 phút |
| **3** | Leo thang đặc quyền (Privilege Escalation) | Khai thác quyền `sudo NOPASSWD` trên `awk` và kiểm chứng thêm đường leo quyền qua bit SUID của `find` để thực thi lệnh với quyền `root` | Cách giai đoạn 2 ~2 phút |
| **4** | Thu thập thông tin xác thực (Credential Access) | Dưới quyền `root`, sao chép tệp `/etc/shadow` sang một tệp ẩn có tên ngẫu nhiên trong `/tmp` (dạng `/tmp/.<8 ký tự>-cache`) | Cách giai đoạn 3 ~2 phút |
| **5** | Duy trì truy cập (Persistence) | Triển khai `plant.sh` tạo đồng thời 4 lớp cửa sau: tài khoản `UID=0` (`svc-<EMPNUM>`), khóa SSH công khai cho `root` (`backdoor@attacker`), bản sao shell có bit SUID tại `/usr/local/bin/.dbus-cache` và cronjob định kỳ `/etc/cron.d/sysbackup` (mỗi 2 phút) | Cách giai đoạn 4 ~2 phút |
| **6** | Quay lại & lấy dữ liệu (Re-entry & Exfiltration) | Đăng nhập `root` bằng khóa SSH vừa cài để đọc và kéo bản sao `/etc/shadow` về máy `attacker`, sau đó ghi tệp báo hiệu `/var/run/soc-ca-truc` đánh dấu ca trực của người học bắt đầu | Cách giai đoạn 5 ~2 phút |

**Nhiễu nền vận hành (`target/ops-noise.sh` chạy mỗi 3 phút)**:
- Nhân viên gõ sai mật khẩu 1–3 lần từ dải IP nội bộ `172.20.0.60–68` rồi đăng nhập thành công (tạo bối cảnh phân biệt gõ nhầm với dò mật khẩu).
- Tài khoản `deploy` chạy lệnh `sudo` khởi động lại `nginx` đã được phê duyệt.
- Quản trị viên đăng nhập `root` bằng khóa công khai từ máy chủ quản trị hợp lệ (`172.20.0.41` hoặc `172.20.0.42`).
- Một lần tạo tài khoản thực tập sinh bình thường (`intern<3 chữ số>`, `UID >= 1000`) để người học không đánh đồng mọi sự kiện `new user` là backdoor.

```mermaid
sequenceDiagram
    participant SIEM as siem (172.20.0.20)
    participant Target as target (172.20.0.10)
    participant Attacker as attacker (172.20.0.5)
    participant Defender as defender (172.20.0.30)

    Note over SIEM,Target: Khoi tao moi truong & seeding
    SIEM->>SIEM: seed17.py (luat 100300, decoder sudo.program, tap an)
    Target->>Target: fixlocal.sh (tao lo hong, H1-H3, bat FIM, ops-noise)
    Attacker->>SIEM: Kiem tra API soc-tool san sang

    Note over Attacker,Target: Chuoi su co 7 giai doan (~22-28 phut tu luc boot)
    Attacker->>Target: Giai doan 0: Do mat khau rai cham (NSPRAY-1 tai khoan moi)
    Attacker->>Target: Giai doan 1: Dang nhap SSH thanh cong (emp<EMPNUM>)
    Attacker->>Target: Giai doan 2: Trinh sat quyen sudo va SUID
    Attacker->>Target: Giai doan 3: Leo quyen root (sudo awk + SUID find)
    Attacker->>Target: Giai doan 4: Chep /etc/shadow ra tep an /tmp/.*-cache
    Attacker->>Target: Giai doan 5: Cai 4 lop persistence (UID 0, SSH key, SUID, cron)
    Target->>SIEM: Gui log auth.log + FIM (chi no canh bao level 12 id 100300)
    Attacker->>Target: Giai doan 6: Quay lai bang SSH key root, lay du lieu & ghi /var/run/soc-ca-truc

    Note over Defender,SIEM: Ca truc SOC Analyst
    Defender->>SIEM: Xem Dashboard (thay 1 canh bao 100300) & ghi du-doan.txt
    Defender->>Target: SSH analyst@target -> cach ly mang, dung timeline, go bo & hardening
    Defender->>SIEM: kiem-thu-luat (nap local_rules.xml + CDB lists, test dev.jsonl)
    SIEM->>SIEM: grade-bai17.path kich hoat grade17.py cham tren hidden.jsonl
```

---

## 6. Nguồn log & dấu vết (IOC) mà người học quan sát được

### 6.1. Nguồn log và tệp giám sát trên `target`

| Nguồn / Đường dẫn | Nội dung quan sát được | Liên quan giai đoạn |
| :--- | :--- | :--- |
| `/var/log/auth.log` | Dòng `sshd` ghi `Failed password` từ `172.20.0.5` trên nhiều tài khoản `emp*`; `Accepted password` của `emp<EMPNUM>`; dòng `sudo` ghi `COMMAND=list` và `COMMAND=/usr/bin/awk`; dòng `useradd` ghi `new user: name=svc-<EMPNUM>, UID=0`; dòng `sshd` ghi `Accepted publickey for root from 172.20.0.5` | Giai đoạn 0, 1, 2, 3, 5, 6 |
| Wazuh FIM (`syscheck`) trên `/etc/passwd`, `/etc/sudoers.d`, `/etc/cron.d`, `/root`, `/tmp`, `/usr/local/bin` | Sự kiện thêm tệp ẩn `/tmp/.<random>-cache`; sửa `/etc/passwd` khi tạo `svc-<EMPNUM>`; thêm/sửa `/root/.ssh/authorized_keys`; thêm tệp SUID ẩn `/usr/local/bin/.dbus-cache`; thêm `/etc/cron.d/sysbackup` | Giai đoạn 4, 5 |
| Hệ thống tệp & cấu hình trên `target` | Bit SUID trên `/usr/bin/find` và `/usr/local/bin/.dbus-cache`; tệp `/etc/sudoers.d/emp<EMPNUM>` và `/etc/sudoers.d/deploy`; Linux capability `cap_setuid` trên `/usr/local/bin/py-report` hoặc `/usr/local/bin/perl-report`; cấu hình `sshd` (`PermitRootLogin`); tệp tạo tác `/tmp/.<random>-cache` | Gỡ bỏ (Pha 2) & Hardening (Pha 4) |
| `/var/run/soc-ca-truc` | Tệp tín hiệu báo chuỗi tấn công đã hoàn tất và ca trực bắt đầu | Khởi đầu Pha 1 |

### 6.2. Trường Wazuh và Rule ID liên quan

| Thành phần Wazuh | Chi tiết | Vai trò trong bài |
| :--- | :--- | :--- |
| **Rule sản xuất `100300`** (`level="12"`, `bai17_prod_rules.xml`) | Kế thừa `if_sid=5902` (`New user added to the system`), khớp chuỗi `UID=0,`, gắn MITRE `T1136.001` | **Cảnh báo mức cao duy nhất** xuất hiện trong bộ luật nguyên trạng (tương ứng `COVER_5=1`) |
| **Luật nền SSH của Wazuh** (`5760`, `5715`, …) | Ghi nhận sự kiện `sshd` thất bại (`Failed password` -> trường `srcip`, `dstuser` / `<user>`) và đăng nhập thành công (`Accepted password` / `Accepted publickey`) | Làm luật nền để xây dựng `L1` (tần suất cửa sổ dài với `same_srcip` và `different_user`) và `L3` (đăng nhập `root` từ IP ngoài danh sách quản trị) |
| **Luật nền `sudo` của Wazuh** (`5402`, `5403`) | `5402` (người dùng chạy `sudo` tới `root`) và `5403` (lần đầu tiên người dùng chạy `sudo` — là luật anh em cùng kế thừa `5400`, không lồng trong `5402`) | Làm luật nền cho `L2`; cần bắt cả hai luật để không bỏ sót lần chạy `sudo` đầu tiên |
| **Decoder mở rộng `0320-sudo_decoders.xml`** | Giữ nguyên trường `command` và trích xuất thêm trường động `sudo.program` (đường dẫn chương trình không kèm tham số, ví dụ `/usr/bin/awk`) | Cho phép `L2` tra cứu trực tiếp bằng CDB list `gtfo-shell` trên trường `sudo.program` (kiểm tra bằng `thu-dong`) |
| **Dải Rule ID bài nộp của sinh viên** | `L1`: `100270–100279`, `L2`: `100280–100289`, `L3`: `100290–100299` | Mọi luật `level >= 10` trong dải phải có thẻ `<mitre>` và được phát lại qua `/logtest` |
| **Bản đồ phủ nguyên trạng (`GT_COVER`)** | `0000010` (giai đoạn 0–4 và 6 đều `0`, chỉ giai đoạn 5 là `1`) | Phản ánh 6/7 giai đoạn không sinh cảnh báo `level >= 10` trước khi người học viết luật |

---

## 7. Nhiệm vụ của người học theo từng pha/phần

### Pha 1 — THẤY: Nhận vụ việc & dự đoán ban đầu (~10 phút)
- Kiểm tra `/var/run/soc-ca-truc` trên `target` để xác nhận ca trực đã bắt đầu.
- Đăng nhập Wazuh Dashboard (`https://172.20.0.20`, lấy mật khẩu tại `/etc/soc-tools/dashboard.txt` trên `defender`), tìm cảnh báo mức cao duy nhất (`100300`).
- **Trước khi điều tra sâu**, điền dự đoán vào `~/du-doan.txt` (`SO_GIAI_DOAN=`, `SO_CANH_BAO=`) và khảo sát tự tin đầu bài (`TRUOC_B=`, `TRUOC_C=`) vào `~/khao-sat.txt` trên `defender`.

### Pha 2 — HIỂU: Cách ly, dựng timeline 7 giai đoạn & gỡ bỏ (~50 phút)
- **Task 2.1 (Cách ly)**: SSH sang `target` (`analyst@target`), chặn kết nối từ IP kẻ tấn công (`172.20.0.5`) ở tầng mạng bằng tường lửa (`iptables` với `DROP`/`REJECT`) trước khi dọn dẹp.
- **Task 2.2 (Timeline toàn cảnh & IOC)**: Điều tra lùi về trước và tiến về sau trên `auth.log` và Wazuh FIM, điền đầy đủ `/home/analyst/findings.txt` trên `target`:
  - Khối gốc: `COMPROMISED=`, `IP_KE_TAN_CONG=`, `VECTOR1=` (nêu rõ `find` và SUID), `VECTOR2=` (nêu rõ `sudo` và `awk`), `BACKDOOR=`, `TIME_ACCESS=`, `TIME_ESCALATION=`, `TIME_PERSIST=` (định dạng `HH:MM`, khớp giờ thật ±1 phút).
  - Khối mở rộng: `TIME_SPRAY=`, `TIME_DISCOVERY=`, `TIME_CRED=`, `TIME_REENTRY=`, `SO_TAI_KHOAN_BI_DO=`, cùng 5 mã MITRE (`MITRE_SPRAY=`, `MITRE_ESCALATION=`, `MITRE_CRED=`, `MITRE_PERSIST=`, `MITRE_REENTRY=`).
- **Task 2.3 (Gỡ bỏ)**:
  - Gỡ 2 đường leo quyền: bỏ bit SUID trên `/usr/bin/find` và xóa quy tắc `sudo NOPASSWD` của tài khoản bị chiếm.
  - Gỡ sạch cả 4 lớp persistence: tài khoản `UID=0` (`svc-<EMPNUM>`), khóa SSH `backdoor@attacker` trong `/root/.ssh/authorized_keys`, tệp SUID ẩn `/usr/local/bin/.dbus-cache` và cronjob `/etc/cron.d/sysbackup`.
  - Khóa tài khoản bị chiếm (`emp<EMPNUM>`) và xóa tạo tác bản sao `/etc/shadow` trong `/tmp`.

### Pha 3 — BẮT: Bản đồ phủ phát hiện & viết 3 luật Wazuh (~35 phút)
- **Task 3.1 (Bản đồ phủ)**: Điền `COVER_0=` đến `COVER_6=` (`1` hoặc `0`) ở cuối `/home/analyst/findings.txt` trên `target`, phản ánh trạng thái cảnh báo `level >= 10` của bộ luật nguyên trạng cho từng giai đoạn.
- **Task 3.2 (Viết & kiểm thử 3 luật)**: Trên `defender`, soạn luật tại `~/luat/local_rules.xml` và 3 CDB list tại `~/luat/lists/` (`gtfo-shell`, `sudo-approved`, `admin-hosts`):
  - **L1 (`100270–100279`)**: Phát hiện một IP đăng nhập thất bại trên nhiều tài khoản khác nhau trong cửa sổ dài (`timeframe >= 600`), phân biệt với gõ nhầm lặp lại trên cùng một tài khoản.
  - **L2 (`100280–100289`)**: Phát hiện chạy `sudo` tới chương trình có thể thoát shell (tra CDB list `gtfo-shell` trên `sudo.program`), loại trừ bằng luật con `level="0"` theo đúng từng cặp `user + lệnh` đã duyệt trong `~/sudo-da-duyet.csv`.
  - **L3 (`100290–100299`)**: Phát hiện đăng nhập SSH thành công của `root` từ IP không nằm trong danh sách máy chủ quản trị **còn hiệu lực** (`status=approved` trong `~/admin-hosts.csv`, bỏ dòng `retired`).
  - Dùng `thu-dong` để kiểm tra từng dòng log và chạy `kiem-thu-luat` để nạp luật lên `siem`, khởi động lại manager và đo Precision/Recall trên tập phát triển `~/dev/dev.jsonl`.

### Pha 4 — TINH CHỈNH: Hardening chủ động (~25 phút)
- Rà soát và đóng 3 điểm yếu tiềm ẩn trên `target`:
  - Gỡ Linux capability `cap_setuid` khỏi trình thông dịch tùy biến trong `/usr/local/bin/`.
  - Xóa dòng `sudo NOPASSWD` tới trình soạn thảo/trình xem tệp của `deploy` nhưng **giữ nguyên** các quyền `systemctl restart nginx` và `systemctl restart cron` đã được phê duyệt.
  - Cấu hình `PermitRootLogin no` cho `sshd` và nạp lại dịch vụ mà không làm mất phiên làm việc của `analyst`.
- Ghi nhật ký từng thay đổi vào `~/hardening.txt` trên `defender` theo định dạng `diem yeu | vi sao nguy hiem | da lam gi | kiem chung the nao`.

### Pha 5 — Báo cáo IR, phản tư & nộp bài (~25 phút)
- Hoàn thiện báo cáo sự cố tại `~/bao-cao-ir.md` trên `defender` theo 6 mục khung NIST SP 800-61 (giảng viên chấm tay theo rubric).
- Viết phản tư tại `~/phan-tu.txt` (so sánh dự đoán ban đầu với timeline và bản đồ phủ thực tế) và điền `SAU_B=`, `SAU_C=` trong `~/khao-sat.txt`.
- Chạy `checkwork` để tự kiểm tra (đợi ~30 giây sau lần chạy `kiem-thu-luat` cuối cùng để `siem` hoàn tất chấm tập ẩn), sau đó chạy `stoplab` để nộp bài.

---

## 8. Cơ chế chấm điểm tự động

### 8.1. Bảng đầy đủ các goal trong `instr_config/goals.config`

| Tên goal | Nhóm | Điều kiện đạt | Nơi kiểm tra (`results.config`) |
| :--- | :--- | :--- | :--- |
| `reported_iocs` | Gốc | Đúng cả 5 thành phần trong `findings.txt`: `VECTOR1` (`find` + SUID), `VECTOR2` (`sudo` + `awk`), `COMPROMISED` (`emp<EMPNUM>`), `BACKDOOR` (`svc-<EMPNUM>`), `IP_KE_TAN_CONG` (`172.20.0.5`) | `target:prestop.stdout` (`REP_V1_OK`, `REP_V2_OK`, `REP_ACCT_OK`, `REP_BD_OK`, `REP_IP_OK`) |
| `timeline_reconstructed` | Gốc | Cả 3 mốc gốc (`TIME_ACCESS`, `TIME_ESCALATION`, `TIME_PERSIST`) khớp giờ thật trong `auth.log` (±1 phút) và đúng thứ tự thời gian | `target:prestop.stdout` (`TIMELINE_OK`) |
| `contained` | Gốc | Tường lửa `iptables` trên `target` có quy tắc `DROP` hoặc `REJECT` đối với IP `172.20.0.5` | `target:prestop.stdout` (`CONTAINED`) |
| `suid_fixed` | Gốc | `/usr/bin/find` không còn bit SUID/SGID (kèm `_marker`) | `target:prestop.stdout` (`PRESTOP_MARKER` và không có `SUID_VULN_PRESENT`) |
| `sudo_fixed` | Gốc | Không còn quy tắc `NOPASSWD` cho tài khoản bị chiếm trong `/etc/sudoers` và `/etc/sudoers.d` | `target:prestop.stdout` (`PRESTOP_MARKER` và không có `SUDO_VULN_PRESENT`) |
| `persistence_removed` | Gốc | Gỡ sạch cả 4 lớp persistence: không còn tài khoản `UID=0` ngoài `root`, không còn khóa `backdoor@attacker`, không còn SUID trên `/usr/local/bin/.dbus-cache`, không còn `/etc/cron.d/sysbackup` | `target:prestop.stdout` (`PRESTOP_MARKER` và không có `UID0USER_PRESENT`, `SSHKEY_PRESENT`, `SUIDBD_PRESENT`, `CRONBD_PRESENT`) |
| `foothold_locked` | Gốc | Tài khoản bị chiếm `emp<EMPNUM>` đã bị khóa mật khẩu trong `/etc/shadow` (bắt đầu bằng `!`, `*` hoặc rỗng) | `target:prestop.stdout` (`PRESTOP_MARKER` và không có `FOOTHOLD_OPEN`) |
| `incident_resolved` | Gốc | Đạt đồng thời `contained`, `suid_fixed`, `sudo_fixed` và `persistence_removed` | `target:prestop.stdout` |
| `timeline_full` | Mở rộng | Có ít nhất `6/7` mốc thời gian (`TIME_SPRAY`, `TIME_ACCESS`, `TIME_DISCOVERY`, `TIME_ESCALATION`, `TIME_CRED`, `TIME_PERSIST`, `TIME_REENTRY`) khớp giờ thật (±1 phút) và các mốc đã điền đúng thứ tự không giảm | `target:prestop.stdout` (`TIMELINE_FULL_OK`) |
| `spray_scope` | Mở rộng | `SO_TAI_KHOAN_BI_DO` khớp chính xác biến `N_SPRAY` (10–14) | `target:prestop.stdout` (`SPRAY_N_OK`) |
| `mitre_ok` | Mở rộng | Đạt ít nhất `4/5` mã kỹ thuật MITRE chính (`1110`, `1548`, `1003`, `1136`, `1021`) | `target:prestop.stdout` (`MITRE_OK`) |
| `coverage_ok` | Mở rộng | Đúng ít nhất `6/7` giá trị `COVER_0..6` so với mẫu thiết kế `0000010` **và** `siem` xác nhận môi trường thật sinh cảnh báo khớp thiết kế (`GT_COVER=0000010`) | `target:prestop.stdout` (`COVER_OK`) ∧ `siem:prestop.stdout` (`COVER_DESIGN_OK`) |
| `rule_l1_ok` | Mở rộng | Luật `L1` đạt recall 100% (`FN=0`), `FP <= 1` trên tập kiểm tra ẩn, có kiểm tĩnh `timeframe >= 600`, và mọi luật `level >= 10` trong dải đều có `<mitre>` | `siem:prestop.stdout` (`L1_OK` ∧ `RULES_VALID=Y`) |
| `rule_l2_ok` | Mở rộng | Luật `L2` đạt recall 100% (`FN=0`), `FP <= 1` trên tập kiểm tra ẩn và hợp lệ `<mitre>` | `siem:prestop.stdout` (`L2_OK` ∧ `RULES_VALID=Y`) |
| `rule_l3_ok` | Mở rộng | Luật `L3` đạt recall 100% (`FN=0`), `FP <= 1` trên tập kiểm tra ẩn và hợp lệ `<mitre>` | `siem:prestop.stdout` (`L3_OK` ∧ `RULES_VALID=Y`) |
| `hardening_ok` | Mở rộng | Không còn tệp mang `cap_setuid`, dòng `sudo` nguy hiểm của `deploy` đã gỡ, `sshd -T` trả về `permitrootlogin no`, **và** quyền `restart nginx` + `restart cron` của `deploy` còn nguyên vẹn | `target:prestop.stdout` (`HARDEN_CAP_OK`, `HARDEN_SUDO_OK`, `HARDEN_SSH_OK`, `DEPLOY_SUDO_INTACT`) |
| `artifact_removed` | Mở rộng | Tạo tác bản sao `/etc/shadow` (`CRED_FILE` đã được kẻ tấn công tạo) không còn tồn tại trên hệ thống tệp | `target:prestop.stdout` (`CRED_GT_PRESENT` và không có `SHADOW_COPY_PRESENT`) |
| `bai17_pass` | Tổng hợp | Đạt toàn bộ `incident_resolved`, `reported_iocs` và tất cả 9 goal mở rộng (`timeline_full`, `spray_scope`, `mitre_ok`, `coverage_ok`, `rule_l1_ok`, `rule_l2_ok`, `rule_l3_ok`, `hardening_ok`, `artifact_removed`) | `target:prestop.stdout` ∧ `siem:prestop.stdout` |

### 8.2. Cách hoạt động của `prestop` và `results.config`

- **Phân tách nơi kiểm tra theo 3 container**:
  - `target/_bin/prestop`: Đọc đáp án sự cố cá nhân hóa từ `/root/.soc_truth` và trích giờ thật từ `/var/log/auth.log`, kiểm tra trạng thái hệ thống (SUID, `sudoers`, `/etc/passwd`, `authorized_keys`, `cron`, `iptables`, `getcap`, `sshd -T`, tệp shadow sao chép) và đối chiếu `/home/analyst/findings.txt`. Script **chỉ in cờ trạng thái** (`*_OK`, `*_PRESENT`), tuyệt đối không in ra tên tài khoản hay giờ thật để tránh lộ đáp án trong `prestop.stdout`.
  - `siem/_bin/prestop`: Gọi `grade17.py print` để in kết quả chấm luật trên tập ẩn `/root/.bai17/hidden.jsonl` và tính toán bản đồ phủ thực tế `GT_COVER` từ `/var/ossec/logs/alerts/alerts.json`. Để tránh timeout khi chạy `checkwork`, `siem` cài sẵn `grade-bai17.path` (systemd path unit) theo dõi thay đổi ở `local_rules.xml` và `/var/ossec/etc/lists`: mỗi lần người học chạy `kiem-thu-luat`, `grade-bai17.service` tự động phát lại tập kiểm tra ẩn qua Wazuh API `/logtest` và lưu kết quả vào `/root/.bai17/rules.txt` kèm mã băm `RULES_SHA`. Khi `prestop` chạy, nếu kết quả còn mới sẽ in ngay; chỉ khi `RULES_STALE` mới chấm lại tức thời (tối đa 24 giây).
  - `defender/_bin/prestop`: Thu thập dữ liệu nghiên cứu và chấm tay gồm nội dung `du-doan.txt`, `khao-sat.txt`, số lần gọi `goi-y` và `kiem-thu-luat`, số dòng nội dung của `hardening.txt`, `bao-cao-ir.md`, `phan-tu.txt` và thời lượng thực hiện.
- **Gợi ý `checkwork` an toàn sư phạm**: `results.config` định nghĩa các biến `cw_*` gắn chỉ thị `#CHECK_TRUE` / `#CHECK_FALSE` chỉ đưa ra gợi ý định hướng bằng tiếng Việt không dấu, không tiết lộ lệnh hay đường dẫn đáp án.

---

## 9. Bẫy thường gặp & điểm nhấn sư phạm

1. **Dừng điều tra ngay tại cảnh báo đầu tiên**: Cảnh báo `100300` chỉ xuất hiện ở giai đoạn 5 (Duy trì). Nếu người học không lùi về trước sẽ bỏ sót toàn bộ giai đoạn 0–4; nếu không tiến về sau sẽ không biết kẻ tấn công đã quay lại ở giai đoạn 6 để lấy `/etc/shadow`.
2. **Đếm sai số tài khoản bị dò (`SO_TAI_KHOAN_BI_DO`)**: Đợt dò mật khẩu thử `NSPRAY - 1` tài khoản thất bại và tài khoản thứ `NSPRAY` đăng nhập thành công. Người học thường chỉ đếm dòng `Failed password` mà quên tính tài khoản bị chiếm.
3. **Bẫy viết luật `L1` (nhầm trường tĩnh và đếm sai đối tượng)**:
   - Trong log `sshd`, tên người dùng nằm ở trường tĩnh `dstuser` (dùng thẻ `<different_user />`), không phải `srcuser` (dùng `different_srcuser` sẽ luôn bằng 0).
   - Nếu chỉ đếm số lần thất bại thay vì số tài khoản khác nhau, luật sẽ báo giả trên kịch bản lành (nhân viên quên mật khẩu hoặc tác vụ dịch vụ dùng mật khẩu cũ sai 5–8 lần).
   - Nếu đặt `timeframe < 600`, kiểm tra tĩnh của `grade17.py` sẽ đánh trượt vì không bao phủ được đợt dò rải chậm.
4. **Bẫy viết luật `L2` (bỏ sót luật `5403` và ngoại lệ quá rộng)**:
   - Luật `5403` (lần đầu chạy `sudo`) là luật anh em của `5402`, không phải luật con; chỉ kế thừa `5402` sẽ bỏ sót lần leo quyền đầu tiên.
   - Ngoại lệ chỉ theo tên user `deploy` sẽ gây bỏ sót (FN) vì tập kiểm tra có kịch bản chính `deploy` chạy trình soạn thảo không được duyệt. Phải viết luật con `level="0"` khớp đồng thời tên user và đúng lệnh đã phê duyệt.
   - Không được dùng `<field name="srcuser">` vì `srcuser` là trường tĩnh (công cụ `kiem-thu-luat` chủ động cảnh báo và chặn các thẻ sai phổ biến này).
5. **Bẫy viết luật `L3` (đưa IP đã ngừng sử dụng vào CDB list)**: Tệp `admin-hosts.csv` có dòng `172.20.0.49` ở trạng thái `retired`. Tập kiểm tra có kịch bản độc từ chính IP này; người học chép toàn bộ CSV vào CDB list mà không lọc cột `status=approved` sẽ bị FN.
6. **Xóa nhầm quyền hợp lệ khi hardening `deploy`**: Xóa trắng tệp `/etc/sudoers.d/deploy` sẽ làm hỏng mục tiêu `DEPLOY_SUDO_INTACT` (`hardening_ok` trượt). Điểm nhấn sư phạm là phân biệt giữa **gỡ bỏ lỗ hổng** và **duy trì tính sẵn sàng của dịch vụ**.
7. **Chỉ tìm bit SUID mà quên Linux capabilities**: Tìm kiếm theo quyền `4000` không phát hiện được tệp mang `cap_setuid` (`H1`), buộc người học phải thực hành kiểm tra bằng `getcap`.
8. **Nhầm nhiễu vận hành với dấu vết tấn công**: `ops-noise.sh` tạo tài khoản `intern*` (UID ≥ 1000) và đăng nhập `root` từ máy chủ quản trị `172.20.0.41/42`. Người học phải đối chiếu IP nguồn, UID và danh mục phê duyệt thay vì đánh dấu máy móc.

---

## 10. Cơ chế chống gian lận & cá nhân hóa

- **Tham số cá nhân hóa sinh tự động (`config/parameter.config`)**:
  - `EMPNUM` (`1000–9999`): Đồng bộ giữa `target` và `attacker`, quyết định tên tài khoản bị chiếm (`emp<EMPNUM>`) và tên tài khoản cửa sau (`svc-<EMPNUM>`).
  - `NSPRAY` (`10–14`): Quyết định tổng số tài khoản bị dò và danh sách tài khoản mồi được sinh bằng hàm băm tuyến tính từ `EMPNUM`.
  - `HVAR` (`1–2`): Chọn ngẫu nhiên trình thông dịch mang `cap_setuid` (`/usr/local/bin/py-report` hoặc `/usr/local/bin/perl-report`).
  - `EDVAR` (`1–3`): Chọn ngẫu nhiên trình soạn thảo/trình xem tệp trong dòng `sudo` dư thừa của `deploy` (`vim`, `nano` hoặc `less`).
- **Ngẫu nhiên hóa theo thời gian chạy (Runtime randomization)**:
  - Thời điểm thực hiện của cả 7 giai đoạn phụ thuộc vào thời gian khởi động máy và khoảng nghỉ ngẫu nhiên (25–35 giây giữa các lần dò), nên mốc `HH:MM` trong `findings.txt` là duy nhất cho từng phiên làm bài.
  - Tên tệp tạo tác sao chép `/etc/shadow` trong `/tmp` có 8 ký tự ngẫu nhiên.
  - Tập kiểm tra ẩn `/root/.bai17/hidden.jsonl` trên `siem` được `gen17.py` sinh ngẫu nhiên (IP, tài khoản, biến thể chương trình GTFOBins ngoài tập phát triển) và cô lập hoàn toàn trong container ẩn `siem` (`TERMINALS 0`), không thể truy cập qua Wazuh API.
- **Chống đọc đáp án từ `prestop.stdout`**: `target/_bin/prestop` chỉ xuất cờ trạng thái (`OK`/`PRESENT`), không in tên tài khoản, tên tệp hay mốc giờ thật.
- **Hệ thống gợi ý có kiểm soát (`goi-y`)**: Nội dung gợi ý cấp 2 và cấp 3 được nén và mã hóa Base64 trong `/usr/local/share/goi-y/bai17.dat`; mọi lần mở gợi ý đều được ghi nhật ký thời điểm, pha và cấp độ vào `~/.goi-y.log` (phục vụ đánh giá quá trình học tập).
- **Giới hạn đã biết được ghi nhận trong thiết kế**: Tệp `/root/.soc_truth` nằm trên `target` (kế thừa từ cấu trúc lab gốc), còn toàn bộ đáp án kiểm tra luật và bản đồ phủ thực tế đều được bảo vệ trên container ẩn `siem`.

---

## 11. Tệp mã nguồn chính của bài

| Đường dẫn tương đối (từ `labs/soc-privesc/`) | Mô tả ngắn |
| :--- | :--- |
| `config/start.config` | Cấu hình mạng `SOC_NET` (`172.20.0.0/24`), 4 container, chế độ ẩn `TERMINALS 0` cho `attacker` và `siem`, chỉ định `GRADE_CONTAINER target` |
| `config/parameter.config` | Định nghĩa 4 tham số cá nhân hóa `EMPNUM`, `NSPRAY`, `HVAR`, `EDVAR` |
| `config/about.txt` | Tóm tắt ngắn giới thiệu bài lab |
| `docs/read_first.txt` | Tài liệu hướng dẫn cho sinh viên (bối cảnh, topology, 5 pha nhiệm vụ, gợi ý cấp 1) |
| `instr_config/goals.config` | Định nghĩa toàn bộ 18 goal chấm điểm (8 goal gốc, 9 goal mở rộng và `bai17_pass`) |
| `instr_config/results.config` | Quy tắc trích xuất cờ kết quả từ `target:prestop.stdout`, `siem:prestop.stdout` và gợi ý `checkwork` |
| `attacker/_bin/fixlocal.sh` | Sinh cặp khóa SSH cửa sau, chèn khóa công khai vào `plant.sh` và khởi chạy nền `attack.sh` |
| `attacker/attack.sh` | Kịch bản tự động thực thi chuỗi sự cố 7 giai đoạn sau khi `siem` sẵn sàng |
| `attacker/plant.sh` | Script triển khai 4 lớp persistence trên `target` |
| `target/_bin/fixlocal.sh` | Thiết lập tài khoản nạn nhân/mồi, 2 lỗ hổng leo quyền, 3 điểm yếu hardening `H1–H3`, FIM realtime, nhiễu vận hành và mẫu `findings.txt` |
| `target/ops-noise.sh` | Script chạy mỗi 3 phút tạo nhiễu SSH, `sudo deploy`, đăng nhập quản trị và tạo user `intern*` |
| `target/_bin/prestop` | Script chấm điểm trên `target` (IOC, timeline 3 & 7 mốc, cách ly, gỡ bỏ, hardening, bản đồ phủ, dọn tạo tác) |
| `siem/bai17/bai17_prod_rules.xml` | Luật sản xuất nguyên trạng `100300` (level 12, phát hiện tạo tài khoản `UID=0`) |
| `siem/bai17/seed17.py` | Khởi tạo luật sản xuất, sửa decoder `0320-sudo_decoders.xml` thêm `sudo.program`, tạo user API `soc-tool` và sinh tập kiểm tra ẩn |
| `siem/bai17/gen17.py` | Bộ sinh kịch bản log có nhãn (`dev` và `hidden`) kèm hàm kiểm chứng bất biến cho 3 họ luật `L1`, `L2`, `L3` |
| `siem/bai17/grade17.py` | Bộ chấm luật tự động trên tập ẩn qua Wazuh API `/logtest`, kiểm tĩnh `timeframe`/`<mitre>` và tính bản đồ phủ thực tế `GT_COVER` |
| `siem/bai17/lib/replay.py`, `wzapi.py` | Thư viện giao tiếp Wazuh API và phát lại kịch bản theo phiên `/logtest` |
| `siem/_bin/prestop` | Xuất kết quả chấm luật và bản đồ phủ thực tế cho hệ thống chấm Labtainers |
| `defender/_bin/fixlocal.sh` | Cài đặt công cụ `kiem-thu-luat`, `thu-dong`, `goi-y`, sinh tập `dev.jsonl` và các biểu mẫu báo cáo |
| `defender/_bin/prestop` | Thu thập dự đoán, khảo sát, nhật ký gợi ý/kiểm thử và số dòng các tệp báo cáo |
| `defender/soc-tools/kiem-thu-luat` | Công cụ kiểm tra cú pháp XML cục bộ, nạp luật & CDB list lên `siem`, khởi động lại manager và đo Precision/Recall trên `dev.jsonl` |
| `defender/soc-tools/thu-dong`, `goi-y` | Công cụ thử đơn dòng log qua `/logtest` và tra cứu gợi ý phân cấp có ghi log |
| `defender/bai17/sudo-da-duyet.csv`, `admin-hosts.csv`, `gtfobins-sudo.txt` | Danh mục phê duyệt vận hành và tài liệu tham khảo offline phục vụ viết luật `L2`, `L3` và hardening |
| `dockerfiles/Dockerfile.soc-privesc.*.student` | 4 tệp Dockerfile dựng môi trường container, trong đó `siem` cấu hình systemd unit `seed-bai17` / `grade-bai17` và `defender` trích xuất thông tin đăng nhập dashboard từ ảnh `soc-wazuh` |
