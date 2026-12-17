# Bài 11 — Chặng 3: `soc-detection-tuning` — Tinh chỉnh luật phát hiện & Đo lường FP/FN trên Wazuh SIEM

## 1. Thông tin chung

| Thuộc tính | Chi tiết |
| :--- | :--- |
| **Mã bài lab** | `soc-detection-tuning` (tên nội bộ trong script cài đặt: Bài 16 — Tinh chỉnh phát hiện, đo FP/FN) |
| **Chặng** | Chặng 3 — Kỹ nghệ phát hiện & Tối ưu vận hành SOC (Detection Engineering) |
| **Thời lượng ước tính** | 45 – 60 phút |
| **Độ khó** | Trung bình – Khá (Intermediate – Upper-Intermediate) |
| **Số container** | 1 container (`siem`) trên mạng `172.20.0.0/24` |
| **Kỹ năng chính** | Phân tích gốc rễ False Positive (FP) và False Negative (FN); kiểm thử decoder/rule với `wazuh-logtest`; viết và tinh chỉnh luật Wazuh XML (`<decoded_as>`, `<if_sid>`, `<field>`, `<url type="pcre2">`); xây dựng biểu thức chính quy PCRE2 chống kỹ thuật làm rối; áp dụng ngoại lệ (allowlist) an toàn theo danh mục dịch vụ; đo lường định lượng Precision/Recall trên tập Dev và tập kiểm thử ẩn; gắn thẻ MITRE ATT&CK và viết ghi chú thay đổi luật |
| **MITRE ATT&CK** | `T1059` (Command and Scripting Interpreter — phiên shell tương tác ngược qua trình thông dịch/tiện ích mạng), `T1190` (Exploit Public-Facing Application — chèn mã SQL qua ứng dụng web) |

---

## 2. Mục tiêu học tập

Sau khi hoàn thành bài lab, người học có khả năng:

1. **Đo lường định lượng chất lượng luật phát hiện SIEM**: Hiểu và tính toán được các chỉ số từ ma trận nhầm lẫn (TP, FP, FN, TN), đặc biệt là **Precision** (độ chính xác — kiểm soát báo động giả) và **Recall** (độ phủ — tránh bỏ sót tấn công) thông qua cơ chế phát lại tập log có nhãn qua `wazuh-logtest`.
2. **Thực hành quy trình Detection Engineering bài bản**: Tuân thủ đầy đủ chu trình *Đo baseline → Phân tích nguyên nhân gốc rễ → Tinh chỉnh luật → Kiểm thử lặp → Ghi chép thay đổi và đánh giá rủi ro còn lại*.
3. **Sử dụng thành thạo `wazuh-logtest` để gỡ lỗi decoder và rule**: Đọc hiểu 3 pha xử lý (`Phase 1` Pre-decoding, `Phase 2` Decoding, `Phase 3` Rule matching), phân biệt chính xác **trường động** (`<field name="...">`) với **trường tĩnh** (`<url>`) trong Wazuh.
4. **Khắc phục hai nhóm lỗi kinh điển khi viết luật phát hiện**:
   - Giảm **False Positive** bằng cách giới hạn phạm vi khớp trên đúng trường dữ liệu, neo ranh giới từ/tên tiến trình thay vì khớp chuỗi con trên toàn dòng log, và thiết lập ngoại lệ theo đường dẫn tiến trình từ danh mục dịch vụ còn hiệu lực (`approved`).
   - Giảm **False Negative** bằng cách nhận diện cấu trúc hành vi thay vì từ khóa đơn lẻ, xử lý các biến thể làm rối (mã hóa URL, chèn chú thích nội tuyến, thay đổi chữ hoa/thường) và mở rộng độ phủ sang nhiều công cụ/trình thông dịch tương đương.
5. **Xây dựng luật có khả năng tổng quát hóa (Generalization)**: Tránh tư duy học vẹt (overfitting) vào các mẫu dữ liệu thấy trước trong tập Dev để đạt ngưỡng `Precision >= 90%` và `Recall >= 90%` trên tập kiểm thử ẩn (holdout set).

---

## 3. Bối cảnh & câu chuyện tại Công ty X

Tại Trung tâm Vận hành An ninh (SOC) của **Công ty X** (hạ tầng mạng `172.20.0.0/24`), hệ thống **Wazuh SIEM** đang gặp khủng hoảng nghiêm trọng về chất lượng cảnh báo (**Alert Fatigue**). Hai bộ luật phát hiện trọng yếu — nhóm **Reverse Shell** (`100230–100249`) và nhóm **SQL Injection** (`100250–100269`) — liên tục phát sinh hàng loạt báo động giả, khiến các chuyên viên Tier-1 mất niềm tin và dần bỏ qua cảnh báo.

Hệ quả đã xuất hiện trong báo cáo hậu kiểm sự cố (`postmortem.txt`) cùng hai phiếu yêu cầu tinh chỉnh khẩn cấp từ đội Tier-1:

- **Yêu cầu #01 — Họ Reverse Shell (`yc-01-reverse-shell.txt`)**: Luật gốc (`100230`) khớp chuỗi con `"nc"` trên toàn bộ dòng log tiến trình. Vì vậy, mỗi đêm hàng đợi cảnh báo bị ngập bởi các tác vụ quản trị hợp lệ như `rsync`, `sync` hay agent giám sát sức khỏe `/opt/monitoring/health-nc`. Trong khi đó, một phiên shell tương tác ngược thật xảy ra trên máy chủ `db-core` sử dụng cơ chế mở kết nối mạng trực tiếp của shell (không gọi tiến trình chứa chuỗi `"nc"`) đã hoàn toàn không kích hoạt cảnh báo.
- **Yêu cầu #02 — Họ SQL Injection (`yc-02-sqli.txt`)**: Luật gốc (`100250`) tìm kiếm từ khóa đơn lẻ trên toàn dòng access log web và phân biệt chữ hoa/thường. Hệ quả là mọi truy vấn tìm kiếm sản phẩm hay đường dẫn bài viết có chứa các từ tiếng Anh thông thường (như *"select"*, *"union"*) đều tạo báo động giả; ngược lại, một đợt khai thác SQLi thật sử dụng mã hóa phần trăm URL, chèn chú thích nội tuyến cắt đôi từ khóa và viết chữ HOA đã vượt qua hệ thống giám sát mà không bị phát hiện.

Với vai trò **Kỹ sư Phát hiện (Detection Engineer)** làm việc trực tiếp trên máy chủ `siem` (`172.20.0.20`), người học cần tiếp nhận yêu cầu từ Tier-1, đối chiếu danh mục dịch vụ đã duyệt (`svc-da-duyet.csv`), đo mức cơ sở (baseline), tìm nguyên nhân gốc rễ và viết lại cả hai bộ luật để khôi phục độ tin cậy cho SOC.

---

## 4. Kiến trúc hệ thống

Khác với các bài ứng phó sự cố trực tuyến nhiều máy, `soc-detection-tuning` (phiên bản V1 — Hướng B) tập trung chuyên sâu vào kỹ nghệ tinh chỉnh luật cho hai họ phát hiện phi tần suất (non-frequency rules) bằng phương pháp phát lại tập log có nhãn qua `wazuh-logtest`. Vì vậy, bài lab triển khai gọn trong **1 container duy nhất** trên mạng `SOC_NET` (`172.20.0.0/24`, Gateway `172.20.0.101`):

| Container | Địa chỉ IP | Vai trò | Hiển thị / Ẩn | Dịch vụ & thành phần chính |
| :--- | :--- | :--- | :--- | :--- |
| `siem` | `172.20.0.20` | Máy chủ Wazuh SIEM & Môi trường Detection Engineering (`GRADE_CONTAINER`) | Hiển thị (`TERMINALS 1`, người dùng `ubuntu`) | Ảnh nền `localhost:5000/soc-wazuh:latest` (`wazuh-manager`, `wazuh-indexer`, `wazuh-dashboard`); bộ kiểm thử `wazuh-logtest`; decoder `procmon` (tùy chỉnh) & `web-accesslog` (có sẵn); tiện ích `thu-dong`, `kiem-thu-luat`, `/usr/local/bin/nap-luat`; tập Dev (`~/dev/*.tsv`) và tập Ẩn (`/root/.hidden/*.tsv`, `root:0600`) |

```mermaid
flowchart LR
    subgraph SOC_NET["Mang noi bo Cong ty X (172.20.0.0/24)"]
        subgraph SIEM["Container siem (172.20.0.20) - GRADE_CONTAINER"]
            User["Nguoi hoc (ubuntu)"]
            WorkRule["~/luat/local_rules.xml"]
            DevSet["Tap DEV (~/dev/shell.tsv, web.tsv)"]
            Helpers["Helper: thu-dong / kiem-thu-luat"]
            NapLuat["sudo /usr/local/bin/nap-luat"]
            ActiveRule["/var/ossec/etc/rules/local_rules.xml"]
            Decoders["Decoders: procmon + web-accesslog"]
            Logtest["/var/ossec/bin/wazuh-logtest"]
            HiddenSet["Tap AN (/root/.hidden/*.tsv - root:0600)"]
            Prestop["prestop (root) -> prestop.stdout"]
        end
    end

    User -->|"Chinh sua luat"| WorkRule
    User -->|"Tu kiem & soi FP/FN"| Helpers
    Helpers -->|"Nap & kiem tra cu phap"| NapLuat
    WorkRule --> NapLuat
    NapLuat -->|"Ghi de (root:wazuh 640)"| ActiveRule
    Helpers -->|"Phat lai tung dong"| Logtest
    DevSet --> Helpers
    ActiveRule --> Logtest
    Decoders --> Logtest
    Prestop -->|"Phat lai theo lo (1 lan/ho)"| Logtest
    HiddenSet --> Prestop
```

---

## 5. Cơ chế tự động & luồng sự kiện

### 5.1. Gieo dữ liệu (Seeding) & đóng gói môi trường

Do ảnh nền `localhost:5000/soc-wazuh:latest` không chạy boot-hook `fixlocal.sh` của Labtainers (`siem/_bin/fixlocal.sh` chỉ trả về `exit 0`), toàn bộ thành phần của bài lab được đóng gói sẵn (bake) trong `Dockerfile.soc-detection-tuning.siem.student`:

1. **Cấu hình ngôn ngữ & thời gian**: Thiết lập locale `C.UTF-8` trong `/etc/default/locale`, `/etc/environment` và `~/.bashrc` (để trình soạn thảo `nano` hiển thị/sửa tiếng Việt có dấu chính xác trong phiên login terminal của Labtainers), đồng thời đặt múi giờ `Asia/Ho_Chi_Minh`.
2. **Cài đặt Decoder tùy chỉnh `procmon`**: Bổ sung cặp decoder `procmon` và `procmon-fields` vào `/var/ossec/etc/decoders/local_decoder.xml` nhằm nhận diện `program_name` là `procmon` và bóc tách hai trường động `exe` và `command` bằng biểu thức chính quy PCRE2. Riêng nhật ký web sử dụng trực tiếp decoder `web-accesslog` tích hợp sẵn của Wazuh.
3. **Khởi tạo luật gốc & tài liệu nghiệp vụ**:
   - Cài đặt phiên bản luật gốc vào `/var/ossec/etc/rules/local_rules.xml` (`root:wazuh`, quyền `640`) để hệ thống sẵn sàng chạy kiểm thử ngay khi mở lab.
   - Đưa bản làm việc vào `~/luat/local_rules.xml` và lưu bản sao nguyên trạng vào `~/luat/.goc/local_rules.xml` để người học đối chiếu hoặc khôi phục khi cần.
   - Đưa bộ tài liệu bối cảnh vào `$HOME`: `~/yeu-cau/` (2 yêu cầu từ Tier-1 và trích đoạn `postmortem.txt`), `~/svc-da-duyet.csv`, phiếu câu hỏi `~/do-dac.txt`, và mẫu báo cáo `~/thay-doi-luat.md`.
4. **Gieo hai tập dữ liệu có nhãn độc lập**:
   - **Tập Dev** (`~/dev/shell.tsv` và `~/dev/web.tsv`, người học đọc được): mỗi tệp gồm **13 dòng** (`8` mẫu lành tính `B` + `5` mẫu độc hại `M`).
   - **Tập Ẩn** (`/root/.hidden/shell.tsv` và `/root/.hidden/web.tsv`, quyền thư mục `700`, quyền tệp `600`, chủ sở hữu `root:root`): mỗi tệp gồm **26 dòng** (`16` mẫu lành tính `B` + `10` mẫu độc hại `M`).
5. **Phân quyền `sudo` tối thiểu & chống boot-race**:
   - Tạo `/usr/local/bin/nap-luat` để sao chép luật vào `/var/ossec/etc/rules/local_rules.xml`, chuẩn hóa quyền và kiểm tra nhanh lỗi cú pháp qua `wazuh-logtest`.
   - Cấu hình `/etc/sudoers.d/labtainer-tuning` chỉ cho phép `ubuntu` chạy không mật khẩu đúng 2 lệnh: `/var/ossec/bin/wazuh-logtest` và `/usr/local/bin/nap-luat`.
   - `/entrypoint.sh` khôi phục quyền sở hữu cho các dịch vụ Wazuh, dọn tệp `rids`/`client.keys` cũ và chạy vòng giám sát `ensure_mgr` chống lỗi khởi động chậm trước khi `exec /sbin/init`.

### 5.2. Luồng kịch bản theo trình tự thời gian

Bài lab không sinh lưu lượng tấn công liên tục ở chế độ nền mà vận hành theo **vòng lặp kỹ nghệ phát hiện (Iterative Detection Engineering Loop)**:

1. **Khởi động & Đo mức cơ sở (Baseline)**: Người học chạy `kiem-thu-luat` trên bộ luật gốc chưa sửa. Công cụ tự gọi `nap-luat`, phát lại từng dòng trong `~/dev/shell.tsv` và `~/dev/web.tsv` qua `wazuh-logtest`, in ra các chỉ số `TP/FP/FN/TN`, `Precision`, `Recall`, liệt kê chi tiết từng dòng báo giả/bỏ sót và ghi lại lịch sử chạy vào `~/.ktl-history`.
2. **Phân tích nguyên nhân gốc rễ**: Người học dùng `thu-dong "<dòng log>"` để quan sát trực tiếp đầu ra giải mã (`Phase 1–3`) của `wazuh-logtest`, từ đó hiểu rõ lý do gây FP/FN và hoàn thành phiếu `~/do-dac.txt`.
3. **Tinh chỉnh & Kiểm thử lặp**: Người học sửa `~/luat/local_rules.xml` rồi chạy lại `kiem-thu-luat` (không cần khởi động lại `wazuh-manager` vì `wazuh-logtest` đọc luật trực tiếp từ tệp trên đĩa). Quá trình lặp lại đến khi cả hai họ đạt chỉ số cao trên Tập Dev và đảm bảo luật mang tính tổng quát.
4. **Lập tài liệu & Chấm điểm tự động**: Người học ghi chú giải trình vào `~/thay-doi-luat.md` rồi chạy `checkwork` / `stoplab`. Script `prestop` chạy dưới quyền `root`, gom toàn bộ Tập Ẩn phát lại theo lô qua `wazuh-logtest` để tính Precision/Recall thật và xuất các marker chấm điểm.

### 5.3. Nhiễu nền (Benign Traffic) & Cá nhân hóa theo sinh viên

- **Nhiễu nền (mẫu `B` — lành tính)**: Cả Tập Dev và Tập Ẩn đều được thiết kế nhiều mẫu lành tính mang tính "gây nhiễu" gần giống mẫu tấn công nhằm kiểm chứng độ chính xác của luật:
  - *Họ tiến trình (`shell.tsv`)*: thao tác quản trị hợp lệ (`vim`, `tar`, `psql`, `apt`, `curl`, `git`, `scp`, `node`, `systemctl`, `ln`), các lệnh và đường dẫn sao lưu vô tình chứa chuỗi con `"nc"` (`rsync`, `sync`, đường dẫn sao lưu có chữ `nc`, daemon hệ thống `incrond`), cùng agent giám sát đã được phê duyệt `/opt/monitoring/health-nc`.
  - *Họ web (`web.tsv`)*: truy cập trang tĩnh, API nội bộ, tham số tiếp thị/sắp xếp thông thường, và đặc biệt các truy vấn tìm kiếm hoặc đường dẫn thân thiện có chứa từ tiếng Anh trùng với từ khóa SQL (ví dụ tìm kiếm chứa *"select"*, *"union"*, *"unionpay"*, *"or"*).
- **Cá nhân hóa theo sinh viên**: Theo ghi chú trong `config/parameter.config`, phiên bản **V1** sử dụng **Tập Ẩn cố định** (không biến đổi theo `LAB_MASTER_SEED`), bù lại tập này được cách ly hoàn toàn ở quyền `root:0600` và tách biệt với Tập Dev về cả địa chỉ IP tấn công (`198.51.100.7` so với `203.0.113.9`), mốc thời gian (`Nov 19` so với `Nov 18`), kích thước (gấp đôi) lẫn các biến thể kỹ thuật mới. Cơ chế sinh tập ẩn cá nhân hóa theo từng sinh viên được quy hoạch cho phiên bản **V2**.

```mermaid
sequenceDiagram
    participant SV as Nguoi hoc (ubuntu)
    participant KTL as kiem-thu-luat / thu-dong
    participant NL as nap-luat (sudo)
    participant LT as wazuh-logtest
    participant PS as prestop (root)

    Note over SV,LT: Pha 1 & 2 - Do baseline, phan tich goc re & tinh chinh tren Tap DEV
    SV->>KTL: Chay kiem-thu-luat (tren luat goc)
    KTL->>NL: Nap ~/luat/local_rules.xml -> /var/ossec/etc/rules/local_rules.xml
    NL->>LT: Kiem tra cu phap ruleset
    NL-->>KTL: Hop le (exit 0)
    KTL->>LT: Phat lai tung dong ~/dev/shell.tsv va ~/dev/web.tsv
    LT-->>KTL: Rule ID no cho tung dong
    KTL-->>SV: In TP/FP/FN/TN, Precision/Recall, dong FP/FN + ghi ~/.ktl-history

    SV->>KTL: Chay thu-dong "<dong log>" de soi decoder/truong/luat
    KTL->>LT: Kiem thu 1 dong (doc STDERR)
    LT-->>SV: Hien thi Phase 1, Phase 2 (truong), Phase 3 (luat no)

    SV->>SV: Dien ~/do-dac.txt, sua ~/luat/local_rules.xml, lap kiem-thu-luat & viet ~/thay-doi-luat.md

    Note over SV,PS: Pha 3 - Cham diem tu dong (checkwork / stoplab) tren Tap AN
    SV->>PS: Kich hoat checkwork / stoplab
    PS->>PS: Kiem tra ~/do-dac.txt, ~/.ktl-history, cu phap & <mitre> & dai ID
    PS->>LT: Gom toan bo /root/.hidden/shell.tsv (1 lan/ho)
    LT-->>PS: Chuoi ket qua Phase 1..3 -> tinh SHELL_PREC, SHELL_REC
    PS->>LT: Gom toan bo /root/.hidden/web.tsv (1 lan/ho)
    LT-->>PS: Chuoi ket qua Phase 1..3 -> tinh WEB_PREC, WEB_REC
    PS-->>SV: Xuat marker (DO_DAC_OK, BASELINE_MEASURED, RULES_OK, SHELL_OK, WEB_OK) ra prestop.stdout
```

---

## 6. Nguồn log & dấu vết (IOC) mà người học quan sát được

### 6.1. Đường dẫn tệp log, decoder & cấu hình liên quan

| Thành phần | Đường dẫn trên `siem` | Vai trò |
| :--- | :--- | :--- |
| Tập Dev — Reverse Shell | `~/dev/shell.tsv` | 13 dòng log tiến trình định dạng `NHAN<TAB>syslog_procmon` (`8 B`, `5 M`) |
| Tập Dev — SQL Injection | `~/dev/web.tsv` | 13 dòng Apache access log định dạng `NHAN<TAB>access_log` (`8 B`, `5 M`) |
| Tập Ẩn (chấm điểm) | `/root/.hidden/shell.tsv`, `/root/.hidden/web.tsv` | Mỗi tệp 26 dòng (`16 B`, `10 M`), quyền `root:0600` (người học không đọc được) |
| Decoder tùy chỉnh | `/var/ossec/etc/decoders/local_decoder.xml` | Chứa decoder `procmon` và `procmon-fields` tách trường `exe` và `command` |
| Luật đang làm việc | `~/luat/local_rules.xml` | Tệp người học chỉnh sửa (bản gốc dự phòng tại `~/luat/.goc/local_rules.xml`) |
| Luật Wazuh đang nạp | `/var/ossec/etc/rules/local_rules.xml` | Bản hoạt động được cập nhật bởi `nap-luat` và được `prestop` chấm điểm |
| Lịch sử tự kiểm thử | `~/.ktl-history` | Ghi dấu thời gian và Precision/Recall mỗi lần chạy `kiem-thu-luat` |

### 6.2. Trường Wazuh & dải Rule ID

| Họ phát hiện | Decoder / Luật cha | Trường Wazuh cần đối khớp | Dải Rule ID bắt buộc | Luật gốc & MITRE |
| :--- | :--- | :--- | :--- | :--- |
| **Reverse Shell** | `<decoded_as>procmon</decoded_as>` | **Trường động**: `<field name="exe">` (đường dẫn nhị phân) và `<field name="command">` (dòng lệnh đầy đủ) | `100230 – 100249` | `100230` (`level="10"`, `T1059`) |
| **SQL Injection** | `<if_sid>31100</if_sid>` (thuộc decoder `web-accesslog`) | **Trường tĩnh**: thẻ `<url>` (hỗ trợ `<url type="pcre2">`). **Lưu ý**: không dùng `<field name="url">` vì `url` là trường static | `100250 – 100269` | `100250` (`level="10"`, `T1190`) |

### 6.3. Dấu vết & đặc trưng hành vi cần nhận diện (mức khái niệm)

- **Nhóm Reverse Shell (`procmon`)**:
  - *Đặc trưng độc hại cần bắt*:
    - Tiện ích mạng (như họ Netcat/Ncat, BusyBox tích hợp mạng, Socat) được gọi kèm cờ thực thi trình thông dịch lệnh hoặc liên kết luồng vào/ra với kết nối TCP ra ngoài.
    - Trình thông dịch shell mở kết nối trực tiếp qua thiết bị mạng ảo của hệ điều hành và chuyển hướng luồng vào/ra tới địa chỉ IP bên ngoài (`203.0.113.9` ở Tập Dev; `198.51.100.7` ở Tập Ẩn).
    - Các trình thông dịch kịch bản phổ biến (Python, Perl, PHP, Ruby) chạy đoạn mã nội tuyến để khởi tạo socket TCP kết nối ra ngoài kết hợp gọi shell tương tác.
  - *Đặc trưng lành tính cần loại trừ / không khớp nhầm*:
    - Các tiện ích sao lưu, đồng bộ tệp, trình soạn thảo, quản trị gói, truy vấn cơ sở dữ liệu cục bộ, daemon hệ thống có tên chứa chuỗi con `"nc"`.
    - Agent giám sát nằm trong danh mục đã phê duyệt (`~/svc-da-duyet.csv`) có trạng thái `approved` (như `/opt/monitoring/health-nc`, `/usr/bin/rsync`). **Không** đưa mục có trạng thái `retired` (`/opt/legacy/dns-sync`) vào ngoại lệ.
- **Nhóm SQL Injection (`web-accesslog`)**:
  - *Đặc trưng độc hại cần bắt*:
    - Xuất hiện **cấu trúc câu truy vấn SQL bị chèn** bên trong trường URL: tổ hợp nhiều từ khóa/mệnh đề SQL đi liền nhau (hợp nhất kết quả truy vấn, điều kiện logic luôn đúng, câu lệnh thao tác/xóa bảng) thay vì một từ đơn lẻ.
    - Xử lý được các kỹ thuật làm rối phổ biến: biến đổi chữ HOA/thường lẫn lộn, mã hóa phần trăm URL cho khoảng trắng/dấu nháy đơn/toán tử so sánh, dùng dấu `+` thay khoảng trắng, chèn chú thích nội tuyến cắt đôi từ khóa, hoặc sử dụng giá trị biểu diễn thập lục phân trước mệnh đề SQL.
  - *Đặc trưng lành tính cần tránh báo giả*:
    - Các từ tiếng Anh thông thường xuất hiện riêng lẻ trong truy vấn tìm kiếm sản phẩm, đường dẫn bài viết, danh mục sản phẩm hoặc tham số tiếp thị/sắp xếp.

---

## 7. Nhiệm vụ của người học theo từng pha

### Pha 1 — Tiếp nhận yêu cầu, Đo baseline & Phân tích gốc rễ
1. Đọc kỹ tài liệu nghiệp vụ tại `~/yeu-cau/yc-01-reverse-shell.txt`, `~/yeu-cau/yc-02-sqli.txt`, `~/yeu-cau/postmortem.txt` và danh mục dịch vụ `~/svc-da-duyet.csv`.
2. Chạy lệnh `kiem-thu-luat` (chạy trực tiếp dưới quyền `ubuntu`, **không** thêm `sudo`) trên bộ luật gốc chưa sửa để ghi nhận mức Precision/Recall ban đầu vào `~/.ktl-history` và xem danh sách các dòng FP/FN.
3. Sử dụng `thu-dong "<dòng log>"` cho một số dòng FP và FN tiêu biểu ở cả hai họ để kiểm tra decoder, tên trường trích xuất và nguyên nhân luật gốc nổ sai hoặc bỏ sót.
4. Hoàn thành 4 câu hỏi trắc nghiệm phân tích nguyên nhân gốc rễ (`D1`–`D4`) trong `~/do-dac.txt`.

### Pha 2 — Tinh chỉnh hai bộ luật phát hiện trên Wazuh
1. Mở và chỉnh sửa tệp `~/luat/local_rules.xml` (có thể tham khảo/khôi phục từ `~/luat/.goc/local_rules.xml`).
2. **Họ Reverse Shell (`100230–100249`)**:
   - Giữ `<decoded_as>procmon</decoded_as>`, chuyển sang khớp chính xác trên `<field name="exe">` và `<field name="command">` kèm neo ranh giới để không bắt nhầm chuỗi con trong từ khác.
   - Mở rộng nhận diện các nhóm hành vi mở shell ngược (tiện ích mạng có cờ thực thi, chuyển hướng thiết bị mạng ảo của shell, các trình thông dịch mở kết nối socket).
   - Loại trừ đúng cách agent giám sát hợp lệ theo đường dẫn tiến trình (`exe`) từ danh mục `approved` (tuyệt đối không loại trừ theo tên máy nguồn hay hạ mức cảnh báo).
3. **Họ SQL Injection (`100250–100269`)**:
   - Kế thừa chuỗi luật web bằng `<if_sid>31100</if_sid>` và chỉ đối khớp trên URL bằng thẻ `<url type="pcre2">` (không dùng `<field name="url">`).
   - Thiết kế mẫu PCRE2 nhận diện cấu trúc truy vấn bị chèn (từ khóa/toán tử liên kết qua khoảng trắng, mã hóa URL hoặc chú thích nội tuyến), bật cờ không phân biệt hoa/thường (`(?i)`).
4. Đảm bảo tuân thủ chuẩn: cú pháp hợp lệ, mọi luật mức `>= 10` đều có thẻ `<mitre><id>...</id></mitre>`, toàn bộ rule ID nằm đúng trong hai dải quy định.

### Pha 3 — Kiểm thử lặp, Ghi chép thay đổi & Nộp bài
1. Chạy lặp `kiem-thu-luat` sau mỗi lần sửa để nạp luật mới vào `/var/ossec/etc/rules/local_rules.xml` và kiểm tra Precision/Recall trên Tập Dev. Tự rà soát xem luật đã đủ tổng quát cho các biến thể ngoài Tập Dev hay chưa.
2. Điền đầy đủ 4 ý bắt buộc cho mỗi họ luật trong `~/thay-doi-luat.md` (Gốc rễ FP, Gốc rễ FN, Thay đổi đã làm, Số liệu trước/sau và rủi ro còn lại).
3. Chạy `checkwork` để kiểm tra kết quả trên Tập Ẩn và `stoplab` khi hoàn tất.

### Bảng tổng hợp tệp phải nộp và định dạng

| Tệp nộp | Định dạng yêu cầu | Hình thức chấm |
| :--- | :--- | :--- |
| `~/do-dac.txt` | Văn bản phẳng, điền 1 chữ số (`1`–`4`) ngay sau dấu `=` cho từng dòng `D1=`, `D2=`, `D3=`, `D4=` | Chấm tự động (`do_dac`) |
| `~/luat/local_rules.xml` (đồng bộ sang `/var/ossec/etc/rules/local_rules.xml` qua `kiem-thu-luat`) | XML luật Wazuh hợp lệ, đúng dải ID `100230–100249` (Reverse Shell) và `100250–100269` (SQLi), có thẻ `<mitre>` cho luật mức `>= 10` | Chấm tự động (`shell_ok`, `web_ok`, `rules_ok`) |
| `~/.ktl-history` | Tệp nhật ký tự động sinh bởi `kiem-thu-luat`, lưu timestamp và chỉ số `P=... R=...` | Chấm tự động (`baseline_measured`) |
| `~/thay-doi-luat.md` | Markdown trình bày 4 ý cho mỗi họ luật (gốc rễ FP, gốc rễ FN, thay đổi đã làm, số liệu trước/sau + rủi ro còn lại) | Giảng viên chấm tay |

---

## 8. Cơ chế chấm điểm tự động

### 8.1. Bảng các tiêu chí (Goals) trong `instr_config/goals.config`

| Tên goal | Biểu thức trong `goals.config` | Điều kiện đạt | Nơi kiểm tra (`results.config`) |
| :--- | :--- | :--- | :--- |
| `do_dac` | `boolean : cw_dodac` | Trả lời đúng tối thiểu **3/4 câu** (`D1`–`D4`) trong `~/do-dac.txt` | Marker `DO_DAC_OK` trong `siem:prestop.stdout` |
| `baseline_measured` | `boolean : cw_baseline` | Tệp `~/.ktl-history` tồn tại và có ít nhất 1 lần chạy ghi nhận `Precision < 75%` (đã đo luật gốc trước khi sửa) | Marker `BASELINE_MEASURED` trong `siem:prestop.stdout` |
| `shell_ok` | `boolean : cw_shell` | Phát lại Tập Ẩn `/root/.hidden/shell.tsv` (dải `100230–100249`) đạt đồng thời **Precision ≥ 90%** và **Recall ≥ 90%** | Marker `SHELL_OK` trong `siem:prestop.stdout` |
| `web_ok` | `boolean : cw_web` | Phát lại Tập Ẩn `/root/.hidden/web.tsv` (dải `100250–100269`) đạt đồng thời **Precision ≥ 90%** và **Recall ≥ 90%** | Marker `WEB_OK` trong `siem:prestop.stdout` |
| `rules_ok` | `boolean : cw_rules` | `wazuh-logtest` nạp `/var/ossec/etc/rules/local_rules.xml` không có lỗi (`error`/`cannot load`/`invalid`); số thẻ `<mitre>` ≥ số luật `1002xx`; không có rule ID ngoài dải `100230–100269` | Marker `RULES_OK` trong `siem:prestop.stdout` |

*(Ghi chú: Tệp `~/thay-doi-luat.md` không có goal tự động; được giảng viên chấm thủ công sau khi thu bài.)*

### 8.2. Cách hoạt động của `siem/_bin/prestop` và `instr_config/results.config`

- **Cơ chế đánh giá trạng thái mới nhất (chống "sticky pass")**: Trong `goals.config` và `results.config`, tất cả 5 tiêu chí đều trỏ thẳng tới kết quả có tiền tố `cw_*` (không dùng tiền tố `_` vốn khiến Labtainers quét mọi bản ghi lịch sử). Nhờ vậy, hệ thống chỉ xét tệp `siem:prestop.stdout` của lần chạy `checkwork`/`stoplab` gần nhất; nếu người học sửa hỏng luật ở lần sau, kết quả sẽ phản ánh đúng ngay lập tức.
- **Ưu tiên in các marker nhẹ trước**: `prestop` đặt phần kiểm tra `DO_DAC_OK`, `BASELINE_MEASURED` và `RULES_OK` lên đầu để đảm bảo các marker này luôn được xuất ra đầy đủ ngay cả khi hệ thống tải nặng.
- **Tối ưu hiệu năng `wazuh-logtest` bằng xử lý theo lô (Batching)**: Gọi `wazuh-logtest` riêng lẻ cho từng dòng của Tập Ẩn (52 lần nạp toàn bộ ruleset) rất chậm và dễ bị `stoplab` ngắt do timeout. Do đó, hàm `score_family` trong `prestop` nối toàn bộ 26 dòng của mỗi họ thành một luồng đầu vào duy nhất, đẩy qua `wazuh-logtest` **1 lần cho mỗi họ** (chỉ mất vài giây), sau đó dùng `awk` phân tách từng sự kiện dựa trên mốc `**Phase 1` để kiểm tra xem có rule ID thuộc dải mục tiêu kích hoạt hay không.
- **Quy ước toán học an toàn**: Hàm `pct` quy ước mẫu số bằng `0` trả về `0%`. Nhờ đó, một bộ luật "im lặng hoàn toàn" (`TP = 0, FP = 0`) sẽ nhận `Precision = 0%` và `Recall = 0%`, không thể lách ngưỡng chấm.
- **Bảo mật đáp án & phản hồi gợi ý**: `prestop` chỉ xuất các chuỗi marker đạt/không đạt cùng 4 chỉ số tổng hợp của chính sinh viên (`SHELL_PREC`, `SHELL_REC`, `WEB_PREC`, `WEB_REC`), tuyệt đối không in ra nội dung hay nhãn của Tập Ẩn. Khi chạy `checkwork`, các dòng `#CHECK_TRUE:` trong `results.config` sẽ hiển thị gợi ý định hướng sửa lỗi tương ứng cho từng tiêu chí chưa đạt.

---

## 9. Bẫy thường gặp & điểm nhấn sư phạm

### 9.1. Bẫy thường gặp của người học

1. **Dùng `<field name="url">` cho trường tĩnh `url`**: Trong Wazuh, `url` do `web-accesslog` trích xuất là trường tĩnh (static field). Khai báo `<field name="url">` sẽ gây lỗi nạp luật (`Field 'url' is static`); bắt buộc phải dùng thẻ `<url type="pcre2">`.
2. **Đưa dịch vụ đã ngưng (`retired`) vào danh sách ngoại lệ**: Tệp `~/svc-da-duyet.csv` cố tình chứa dòng `/opt/legacy/dns-sync` với trạng thái `retired` và cảnh báo rõ không được dùng làm ngoại lệ. Đọc lướt danh mục có thể dẫn đến tạo điểm mù giám sát.
3. **Học vẹt (Overfitting) theo Tập Dev**: Viết luật chỉ khớp cứng địa chỉ IP trong Tập Dev (`203.0.113.9`) hoặc liệt kê đúng 5 mẫu lệnh/URL của Tập Dev sẽ cho kết quả 100% khi chạy `kiem-thu-luat`, nhưng sẽ trượt nặng trên Tập Ẩn vì Tập Ẩn dùng IP khác (`198.51.100.7`) và chứa thêm nhiều biến thể công cụ/cú pháp mới (PHP, Ruby, BusyBox, Socat, tham số dài, mã hóa dấu bằng, thập lục phân, câu lệnh xóa bảng).
4. **Quên chạy `kiem-thu-luat` trước khi sửa luật gốc**: Nếu chỉnh sửa ngay `~/luat/local_rules.xml` rồi mới chạy `kiem-thu-luat` lần đầu, tệp `~/.ktl-history` sẽ không ghi nhận được lần chạy có `Precision < 75%`, dẫn đến trượt `baseline_measured`. (Cách khắc phục: tạm khôi phục luật gốc từ `~/luat/.goc/local_rules.xml`, chạy `kiem-thu-luat` một lần rồi khôi phục lại bản đã tinh chỉnh.)
5. **Sửa `~/luat/local_rules.xml` nhưng quên chạy lại `kiem-thu-luat`**: `prestop` chấm trên `/var/ossec/etc/rules/local_rules.xml`. Nếu không chạy `kiem-thu-luat` (để kích hoạt `nap-luat`) sau lần chỉnh sửa cuối cùng, hệ thống sẽ chấm bản luật cũ.
6. **Chạy `sudo kiem-thu-luat` hoặc sai luồng STDOUT/STDERR với `wazuh-logtest`**: Chạy `kiem-thu-luat` kèm `sudo` có thể làm sai biến `$HOME` khiến `~/.ktl-history` không được ghi đúng chỗ; ngoài ra cần lưu ý `wazuh-logtest` in kết quả ra `STDERR` (helper `thu-dong` đã xử lý sẵn việc chuyển hướng `STDOUT` về `/dev/null`).
7. **Quên thẻ `<mitre>` hoặc dùng ID ngoài dải cho luật phụ trợ**: Khi tách thành nhiều luật con (ví dụ luật ngoại lệ hoặc luật theo từng nhóm kỹ thuật), mọi rule ID phải nằm trong `100230–100269` và số thẻ `<mitre>` trong tệp phải không nhỏ hơn tổng số luật `1002xx` để đạt `rules_ok`.

### 9.2. Điểm nhấn sư phạm

- **Tư duy định lượng trong Detection Engineering**: Giúp người học trực tiếp cảm nhận sự đánh đổi giữa Precision và Recall, hiểu rõ tại sao một luật quá rộng gây Alert Fatigue còn một luật quá hẹp lại bỏ sót tấn công thực tế.
- **Mô phỏng chuẩn đánh giá Dev / Holdout**: Việc tách biệt rõ ràng Tập Dev (được xem) và Tập Ẩn (chỉ chấm) rèn luyện tư duy viết luật dựa trên **bản chất hành vi** thay vì chạy theo chuỗi chữ ký cứng.
- **Kết hợp tự động hóa và phản biện kỹ thuật**: Bên cạnh 5 mục chấm tự động khách quan, tệp `~/thay-doi-luat.md` buộc người học phải tự phân tích *"rủi ro còn lại — kẻ tấn công còn có thể né luật mới bằng cách nào"*, nuôi dưỡng tư duy phòng thủ theo chiều sâu.

---

## 10. Cơ chế chống gian lận & cá nhân hóa

- **Cách ly Tập Ẩn bằng phân quyền hệ điều hành**: Thư mục `/root/.hidden` (`700`) và hai tệp đáp án `shell.tsv`, `web.tsv` (`600`) thuộc sở hữu tuyệt đối của `root:root`. Tài khoản `ubuntu` của sinh viên không có quyền đọc hay liệt kê thư mục này.
- **Nguyên tắc đặc quyền tối thiểu (Least Privilege `sudo`)**: `/etc/sudoers.d/labtainer-tuning` chỉ cấp quyền `NOPASSWD` cho đúng 2 tệp thực thi là `/var/ossec/bin/wazuh-logtest` và `/usr/local/bin/nap-luat`, ngăn việc lạm dụng `sudo` để đọc Tập Ẩn hoặc sửa script chấm điểm.
- **Tách biệt hoàn toàn Tập Dev và Tập Ẩn**: Tập Ẩn có số lượng gấp đôi Tập Dev, thay đổi IP nguồn, mốc thời gian, bổ sung các mẫu lành tính bẫy mới và nhiều biến thể tấn công chưa từng xuất hiện ở Tập Dev — vô hiệu hóa mọi nỗ lực hardcode từ Tập Dev.
- **Chống lách điểm bằng luật rỗng & chống lưu điểm cũ**: Quy ước `0/0 → 0%` loại bỏ mẹo tắt luật để lấy Precision; cơ chế `cw_*` trong `results.config` chỉ đọc lần chạy `prestop` mới nhất để tránh trường hợp đạt một lần rồi sửa sai vẫn đậu.
- **Kiểm chứng quy trình làm việc**: Tiêu chí `baseline_measured` dựa trên `~/.ktl-history` đảm bảo người học thực sự trải qua bước đo baseline trước khi tinh chỉnh.
- **Hiện trạng cá nhân hóa (V1) & định hướng V2**: Ở phiên bản V1, `config/parameter.config` chưa sinh biến thể tập ẩn riêng theo từng sinh viên (`LAB_MASTER_SEED`), nên bài lab kết hợp bảo vệ Tập Ẩn bằng `root:0600` cùng phần tự luận `~/thay-doi-luat.md` do giảng viên chấm tay để chống sao chép hình thức; cấu trúc `parameter.config` đã được chuẩn bị sẵn để mở rộng cá nhân hóa tập ẩn theo sinh viên ở phiên bản V2.

---

## 11. Tệp mã nguồn chính của bài

| Đường dẫn tương đối | Mô tả ngắn |
| :--- | :--- |
| `labs/install-soc-detection-tuning.sh` | Script tổng hợp tự động sinh toàn bộ cấu trúc lab `soc-detection-tuning` trên VM Labtainers |
| `soc-detection-tuning/config/start.config` | Khai báo mạng `SOC_NET` (`172.20.0.0/24`), container `siem` (`172.20.0.20`) và `GRADE_CONTAINER siem` |
| `soc-detection-tuning/config/about.txt` | Mô tả tóm tắt bối cảnh, mục tiêu Precision/Recall và cách chấm của bài lab |
| `soc-detection-tuning/config/parameter.config` | Cấu hình tham số cá nhân hóa (V1 giữ tập ẩn cố định `root:0600`, dự phòng cho V2) |
| `soc-detection-tuning/dockerfiles/Dockerfile.soc-detection-tuning.siem.student` | Dockerfile dựng container `siem` từ `soc-wazuh:latest`: bake decoder `procmon`, Tập Ẩn `/root/.hidden/*.tsv`, helper `nap-luat`, luật gốc, `sudoers` giới hạn, locale UTF-8 và `/entrypoint.sh` |
| `soc-detection-tuning/siem/_bin/kiem-thu-luat` | Tiện ích nạp `~/luat/local_rules.xml`, phát lại Tập Dev qua `wazuh-logtest`, in TP/FP/FN/TN, Precision/Recall và ghi `~/.ktl-history` |
| `soc-detection-tuning/siem/_bin/thu-dong` | Tiện ích kiểm thử nhanh 1 dòng log qua `wazuh-logtest` (đọc `STDERR`) để soi decoder, trường và luật kích hoạt |
| `soc-detection-tuning/siem/_bin/prestop` | Script chấm điểm chạy dưới quyền `root`: kiểm tra `do-dac.txt`, baseline, cú pháp/`<mitre>`/dải ID và phát lại Tập Ẩn theo lô để xuất các marker |
| `soc-detection-tuning/siem/luat/local_rules.xml` | Tệp luật gốc chứa 2 luật "ồn" (`100230`, `100250`) để sinh viên tinh chỉnh (bản sao dự phòng tại `siem/luat/.goc/local_rules.xml`) |
| `soc-detection-tuning/siem/dev/shell.tsv`, `siem/dev/web.tsv` | Hai tệp Tập Dev có nhãn (`M`/`B`) cho họ Reverse Shell và SQLi |
| `soc-detection-tuning/siem/svc-da-duyet.csv` | Danh mục dịch vụ đã duyệt (kèm cột trạng thái `approved`/`retired`) |
| `soc-detection-tuning/siem/yeu-cau/` | Thư mục chứa 2 phiếu yêu cầu từ Tier-1 (`yc-01-reverse-shell.txt`, `yc-02-sqli.txt`) và `postmortem.txt` |
| `soc-detection-tuning/siem/do-dac.txt` | Phiếu 4 câu hỏi phân tích nguyên nhân gốc rễ (chấm tự động) |
| `soc-detection-tuning/siem/thay-doi-luat.md` | Mẫu báo cáo ghi chú thay đổi luật (giảng viên chấm tay) |
| `soc-detection-tuning/docs/read_first.txt` | Hướng dẫn nhanh dành cho người học khi bắt đầu bài lab |
| `soc-detection-tuning/instr_config/goals.config` | Định nghĩa 5 goal chấm điểm tự động (`do_dac`, `baseline_measured`, `shell_ok`, `web_ok`, `rules_ok`) |
| `soc-detection-tuning/instr_config/results.config` | Ánh xạ 5 marker từ `siem:prestop.stdout` (chế độ `cw_*` latest-only) kèm gợi ý `#CHECK_TRUE:` |
