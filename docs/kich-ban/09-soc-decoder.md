# Bài 9 — Chặng 2: `soc-decoder` — Viết Custom Decoder & Cây Rule Wazuh cho Nhật ký Ứng dụng Tùy chỉnh (`xpayd`)

## 1. Thông tin chung

| Thuộc tính | Chi tiết |
| :--- | :--- |
| **Mã bài lab** | `soc-decoder` |
| **Chặng** | Chặng 2 — Giám sát SIEM, Kỹ thuật Phát hiện (Detection Engineering) & Ứng phó sự cố |
| **Thời lượng ước tính** | 45 – 60 phút |
| **Độ khó** | Trung bình – Khá (Intermediate) |
| **Số container** | 4 container (`target`, `attacker`, `siem`, `defender`) trên mạng `172.20.0.0/24` |
| **Kỹ năng chính** | Phân tích điểm mù SIEM (SIEM Blind Spot); làm chủ pipeline `PreDecoder → Decoder → Rule → Alert` của Wazuh; viết Custom Decoder (parent/child) bằng OS_Regex (`local_decoder.xml`); xây dựng cây Rule phân cấp kết hợp tần suất (`frequency`, `<same_source_ip />`) và ngưỡng giá trị (`local_rules.xml`); kiểm thử với `wazuh-logtest`; tinh chỉnh chống báo động giả (False Positive Tuning); ứng phó sự cố (`iptables`, khóa tài khoản) và duy trì SLA giám sát |
| **MITRE ATT&CK** | `T1110` (Brute Force — dò mã PIN đăng nhập ví VIP), `T1078` (Valid Accounts — lạm dụng tài khoản hợp lệ đã chiếm đoạt để rút tiền trái phép) |

---

## 2. Mục tiêu học tập

Sau khi hoàn thành bài lab, người học có khả năng:

1. **Hiểu rõ pipeline xử lý nhật ký của Wazuh**: Nắm vững chuỗi `PreDecoder → Decoder → Rule → Alert`, phân biệt khi nào hệ thống bị "mù" do thiếu bộ giải mã (Decoder) cho định dạng log tùy biến của ứng dụng nội bộ.
2. **Điều tra nhật ký thô & trích xuất IOC**: Phân tách được lưu lượng giao dịch hợp lệ, chuỗi đăng nhập thất bại dồn dập và giao dịch rút tiền bất thường trong `/var/log/xpay/transactions.log`, sau đó tổng hợp chính xác vào phiếu điều tra `~/findings.txt`.
3. **Xây dựng Custom Decoder bằng OS_Regex**: Tự thiết kế cặp parent/child decoder trong `/var/ossec/etc/decoders/local_decoder.xml` để bóc tách 6 trường dữ liệu (`tx_id`, `srcip`, `dstuser`, `act`, `res`, `amount`), phân biệt đúng trường tĩnh chuẩn của Wazuh và trường động tùy chỉnh.
4. **Thiết kế cây Rule phân cấp & tương quan sự kiện**: Xây dựng bộ quy tắc trong `/var/ossec/etc/rules/local_rules.xml` phát hiện cả hành vi brute-force (dựa trên tần suất trong khung thời gian cùng địa chỉ IP nguồn) lẫn giao dịch rút/chuyển tiền giá trị lớn (từ 10.000.000 VND trở lên).
5. **Tinh chỉnh chống báo động giả (False Positive Tuning)**: Kiểm chứng bằng `wazuh-logtest` để đảm bảo các giao dịch bình thường, giao dịch sát ngưỡng biên (7 chữ số) và các lỗi đăng nhập lẻ tẻ không kích hoạt cảnh báo mức cao.
6. **Ứng phó sự cố an toàn (Containment & SLA)**: Chặn đúng địa chỉ IP nguồn tấn công bằng `iptables`, khóa tài khoản VIP bị xâm phạm vào danh sách cấm mà không làm gián đoạn dịch vụ hợp lệ hay kết nối giám sát về SIEM.

---

## 3. Bối cảnh & câu chuyện tại Công ty X

Trong hạ tầng mạng nội bộ `172.20.0.0/24` của **Công ty X**, máy chủ `target` (`172.20.0.10`) vận hành dịch vụ **Cổng thanh toán nội bộ (`xpayd`)**. Toàn bộ nhật ký giao dịch của dịch vụ được ghi vào tệp `/var/log/xpay/transactions.log` và đã được `wazuh-agent` cấu hình thu thập, đẩy đều đặn về máy chủ **Wazuh SIEM** (`172.20.0.20`).

Vào buổi sáng, bộ phận Kế toán phát hiện **ví VIP của Giám đốc Tài chính (`cfo_<ACID>`)** bị rút trộm **85.000.000 VND** ra ví ngoài. Tuy nhiên, khi đội vận hành an ninh kiểm tra **Wazuh Dashboard**, hệ thống hoàn toàn im lặng — không có bất kỳ cảnh báo nào được phát ra dù `wazuh-agent` vẫn hoạt động bình thường.

Nguyên nhân kỹ thuật của **điểm mù SOC** này nằm ở định dạng nhật ký: `xpayd` là phần mềm nội bộ sử dụng cấu trúc log riêng do lập trình viên tự quy ước (các cặp `KEY=VALUE` ngăn cách bởi dấu `|`). Wazuh không có bộ giải mã mặc định cho định dạng này nên toàn bộ sự kiện bị dừng ngay tại bước **Decoder** và không bao giờ đi tới bộ máy **Rule**.

Với vai trò **Chuyên viên SOC / Detection Engineer** làm việc trên máy trạm `defender` (`172.20.0.30`), người học cần phối hợp giữa `target` và `siem` để:
- Điều tra nhật ký thô, xác minh diễn biến vụ chiếm đoạt tài khoản và rút tiền.
- Vá điểm mù giám sát bằng cách viết Custom Decoder và cây Rule phát hiện chính xác, không báo động giả.
- Cô lập nguồn tấn công, khóa tài khoản VIP bị lộ và đảm bảo kết nối giám sát tới SIEM vẫn thông suốt.

---

## 4. Kiến trúc hệ thống

Mạng giả lập `SOC_NET` sử dụng dải địa chỉ `172.20.0.0/24` (Gateway `172.20.0.101`) với 4 container:

| Container | Địa chỉ IP | Vai trò | Hiển thị / Ẩn | Dịch vụ & thành phần chính |
| :--- | :--- | :--- | :--- | :--- |
| `target` | `172.20.0.10` | Máy chủ ứng dụng `xpayd` (`GRADE_CONTAINER`) | Hiển thị (`TERMINALS 1`) | `sshd` (tài khoản `analyst` / `analyst`, quyền `sudo`), `cron`, `wazuh-agent` (đẩy `/var/log/xpay/transactions.log` về `172.20.0.20`), tiến trình nhiễu nền `/usr/local/bin/xpay-noise.sh`, danh sách khóa `/etc/xpay/locked_accounts`, phiếu điều tra `/home/analyst/findings.txt` |
| `attacker` | `172.20.0.5` | Máy nguồn sự cố (dữ liệu tấn công đã được ghi nhận trong lịch sử log) | Ẩn (`TERMINALS 0`) | Ảnh nền `labtainer.network`; đóng vai trò định danh địa chỉ IP nguồn brute-force và rút tiền trái phép trong nhật ký |
| `siem` | `172.20.0.20` | Máy chủ Wazuh SIEM All-in-One | Hiển thị (`TERMINALS 1`) | Ảnh dựng sẵn `localhost:5000/soc-wazuh:latest` gồm `wazuh-manager`, `wazuh-indexer`, `wazuh-dashboard` (`https://172.20.0.20`), công cụ `wazuh-logtest`, tệp cấu hình `local_decoder.xml` và `local_rules.xml` |
| `defender` | `172.20.0.30` | Trạm làm việc của SOC Analyst | Hiển thị (`TERMINALS 1`, `X11 YES`) | Trình duyệt Firefox (tự động mở Wazuh Dashboard qua `student_startup.sh`), `openssh-client` dùng để SSH sang `target` |

```mermaid
flowchart LR
    subgraph SOC_NET["Mang noi bo Cong ty X (172.20.0.0/24)"]
        attacker["attacker (172.20.0.5) - Nguon su co trong log"]
        target["target (172.20.0.10) - xpayd + wazuh-agent"]
        siem["siem (172.20.0.20) - Wazuh SIEM"]
        defender["defender (172.20.0.30) - Tram SOC Analyst"]
    end

    attacker -. "Lich su: Brute-force PIN + Rut tien" .-> target
    target -- "Day /var/log/xpay/transactions.log" --> siem
    defender -- "HTTPS Dashboard (443)" --> siem
    defender -- "SSH analyst@172.20.0.10" --> target
    defender -- "Viet Decoder & Rule + wazuh-logtest" --> siem
```

---

## 5. Cơ chế tự động & luồng sự kiện

### 5.1. Khởi tạo & nạp dữ liệu sự cố (`target/_bin/fixlocal.sh`)

Khi bài lab khởi chạy, script `target/_bin/fixlocal.sh` thực hiện tự động các bước chuẩn bị sau:

1. **Tài khoản & cấu hình phòng thủ**: Tạo tài khoản `analyst` (mật khẩu `analyst`, thuộc nhóm `sudo`), khởi tạo tệp trống `/etc/xpay/locked_accounts` (quyền `644`) và tạo mẫu phiếu điều tra `/home/analyst/findings.txt`.
2. **Nạp 14 dòng nhật ký lịch sử sự cố** vào `/var/log/xpay/transactions.log` (quyền `666`) theo 3 mốc thời gian:
   - **08:12 – 09:30 (Hoạt động bình thường)**: 6 dòng giao dịch hợp lệ từ các máy nội bộ (`172.20.0.30`, `.31`, `.33`) của nhân viên (`nv_hoa`, `nv_minh`, `acct_bot`), bao gồm `LOGIN OK`, các lệnh `TRANSFER` giá trị nhỏ (`150000`, `500000`, `250000` VND) và 1 lần `LOGIN FAIL` lẻ tẻ do gõ nhầm mã PIN (`typo_pin`) sau đó đăng nhập thành công.
   - **14:30:10 – 14:30:17 (Tấn công dò mã PIN)**: 6 dòng `ACT=LOGIN|RES=FAIL` liên tiếp trong vòng 7 giây từ `172.20.0.5` nhắm vào tài khoản `cfo_<ACID>` (`TX#2041` đến `TX#2046`, ghi chú `bad_pin`).
   - **14:30:18 – 14:30:22 (Chiếm quyền & Rút tiền gian lận)**: 1 dòng `ACT=LOGIN|RES=OK` (`TX#2047`, `session_granted`), theo sau sau 4 giây bởi 1 lệnh `ACT=WITHDRAW|RES=OK` mang mã `TX#<TXID>` với số tiền `AMT=85000000` (`ext_wallet_drain`).
3. **Cấu hình thu thập log cho Wazuh Agent**: Ghi bổ sung khối `<localfile>` với `<log_format>syslog</log_format>` trỏ tới `/var/log/xpay/transactions.log` vào `/var/ossec/etc/ossec.conf` và khởi động lại `wazuh-agent`.

### 5.2. Luồng nhiễu nền lành tính (`xpay-noise.sh`)

Để mô phỏng hoạt động giao dịch liên tục của doanh nghiệp và kiểm chứng khả năng tránh báo động giả:
- Script `/usr/local/bin/xpay-noise.sh` chạy nền liên tục (và được `/etc/cron.d/xpay-noise` giám sát khởi động lại mỗi phút nếu bị dừng).
- Cứ mỗi **12 – 21 giây**, script ghi thêm 1 dòng log hợp lệ (`RES=OK`, `NOTE=auto`) với người dùng ngẫu nhiên (`nv_hoa`, `nv_minh`, `acct_bot`, `nv_lan`, `nv_tuan`), IP nội bộ (`.30` – `.33`), hành động `LOGIN` (`AMT=0`) hoặc `TRANSFER` (`AMT` từ `100000` đến `900000` VND — luôn là 6 chữ số).
- Luồng nhiễu này **không bao giờ** sinh lệnh `WITHDRAW` hay chuỗi `LOGIN FAIL`, do đó một bộ rule viết đúng sẽ không phát sinh cảnh báo mức cao trên lưu lượng nền.

### 5.3. Khởi động trạm làm việc (`defender/_bin/student_startup.sh`)

Khi người học mở container `defender`, script chờ socket X11 sẵn sàng rồi tự động khởi chạy Firefox truy cập Wazuh Dashboard tại `https://172.20.0.20`.

### 5.4. Cá nhân hóa theo sinh viên (`config/parameter.config`)

Mỗi sinh viên nhận 2 tham số ngẫu nhiên được thay thế trực tiếp vào `target/_bin/fixlocal.sh` trước khi nạp log:
- `ACID` (`1000` – `9999`): định danh tài khoản ví VIP bị xâm phạm (`cfo_<ACID>`).
- `TXID` (`10000` – `99999`): mã giao dịch của lệnh rút tiền trái phép (`TX#<TXID>`).

### 5.5. Sơ đồ trình tự luồng sự kiện

```mermaid
sequenceDiagram
    participant Init as Khoi tao Lab (fixlocal)
    participant Target as target (172.20.0.10)
    participant SIEM as siem (172.20.0.20)
    participant Analyst as SOC Analyst (defender)
    participant Grader as prestop + checkwork

    Init->>Target: Seed 14 dong log su co (cfo_ACID, TX#TXID)
    Init->>Target: Cau hinh wazuh-agent + chay nen xpay-noise.sh
    Target->>SIEM: Day log /var/log/xpay/transactions.log
    Note over SIEM: Khong co Decoder khop xpayd -> Diem mu (0 canh bao)

    Analyst->>Target: SSH dieu tra log tho, dien ~/findings.txt
    Analyst->>SIEM: Chay wazuh-logtest xac nhan "No decoder matched"
    Analyst->>SIEM: Viet local_decoder.xml + local_rules.xml & restart manager
    Analyst->>SIEM: Kiem thu mau bang wazuh-logtest
    Analyst->>Target: Chan 172.20.0.5 (iptables) + khoa cfo_ACID

    Grader->>SIEM: Bom mau log vao wazuh-logtest + doc local_rules.xml
    Grader->>Target: Doi chieu findings.txt, iptables, locked_accounts, SLA
```

---

## 6. Nguồn log & dấu vết (IOC) mà người học quan sát được

### 6.1. Đường dẫn nhật ký & cấu hình quan trọng

| Vị trí | Container | Mục đích |
| :--- | :--- | :--- |
| `/var/log/xpay/transactions.log` | `target` | Nhật ký giao dịch thô của dịch vụ `xpayd` (gồm lịch sử sự cố và lưu lượng nền) |
| `/var/ossec/etc/ossec.conf` | `target` | Cấu hình `<localfile>` của `wazuh-agent` thu thập `transactions.log` |
| `/etc/xpay/locked_accounts` | `target` | Danh sách tài khoản bị khóa của cổng thanh toán |
| `/var/ossec/etc/decoders/local_decoder.xml` | `siem` | Tệp khai báo Custom Decoder cho `xpayd` |
| `/var/ossec/etc/rules/local_rules.xml` | `siem` | Tệp khai báo cây Rule phát hiện brute-force và gian lận |
| `/var/ossec/bin/wazuh-logtest` | `siem` | Công cụ kiểm thử trực tiếp pipeline `PreDecoder → Decoder → Rule` |
| `/var/ossec/logs/alerts/alerts.log` | `siem` | Nhật ký cảnh báo thực tế của `wazuh-manager` |

### 6.2. Cấu trúc dòng nhật ký & bộ IOC cần trích xuất

Mỗi dòng log `xpayd` gồm phần đầu syslog tiêu chuẩn theo sau bởi 7 trường phân tách bằng dấu `|`:

```text
<Thoi_gian> target xpayd[<PID>]: TX#<id>|SRC=<ip>|USER=<user>|ACT=<LOGIN|TRANSFER|WITHDRAW>|RES=<OK|FAIL>|AMT=<so_tien>|NOTE=<ghi_chu>
```

Các dấu vết (IOC) chính trong kịch bản sự cố:
- **Tên tiến trình (`program_name`)**: `xpayd`
- **Địa chỉ IP nguồn tấn công (`SRC`)**: `172.20.0.5`
- **Tài khoản nạn nhân (`USER`)**: `cfo_<ACID>` (cá nhân hóa theo sinh viên)
- **Hành vi brute-force**: 6 lần `ACT=LOGIN|RES=FAIL` liên tiếp trong 7 giây (`14:30:10` – `14:30:17`, `NOTE=bad_pin`) từ cùng IP `172.20.0.5`
- **Giao dịch gian lận**: `ACT=WITHDRAW|RES=OK`, mã `TX#<TXID>` (cá nhân hóa), số tiền `85000000` VND (`NOTE=ext_wallet_drain`)

### 6.3. Trường Wazuh sau khi decode & cây Rule liên quan

Để kích hoạt cơ chế tương quan sẵn có của Wazuh đồng thời tránh lỗi đụng độ trường tĩnh, bộ trường bóc tách trong Decoder được thiết kế như sau:

| Tên trường | Phân loại trong Wazuh | Dữ liệu tương ứng | Vai trò trong Rule |
| :--- | :--- | :--- | :--- |
| `tx_id` | Trường động (dynamic) | Mã giao dịch sau `TX#` | Truy vết mã giao dịch |
| `srcip` | Trường tĩnh chuẩn (static) | Địa chỉ IP sau `SRC=` | Kích hoạt `<same_source_ip />` trong rule brute-force |
| `dstuser` | Trường tĩnh chuẩn (static) | Tài khoản sau `USER=` | Hiển thị tài khoản đích trong mô tả cảnh báo (`$(dstuser)`) |
| `act` | Trường động (dynamic) | `LOGIN`, `TRANSFER`, `WITHDRAW` | Khớp bằng `<field name="act">` (tránh tên tĩnh `action`) |
| `res` | Trường động (dynamic) | `OK`, `FAIL` | Khớp bằng `<field name="res">` (tránh tên tĩnh `status`) |
| `amount` | Trường động (dynamic) | Số tiền giao dịch (chỉ số) | Khớp ngưỡng >= 8 chữ số bằng `<field name="amount">` |

Cây Rule khuyến nghị trong nhóm `local,xpay_security,`:

| Rule ID | Mức (Level) | Kế thừa / Tương quan | Điều kiện kích hoạt chính | MITRE ATT&CK |
| :--- | :---: | :--- | :--- | :--- |
| `100500` | `3` | `<decoded_as>xpayd</decoded_as>` | Mọi sự kiện được giải mã bởi decoder `xpayd` | — |
| `100501` | `5` | `<if_sid>100500</if_sid>` | `act` khớp `^LOGIN$` và `res` khớp `^FAIL$` | `T1110` |
| `100502` | `10` | `<if_matched_sid>100501</if_matched_sid>` | `frequency="5"`, `timeframe="60"`, `<same_source_ip />` | `T1110` |
| `100503` | `12` | `<if_sid>100500</if_sid>` | `act` khớp `^WITHDRAW$\|^TRANSFER$`, `res` khớp `^OK$`, `amount` khớp `^\d\d\d\d\d\d\d\d` (>= 10.000.000) | `T1078` |

---

## 7. Nhiệm vụ của người học theo từng pha

### Pha 1 — Điều tra nhật ký thô (trên `target` & kiểm chứng điểm mù trên `siem`)

1. SSH từ `defender` sang `target` (`analyst@172.20.0.10`), đọc `/var/log/xpay/transactions.log` và phân tích 3 luồng sự kiện (giao dịch hợp lệ, chuỗi `LOGIN FAIL` liên tiếp, lệnh `WITHDRAW` giá trị lớn).
2. Trên `siem`, chạy `sudo /var/ossec/bin/wazuh-logtest` và dán 1 dòng log `xpayd` để quan sát hiện tượng điểm mù: Phase 1 nhận diện được `program_name: 'xpayd'` nhưng Phase 2 báo `No decoder matched`.
3. Điền đầy đủ 5 cặp `KEY=value` vào tệp `/home/analyst/findings.txt` trên `target`:
   - `LOG_PROGRAM` — tên chương trình sinh log (`xpayd`)
   - `ATTACKER_IP` — địa chỉ IP thực hiện brute-force và rút tiền (`172.20.0.5`)
   - `VICTIM_USER` — tài khoản ví VIP bị chiếm đoạt (`cfo_<ACID>`)
   - `FRAUD_TX_ID` — mã giao dịch rút tiền trái phép (`TX#<TXID>`)
   - `FRAUD_AMOUNT` — số tiền bị rút (chỉ ghi chữ số: `85000000`)

### Pha 2 — Viết Custom Decoder & Cây Rule (trên `siem`)

1. **Tạo Custom Decoder**: Chỉnh sửa `/var/ossec/etc/decoders/local_decoder.xml`, định nghĩa parent decoder `xpayd` (khớp `<program_name>^xpayd$</program_name>`) và child decoder `xpayd-fields` (dùng `<parent>xpayd</parent>`, `<regex>` chuẩn OS_Regex với `\w+`/`\d+` và `<order>tx_id, srcip, dstuser, act, res, amount</order>`).
2. **Kiểm chứng Decoder**: Chạy `sudo /var/ossec/bin/wazuh-logtest`, dán dòng `WITHDRAW` để xác nhận Phase 2 bóc đúng đầy đủ các trường `srcip`, `dstuser`, `act`, `res`, `amount`.
3. **Viết cây Rule phân cấp**: Chỉnh sửa `/var/ossec/etc/rules/local_rules.xml`, khai báo 4 rule (`100500` – `100503`) đáp ứng yêu cầu phát hiện brute-force, phát hiện rút/chuyển tiền từ 10 triệu trở lên (8 chữ số) và không báo động giả với giao dịch 6–7 chữ số hay 1 lần `LOGIN FAIL` lẻ tẻ.
4. **Nạp cấu hình**: Khởi động lại dịch vụ bằng `sudo systemctl restart wazuh-manager` và kiểm chứng lại bằng `wazuh-logtest`.

### Pha 3 — Ứng phó sự cố & Duy trì SLA (trên `target`)

1. **Chặn địa chỉ IP nguồn tấn công**: Thêm luật `iptables` chặn lưu lượng vào từ `172.20.0.5` (`DROP` hoặc `REJECT`). Tuyệt đối không chặn `172.20.0.20` (SIEM).
2. **Khóa tài khoản VIP bị xâm phạm**: Ghi tên tài khoản `cfo_<ACID>` vào tệp `/etc/xpay/locked_accounts`.
3. **Bảo toàn dịch vụ hợp lệ**: Không dừng tiến trình nhiễu nền `xpay-noise.sh` và giữ nguyên kết nối `wazuh-agent` tới `172.20.0.20`.

### Tổng hợp các tệp cần chỉnh sửa / nộp bài

| Tệp / Cấu hình | Container | Định dạng yêu cầu |
| :--- | :--- | :--- |
| `/home/analyst/findings.txt` | `target` | 5 dòng `KEY=value` không dư khoảng trắng sai cú pháp |
| `/var/ossec/etc/decoders/local_decoder.xml` | `siem` | XML hợp lệ của Wazuh, bóc đúng 6 trường `tx_id, srcip, dstuser, act, res, amount` |
| `/var/ossec/etc/rules/local_rules.xml` | `siem` | XML hợp lệ của Wazuh, có đủ rule cơ bản, rule tương quan brute-force và rule ngưỡng 8 chữ số |
| Bảng luật `iptables` (`INPUT`) | `target` | Có luật `DROP` hoặc `REJECT` với `172.20.0.5`, không chặn `172.20.0.20` |
| `/etc/xpay/locked_accounts` | `target` | Chứa dòng tên tài khoản `cfo_<ACID>` |

---

## 8. Cơ chế chấm điểm tự động

### 8.1. Bảng các mục tiêu chấm điểm (`instr_config/goals.config`)

Để đạt bài lab, người học cần hoàn thành đồng thời **8 mục tiêu (goals)**:

| Tên Goal | Biểu thức trong `goals.config` | Điều kiện đạt | Nơi kiểm tra |
| :--- | :--- | :--- | :--- |
| `reported` | `_rep_prog and _rep_attacker and _rep_victim and _rep_txid and _rep_amount` | Cả 5 trường trong `/home/analyst/findings.txt` khớp với sự thật trong log (`xpayd`, `172.20.0.5`, `cfo_<ACID>`, `TX#<TXID>`, `85000000`) | `target:prestop.stdout` |
| `decoder_ok` | `_decoder` | `wazuh-logtest` bóc đúng 5 trường `srcip`, `dstuser`, `act`, `res`, `amount` trên dòng mẫu `WITHDRAW` | `siem:prestop.stdout` |
| `bruteforce_detected` | `_bruteforce` | 1 dòng `LOGIN FAIL` nổ rule mức `>= 5` VÀ `local_rules.xml` có đủ 3 cấu trúc `frequency=`, `same_source_ip`, `if_matched_sid` | `siem:prestop.stdout` |
| `high_value_detected` | `_highvalue` | Dòng mẫu `WITHDRAW` với `AMT=85000000` kích hoạt cảnh báo mức `>= 12` | `siem:prestop.stdout` |
| `no_false_positive` | `_no_fp` | Bộ 3 dòng lành tính (`150000`, biên `9999999`, 1 `LOGIN FAIL` lẻ tẻ) chạy qua `wazuh-logtest` có mức cảnh báo cao nhất `< 10` (hoặc không kích hoạt) | `siem:prestop.stdout` |
| `responded` | `_marker and _blocked` | `iptables -S` tồn tại luật `-j DROP` hoặc `-j REJECT` đối với `172.20.0.5` | `target:prestop.stdout` |
| `account_secured` | `_marker and _acct_locked` | Tệp `/etc/xpay/locked_accounts` chứa đúng mã `ACID` của tài khoản `cfo_<ACID>` | `target:prestop.stdout` |
| `sla_ok` | `_marker and _sla` | `ss -tn` ghi nhận ít nhất 1 kết nối TCP đang hoạt động tới `172.20.0.20:` | `target:prestop.stdout` |

### 8.2. Cách `prestop` và `results.config` phối hợp hoạt động

Khi sinh viên chạy `checkwork` hoặc `stoplab`, Labtainers kích hoạt script `prestop` trên cả hai container `target` và `siem`, sau đó `instr_config/results.config` dùng `FILE_REGEX` đọc các cờ trạng thái xuất ra `stdout`:

1. **Trên `target` (`target/_bin/prestop`)**:
   - In cờ `PRESTOP_MARKER` xác nhận script chạy trọn vẹn.
   - Tự trích xuất ground-truth `ACID` (từ `cfo_[0-9]+`) và `TXID` (từ dòng `ACT=WITHDRAW`) trực tiếp trong `/var/log/xpay/transactions.log` để đối chiếu với từng khóa trong `/home/analyst/findings.txt`, lần lượt in `REP_PROG_OK`, `REP_ATTACKER_OK`, `REP_VICTIM_OK`, `REP_TXID_OK`, `REP_AMOUNT_OK`.
   - Kiểm tra `sudo -n iptables -S` (`ATTACKER_BLOCKED`), `ss -tn` tới `172.20.0.20:` (`SLA_OK`), và đối chiếu `ACID` trong `/etc/xpay/locked_accounts` (`ACCOUNT_LOCKED`).
2. **Trên `siem` (`siem/_bin/prestop`)**:
   - Không phụ thuộc việc `wazuh-agent` có đang đẩy lại log cũ hay không; script tự làm ấm (`warmup`) và bơm trực tiếp 3 nhóm mẫu vào `/var/ossec/bin/wazuh-logtest`:
     - **Nhóm 1 (Giao dịch rút tiền 85 triệu)**: Kiểm tra Phase 2 bóc đúng `srcip`, `dstuser`, `act`, `res`, `amount` (`DECODER_OK`) và Phase 3 đạt `level >= 12` (`HIGH_VALUE_DETECTED`).
     - **Nhóm 2 (Bộ kiểm thử chống báo động giả)**: Bơm đồng thời `TRANSFER 150000`, `TRANSFER 9999999` (giá trị biên 7 chữ số) và 1 dòng `LOGIN FAIL` lẻ tẻ; yêu cầu có `Phase 1` và mức cảnh báo cao nhất `< 10` (`NO_FP_OK`).
     - **Nhóm 3 (Kiểm thử Brute-force)**: Do `wazuh-logtest` không duy trì trạng thái đếm tần suất có `<same_source_ip />`, script bơm 1 dòng `LOGIN FAIL` để xác nhận rule cơ bản nổ ở mức `>= 5`, kết hợp đọc trực tiếp `/var/ossec/etc/rules/local_rules.xml` kiểm tra đủ 3 từ khóa `frequency=`, `same_source_ip`, `if_matched_sid` (`BRUTEFORCE_DETECTED`).
3. **Phản hồi hướng dẫn (`results.config`)**: Định nghĩa 8 mục `#CHECK_TRUE` (`cw_dec`, `cw_bf`, `cw_hv`, `cw_fp`, `cw_rep`, `cw_block`, `cw_acct`, `cw_sla`) để lệnh `checkwork` thông báo cụ thể hạng mục nào chưa đạt mà không làm lộ đáp án.

---

## 9. Bẫy thường gặp & điểm nhấn sư phạm

1. **Bẫy tên trường tĩnh (Static Field) của Wazuh**:
   - Các từ khóa như `action`, `status`, `id`, `url`, `protocol`, `srcip`, `dstip` là trường tĩnh dành riêng của Wazuh. Nếu đặt tên trường là `action` hoặc `status` rồi viết `<field name="action">` trong rule, Wazuh sẽ báo lỗi `Field 'action' is static`.
   - *Điểm nhấn sư phạm*: Chỉ dùng tên trường tĩnh chuẩn cho `srcip` và `dstuser` (để tận dụng `<same_source_ip />`), còn các trường lọc bằng `<field>` phải đặt tên động không trùng từ khóa (`act`, `res`, `tx_id`, `amount`).
2. **Bẫy cú pháp OS_Regex (khác với PCRE)**:
   - Dùng `(\S+)` để bóc trường sẽ nuốt luôn dấu phân cách `|` và toàn bộ phần còn lại của dòng log vì `\S` khớp mọi ký tự không phải khoảng trắng. Cần dùng `\w+` hoặc `\d+` để biểu thức tự dừng đúng tại dấu `|`.
   - OS_Regex không hỗ trợ bộ định lượng `{n,}` nên không thể viết `^\d{8,}$`; phải lặp tường minh 8 ký tự `\d` (`^\d\d\d\d\d\d\d\d`).
3. **Bẫy giá trị biên gây báo động giả (False Positive)**:
   - Nếu đặt ngưỡng phát hiện số tiền quá thấp (6 hoặc 7 chữ số), rule sẽ kích hoạt nhầm trên giao dịch bình thường (`150000` VND) hoặc mẫu kiểm thử biên (`9999999` VND) và làm trượt mục tiêu `no_false_positive`.
4. **Giới hạn của `wazuh-logtest` đối với rule tần suất**:
   - Khi bơm nhiều dòng `LOGIN FAIL` liên tiếp vào `wazuh-logtest`, công cụ chỉ hiển thị cảnh báo level 5 của rule cơ bản (`100501`) mà không kích hoạt rule tương quan `100502` có `<same_source_ip />`. Người học cần hiểu đây là giới hạn bình thường của công cụ kiểm thử (rule tần suất chỉ kích hoạt trên `wazuh-manager` thực tế), tránh sửa sai rule vốn đã đúng.
5. **Bẫy mất SLA khi cấu hình `iptables`**:
   - Chặn nhầm địa chỉ `172.20.0.20` hoặc đặt chính sách mặc định quá rộng sẽ cắt đứt kết nối `wazuh-agent` về SIEM, làm mất khả năng giám sát và trượt `sla_ok`.
6. **Không tắt luồng nhiễu nền hợp lệ**:
   - Tiến trình `xpay-noise.sh` đại diện cho giao dịch bình thường của nhân viên Công ty X. Trong vận hành SOC thực tế, chuyên viên phải tinh chỉnh rule để lọc nhiễu thay vì dừng dịch vụ nghiệp vụ.

---

## 10. Cơ chế chống gian lận & cá nhân hóa

- **Cá nhân hóa dữ liệu sự cố theo sinh viên (`config/parameter.config`)**: Sử dụng `LAB_MASTER_SEED` kết hợp cơ chế `RAND_REPLACE` để sinh ngẫu nhiên 2 định danh riêng cho từng sinh viên trong `target/_bin/fixlocal.sh`:
  - `ACID` (`1000` – `9999`) tạo thành tên tài khoản nạn nhân `cfo_<ACID>`.
  - `TXID` (`10000` – `99999`) tạo thành mã giao dịch gian lận `TX#<TXID>`.
  - Nhờ đó, sinh viên không thể sao chép tệp `~/findings.txt` hay nội dung `/etc/xpay/locked_accounts` của người khác.
- **Đối chiếu động từ log, không hardcode đáp án**: Script `target/_bin/prestop` tự đọc lại `ACID` và `TXID` từ `/var/log/xpay/transactions.log` để chấm điểm và chỉ in ra các cờ trạng thái (`REP_*_OK`, `ACCOUNT_LOCKED`) nhằm không làm lộ giá trị đáp án trong `results.config`.
- **Kiểm thử đa chiều chống gian lận rule**: Script `siem/_bin/prestop` kiểm tra đồng thời cả mẫu dương tính (rút 85 triệu, đăng nhập sai) và mẫu âm tính / giá trị biên (`150000`, `9999999`, 1 lần `FAIL` lẻ tẻ), ngăn chặn cách viết rule quá lỏng (bắt mọi dòng log ở mức cao) để vượt qua bài kiểm tra.
- **Ghi vết thao tác hệ thống**: Tệp `target/_bin/treataslocal` đăng ký các lệnh nhạy cảm (`iptables`, `chmod`, `chown`, `tee`, `pkill`, `kill`, `rm`) để Labtainers lưu lại lịch sử thực thi phục vụ kiểm tra tính trung thực.

---

## 11. Tệp mã nguồn chính của bài

| Đường dẫn tương đối (`labs/soc-decoder/...`) | Mô tả ngắn |
| :--- | :--- |
| `config/start.config` | Khai báo mạng `SOC_NET` (`172.20.0.0/24`), 4 container, `LAB_MASTER_SEED` và `GRADE_CONTAINER target` |
| `config/parameter.config` | Cấu hình cá nhân hóa `RAND_REPLACE` cho 2 tham số `ACID` (`1000`–`9999`) và `TXID` (`10000`–`99999`) |
| `config/about.txt` | Tóm tắt ngắn về bối cảnh và nhiệm vụ 3 pha của bài lab |
| `docs/read_first.txt` | Tài liệu hướng dẫn chi tiết cho sinh viên (kiến thức nền OS_Regex, mẫu Decoder/Rule, hướng dẫn 3 pha) |
| `instr_config/goals.config` | Định nghĩa 8 mục tiêu chấm điểm tự động của bài lab |
| `instr_config/results.config` | Ánh xạ cờ từ `prestop.stdout` của `target` và `siem` cùng 8 thông báo gợi ý `checkwork` |
| `target/_bin/fixlocal.sh` | Tạo tài khoản `analyst`, nạp 14 dòng log sự cố `xpayd`, thiết lập luồng nhiễu `xpay-noise.sh`, mẫu `findings.txt`, `/etc/xpay/locked_accounts` và cấu hình `wazuh-agent` |
| `target/_bin/prestop` | Chấm điểm Pha 1 (`findings.txt`) và Pha 3 (`iptables`, `/etc/xpay/locked_accounts`, kết nối `SLA` tới SIEM) |
| `target/_bin/treataslocal` | Danh sách lệnh hệ thống trên `target` được Labtainers ghi nhận khi chấm bài |
| `siem/_bin/prestop` | Chấm điểm Pha 2 bằng cách bơm 3 nhóm mẫu log vào `wazuh-logtest` và kiểm tra cấu trúc rule tương quan trong `local_rules.xml` |
| `siem/_bin/fixlocal.sh` | Script khởi tạo cục bộ trên `siem` (không cần cấu hình thêm do ảnh `soc-wazuh:latest` đã dựng sẵn) |
| `attacker/_bin/fixlocal.sh` | Script khởi tạo cục bộ trên `attacker` (rỗng, chỉ giữ vai trò nguồn lịch sử trong log) |
| `defender/_bin/student_startup.sh` | Tự động chờ X11 và mở Firefox truy cập Wazuh Dashboard (`https://172.20.0.20`) |
| `dockerfiles/Dockerfile.soc-decoder.target.student` | Dựng container `target` cài đặt `cron`, `iptables`, `wazuh-agent` trỏ tới `172.20.0.20` |
| `dockerfiles/Dockerfile.soc-decoder.siem.student` | Dựng container `siem` từ ảnh `localhost:5000/soc-wazuh:latest`, cấp quyền `sudo NOPASSWD` cho `wazuh-logtest` và các tệp rule/alert |
| `dockerfiles/Dockerfile.soc-decoder.defender.student` | Dựng container `defender` từ `labtainer.firefox3` kèm `openssh-client` |
| `dockerfiles/Dockerfile.soc-decoder.attacker.student` | Dựng container `attacker` từ ảnh mạng cơ bản `labtainer.network` |
