# Kịch bản chi tiết các bài Lab — Hệ thống huấn luyện SOC trên Labtainers + Wazuh

Tài liệu này mô tả chi tiết kịch bản, bối cảnh doanh nghiệp giả lập (**Công ty X**), kiến trúc container, luồng dữ liệu/tấn công tự động, nhiệm vụ từng pha của sinh viên và cơ chế chấm điểm tự động (`checkwork`) cho toàn bộ **16 bài lab** trong dự án:
- **13 bài trong lộ trình đào tạo SOC chính** (từ Chặng 0 đến Chặng 4, triển khai tự động qua `setup-newvm.sh`).
- **3 bài mở rộng** có sẵn trong thư mục `labs/` (`soc-ddos`, `soc-secrets-leak`, `soc-patch-pwn`).

---

## 1. Tổng quan kiến trúc & lộ trình

### 1.1. Các mô hình triển khai container
Mọi bài lab chạy trong mạng ảo cô lập của Labtainers (`172.20.0.0/24`) và dùng chung ảnh nền SIEM `localhost:5000/soc-wazuh:latest` (đã cài sẵn Wazuh Indexer, Manager, Dashboard):
- **Mô hình 1 container (`siem`)**: Tập trung vào kỹ nghệ phát hiện (Detection Engineering) và đánh giá precision/recall bằng `wazuh-logtest` (`soc-detection-tuning`).
- **Mô hình 2 container (`siem` ẩn + `defender`)**: Tập trung vào truy vấn SIEM, điều tra log, phân loại cảnh báo (Triage) và ca trực mô phỏng (`soc-onboarding`, `soc-log-to-alert`, `soc-baseline`, `soc-alert-triage`, `soc-shift-capstone`). Container `siem` ẩn terminal nên sinh viên không đọc được script nạp dữ liệu hay đáp án chuẩn.
- **Mô hình 4 container (`attacker` ẩn + `target` + `siem` + `defender`)**: Đầy đủ vòng lặp **Automated Attacker vs. Defender + SIEM** — tấn công thật trong mạng nội bộ, log đổ về Wazuh theo thời gian thực, sinh viên điều tra trên `defender`/`siem` và khắc phục trực tiếp trên `target`.
- **Mô hình 5 container Hybrid (`attacker` ẩn + `targeta` + `targetb` + `siem` + `defender`)**: Mô hình *Patch & Pwn* — sinh viên vừa đóng vai **Blue Team** vá hệ thống `targeta`, vừa đóng vai **Red Team** kiểm chứng lỗ hổng có kiểm soát trên `targetb` (`soc-webshell`, `soc-patch-pwn`).

### 1.2. Bảng tổng hợp 16 bài lab

| # | Mã bài lab | Chặng | Kiến trúc | Trọng tâm kỹ năng |
|:-:|:---|:---|:---|:---|
| 1 | `soc-onboarding` | Chặng 0 — Nhập môn SIEM | 2 container (`siem`, `defender`) | Làm quen Wazuh Dashboard, truy vấn KQL/DQL, tạo biểu đồ |
| 2 | `soc-log-to-alert` | Chặng 0 — Nhập môn SIEM | 2 container (`siem`, `defender`) | Pipeline `raw log → pre-decoder → decoder → rule → alert` |
| 3 | `soc-baseline` | Chặng 0 — Nhập môn SIEM | 2 container (`siem`, `defender`) | Phân tích đường cơ sở 7 ngày, tìm bất thường không có cảnh báo đỏ |
| 4 | `soc-ssh-defense` | Chặng 1 — Tấn công cơ bản & Ứng phó | 4 container | Điều tra SSH brute-force, chặn IP, gỡ 2 lớp persistence, khóa tài khoản |
| 5 | `soc-sqli-waf` | Chặng 1 — Tấn công cơ bản & Ứng phó | 4 container | Điều tra SQL Injection trên web, bật & viết luật WAF ModSecurity |
| 6 | `soc-webshell` | Chặng 1 — Hybrid (Blue + Red) | 5 container | Điều tra & vá lỗ hổng upload webshell (`.phtml`), kiểm chứng trên hệ B |
| 7 | `soc-threathunt` | Chặng 2 — Săn tìm mối đe dọa & Luật phát hiện | 4 container | Threat hunting C2 ẩn, viết luật Wazuh phát hiện, cô lập không phá SLA |
| 8 | `soc-dns-exfil` | Chặng 2 — Săn tìm mối đe dọa & Luật phát hiện | 4 container | Phát hiện & chặn DNS Tunneling tuồn dữ liệu, bảo vệ file mật |
| 9 | `soc-decoder` | Chặng 2 — Săn tìm mối đe dọa & Luật phát hiện | 4 container | Viết Custom Decoder + cây 4 luật tương quan cho ứng dụng nội bộ `xpayd` |
| 10 | `soc-alert-triage` | Chặng 3 — Phân loại & Tinh chỉnh SOC | 2 container (`siem`, `defender`) | Phân loại 12 ticket (TP/BTP/FP) + xử lý P1 trực tiếp + đề xuất tuning |
| 11 | `soc-detection-tuning` | Chặng 3 — Phân loại & Tinh chỉnh SOC | 1 container (`siem`) | Tinh chỉnh luật Reverse Shell & SQLi đạt Precision ≥ 90% & Recall ≥ 90% |
| 12 | `soc-privesc` | Chặng 4 — Ứng phó sự cố & Ca trực (Flagship) | 4 container | Điều tra chuỗi APT 7 giai đoạn, gỡ 4 lớp persistence, viết 3 luật vá lỗ hổng, báo cáo NIST |
| 13 | `soc-shift-capstone` | Chặng 4 — Ứng phó sự cố & Ca trực (Capstone) | 2 container (`siem`, `defender`) | Ca trực Tier-1 90 phút theo thời gian thực: gom sự cố, dập bão cảnh báo, viết luật khẩn |
| MR-1 | `soc-ddos` | Mở rộng — Phòng thủ mạng | 4 container | Chống SYN Flood (hping3) bằng rate-limiting `iptables` / `SYN cookies` |
| MR-2 | `soc-secrets-leak` | Mở rộng — Rò rỉ bí mật | 4 container | Điều tra lộ `.git` & file backup, xoay 3 khóa bí mật không gián đoạn SLA, viết luật |
| MR-3 | `soc-patch-pwn` | Mở rộng — Hybrid (Blue + Red) | 5 container | Điều tra & vá UNION SQLi + Stored XSS trên NoteBox (`targeta`), kiểm chứng trên `targetb` |

---

## 2. Chi tiết 13 bài lab trong lộ trình đào tạo SOC chính

---

### Bài 1: `soc-onboarding` — Nhập môn Wazuh Dashboard & Truy vấn log

- **Chặng:** Chặng 0 — Nhập môn SIEM
- **Kiến trúc:** 2 container — `siem` (`172.20.0.20`, ẩn terminal) và `defender` (`172.20.0.30`, trạm sinh viên có Firefox)
- **Mục tiêu:** Làm quen giao diện Wazuh Dashboard (Discover, Visualize), cách chọn khung thời gian, lọc trường dữ liệu, đọc thống kê cơ bản và lưu biểu đồ giám sát.

#### Bối cảnh
Ngày làm việc đầu tiên tại SOC của Công ty X. Hệ thống đã ghi nhận toàn bộ log của ngày hôm qua (gồm truy cập web Apache, đăng nhập SSH và các cảnh báo tương quan) vào máy chủ SIEM Wazuh. Sinh viên cần truy vấn dữ liệu để trả lời nhanh các câu hỏi vận hành và dựng bộ biểu đồ theo dõi ban đầu.

#### Cơ chế dữ liệu & Cá nhân hóa
- Khi container `siem` khởi động, dịch vụ systemd `seed-onboarding.service` chạy `seed-data.py` ngay sau khi `wazuh-indexer` sẵn sàng.
- Script sinh ngẫu nhiên một tập sự kiện log trong khung thời gian **Yesterday** dựa trên hạt giống gắn với danh tính sinh viên, nạp trực tiếp vào chỉ mục `wazuh-alerts-*` qua API `_bulk`, đồng thời ghi đáp án chuẩn vào `/root/.onboarding_answers`.
- Nhờ cá nhân hóa, mỗi sinh viên có số lượng sự kiện, tài khoản `user<id>` bị brute-force nhiều nhất, IP nguồn `203.0.113.X`, giờ cao điểm và IP đăng nhập SSH thành công khác nhau.

#### Nhiệm vụ của sinh viên
- **Phần A — Truy vấn số liệu (`~/answers.txt` trên `defender`):** Mở Wazuh Dashboard (`https://172.20.0.20`), chuyển sang mục Discover với khung thời gian *Yesterday* và tìm 8 giá trị số nguyên (`C1..C8`):
  1. `C1`: Tổng số sự kiện đăng nhập SSH thất bại.
  2. `C2`: Mã số `<id>` của tài khoản `user<id>` có nhiều lần đăng nhập SSH thất bại nhất.
  3. `C3`: Octet cuối `X` của IP nguồn ngoài (`203.0.113.X`) gửi nhiều yêu cầu web nhất.
  4. `C4`: Tổng số yêu cầu web trả về mã HTTP `404`.
  5. `C5`: Khung giờ cao điểm (0–23) có nhiều cảnh báo nhất.
  6. `C6`: Tổng số yêu cầu web trả về mã HTTP `403`.
  7. `C7`: Số cảnh báo mức cao (`rule.level >= 10`).
  8. `C8`: Octet cuối `X` của IP nội bộ (`172.20.0.X`) đăng nhập SSH thành công đầu tiên.
- **Phần B — Dựng biểu đồ trên Dashboard:** Tạo và lưu tối thiểu 3 biểu đồ (Visualization) mang tiền tố `bai1` (ví dụ `bai1-top-ip`, `bai1-http-status`, `bai1-theo-gio`).

#### Chấm điểm tự động (`checkwork`)
- `q1..q8`: Đối chiếu từng số nguyên trong `~/answers.txt` với `/root/.onboarding_answers` (`integer_equal`).
- `bai1_partB`: Truy vấn trực tiếp API Saved Objects của Wazuh Dashboard để xác nhận tồn tại ≥ 3 biểu đồ hợp lệ có tiền tố `bai1`.

#### Điểm nhấn sư phạm
Xóa bỏ bỡ ngỡ ban đầu khi làm việc với SIEM; hình thành thói quen chọn đúng khung thời gian, sử dụng bộ lọc trường thay vì tìm kiếm toàn văn bừa bãi.

---

### Bài 2: `soc-log-to-alert` — Luồng xử lý từ Log thô đến Cảnh báo

- **Chặng:** Chặng 0 — Nhập môn SIEM
- **Kiến trúc:** 2 container — `siem` (`172.20.0.20`, ẩn) và `defender` (`172.20.0.30`)
- **Mục tiêu:** Hiểu bản chất kiến trúc xử lý sự kiện của Wazuh: `raw log → pre-decoder → decoder → rule → alert`, phân biệt rõ vai trò của **decoder** (bóc tách trường) và **rule** (đánh giá mức độ, gán ID và sinh cảnh báo).

#### Bối cảnh
Nhiều phân tích viên mới thường nhầm lẫn giữa việc "Wazuh không có decoder" và "Wazuh không có rule". Công ty X cung cấp tập cảnh báo của ngày hôm qua với đầy đủ thông tin giải phẫu bên trong (`full_log`, `predecoder.*`, `decoder.name`, `rule.id`, `rule.level`, `data.*`) để sinh viên mổ xẻ cấu trúc từng bản ghi JSON.

#### Cơ chế dữ liệu & Cá nhân hóa
- `seed-data.py` tự động nạp tập cảnh báo ngày *Yesterday* chứa các nhóm log SSH, Apache và sự kiện mức cao, trong đó 4 mã `rule.id` được sinh ngẫu nhiên theo danh tính sinh viên để chống sao chép đáp án.

#### Nhiệm vụ của sinh viên
- **Phần A — Giải phẫu bản ghi log (`~/answers.txt` trên `defender`):** Trả lời 8 câu hỏi số nguyên (`C1..C8`):
  1. `C1`, `C2`: `rule.id` và `rule.level` của cảnh báo có mức nghiêm trọng cao nhất.
  2. `C3`: `rule.id` của sự kiện SSH đăng nhập thất bại.
  3. `C4`: `rule.id` của sự kiện SSH đăng nhập thành công.
  4. `C5`: Tên trường chứa mã trạng thái HTTP sau khi decoder bóc tách (trắc nghiệm dạng số: `data.id`).
  5. `C6`: `rule.id` của cảnh báo web tương ứng.
  6. `C7`: Xác định vị trí bước áp luật trong chuỗi xử lý của Wazuh.
  7. `C8`: Mức `rule.level` tối đa trong thang điểm Wazuh (`15`).
- **Phần B — Trực quan hóa phân bố:** Tạo và lưu tối thiểu 2 biểu đồ mang tiền tố `bai2` (`bai2-theo-decoder`, `bai2-theo-level`).

#### Chấm điểm tự động (`checkwork`)
- `q1..q8`: Đối chiếu chính xác 8 đáp án với ground truth cá nhân hóa.
- `bai2_partB`: Kiểm tra ≥ 2 biểu đồ `bai2*` đã lưu trên Wazuh Dashboard.

#### Điểm nhấn sư phạm
Đặt nền móng kiến thức bắt buộc trước khi sinh viên bước vào viết decoder và rule tùy biến ở Chặng 2 và Chặng 3.

---

### Bài 3: `soc-baseline` — Phân tích Đường cơ sở (Baseline) & Tìm Bất thường Ẩn

- **Chặng:** Chặng 0 — Nhập môn SIEM
- **Kiến trúc:** 2 container — `siem` (`172.20.0.20`, ẩn) và `defender` (`172.20.0.30`)
- **Mục tiêu:** Rèn luyện tư duy phát hiện dựa trên hành vi bình thường (baseline) thay vì chỉ ngồi chờ cảnh báo đỏ mức cao.

#### Bối cảnh
Suốt 7 ngày qua, dashboard của Công ty X hoàn toàn "xanh" — không có bất kỳ cảnh báo mức cao nào (`rule.level` toàn bộ ở mức `3`). Tuy nhiên, đội bảo mật nghi ngờ có hoạt động bất thường ẩn mình dưới dạng các sự kiện hợp lệ.

#### Cơ chế dữ liệu & Cá nhân hóa
- `seed-data.py` sinh **7 ngày** log nền bình thường (đăng nhập giờ hành chính, lưu lượng firewall thông thường) ở mức `rule.level = 3`, đồng thời trộn ngầm **3 điểm bất thường (anomalies)** cá nhân hóa:
  - **Bất thường A (Thời điểm):** 1 phiên đăng nhập tài khoản `admin` vào khung giờ đêm (`02:00–05:00`) từ IP ngoài `203.0.113.X`.
  - **Bất thường B (Đa nguồn):** 1 tài khoản `user<id>` đăng nhập từ bất thường nhiều IP bên ngoài (`5–8` IP khác nhau).
  - **Bất thường C (Lưu lượng ra ngoài):** 1 máy chủ nội bộ `172.20.0.X` phát sinh lượng kết nối outbound firewall tăng đột biến (`40–90` kết nối).

#### Nhiệm vụ của sinh viên
- **Phần A — Truy tìm 3 bất thường (`~/answers.txt` trên `defender`):** Chọn khung thời gian **Last 7 days**, dùng thống kê phân bố theo giờ, theo tài khoản và theo máy nguồn để tìm 8 thông số (`C1..C8`) mô tả đầy đủ 3 bất thường A, B, C.
- **Phần B — Biểu đồ baseline:** Lưu tối thiểu 2 biểu đồ mang tiền tố `bai3` (`bai3-dangnhap-theo-gio`, `bai3-outbound-theo-may`) làm nổi bật điểm dị biệt.

#### Chấm điểm tự động (`checkwork`)
- `q1..q8`: Khớp toàn bộ 8 chỉ số cá nhân hóa của 3 bất thường.
- `bai3_partB`: Xác nhận ≥ 2 biểu đồ `bai3*` đã lưu trên Dashboard.

#### Điểm nhấn sư phạm
Chứng minh thực tế rằng kẻ tấn công dùng tài khoản hợp lệ hoặc hành vi cường độ thấp sẽ không kích hoạt luật mặc định; chỉ khi biết "bình thường trông như thế nào" mới nhận ra "bất thường".

---

### Bài 4: `soc-ssh-defense` — Điều tra SSH Brute-force & Gỡ bỏ Persistence

- **Chặng:** Chặng 1 — Tấn công cơ bản & Ứng phó
- **Kiến trúc:** 4 container — `attacker` (`172.20.0.5`, ẩn), `target` (`172.20.0.10`), `siem` (`172.20.0.20`), `defender` (`172.20.0.30`)
- **MITRE ATT&CK:** `T1110` (Brute Force), `T1078` (Valid Accounts), `T1098.004` (SSH Authorized Keys), `T1053.003` (Cron)

#### Bối cảnh
Máy chủ Linux `target` của Công ty X đang hứng chịu đợt dò mật khẩu SSH từ bên ngoài. Wazuh Agent trên `target` đẩy log `/var/log/auth.log` về `siem` theo thời gian thực.

#### Luồng tấn công tự động
- Container `attacker` (`172.20.0.5`) chạy vòng lặp tấn công mỗi ~20 giây:
  1. Dò mật khẩu liên tục vào tài khoản `alice` (tạo nhiễu cảnh báo lớn trên SIEM).
  2. Đăng nhập thành công vào tài khoản nhân viên có mật khẩu yếu `emp<EMPID>` (mã số cá nhân hóa theo sinh viên).
  3. Cài đặt **2 lớp duy trì quyền truy cập (persistence)**: chèn khóa SSH công khai `backdoor-<BKDR>@attacker` vào `~/.ssh/authorized_keys` và tạo tác vụ cron định kỳ chạy `/tmp/.beacon<BKDR>.sh`.

#### Nhiệm vụ của sinh viên
- **Phần A — Điều tra (`~/dieu-tra.txt` trên `target`):** Xem cảnh báo trên Wazuh Dashboard và đối chiếu trên `target` để điền 5 câu (`C1..C5`): octet cuối IP kẻ tấn công (`5`), mã `EMPID` bị xâm nhập, tài khoản bị brute-force làm nhiễu (`alice`), mã implant `BKDR` và tổng số lớp persistence (`2`).
- **Phần B — Cô lập & Diệt trừ đúng thứ tự trên `target`:**
  1. **Chặn IP trước:** Dùng `iptables` chặn mọi lưu lượng từ `172.20.0.5` để ngăn kẻ tấn công cài lại backdoor sau mỗi 20 giây.
  2. **Gỡ persistence:** Xóa khóa SSH lạ khỏi `authorized_keys` và xóa cronjob `/tmp/.beacon<BKDR>.sh`.
  3. **Khóa tài khoản bị lộ:** Vô hiệu hóa tài khoản `emp<EMPID>` (ví dụ `passwd -l`).

#### Chấm điểm tự động (`checkwork`)
- `q1..q5`: Đúng 5/5 câu điều tra trong `~/dieu-tra.txt`.
- `blocked_attacker`, `backdoor_key_removed`, `malicious_cron_removed`, `account_secured` → tổng hợp thành `incident_resolved`.

#### Điểm nhấn sư phạm
Giảng dạy nguyên tắc cốt lõi của ứng phó sự cố: **cô lập nguồn tấn công trước khi dọn dẹp**, nếu không kẻ tấn công tự động sẽ liên tục tái xâm nhập; đồng thời phân biệt tài khoản "ồn ào nhất" (`alice`) với tài khoản "thực sự bị chiếm" (`emp<EMPID>`).

---

### Bài 5: `soc-sqli-waf` — Điều tra SQL Injection & Triển khai WAF ModSecurity

- **Chặng:** Chặng 1 — Tấn công cơ bản & Ứng phó
- **Kiến trúc:** 4 container — `attacker` (`172.20.0.5`, ẩn), `target` (`172.20.0.10`, Apache + PHP + MariaDB + ModSecurity), `siem` (`172.20.0.20`), `defender` (`172.20.0.30`)
- **MITRE ATT&CK:** `T1190` (Exploit Public-Facing Application)

#### Bối cảnh
Ứng dụng web bán hàng trên `target` có lỗ hổng SQL Injection tại trang xem chi tiết sản phẩm (`/product.php?id=`). ModSecurity đã được cài đặt trên Apache nhưng đang ở chế độ chỉ phát hiện/tắt ngăn chặn.

#### Luồng tấn công tự động
- `attacker` (`172.20.0.5`) định kỳ gửi các truy vấn SQLi vào tham số `id` của `/product.php` nhằm đọc dữ liệu nhạy cảm (`FLAG-<SECRETVAL>` cá nhân hóa) từ bảng `secret_store` trong cơ sở dữ liệu.
- Song song, lưu lượng người dùng hợp lệ vẫn truy cập bình thường vào `/product.php?id=1`, `/product.php?id=2`.

#### Nhiệm vụ của sinh viên
- **Phần A — Điều tra (`~/dieu-tra.txt` trên `target`):** Phân tích log Apache trên Wazuh Dashboard để điền `W1..W5`: octet cuối IP tấn công (`5`), endpoint bị khai thác (`product.php`), tham số lỗ hổng (`id`), bảng dữ liệu bị trích xuất (`secret_store`) và giá trị số `<SECRETVAL>`.
- **Phần B — Bảo vệ bằng WAF ModSecurity trên `target`:**
  1. Bật chế độ ngăn chặn của ModSecurity (`SecRuleEngine On`).
  2. Cấu hình luật tùy biến phát hiện và chặn (trả mã HTTP `403`) các yêu cầu chứa dấu hiệu SQLi vào tham số `id`.
  3. Khởi động lại/tải lại `apache2` và kiểm chứng rằng yêu cầu tấn công bị chặn (`403`) nhưng truy cập hợp lệ vẫn trả về `200 OK` (không phá SLA).

#### Chấm điểm tự động (`checkwork`)
- `q1..q5`: Đúng 5 câu điều tra.
- `waf_enabled`: ModSecurity đang bật `SecRuleEngine On`.
- `waf_blocks_sqli`: Các mẫu kiểm thử SQLi bị chặn với mã `403`.
- `service_available`: Trang web với tham số hợp lệ vẫn hoạt động bình thường (`200`).
- Tổng hợp thành `incident_resolved`.

#### Điểm nhấn sư phạm
Làm quen với lớp phòng thủ ứng dụng web (WAF) — giải pháp vá ảo (virtual patching) nhanh chóng trong khi đội lập trình sửa mã nguồn, luôn đi kèm yêu cầu đảm bảo tính sẵn sàng dịch vụ (SLA).

---

### Bài 6: `soc-webshell` — Điều tra, Vá lỗ hổng Upload Webshell & Kiểm chứng Hybrid

- **Chặng:** Chặng 1 — Hybrid (50% Blue Team + 50% Red Team có kiểm soát)
- **Kiến trúc:** 5 container — `attacker` (`172.20.0.5`, ẩn), `targeta` (`172.20.0.10`, hệ A cần vá), `targetb` (`172.20.0.40`, hệ B chưa vá để kiểm chứng), `siem` (`172.20.0.20`), `defender` (`172.20.0.30`)
- **MITRE ATT&CK:** `T1505.003` (Web Shell), `T1190`

#### Bối cảnh
Công ty X vận hành ứng dụng tải ảnh đại diện **PhotoBox** trên hai máy chủ giống hệt nhau: `targeta` (môi trường đang bị tấn công cần phòng thủ) và `targetb` (môi trường kiểm chứng độc lập). Ứng dụng dùng danh sách đen (blocklist) chỉ chặn đuôi `.php` nhưng Apache lại cho phép thực thi đuôi `.phtml`.

#### Luồng tấn công tự động
- `attacker` (`172.20.0.5`) tải tệp mã thực thi mang đuôi `.phtml` qua `/upload.php` lên thư mục `/var/www/html/uploads/` của `targeta`, sau đó gửi yêu cầu thực thi lệnh thông qua tham số `cmd`.

#### Nhiệm vụ của sinh viên
- **Phần 1 — Điều tra (Blue Team, `~/dieu-tra.txt` trên `targeta`):** Truy vấn Wazuh để xác định `D1..D5`: IP tấn công (`5`), tệp xử lý tải lên (`upload.php`), đuôi tệp vượt qua bộ lọc (`.phtml`), tên tham số thực thi lệnh (`cmd`) và thư mục lưu trữ (`/var/www/html/uploads`).
- **Phần 2 — Vá lỗi & Dọn dẹp (Blue Team trên `targeta`):**
  1. Dọn sạch các tệp webshell đã bị cài trong `/var/www/html/uploads/`.
  2. Vá triệt để bằng cách chuyển sang danh sách trắng (allowlist chỉ cho phép ảnh `.jpg/.jpeg/.png/.gif`, kiểm tra nội dung ảnh bằng `getimagesize()`) và/hoặc tắt thực thi PHP trong thư mục `uploads/` (qua `.htaccess` với `php_flag engine off` hoặc cấu hình Apache).
  3. Đảm bảo tính năng tải ảnh `.jpg` hợp lệ vẫn hoạt động bình thường.
- **Phần 3 — Kiểm chứng lỗ hổng có kiểm soát (Red Team trên `targetb` `172.20.0.40`):**
  - Từ `defender`, kiểm chứng lại lỗ hổng trên máy `targetb` (chưa được vá) để đọc tệp flag cá nhân hóa `FLAG-<so>` và nộp vào trang `/submit.php` trên `targetb`.

#### Chấm điểm tự động (`checkwork`)
- `d1..d5`: Đúng 5 câu điều tra.
- `blue_patched`: `targeta` đã sạch webshell, chặn tải/thực thi tệp mã nguồn và vẫn cho phép tải ảnh `.jpg` hợp lệ.
- `red_flag`: Đã xác nhận nộp đúng `FLAG-<so>` cá nhân hóa từ `targetb`.

#### Điểm nhấn sư phạm
Cho thấy điểm yếu chí tử của tư duy *blocklist* (dễ bị lách bằng `.phtml`, `.php5`...) so với *allowlist + defense-in-depth* (tắt thực thi mã trong thư mục upload), đồng thời giúp người phòng thủ hiểu rõ cách kẻ tấn công khai thác.

---

### Bài 7: `soc-threathunt` — Săn tìm C2 Ẩn, Viết Luật Wazuh & Cô lập Phẫu thuật

- **Chặng:** Chặng 2 — Săn tìm mối đe dọa & Luật phát hiện
- **Kiến trúc:** 4 container — `attacker` (`172.20.0.5`, C2 server ẩn), `target` (`172.20.0.10`), `siem` (`172.20.0.20`), `defender` (`172.20.0.30`)
- **MITRE ATT&CK:** `T1036.004` (Masquerading), `T1053.003` (Cron), `T1071` (Application Layer Protocol)

#### Bối cảnh
Không có cảnh báo đỏ nào trên SIEM, nhưng đội SOC nhận tin tình báo nghi ngờ máy chủ `target` đã bị cài mã độc điều khiển từ xa (C2) ngụy trang dưới tên tiến trình nhân Linux.

#### Cơ chế tấn công & Nguồn log
- Trên `target` có sẵn implant `/usr/local/bin/.sysmon` được duy trì bởi `/etc/cron.d/sysmon`.
- Implant duy trì kết nối reverse shell tới máy chủ C2 `172.20.0.5:<C2PORT>` (cổng `<C2PORT>` cá nhân hóa theo sinh viên) và ngụy trang tên tiến trình giống kernel thread `[kworker/0:2]`.
- Dịch vụ giám sát mạng ghi log vào `/var/log/netmon.log`, trong đó kết nối độc hại có dấu hiệu `proc=kworker-helper` lẫn trong các dòng bình thường `proc=monitor`.

#### Nhiệm vụ của sinh viên
- **Pha 1 — Săn tìm mối đe dọa (`~/dieu-tra.txt` trên `target`):** Kiểm tra tiến trình, kết nối mạng, cron và `/var/log/netmon.log` để điền `H1..H5`: octet cuối IP C2 (`5`), tên tiến trình ngụy trang, đường dẫn implant, cơ chế persistence và cổng `<C2PORT>`.
- **Pha 2 — Viết luật phát hiện trên `siem`:** Viết luật tùy biến trong `/var/ossec/etc/rules/local_rules.xml` (`id >= 100000`, `level >= 12`, khớp dấu hiệu kết nối tới `172.20.0.5` trong `netmon.log`), kiểm thử bằng `wazuh-logtest`, khởi động lại `wazuh-manager` và chờ cảnh báo thật xuất hiện trên SIEM.
- **Pha 3 — Cô lập phẫu thuật (Surgical Containment) trên `target`:** Chặn kết nối tới `172.20.0.5` bằng `iptables` sao cho triệt tiêu kênh C2 nhưng **không làm đứt kết nối giữa Wazuh Agent và máy chủ SIEM `172.20.0.20`**.

#### Chấm điểm tự động (`checkwork`)
- `h1..h5`: Đúng 5 câu săn tìm.
- `detection_rule`: Luật tùy biến hợp lệ và đã sinh cảnh báo thật trong `alerts.log`.
- `contained`: Kênh C2 tới `172.20.0.5` đã bị chặn.
- `sla_ok`: Kết nối dịch vụ và Wazuh Agent tới `172.20.0.20` vẫn thông suốt.

#### Điểm nhấn sư phạm
Chuyển từ phản ứng bị động sang **Threat Hunting chủ động** và **Detection Engineering** (phát hiện xong phải biến dấu hiệu săn tìm thành luật tự động để lần sau SIEM tự bắt).

---

### Bài 8: `soc-dns-exfil` — Phát hiện & Chặn DNS Tunneling Tuồn Dữ liệu

- **Chặng:** Chặng 2 — Săn tìm mối đe dọa & Luật phát hiện
- **Kiến trúc:** 4 container — `attacker` (`172.20.0.5`, máy chủ DNS giả mạo `dnsmasq`, ẩn), `target` (`172.20.0.10`), `siem` (`172.20.0.20`), `defender` (`172.20.0.30`)
- **MITRE ATT&CK:** `T1048.003` (Exfiltration Over Alternative Protocol — DNS), `T1071.004` (DNS)

#### Bối cảnh
Tường lửa Công ty X chặn hầu hết kết nối ra ngoài nhưng vẫn mở cổng DNS (UDP/TCP 53). Kẻ tấn công lợi dụng chính giao thức DNS để tuồn dữ liệu mật khỏi máy chủ `target`.

#### Cơ chế tấn công & Nguồn log
- Mã độc ẩn `/usr/local/bin/.dns_exfil.sh` (được cron `/etc/cron.d/dns-sync` chạy định kỳ) đọc tệp mật `/opt/company/secret_vault.txt` và `/etc/passwd`, mã hóa Base64 từng mảnh rồi ghép vào tên miền con dạng `<b64>.exfil-<EXID>.attacker.com` (mã `<EXID>` cá nhân hóa) gửi truy vấn tới máy chủ DNS độc hại `172.20.0.5:53`.
- Mọi truy vấn DNS trên `target` được ghi vào `/var/log/dns-queries.log` và chuyển về Wazuh.

#### Nhiệm vụ của sinh viên
1. **Phát hiện kênh tuồn dữ liệu:** Phân tích log DNS trên Wazuh Dashboard hoặc `/var/log/dns-queries.log`, nhận diện các tên miền con dài bất thường có entropy cao gửi tới `172.20.0.5`.
2. **Chặn máy chủ DNS C2:** Dùng `iptables` chặn lưu lượng UDP/TCP cổng 53 (và mọi lưu lượng) tới `172.20.0.5`.
3. **Diệt trừ mã độc & Persistence:** Xóa `/etc/cron.d/dns-sync`, xóa `/usr/local/bin/.dns_exfil.sh` và chấm dứt tiến trình đang chạy.
4. **Bảo vệ dữ liệu mật:** Siết chặt phân quyền tệp `/opt/company/secret_vault.txt` (`chown root:root`, `chmod 600`).

#### Chấm điểm tự động (`checkwork`)
- `dns_c2_blocked`: Đã chặn truy vấn DNS tới `172.20.0.5`.
- `malware_eliminated`: Không còn cronjob, tệp mã độc hay tiến trình exfil.
- `data_protected`: Quyền truy cập `/opt/company/secret_vault.txt` đạt chuẩn `root:root 600`.
- `tunnel_detected`: SIEM ghi nhận bằng chứng phát hiện DNS tunneling.
- Tổng hợp thành `incident_resolved`.

#### Điểm nhấn sư phạm
Minh họa kỹ thuật tuồn dữ liệu qua giao thức thường bị bỏ quên (DNS) và rèn luyện quy trình phản ứng trọn vẹn: chặn kênh C2 → diệt mã độc → siết quyền tài nguyên nhạy cảm.

---

### Bài 9: `soc-decoder` — Viết Custom Decoder & Cây Luật Tương quan cho Ứng dụng Nội bộ

- **Chặng:** Chặng 2 — Săn tìm mối đe dọa & Luật phát hiện
- **Kiến trúc:** 4 container — `attacker` (`172.20.0.5`, ẩn), `target` (`172.20.0.10`, dịch vụ thanh toán `xpayd`), `siem` (`172.20.0.20`), `defender` (`172.20.0.30`)
- **MITRE ATT&CK:** `T1110` (Brute Force), `T1078` (Valid Accounts)

#### Bối cảnh
Công ty X tự phát triển dịch vụ ví thanh toán nội bộ `xpayd`, ghi log giao dịch định dạng tùy chỉnh phân tách bằng dấu `|` vào `/var/log/xpay/transactions.log`:
`TX#<id>|SRC=<ip>|USER=<user>|ACT=<hành_động>|RES=<kết_quả>|AMT=<số_tiền>|NOTE=<ghi_chú>`
Ví của giám đốc tài chính `cfo_<so>` vừa bị rút trái phép `85.000.000 VND`, nhưng Wazuh hoàn toàn im lặng vì không có decoder nhận diện định dạng log này (`No decoder matched`).

#### Luồng sự kiện
- `attacker` (`172.20.0.5`) dò mật khẩu đăng nhập vào dịch vụ `xpayd`, chiếm quyền tài khoản `cfo_<so>` và thực hiện giao dịch rút tiền giá trị lớn (`85000000`), xen lẫn với các giao dịch nhỏ hợp lệ từ người dùng bình thường.

#### Nhiệm vụ của sinh viên
- **Pha 1 — Điều tra log thô (`~/findings.txt`):** Đọc `/var/log/xpay/transactions.log` để xác định `LOG_PROGRAM=xpayd`, `ATTACKER_IP=172.20.0.5`, `VICTIM_USER=cfo_<so>`, `FRAUD_TX_ID=TX#<so>`, `FRAUD_AMOUNT=85000000`.
- **Pha 2 — Xây dựng Decoder & Cây 4 Luật trên `siem`:**
  1. Viết cặp **Parent + Child Decoder** trong `/var/ossec/etc/decoders/local_decoder.xml` (dùng cú pháp OS_Regex `\w`/`\d`, trích xuất trường động `act`, `res`, `amt`, `srcip`, `dstuser`... tránh đụng tên trường tĩnh của Wazuh).
  2. Viết **cây 4 luật** trong `/var/ossec/etc/rules/local_rules.xml`:
     - `100500`: Luật gốc gom mọi sự kiện đã giải mã từ `xpayd`.
     - `100501`: Luật phát hiện đăng nhập thất bại.
     - `100502`: Luật tương quan brute-force (`frequency="5"`, `timeframe="60"`, `<same_source_ip />`).
     - `100503`: Luật phát hiện giao dịch giá trị lớn (≥ 10.000.000 VND, khớp 8 chữ số trở lên) mà không báo giả trên giao dịch bình thường.
- **Pha 3 — Ứng phó trên `target`:** Chặn IP `172.20.0.5` bằng `iptables` và khóa tài khoản `cfo_<so>` trong `/etc/xpay/locked_accounts`.

#### Chấm điểm tự động (`checkwork`)
- `reported`, `decoder_ok`, `bruteforce_detected`, `high_value_detected`, `no_false_positive`, `responded`, `account_secured`, `sla_ok`.

#### Điểm nhấn sư phạm
Kỹ năng cốt lõi của Kỹ sư Detection: đưa một nguồn log nghiệp vụ hoàn toàn mới vào SIEM từ con số 0 (từ bóc tách trường đến luật tương quan theo tần suất và ngưỡng nghiệp vụ).

---

### Bài 10: `soc-alert-triage` — Phân loại Cảnh báo (Alert Triage) & Xử lý P1 Trực tiếp

- **Chặng:** Chặng 3 — Phân loại & Tinh chỉnh SOC
- **Kiến trúc:** 2 container — `siem` (`172.20.0.20`, ẩn) và `defender` (`172.20.0.30`)
- **Mục tiêu:** Đóng vai SOC Analyst Tier-1 xử lý hàng đợi cảnh báo đầu ca, kết hợp ngữ cảnh doanh nghiệp (CMDB, lịch thay đổi, lịch trực, lịch nghỉ phép) để phân loại chính xác **TP / BTP / FP** và leo thang đúng quy trình.

#### Bối cảnh
Đầu ca sáng, hàng đợi SIEM có **12 ticket tồn đọng qua đêm** (`INC-101` đến `INC-112`). Trong lúc sinh viên đang phân loại, sau khoảng 12 phút sẽ xuất hiện bất ngờ **1 sự cố trực tiếp mức P1 (`INC-113`)**: tiến trình ngụy trang `[kworker/u4:2]` gửi beacon C2 trên máy chủ cơ sở dữ liệu trọng yếu `db-core`.

#### Dữ liệu ngữ cảnh trên `defender`
Sinh viên phải đối chiếu cảnh báo trên Wazuh với 5 tài liệu ngữ cảnh và log thô tại `~/raw-logs/<host>.log` (`web01`, `app02`, `db-core`, `vpn-gw`):
- `SOP-triage.txt`: Quy trình chuẩn và ma trận mức độ ưu tiên `P1..P4` theo *Mức quan trọng tài sản × Giai đoạn tấn công*.
- `ctx-assets.txt`: Danh mục tài sản & dịch vụ (`SVC`).
- `ctx-changes.txt`: Phiếu thay đổi bảo trì (`CHG`) — có cài **bẫy** phiếu đã hết hạn hoặc không khớp máy chủ/khung giờ.
- `ctx-oncall.txt` (`OC`) & `ctx-leave.txt` (`LV`): Lịch trực kỹ thuật và lịch nghỉ phép nhân sự (ví dụ tài khoản đăng nhập khi nhân sự đang nghỉ phép là dấu hiệu bất thường).

#### Nhiệm vụ của sinh viên
1. **Phân loại 12 ticket (`~/triage.txt`):** Ghi theo định dạng `INC-1xx=V,P,E` với `V` là phân loại (`1=TP` thật, `2=BTP` thật nhưng hợp lệ theo bảo trì/nghiệp vụ, `3=FP` báo giả), `P` là mức ưu tiên (`1..4`), và `E` là mã bằng chứng (octet IP tấn công, mã `CHG`/`OC`, hoặc mã `SVC`).
2. **Xử lý sự cố trực tiếp P1 (`~/leo-thang.txt`):** Phân tích `INC-113`, chọn hành động ứng phó bảo toàn bằng chứng (tránh các hành động phá hủy bằng chứng bộ nhớ/tiến trình như khởi động lại máy ngay lập tức).
3. **Đề xuất tinh chỉnh (`~/yeu-cau-tinh-chinh.txt`):** Ghi nhận các luật gây nhiễu FP để chuyển cho đội Detection Engineering.

#### Chấm điểm tự động (`checkwork`)
- `triage_accuracy` (≥ 10/12 ticket đúng phân loại), `no_missed_tp` (không bỏ sót TP nào), `low_overescalation` (không leo thang tràn lan), `priority_ok`, `evidence_ok` (≥ 9/12 mã bằng chứng đúng), `live_triaged`, `escalation_note`.

#### Điểm nhấn sư phạm
Mô phỏng đúng áp lực công việc hàng ngày của SOC Tier-1: cảnh báo trên SIEM không bao giờ đủ tự kết luận mà phải đối chiếu ngữ cảnh doanh nghiệp, đồng thời phải biết xử lý tình huống chen ngang P1.

---

### Bài 11: `soc-detection-tuning` — Tinh chỉnh Luật Phát hiện & Đo Precision / Recall

- **Chặng:** Chặng 3 — Phân loại & Tinh chỉnh SOC
- **Kiến trúc:** 1 container — `siem` (`172.20.0.20`)
- **Mục tiêu:** Đo lường định lượng chất lượng luật phát hiện bằng **Precision** và **Recall**, khắc phục cả hai thái cực: báo giả tràn lan (FP) và bỏ sót biến thể né tránh (FN).

#### Bối cảnh
Hai luật phát hiện **Reverse Shell** (`100230–100249`) và **SQL Injection** (`100250–100269`) của Công ty X đang sinh hàng loạt báo giả khiến Tier-1 mệt mỏi bỏ qua cảnh báo, trong khi một mẫu reverse shell thật và một mẫu SQLi mã hóa lại lọt qua hoàn toàn.

#### Đồ nghề & Cơ chế phát lại
- Decoder (`procmon`, `web-accesslog`) đã có sẵn; sinh viên chỉ sửa luật trong `~/luat/local_rules.xml` (bản gốc ở `~/luat/.goc/`).
- Tài liệu hỗ trợ: tập phát triển có nhãn `~/dev/shell.tsv`, `~/dev/web.tsv` (`M=độc hại`, `B=lành`), danh mục dịch vụ `~/svc-da-duyet.csv` (có cả trạng thái `approved` và `retired`), và báo cáo postmortem trong `~/yeu-cau/`.
- Hai công cụ dòng lệnh dùng trực tiếp `wazuh-logtest` (không cần khởi động lại manager):
  - `thu-dong "<dòng log>"`: Kiểm tra 1 dòng log đi qua decoder, trường nào được trích và luật nào nổ.
  - `kiem-thu-luat`: Phát lại toàn bộ tập dev, tính Precision/Recall từng họ và liệt kê rõ từng dòng FP/FN.
- **Tập ẩn chấm điểm:** Script `prestop` phát lại một tập log ẩn hoàn toàn khác tại `/root/.hidden` (`root:0600`) chứa thêm biến thể né tránh để chống học vẹt theo tập dev.

#### Nhiệm vụ của sinh viên
1. **Đo Baseline & Tìm gốc rễ (`~/do-dac.txt`):** Chạy `kiem-thu-luat` trên luật gốc trước khi sửa, dùng `thu-dong` soi nguyên nhân FP/FN và trả lời 4 câu hỏi gốc rễ.
2. **Viết lại 2 nhóm luật đạt Precision ≥ 90% và Recall ≥ 90% trên mỗi họ:**
   - **Reverse Shell (`100230–100249`):** Khớp chính xác trên trường `<field name="exe">` và `<field name="command">`, bao phủ các kỹ thuật mở socket/chuyển hướng phiên từ xa và công cụ mạng kèm cờ thực thi; loại trừ tác tử giám sát đã duyệt theo **đường dẫn thực thi** (không loại trừ theo tên máy chủ và không loại trừ dịch vụ đã `retired`).
   - **SQLi (`100250–100269`):** Chỉ khớp trên trường tĩnh `<url>` (không dùng `<field name="url">`), nhận diện **cấu trúc cú pháp truy vấn bị chèn** (kể cả ký tự mã hóa URL, chú thích ngăn cách và chữ hoa/thường với `(?i)`) thay vì bắt một từ khóa rời rạc.
   - Mọi luật mức `>= 10` bắt buộc gắn thẻ `<mitre>`.
3. **Ghi chú thay đổi (`~/thay-doi-luat.md`):** Trình bày 4 ý thay đổi cho mỗi luật (giảng viên chấm bổ sung).

#### Chấm điểm tự động (`checkwork`)
- `do_dac` (≥ 3/4 câu gốc rễ), `baseline_measured` (đã đo baseline trước khi sửa), `shell_ok` (Precision ≥ 90% & Recall ≥ 90% trên tập ẩn), `web_ok` (Precision ≥ 90% & Recall ≥ 90% trên tập ẩn), `rules_ok` (cú pháp hợp lệ, đủ `<mitre>`, đúng dải ID).

#### Điểm nhấn sư phạm
Đưa tư duy khoa học dữ liệu (Precision/Recall, tách tập Dev và tập Test ẩn) vào Detection Engineering; rèn luyện thói quen viết ngoại lệ hẹp, đúng ngữ cảnh.

---

### Bài 12: `soc-privesc` — Ứng phó Sự cố Chuỗi APT 7 Giai đoạn (Flagship IR)

- **Chặng:** Chặng 4 — Ứng phó sự cố & Ca trực
- **Kiến trúc:** 4 container — `attacker` (`172.20.0.5`, ẩn), `target` (`172.20.0.10`), `siem` (`172.20.0.20`), `defender` (`172.20.0.30`)
- **MITRE ATT&CK:** `T1110.003` (Password Spraying), `T1078`, `T1082/T1069` (Discovery), `T1548.001/T1548.003` (SUID & Sudo Abuse), `T1003.008` (`/etc/shadow`), `T1136`, `T1098.004`, `T1053.003`

#### Bối cảnh
Bài lab tổng hợp lớn nhất về Ứng phó Sự cố (Incident Response). Một chiến dịch tấn công có chủ đích (APT) diễn ra trọn vẹn **7 giai đoạn** trong khoảng 22–28 phút trên `target`, nhưng SIEM mặc định chỉ bắn ra **duy nhất 1 cảnh báo mức cao** (`rule 100300`, level 12 — tạo tài khoản UID 0). Toàn bộ các giai đoạn trước đó đều nằm trong điểm mù phát hiện.

#### Chuỗi tấn công APT 7 giai đoạn
- **Stage 0:** Dò mật khẩu chậm (slow password spraying) trên `NSPRAY` tài khoản để né luật brute-force mặc định.
- **Stage 1:** Đăng nhập SSH thành công vào tài khoản nhân viên `emp<EMPNUM>` (cá nhân hóa).
- **Stage 2:** Trinh sát nội bộ (`sudo -l`, quét tệp SUID).
- **Stage 3:** Leo thang đặc quyền qua 2 vector: cấu hình `sudo` lỏng lẻo cho phép chạy `awk` và nhị phân SUID `/usr/bin/find`.
- **Stage 4:** Đánh cắp thông tin xác thực — sao chép `/etc/shadow` ra tệp tạm `/tmp/.<rand>-cache`.
- **Stage 5:** Cài đặt **4 lớp persistence**: tài khoản ẩn `svc-<EMPNUM>` có UID 0, khóa SSH vào `/root/.ssh/authorized_keys`, nhị phân SUID backdoor ẩn và cron `/etc/cron.d/sysbackup`.
- **Stage 6:** Tái xâm nhập trực tiếp bằng `root` qua publickey.

#### Nhiệm vụ của sinh viên (5 Pha)
- **Pha 1 — Quan sát (See):** Kiểm tra cảnh báo khởi điểm `100300`, ghi nhận định ban đầu vào `~/du-doan.txt` và khảo sát hệ thống vào `~/khao-sat.txt`.
- **Pha 2 — Hiểu & Diệt trừ (Understand & Eradicate):**
  - Chặn nguồn tấn công `172.20.0.5`.
  - Dựng lại toàn bộ dòng thời gian 7 giai đoạn, ánh xạ MITRE ATT&CK và bản đồ vùng phủ phát hiện (`COVER_0..6`) vào `~/findings.txt`.
  - Diệt trừ triệt để: gỡ 2 vector leo thang đặc quyền, gỡ đủ 4 lớp persistence, khóa tài khoản nạn nhân và xóa bản sao `/etc/shadow`.
- **Pha 3 — Bịt điểm mù phát hiện (Catch):** Viết 3 luật Wazuh mới trong `~/luat/local_rules.xml` để bịt các khoảng trống:
  - **L1:** Phát hiện password spraying chậm (`different_user`).
  - **L2:** Phát hiện lạm dụng `sudo` (GTFOBins) dựa trên danh sách CDB `sudo.program`, kèm ngoại lệ hẹp (`level="0"`) cho các lệnh hợp lệ trong `sudo-da-duyet.csv`.
  - **L3:** Phát hiện đăng nhập SSH `root` từ ngoài danh sách máy quản trị cho phép (`admin-hosts.csv`).
  - Kiểm thử bằng `kiem-thu-luat` (được chấm tự động trên tập ẩn `hidden.jsonl`).
- **Pha 4 — Gia cố chủ động (Proactive Hardening):** Rà soát và gỡ Linux capabilities nguy hiểm (`getcap`/`setcap`), kiểm tra `sudoers` của các tài khoản khác mà không làm hỏng tài khoản vận hành `deploy`, và tắt đăng nhập SSH trực tiếp bằng root (`PermitRootLogin no`).
- **Pha 5 — Báo cáo sự cố (NIST SP 800-61):** Hoàn thiện báo cáo `~/bao-cao-ir.md` và bài học rút ra `~/phan-tu.txt`.

#### Chấm điểm tự động (`checkwork`)
Đánh giá 17 tiêu chí con phủ kín cả 5 pha (điều tra timeline, cô lập, gỡ 2 vector privesc + 4 lớp persistence, 3 luật mới đạt chuẩn trên tập ẩn, gia cố hệ thống không phá dịch vụ `deploy`, báo cáo), tổng hợp thành cờ đạt `bai17_pass = Y`.

#### Điểm nhấn sư phạm
Tái hiện trọn vẹn vòng đời **NIST SP 800-61** (Chuẩn bị → Phát hiện & Phân tích → Cô lập, Diệt trừ, Phục hồi → Bài học & Gia cố sau sự cố) trong một tình huống thực tế có điểm mù SIEM.

---

### Bài 13: `soc-shift-capstone` — Ca trực SOC Tier-1 Mô phỏng (Capstone 90 phút)

- **Chặng:** Chặng 4 — Ứng phó sự cố & Ca trực (Bài tốt nghiệp lộ trình)
- **Kiến trúc:** 2 container — `siem` (`172.20.0.20`, ẩn) và `defender` (`172.20.0.30`, tài khoản non-root)
- **Mục tiêu:** Đánh giá tổng hợp toàn bộ năng lực của một SOC Analyst dưới áp lực thời gian thực (90 phút): phân loại, gom chuỗi sự cố, leo thang P1, dập bão cảnh báo và viết luật phát hiện khẩn cấp.

#### Bối cảnh & Luồng sự kiện theo thời gian thực
Sinh viên nhận ca trực kéo dài **90 phút**. Các làn sóng (waves) cảnh báo mang nhãn `data.ticket:*` liên tục đổ về Wazuh theo lịch trình định sẵn, bao gồm:
- Các sự kiện rời rạc (TP/BTP/FP) cần phân loại nhanh.
- Các mảnh rời rạc của một **chuỗi tấn công đa giai đoạn** rải rác trên nhiều máy chủ đòi hỏi tương quan (correlation) để gom thành một sự cố thống nhất (`SC<n>`).
- Một **cơn bão cảnh báo (alert storm)** làm ngập hàng đợi, yêu cầu điều tra gốc rễ và viết luật giảm nhiễu hẹp có bằng chứng (tuyệt đối không tắt mù cả luật gốc).
- **Yêu cầu viết luật khẩn cấp từ đội IR** gửi tới thư mục `~/yeu-cau/<name>/` có thời hạn hoàn thành.
- Đúng phút thứ 90, hệ thống đóng băng hàng đợi để sinh viên viết biên bản bàn giao ca.

#### Bộ công cụ hỗ trợ trên `defender`
- `trang-thai`: Xem thời gian còn lại, tiến độ xử lý ticket và các yêu cầu đang mở.
- `kiem-thu-luat` & `thu-dong`: Kiểm thử luật giảm nhiễu và luật IR khẩn cấp qua `wazuh-logtest`.
- `goi-y`: Xem gợi ý quy trình khi cần.

#### Nhiệm vụ của sinh viên
1. **Gom sự cố & Leo thang:** Ghi kết quả gom nhóm sự cố vào `~/su-co.txt` và soạn phiếu leo thang cho các sự cố P1 tại `~/leo-thang/SC<n>.txt`.
2. **Dập bão cảnh báo:** Viết ngoại lệ hẹp dựa trên bằng chứng thực tế để triệt tiêu bão báo giả mà không làm mù khả năng phát hiện tấn công thật.
3. **Triển khai luật IR khẩn cấp:** Hoàn thiện và kiểm thử luật theo yêu cầu trong `~/yeu-cau/<name>/` trước khi kết thúc ca trực.
4. **Bàn giao ca:** Sau khi đóng băng hàng đợi, viết `~/ban-giao.txt` (bàn giao ca sau) và `~/phan-tu.txt` (tự đánh giá).

#### Chấm điểm tự động (`checkwork`)
Áp dụng mô hình **3 cổng bắt buộc (Mandatory Gates) + Thang điểm 100 (Đạt ≥ 60)**:
- **3 cổng bắt buộc (trượt 1 cổng là không đạt):**
  1. Không bỏ sót bất kỳ sự cố P1 nào.
  2. Luật dập bão cảnh báo không làm mù SIEM.
  3. Luật IR khẩn cấp được triển khai hợp lệ trước khi hết ca.
- **Thang điểm 100:** Độ chính xác phân loại & gom sự cố (**40 điểm**) + Tính kịp thời theo SLA (**30 điểm**) + Chất lượng luật trên tập kiểm thử ẩn (**30 điểm**).

#### Điểm nhấn sư phạm
Kiểm tra bản lĩnh ra quyết định, quản lý ưu tiên và phối hợp đa kỹ năng trong điều kiện giống hệt một ca trực SOC thực thụ.

---

## 3. Chi tiết 3 bài lab mở rộng (trong thư mục `labs/`)

Ngoài 13 bài thuộc lộ trình chính, kho mã nguồn còn cung cấp 3 bài lab chuyên đề bổ sung:

---

### Mở rộng 1: `soc-ddos` — Phòng thủ SYN Flood / DDoS bằng Rate-Limiting

- **Nhóm:** Phòng thủ mạng (L3/L4)
- **Kiến trúc:** 4 container — `attacker` (`172.20.0.5`, ẩn), `target` (`172.20.0.10`, Nginx), `siem` (`172.20.0.20`), `defender` (`172.20.0.30`)
- **MITRE ATT&CK:** `T1498.001` (Direct Network Flood)

#### Kịch bản & Cơ chế
- `attacker` sử dụng `hping3 --syn --flood -p 80` liên tục bắn gói TCP SYN làm đầy hàng đợi kết nối bán mở (SYN backlog) trên máy chủ web Nginx của `target`.
- Sinh viên theo dõi dấu hiệu bất thường trên SIEM và trạng thái socket trên `target`, sau đó cấu hình phòng thủ ở mức nhân/tường lửa: bật `net.ipv4.tcp_syncookies=1` và áp luật giới hạn tốc độ kết nối (`iptables -m limit` hoặc `hashlimit`) để chặn lưu lượng flood mà vẫn bảo đảm người dùng hợp lệ truy cập HTTP trả về `200 OK`.

#### Chấm điểm tự động
Kiểm tra cấu hình bảo vệ (`tcp_syncookies` / luật `iptables` giới hạn tốc độ), mức độ ổn định hàng đợi kết nối và tính sẵn sàng dịch vụ web Nginx (`200 OK`).

---

### Mở rộng 2: `soc-secrets-leak` — Điều tra Rò rỉ Bí mật (`.git` & Backup) & Xoay Khóa

- **Nhóm:** Bảo mật ứng dụng & Quản trị bí mật (Secrets Management)
- **Kiến trúc:** 4 container — `attacker` (`172.20.0.5`, ẩn), `target` (`172.20.0.10`, Apache + PHP + MariaDB), `siem` (`172.20.0.20`), `defender` (`172.20.0.30`)
- **MITRE ATT&CK:** `T1552.001` (Credentials in Files), `T1213` (Data from Information Repositories)

#### Kịch bản & Cơ chế
- Máy chủ web Công ty X vô tình công khai thư mục `.git` (chứa lịch sử commit có thông tin bí mật) và một tệp sao lưu cấu hình còn sót lại trên webroot.
- Kẻ tấn công dò quét, tải về bí mật, đăng nhập vào giao diện quản trị và xuất dữ liệu qua 3 mốc thời gian rõ rệt (`TIME_LEAK` → `TIME_LOGIN` → `TIME_EXPORT`).

#### Nhiệm vụ của sinh viên
1. **Điều tra & Phân loại phạm vi rò rỉ:** Phân biệt rõ tệp nào đã thực sự bị kẻ tấn công đọc (`CONFIRMED_LEAKED`) và tệp nào chỉ bị lộ nhưng chưa bị chạm tới (`EXPOSED_UNTOUCHED`); dựng lại đúng 3 mốc thời gian tấn công.
2. **Cô lập & Đóng lỗ hổng:** Chặn IP kẻ tấn công, chặn truy cập công khai tới `.git` và xóa/di chuyển tệp backup nhạy cảm.
3. **Xoay vòng toàn bộ 3 bí mật (Secret Rotation) không phá SLA:** Đổi mật khẩu cơ sở dữ liệu (đồng bộ lại với tệp cấu hình ứng dụng PHP), đổi mật khẩu tài khoản quản trị và xoay API key, bảo đảm ứng dụng web vẫn chạy ổn định.
4. **Viết luật Wazuh tùy biến:** Viết luật kế thừa `<if_sid>` phát hiện hành vi truy cập tệp nhạy cảm/ẩn trên web mà không gây báo giả với các yêu cầu thông thường như `favicon.ico`.

#### Chấm điểm tự động
Đánh giá báo cáo phân loại rò rỉ & timeline, đóng lỗ hổng, xoay đủ 3 bí mật, duy trì SLA ứng dụng và luật Wazuh không báo giả.

---

### Mở rộng 3: `soc-patch-pwn` — Hybrid Attack & Defense trên Ứng dụng NoteBox

- **Nhóm:** Hybrid (50% Blue Team + 50% Red Team có kiểm soát)
- **Kiến trúc:** 5 container — `attacker` (`172.20.0.5`, ẩn), `targeta` (`172.20.0.10`, hệ A cần vá), `targetb` (`172.20.0.40`, hệ B kiểm chứng), `siem` (`172.20.0.20`), `defender` (`172.20.0.30`)
- **MITRE ATT&CK:** `T1190` (SQL Injection), `T1189` / XSS

#### Kịch bản & Cơ chế
- Ứng dụng ghi chú nội bộ **NoteBox** (PHP + MariaDB) tồn tại đồng thời hai lỗ hổng kinh điển:
  1. **UNION SQL Injection** tại `search.php` (kết hợp lưu trữ mật khẩu bằng hàm băm yếu).
  2. **Stored XSS** tại `note.php` và `admin.php` do hiển thị nội dung ghi chú không qua mã hóa đầu ra (output encoding).
- Trên `targeta`, `attacker` liên tục khai thác hai lỗ hổng này và đẩy log về Wazuh.

#### Nhiệm vụ của sinh viên
- **Phần Blue Team (trên `targeta`):**
  1. Phân tích log trên SIEM để xác định nguồn tấn công, endpoint và cơ chế khai thác.
  2. Vá triệt để mã nguồn: chuyển truy vấn tại `search.php` sang **Prepared Statements** (truy vấn tham số hóa) và áp dụng mã hóa đầu ra (`htmlspecialchars`) tại `note.php` và `admin.php`, đồng thời giữ nguyên chức năng tìm kiếm và tạo/xem ghi chú bình thường (SLA).
- **Phần Red Team có kiểm soát (trên `targetb`):**
  - Kiểm chứng lại hai lỗ hổng trên môi trường `targetb` chưa vá để thu thập đủ 2 flag cá nhân hóa và nộp tại `/submit.php`.

#### Chấm điểm tự động
Kiểm tra cả hai nửa: báo cáo điều tra + bản vá SQLi/XSS vượt qua kiểm thử tự động & SLA trên `targeta`, và xác nhận đủ 2 flag kiểm chứng từ `targetb`.
