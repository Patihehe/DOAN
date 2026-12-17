# Cơ chế Cá nhân hóa (Random đề) & Chấm điểm Tự động theo từng Bài Lab

Tài liệu này giải thích dễ hiểu và chi tiết cách hệ thống huấn luyện SOC trên **Labtainers + Wazuh** tạo đề khác nhau cho từng sinh viên và chấm điểm tự động (`checkwork`) cho toàn bộ **16 bài lab** (13 bài lộ trình chính + 3 bài mở rộng).

---

## 1. Tại sao phải cá nhân hóa và chấm tự động?

- **Chống chép bài:** Nếu đề giống hệt nhau, một sinh viên làm xong gửi đáp án (`answers.txt`, tên tài khoản, mã `FLAG`) cho cả lớp là ai cũng đạt. Nhờ cá nhân hóa, mỗi sinh viên nhận các giá trị IOC/tài khoản/dữ liệu khác nhau nhưng máy vẫn chấm chính xác cho từng người.
- **Đánh giá khách quan, không cần giảng viên chấm tay:** Khi sinh viên gõ `checkwork <tên_lab>`, hệ thống tự kiểm tra cả **kết quả điều tra**, **trạng thái khắc phục thực tế trên máy** (tường lửa, xóa mã độc, vá dịch vụ, giữ SLA) và **chất lượng luật phát hiện Wazuh**.

---

## 2. Ba cơ chế cá nhân hóa trong hệ thống

### Cơ chế 1 — Đổi tham số tự động theo mã SV (`RAND_REPLACE` trong `parameter.config`)
- **Áp dụng cho:** Các bài 4–5 container và bài có container không chạy ảnh nền `soc-wazuh` (Bài 4, 5, 6, 7, 8, 9, 10, 12 và MR-1, MR-2, MR-3).
- **Cách hoạt động:**
  1. Khi sinh viên mở lab lần đầu, Labtainers kết hợp **mã sinh viên/email** (`~/.local/share/labtainers/email.txt`) với `LAB_MASTER_SEED` để tạo ra một hạt giống (seed) riêng, tất định cho sinh viên đó.
  2. Script `parameterize.sh` tự động thay thế các token (như `EMPID`, `C2PORT`, `SECRETVAL`, `FLAGVAL`...) trong `fixlocal.sh`, `attack.sh`, `listen.py` bằng số ngẫu nhiên.
  3. Vì dùng chung một seed, cả `target` lẫn `attacker` nhận **cùng một giá trị** (ví dụ cùng 1 tài khoản nạn nhân `emp1731` hoặc cùng 1 cổng C2 `41820`).
- **Ví dụ dễ hiểu:**
  - Sinh viên A (`B22DCAT001`) → hệ thống bốc ra `EMPID = 1731` → `target` tạo `emp1731`, `attacker` tấn công `emp1731`.
  - Sinh viên B (`B22DCAT002`) → hệ thống bốc ra `EMPID = 4892` → `target` tạo `emp4892`, `attacker` tấn công `emp4892`.
  - Nếu B chép `1731` của A nộp vào → `checkwork` báo **Trượt (`N`)**.

### Cơ chế 2 — Máy `siem` ẩn tự sinh dữ liệu ngẫu nhiên (Self-Random Seed)
- **Áp dụng cho:** Các bài 2 container dùng ảnh nền dựng sẵn `localhost:5000/soc-wazuh:latest` (Bài 1, 2, 3 và Bài 13).
- **Lý do:** Vì `siem` dùng ảnh nền `soc-wazuh` dựng sẵn để tiết kiệm ~85% dung lượng đĩa, boot-hook `fixlocal.sh` mặc định của Labtainers bị bỏ qua nên `parameter.config` được **để trống có chủ đích**.
- **Cách hoạt động:**
  1. Khi container `siem` khởi động, dịch vụ `systemd` tự chạy `seed-data.py` (hoặc `shiftd`) ngay sau khi `wazuh-indexer` lên.
  2. Script tự tung hạt giống ngẫu nhiên để sinh log/cảnh báo nạp vào Wazuh Indexer, đồng thời lưu **đáp án chuẩn** vào thư mục `/root/` (quyền `root:0600`, ví dụ `/root/.onboarding_answers`, `/root/.bai18/seed`).
  3. Container `siem` đặt chế độ ẩn (`TERMINALS 0`) nên sinh viên không thể mở terminal đọc trộm script hay đáp án.
  4. Khi `checkwork` chạy, `prestop` (quyền `root`) đối chiếu bài nộp của sinh viên với tệp đáp án ẩn trong `/root/` rồi chỉ in kết quả chấm.

### Cơ chế 3 — Chấm trên Tập kiểm thử Ẩn (Hidden Test Set)
- **Áp dụng cho:** Các bài viết/tinh chỉnh luật phát hiện Wazuh (Bài 11, kết hợp thêm ở Bài 12 và Bài 13).
- **Lý do:** Nếu chỉ cho sinh viên test trên 1 tập log duy nhất, sinh viên có thể "học vẹt" viết luật khớp đúng vài dòng mẫu.
- **Cách hoạt động:**
  - **Tập Dev (công khai):** Đặt tại `~/dev/` để sinh viên chạy `kiem-thu-luat` tự xem FP/FN và sửa luật.
  - **Tập Test ẩn:** Đặt tại `/root/.hidden` (`root:0600`), chứa bộ log khác hoàn toàn kèm các biến thể né tránh.
  - Khi `checkwork`, `prestop` phát lại **tập Test ẩn** qua `wazuh-logtest`, tính trực tiếp **Precision** và **Recall** rồi chỉ in cờ đạt/không đạt.

---

## 3. Luồng hoạt động chung của lệnh `checkwork`

```mermaid
flowchart LR
    SV["Sinh viên chạy<br/>checkwork &lt;tên_lab&gt;"] --> PS["Labtainers chạy script prestop<br/>(quyền root) trên các container"]
    PS --> CHK["Kiểm tra thực tế:<br/>- Đáp án ẩn / raw-log<br/>- Trạng thái tường lửa, file, SLA<br/>- Chạy wazuh-logtest tập ẩn"]
    CHK --> OUT["In cờ kết quả vào prestop.stdout<br/>(vd: ATTACKER_BLOCKED, SHELL_OK)<br/>KHÔNG lộ đáp án"]
    OUT --> PKG["Đóng gói tệp .lab<br/>gửi sang container igrader"]
    PKG --> RES["results.config trích cờ/số<br/>bằng REGEX / FILE_REGEX"]
    RES --> GOAL["goals.config đánh giá logic<br/>trả bảng điểm Y / N"]
```

---

## 4. Bảng tổng hợp nhanh 16 bài lab

| Bài | Mã lab | Cơ chế Random | Tham số cá nhân hóa | Trọng tâm chấm điểm |
|:-:|:---|:---|:---|:---|
| 1 | `soc-onboarding` | Cơ chế 2 | Toàn bộ tập log Yesterday (`seed-data.py`) | 8 câu `answers.txt` + ≥ 3 biểu đồ `bai1*` |
| 2 | `soc-log-to-alert` | Cơ chế 2 | 4 mã `rule.id` + tập alert Yesterday | 8 câu `answers.txt` + ≥ 2 biểu đồ `bai2*` |
| 3 | `soc-baseline` | Cơ chế 2 | 3 bất thường ẩn trong 7 ngày log nền | 8 câu `answers.txt` + ≥ 2 biểu đồ `bai3*` |
| 4 | `soc-ssh-defense` | Cơ chế 1 | `EMPID` (1000–9999), `BKDR` (100–999) | 5 câu điều tra + chặn IP + gỡ 2 persistence + khóa `emp` |
| 5 | `soc-sqli-waf` | Cơ chế 1 | `SECRETVAL` (100000–999999) | 5 câu điều tra + bật WAF + chặn SQLi (403) + giữ SLA (200) |
| 6 | `soc-webshell` | Cơ chế 1 | `FLAGVAL` (100000–999999) trên `targetb` | 5 câu điều tra + vá & sạch `targeta` + SLA + nộp flag `targetb` |
| 7 | `soc-threathunt` | Cơ chế 1 | `C2PORT` (20000–65000) | 5 câu săn tìm + luật Wazuh nổ thật + chặn `.5` giữ SLA `.20` |
| 8 | `soc-dns-exfil` | Cơ chế 1 | `EXID` (1000–9999) | Chặn DNS `.5` + diệt cron/script + quyền file `600` + alert SIEM |
| 9 | `soc-decoder` | Cơ chế 1 | `ACID` (1000–9999), `TXID` (10000–99999) | 5 câu `findings.txt` + decoder & 4 rule (logtest) + không FP + chặn & khóa |
| 10 | `soc-alert-triage` | Cơ chế 1 | `ATKOCT`, `C2AOCT`, `C2DOCT` (100–240) | Triage ≥ 10/12, 0 miss TP, priority, evidence E ≥ 9/12, P1 `INC-113` |
| 11 | `soc-detection-tuning` | Cơ chế 3 | Tập log ẩn `/root/.hidden` | Baseline + `do-dac.txt` + Precision ≥ 90% & Recall ≥ 90% cả 2 họ + `<mitre>` |
| 12 | `soc-privesc` | Cơ chế 1 + 3 | `EMPNUM`, `NSPRAY`, `HVAR`, `EDVAR` + `hidden.jsonl` | 17 tiêu chí 5 pha (timeline, gỡ 4 persistence, 3 luật mới, hardening, IR) |
| 13 | `soc-shift-capstone` | Cơ chế 2 + 3 | Seed tự sinh `/root/.bai18/seed` + tập ẩn R-A/R-B | 3 cổng bắt buộc + thang 100 điểm (đạt ≥ 60) |
| MR-1 | `soc-ddos` | Cơ chế 1 | `BURST_VAL` (10–30) | Cấu hình `iptables` rate-limit / `syncookies` + Nginx `200 OK` |
| MR-2 | `soc-secrets-leak` | Cơ chế 1 | `ADMNUM`, `DBNUM`, `OPSNUM`, `APINUM`, `SMTPNUM`, `BAKNUM` | Phân loại rò rỉ, timeline, đóng `.git`/backup, xoay 3 bí mật, luật Wazuh |
| MR-3 | `soc-patch-pwn` | Cơ chế 1 | `FLAGVAL`, `XSSVAL` (100000–999999) | Vá SQLi + XSS & giữ SLA trên `targeta` + nộp 2 flag `targetb` |

---

## 5. Chi tiết cơ chế Random & Chấm điểm từng bài

### Bài 1: `soc-onboarding`
- **Cơ chế:** Cơ chế 2 (`parameter.config` để trống; `siem/seed-data.py` tự random).
- **Phần được random:** Số lượng sự kiện SSH thất bại, mã tài khoản `user<id>` bị thử nhiều nhất, IP ngoài `203.0.113.X`, số lỗi HTTP 404/403, giờ cao điểm (0–23), số cảnh báo `level >= 10`, IP nội bộ `172.20.0.X` đăng nhập SSH thành công đầu tiên.
- **Lưu đáp án & chống gian lận:** Ghi vào `/root/.onboarding_answers` trên container `siem` ẩn (`TERMINALS 0`).
- **Cách chấm:** `prestop` đọc `~/answers.txt` của sinh viên, đối chiếu từng số `C1..C8` với đáp án ẩn (`q1..q8`) và gọi API Saved Objects của Wazuh Dashboard kiểm tra tồn tại ≥ 3 biểu đồ có tiền tố `bai1` (`bai1_partB`).

### Bài 2: `soc-log-to-alert`
- **Cơ chế:** Cơ chế 2 (`siem/seed-data.py` tự random).
- **Phần được random:** 4 mã `rule.id` (cảnh báo mức cao nhất, SSH fail, SSH success, web alert) và số lượng bản ghi nạp vào chỉ mục ngày Yesterday.
- **Lưu đáp án:** Tệp ẩn trong `/root/` trên container `siem` ẩn.
- **Cách chấm:** Đối chiếu 8 câu số nguyên `C1..C8` trong `~/answers.txt` (`q1..q8`) và kiểm tra ≥ 2 biểu đồ tiền tố `bai2` trên Dashboard (`bai2_partB`).

### Bài 3: `soc-baseline`
- **Cơ chế:** Cơ chế 2 (`siem/seed-data.py` tự random).
- **Phần được random:** Toàn bộ 7 ngày log nền `level=3` và thông số của 3 bất thường ẩn: giờ đăng nhập đêm của `admin` (`02–05h`) + IP ngoài `203.0.113.X`, tài khoản `user<id>` đăng nhập từ `5–8` IP ngoài, và máy nội bộ `172.20.0.X` có `40–90` kết nối outbound.
- **Lưu đáp án:** Tệp ẩn trong `/root/` trên container `siem` ẩn.
- **Cách chấm:** Đối chiếu 8 câu `C1..C8` trong `~/answers.txt` (`q1..q8`) và kiểm tra ≥ 2 biểu đồ tiền tố `bai3` (`bai3_partB`).

### Bài 4: `soc-ssh-defense`
- **Cơ chế:** Cơ chế 1 (`RAND_REPLACE`).
- **Tham số random:**
  - `EMPID` (`1000–9999`): thay vào cả `target:.local/bin/fixlocal.sh` và `attacker:attack.sh` → tạo tài khoản nạn nhân `emp<EMPID>`.
  - `BKDR` (`100–999`): thay vào `attacker:attack.sh` → gắn vào comment khóa SSH `backdoor-<BKDR>@attacker` và tên cron `/tmp/.beacon<BKDR>.sh`.
- **Cách chấm:** So sánh `~/dieu-tra.txt` (`q1..q5`) với `parameter.EMPID`, `parameter.BKDR`; `prestop` trên `target` kiểm tra luật `iptables` chặn `172.20.0.5`, không còn khóa SSH backdoor, không còn cron độc hại và tài khoản `emp<EMPID>` đã bị khóa (`passwd -l`).

### Bài 5: `soc-sqli-waf`
- **Cơ chế:** Cơ chế 1 (`RAND_REPLACE`).
- **Tham số random:** `SECRETVAL` (`100000–999999`) thay vào `target:.local/bin/fixlocal.sh` → sinh bản ghi `FLAG-<SECRETVAL>` trong bảng `secret_store`.
- **Cách chấm:** So sánh `W1..W5` trong `~/dieu-tra.txt` (bao gồm `SECRETVAL`); `prestop` kiểm tra `SecRuleEngine On`, gửi mẫu kiểm thử SQLi phải trả về `403` (`waf_blocks_sqli`) và gửi yêu cầu hợp lệ phải trả về `200` (`service_available`).

### Bài 6: `soc-webshell`
- **Cơ chế:** Cơ chế 1 (`RAND_REPLACE`).
- **Tham số random:** `FLAGVAL` (`100000–999999`) thay vào `targetb:.local/bin/fixlocal.sh` → sinh cờ cá nhân hóa trên hệ B (`targetb` không có shell cho sinh viên).
- **Cách chấm:**
  - Điều tra: `d1..d5` từ `~/dieu-tra.txt` trên `targeta`.
  - Blue Team (`blue_patched`): `prestop` trên `targeta` kiểm tra sạch tệp lạ trong `uploads/`, thử tải tệp `.phtml` không còn thực thi được (`_rce_open` = false), và tải ảnh `.jpg` hợp lệ vẫn thành công (`SLA_OK`).
  - Red Team (`red_flag`): `targetb` tự xác minh cờ sinh viên nộp qua `/submit.php` khớp `FLAGVAL` (`FLAG_OK`).

### Bài 7: `soc-threathunt`
- **Cơ chế:** Cơ chế 1 (`RAND_REPLACE`).
- **Tham số random:** `C2PORT` (`20000–65000`) thay đồng bộ vào `target:.local/bin/fixlocal.sh` và `attacker:listen.py` → mỗi sinh viên có một cổng C2 khác nhau.
- **Cách chấm:** So sánh `H1..H5` trong `~/dieu-tra.txt` (`H5 = C2PORT`); kiểm tra luật tùy biến trên `siem` đã nổ thật trong `alerts.log` (`detection_rule`); kiểm tra `target` đã chặn `172.20.0.5` (`contained`) nhưng vẫn kết nối bình thường tới SIEM `172.20.0.20` (`sla_ok`).

### Bài 8: `soc-dns-exfil`
- **Cơ chế:** Cơ chế 1 (`RAND_REPLACE`).
- **Tham số random:** `EXID` (`1000–9999`) thay đồng bộ vào `target:.local/bin/fixlocal.sh`, `attacker:attack.sh`, `docs/read_first.txt` → sinh tên miền C2 riêng `exfil-<EXID>.attacker.com`.
- **Cách chấm:** `prestop` kiểm tra chặn UDP/TCP 53 tới `172.20.0.5` (`dns_c2_blocked`), đã xóa `/etc/cron.d/dns-sync` & `/usr/local/bin/.dns_exfil.sh` & diệt tiến trình (`malware_eliminated`), quyền `/opt/company/secret_vault.txt` là `root:root 600` (`data_protected`) và SIEM có bằng chứng phát hiện (`tunnel_detected`).

### Bài 9: `soc-decoder`
- **Cơ chế:** Cơ chế 1 (`RAND_REPLACE`).
- **Tham số random:**
  - `ACID` (`1000–9999`) → tài khoản ví VIP bị chiếm `cfo_<ACID>`.
  - `TXID` (`10000–99999`) → mã giao dịch rút tiền trái phép `TX#<TXID>`.
- **Cách chấm:**
  - `prestop` trên `target` đọc lại chính `/var/log/xpay/transactions.log` để đối chiếu 5 trường trong `~/findings.txt` (`reported`), kiểm tra chặn `172.20.0.5` (`responded`), khóa `cfo_<ACID>` trong `/etc/xpay/locked_accounts` (`account_secured`) và giữ kết nối SIEM (`sla_ok`).
  - `prestop` trên `siem` bơm trực tiếp các dòng log mẫu (giao dịch rút tiền lớn, giao dịch hợp lệ 6 chữ số, ngưỡng biên 9.999.999, 1 dòng FAIL lẻ) vào `wazuh-logtest` để kiểm tra `decoder_ok`, `high_value_detected`, `no_false_positive` và kiểm tra cấu trúc rule tần suất (`bruteforce_detected`).

### Bài 10: `soc-alert-triage`
- **Cơ chế:** Cơ chế 1 (`RAND_REPLACE`).
- **Tham số random:** 3 octet IP trong khoảng `100–240` thay vào `defender:.local/bin/fixlocal.sh`:
  - `ATKOCT` → IP kẻ tấn công ngoài `203.0.113.<ATKOCT>` (bằng chứng cho `INC-101/103/105/109`).
  - `C2AOCT` → IP C2 `198.51.100.<C2AOCT>` (`INC-107`).
  - `C2DOCT` → IP C2 `192.0.2.<C2DOCT>` (`INC-113`).
- **Cách chấm:** `prestop` trên `defender` đọc lại chính các tệp `~/raw-logs/*.log` để đối chiếu với `~/triage.txt` và `~/leo-thang.txt` (dùng tiền tố `cw_*` chống chấm dính): độ chính xác ≥ 10/12, không bỏ sót TP nào, leo thang thừa ≤ 1, ưu tiên đúng, bằng chứng `E` ≥ 9/12, xử lý đúng P1 `INC-113` và không chọn hành động phá hủy bằng chứng `4/6/7`.

### Bài 11: `soc-detection-tuning`
- **Cơ chế:** Cơ chế 3 (Tập kiểm thử ẩn).
- **Phần ẩn chống học vẹt:** Tập log `/root/.hidden` (`root:0600`) tách biệt hoàn toàn với tập Dev `~/dev/shell.tsv` và `~/dev/web.tsv`, bổ sung thêm biến thể né tránh.
- **Cách chấm:** `prestop` trên `siem` dùng `cw_*` (chỉ xét lần chạy mới nhất): kiểm tra ≥ 3/4 câu gốc rễ trong `~/do-dac.txt`, đã đo baseline trước khi sửa (`baseline_measured`), chạy `wazuh-logtest` trên tập ẩn yêu cầu **Precision ≥ 90% và Recall ≥ 90%** cho cả 2 họ Reverse Shell (`shell_ok`) và SQLi (`web_ok`), cú pháp hợp lệ, đúng dải ID và luật `level >= 10` bắt buộc có `<mitre>` (`rules_ok`).

### Bài 12: `soc-privesc`
- **Cơ chế:** Kết hợp Cơ chế 1 (`RAND_REPLACE`) + Cơ chế 3 (Tập ẩn `hidden.jsonl`).
- **Tham số random:**
  - `EMPNUM` (`1000–9999`): đồng bộ `target` và `attacker` → nạn nhân `emp<EMPNUM>`, backdoor `svc-<EMPNUM>`.
  - `NSPRAY` (`10–14`): số tài khoản bị dò trong đợt password spraying.
  - `HVAR` (`1–2`): trình thông dịch mang capability nguy hiểm (`1=python3`, `2=perl`).
  - `EDVAR` (`1–3`): chương trình trong dòng `sudo` nguy hiểm của `deploy` (`1=vim`, `2=nano`, `3=less`).
- **Cách chấm:** 17 mục con phủ đủ 5 pha (nhận định ban đầu, timeline 7 giai đoạn & `COVER_0..6`, cô lập `.5`, gỡ 2 vector privesc + 4 lớp persistence, 3 luật mới L1/L2/L3 đạt chuẩn trên tập ẩn `hidden.jsonl`, gia cố capability & `sudoers` không làm hỏng `deploy` & `PermitRootLogin no`, báo cáo NIST) → tổng hợp thành `bai17_pass`.

### Bài 13: `soc-shift-capstone`
- **Cơ chế:** Kết hợp Cơ chế 2 (Self-Random Seed trên `siem`) + Cơ chế 3 (Tập ẩn).
- **Phần được random:** Khi khởi động lần đầu, `siem` tự sinh hạt giống lưu ở `/root/.bai18/seed`. Từ cùng hạt giống này, `shiftd` sinh lịch làn sóng ticket, tập phát triển của yêu cầu luật khẩn R-A/R-B giao cho `defender`, và tập kiểm thử ẩn để chấm.
- **Cách chấm:** 3 cổng bắt buộc (0 bỏ sót P1, luật dập bão không làm mù SIEM, luật IR khẩn triển khai trước khi hết ca) + thang điểm 100 (**40 điểm** phân loại & gom sự cố + **30 điểm** kịp thời theo SLA + **30 điểm** chất lượng luật trên tập ẩn; đạt ≥ 60 điểm).

### Mở rộng 1: `soc-ddos`
- **Cơ chế:** Cơ chế 1 (`RAND_REPLACE`).
- **Tham số random:** `BURST_VAL` (`10–30`) thay vào `target:.local/bin/fixlocal.sh` và `docs/read_first.txt` → ngưỡng rate-limit riêng cho từng sinh viên.
- **Cách chấm:** `prestop` kiểm tra luật giới hạn tốc độ `iptables` (`limit`/`hashlimit`) hoặc `net.ipv4.tcp_syncookies=1` và xác minh Nginx vẫn trả về `200 OK` cho truy cập hợp lệ.

### Mở rộng 2: `soc-secrets-leak`
- **Cơ chế:** Cơ chế 1 (`RAND_REPLACE`).
- **Tham số random:** 6 số ngẫu nhiên `1000–9999` (`ADMNUM`, `DBNUM`, `OPSNUM`, `APINUM`, `SMTPNUM`, `BAKNUM`) sinh bộ tài khoản, mật khẩu, API key và tên tệp backup riêng cho từng sinh viên.
- **Cách chấm:** Kiểm tra báo cáo phân loại `CONFIRMED_LEAKED`/`EXPOSED_UNTOUCHED` + 3 mốc thời gian, đóng công khai `.git` & xóa backup, xoay đủ 3 bí mật không phá SLA web, và luật Wazuh không báo giả trên `favicon.ico`.

### Mở rộng 3: `soc-patch-pwn`
- **Cơ chế:** Cơ chế 1 (`RAND_REPLACE`).
- **Tham số random:** `FLAGVAL` (`100000–999999`) và `XSSVAL` (`100000–999999`) thay vào `targetb:.local/bin/fixlocal.sh` → sinh 2 cờ cá nhân hóa riêng trên hệ B.
- **Cách chấm:** Kiểm tra bản vá SQLi (Prepared Statements) + XSS (output encoding) và duy trì SLA chức năng NoteBox trên `targeta`; xác minh sinh viên nộp đủ 2 cờ cá nhân hóa trên `targetb`.

---

## 6. Các lớp chống gian lận bổ sung

1. **Ẩn container `siem` và `attacker` (`TERMINALS 0`):** Sinh viên không thể mở terminal vào `attacker` để xem kịch bản hay vào `siem` để đọc đáp án trong `/root/`.
2. **Phân quyền `root:0600`:** Toàn bộ đáp án chuẩn (`/root/.onboarding_answers`, `/root/.bai18/seed`) và tập log kiểm thử ẩn (`/root/.hidden`, `hidden.jsonl`) chỉ có `root` (script `prestop`) mới đọc được.
3. **Không in đáp án ra `prestop.stdout`:** `prestop` chỉ in cờ trạng thái (`OK` / `FAIL`) hoặc gợi ý hướng xử lý, không bao giờ in giá trị đáp án thật.
4. **Chống "chấm dính" (sticky result):** Ở các bài mới (`soc-alert-triage`, `soc-detection-tuning`, `soc-shift-capstone`), `results.config` dùng tiền tố `cw_*` để `igrader` **chỉ xét lần chạy `prestop.stdout` mới nhất**, tránh trường hợp sinh viên từng làm đúng 1 lần rồi sửa sai nhưng vẫn được tính đạt.
