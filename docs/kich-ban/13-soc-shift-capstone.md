# Bài 13 — Chặng 4 (Capstone): `soc-shift-capstone` — Ca trực SOC mô phỏng tổng hợp

## 1. Thông tin chung

| Thuộc tính | Chi tiết |
|---|---|
| **Chặng** | Chặng 4 — Tổng hợp (Capstone, bài lõi) |
| **Mã lab / Định danh nội bộ** | `soc-shift-capstone` (mã triển khai nội bộ: `bai18`) |
| **Thời lượng ước tính** | ~110 phút (10 phút chuẩn bị trước ca + **90 phút ca trực cố định** + 10 phút bàn giao & phản tư) |
| **Độ khó** | Cao nhất (Capstone tổng hợp toàn lộ trình) |
| **Số lượng container** | 2 container (`siem` ẩn + `defender` hiển thị) trên mạng `SOC_NET` (`172.20.0.0/24`) |
| **Kỹ năng chính** | Vận hành ca trực SOC theo SOP dưới áp lực thời gian thực; xếp thứ tự ưu tiên đa luồng việc (P1 > Bão cảnh báo > Yêu cầu luật khẩn > Hàng đợi thường); phân loại TP/BTP/FP và pivot ngữ cảnh (`ctx-*`); gom chuỗi tấn công thành sự cố & leo thang Tier 2/IR; viết luật phát hiện khẩn cấp (R-A) và khoanh vùng bão cảnh báo không làm mù SIEM (R-B) bằng Wazuh + CDB list; bàn giao ca trực |
| **MITRE ATT&CK** | `T1190` (Exploit Public-Facing Application), `T1505.003` (Server Software Component: Web Shell), `T1071` (Application Layer Protocol — C2 Beacon), `T1046` (Network Service Discovery — quét ngang nội bộ), `T1048` (Exfiltration Over Alternative Protocol — tuồn dữ liệu qua DNS) |

---

## 2. Mục tiêu học tập

Bài Capstone không giới thiệu công cụ hoàn toàn mới mà kiểm tra năng lực **phối hợp đồng thời nhiều kỹ năng SOC dưới áp lực thời gian thực**. Sau khi hoàn thành bài lab, người học có thể:

1. **Vận hành ca trực theo quy trình chuẩn (SOP-T1-04):** Tự sắp xếp thứ tự ưu tiên giữa nhiều loại công việc cạnh tranh nhau (sự cố mức P1, bão cảnh báo, yêu cầu viết luật khẩn từ đội IR, và hàng đợi ticket thường) đồng thời giải thích được cơ sở vận hành của thứ tự ưu tiên đó.
2. **Triage chính xác và kịp thời (MTTA thấp):** Phân loại đúng Verdict (`TP` / `BTP` / `FP`), mức độ ưu tiên theo ma trận (Giai đoạn × Mức độ quan trọng tài sản), và trích xuất đúng bằng chứng định lượng (`E`) dựa trên đối chiếu tối thiểu 2 nguồn (log thô ±30 phút và ngữ cảnh doanh nghiệp `ctx-*`).
3. **Liên kết sự kiện thành chiến dịch tấn công:** Nhận diện các ticket rời rạc (thậm chí xen kẽ các bước *không sinh ticket*) cùng thuộc một chuỗi tấn công trên máy chủ trọng yếu, gom thành một sự cố duy nhất (`SC1`) và cập nhật liên tục ghi chú leo thang cho đội IR.
4. **Triển khai luật phát hiện khẩn cấp ("Đủ tốt, kịp lúc"):** Viết và kiểm thử luật Wazuh trong khung thời gian 20 phút từ mô tả hành vi của đội IR (bắt thực thi kịch bản bất thường trong thư mục tải lên mà không phụ thuộc tên tham số, đồng thời loại trừ dịch vụ hợp lệ đã duyệt).
5. **Khoanh vùng bão cảnh báo mà không làm mù SIEM:** Phân biệt luồng cảnh báo ồn ào hợp lệ (triển khai agent sao lưu có phiếu thay đổi `CHG`) với hoạt động trinh sát nội bộ bị che giấu bên trong; xây dựng ngoại lệ hẹp bằng luật con `level="0"` kết hợp CDB list (`srcip` **VÀ** `dstport`), giữ nguyên khả năng phát hiện (Recall ≥ 0,9).
6. **Bàn giao ca trực có cấu trúc:** Tổng hợp ngắn gọn, đầy đủ sự cố đang mở, các thay đổi luật cùng rủi ro đi kèm, ticket còn tồn và các quyết định cần trưởng ca/IR phê duyệt để ca sau tiếp nhận được ngay.

---

## 3. Bối cảnh & câu chuyện tại Công ty X

- **Thời điểm:** Ca đêm thứ Sáu, 22:00. Người học đóng vai **Analyst Tier 1 duy nhất** trực ca đêm kéo dài 90 phút tại SOC Công ty X, kiêm nhiệm xử lý hàng đợi cảnh báo, leo thang sự cố và triển khai/tinh chỉnh luật khẩn khi cần. Trưởng ca chỉ hỗ trợ qua tin nhắn và sẽ đọc biên bản bàn giao đầu tiên vào sáng hôm sau.
- **Bàn giao từ ca chiều (`~/ban-giao-ca-truoc.txt`):**
  1. *Hàng đợi tồn:* Còn 1 ticket từ đầu giờ chiều chưa kịp xử lý (số `INC` nhỏ nhất trong hàng đợi).
  2. *Điểm nóng cần theo dõi:* Máy chủ `web-shop` ghi nhận một số lượt dò quét lỗ hổng SQLi lúc chiều (đã bị chặn với mã 403/500, chưa tính là sự cố của ca đêm). Đặc biệt, luật phát hiện webshell hiện hành trên `web-shop` chỉ kiểm tra duy nhất một tên tham số cố định (`cmd=`) và chưa được khắc phục.
  3. *Thay đổi đã lên lịch:* Đội DevOps triển khai agent sao lưu mới trên các máy chủ nội bộ (có phiếu `CHG` trong `ctx-changes`), trước đây từng gây nhiều cảnh báo ồn trên dashboard. Một số nhân viên đang nghỉ phép hoặc trực on-call (`ctx-hr`).
- **Diễn biến ngầm trong ca:** Nhóm tấn công từ chiến dịch trước quay trở lại nhắm vào `web-shop`, thực hiện trọn vẹn chuỗi 6 bước từ khai thác ứng dụng web, cài đặt webshell, thực thi lệnh với tên tham số biến đổi liên tục, thả implant kết nối C2 định kỳ, lợi dụng chính "bão cảnh báo" từ đợt triển khai sao lưu làm màn khói để quét ngang mạng nội bộ, và cuối cùng tuồn dữ liệu khách hàng ra ngoài qua kênh DNS ở cuối ca khi analyst dễ mệt mỏi nhất.

---

## 4. Kiến trúc hệ thống

Môi trường triển khai trên mạng giả lập `SOC_NET` (`172.20.0.0/24`, Gateway `172.20.0.101`) gồm 2 container thực tế; toàn bộ hạ tầng doanh nghiệp Công ty X (~20 máy chủ/máy trạm ảo thuộc 2 dải mạng nội bộ `10.x.x.x` sinh ngẫu nhiên theo từng sinh viên) được giả lập thông qua dữ liệu log tập trung đẩy vào SIEM.

| Tên container | Địa chỉ IP | Vai trò | Hiển thị / Ẩn | Dịch vụ & thành phần chính |
|---|---|---|---|---|
| `siem` | `172.20.0.20` | Máy chủ Wazuh tập trung + bộ lập lịch ca trực + bộ chấm luật ẩn | **Ẩn** (`TERMINALS 0`, người học không có shell) | Wazuh Manager (API `:55000`), Wazuh Indexer, Wazuh Dashboard (`https://172.20.0.20`), `seed-bai18.service`, `lich-ca.service`, `shiftd.service` (HTTP `:8088` công khai trạng thái ca không chứa đáp án), `grade-bai18.path` / `grade-bai18.service` (tự động chấm lại luật khi `local_rules.xml` đổi) |
| `defender` | `172.20.0.30` | Trạm làm việc của SOC Analyst (nơi chấm điểm — `GRADE_CONTAINER`) | **Hiển thị** (`X11 YES`, `TERMINALS 1`, không có quyền root) | Firefox (truy cập Wazuh Dashboard), `bai18-watcher.service` (đồng bộ mốc ca, tải yêu cầu R-A/R-B, ghi nhật ký MTTA, đóng băng phiếu ở phút 90), `bai18-khoa-quyen.service` (gỡ quyền sudo), bộ công cụ CLI (`trang-thai`, `kiem-thu-luat`, `thu-dong`, `goi-y`), `bai18-thu-thap` |

```mermaid
flowchart LR
    subgraph SOC_NET["Mang SOC_NET (172.20.0.0/24)"]
        subgraph DEF["defender (172.20.0.30 - Hien thi)"]
            FF["Firefox (Wazuh Dashboard)"]
            CLI["Cong cu CLI: trang-thai, thu-dong, kiem-thu-luat, goi-y"]
            FILES["Phieu ca truc & ~/luat/local_rules.xml + CDB lists"]
            WATCH["bai18-watcher.service (Ghi MTTA & Dong bang phut 90)"]
        end

        subgraph SIEM["siem (172.20.0.20 - An, TERMINALS 0)"]
            DASH["Wazuh Dashboard (:443)"]
            API["Wazuh Manager API (:55000) & analysisd"]
            IDX["Wazuh Indexer (wazuh-alerts-*, ctx-*)"]
            SHIFTD["shiftd HTTP (:8088) - shift.json & yeu-cau"]
            LICH["lich-ca.service (Phat 3 luong su kien)"]
            LOCAL["/var/log/soc-shift/*.log (localfile syslog)"]
            GRADE["grade-bai18.service (Replay tap an R-A/R-B)"]
        end
    end

    FF -->|"HTTPS :443 (Discover & ctx-*)"| DASH
    DASH --> IDX
    CLI -->|"HTTPS :55000 (Nap luat & logtest)"| API
    CLI -->|"HTTP :8088 (Trang thai ca)"| SHIFTD
    WATCH -->|"HTTP :8088 (Poll shift.json & tai R-A/R-B)"| SHIFTD
    WATCH -->|"Theo doi & dong bang"| FILES
    LICH -->|"Bulk index ticket & log bo tro"| IDX
    LICH -->|"Ghi luong web/net thoi gian thuc"| LOCAL
    LOCAL -->|"Doc truc tiep qua analysisd"| API
    API --> IDX
    API -.->|"PathChanged local_rules.xml"| GRADE
```

---

## 5. Cơ chế tự động & luồng sự kiện

### 5.1 Giai đoạn khởi tạo (`seed18.py`)
Khi container `siem` khởi động lần đầu, `seed-bai18.service` chạy tuần tự 7 bước (`PLAN`, `WAZUH`, `API_USER`, `CTX`, `RENDER`, `NEN`, `HIDDEN`):
1. **Khởi tạo thế giới & cá nhân hóa:** Tạo seed ngẫu nhiên lưu tại `/root/.bai18/seed` (kèm mốc `t_ref`), gọi `socq.ca.build()` sinh toàn bộ hạ tầng doanh nghiệp giả lập (gồm `web-shop`, `db-core`, `ad-01`, các máy chủ ứng dụng, máy trạm `ws-*`, 2–3 máy chủ sao lưu `bk-01..03`, 40 nhân viên `empXXXX`, IP tấn công, IP C2, tên miền exfil, tên webshell, danh sách tham số, cổng sao lưu, kịch bản hợp lệ trong `uploads/`).
2. **Cấu hình Wazuh:** Khai báo `<localfile>` đọc `/var/log/soc-shift/*.log`, đăng ký 2 CDB list (`etc/lists/sao-luu-hosts`, `etc/lists/sao-luu-ports`), cài đặt luật sản xuất `bai18_prod_rules.xml` (ẩn với sinh viên) và luật khung `local_rules.xml`, tạo tài khoản API riêng (`soc-tool`) phục vụ công cụ kiểm thử.
3. **Nạp ngữ cảnh (`ctx-*`) & nhiễu nền:** Đẩy tài liệu vào 3 chỉ mục `ctx-assets`, `ctx-changes`, `ctx-hr` (tạo sẵn index pattern `ctx-*`) và sinh khoảng 2 giờ log nền sạch trước giờ vào ca (truy cập web khách hàng, đăng nhập SSH nội bộ hợp lệ, truy vấn DNS phổ biến, kết nối `netmon` nội bộ).
4. **Sinh tập kiểm thử phát triển & ẩn:** Sinh `dev-ra.jsonl`, `dev-rb.jsonl` (mở khóa khi yêu cầu xuất hiện) và `hidden.jsonl` (chỉ lưu trên `siem` để chấm điểm).
5. **Đặt mốc `T0`:** Ghi mốc bắt đầu ca `T0`, công bố `shift.json` qua `shiftd` (:8088). Ngay khi đó, `bai18-watcher` trên `defender` phát thông báo *"Ca trực đã bắt đầu"* và đồng hồ 90 phút chính thức chạy.

### 5.2 Ba luồng sự kiện song song (`lich-ca.py`)
Mọi mốc thời gian đều có độ lệch ngẫu nhiên ±2 phút theo từng sinh viên nhưng luôn bảo toàn thứ tự nhân quả:

- **Luồng A — Hàng đợi thường (9 ticket, 3 đợt):** Rút từ bộ mẫu `cases.py` (chỉ thuộc các họ lõi: SSH brute-force/đăng nhập bất thường, DNS, tiến trình, beacon; gồm đủ TP, BTP, FP và mẫu bẫy ngữ cảnh `X1B1`). Không có ticket nào trong Luồng A là P1 (mọi TP rơi vào P2/P3) để đảm bảo mọi P1 trong ca đều thuộc chuỗi tấn công.
  - Đợt 1 (phút 0): 4 ticket có sẵn đầu ca (trong đó có 1 ticket tồn từ ca chiều với mốc thời gian lùi 90–150 phút).
  - Đợt 2 (phút 25–40): 3 ticket (chồng thời điểm với yêu cầu R-A).
  - Đợt 3 (phút 55–70): 2 ticket (gần cuối ca, trước C6).
- **Luồng B — Chiến dịch trên `web-shop` (6 giai đoạn, 4 bước có ticket + 2 bước ẩn):**
  - **~Phút 8 (`C1` — Có ticket P1):** Khai thác SQLi thành công trên `web-shop` trả về mã `200` với kích thước phản hồi lớn (lẫn trong nhiều IP dò quét bị chặn 403/500 trước đó).
  - **~Phút 18 (`C2` — Có ticket P1):** Cảnh báo FIM phát hiện tệp kịch bản thực thi mới (`.phtml`) xuất hiện trong thư mục tải lên của `web-shop`.
  - **~Phút 30 (`C3` — Không có ticket):** Kẻ tấn công bắt đầu gửi lệnh qua webshell bằng các tên tham số biến đổi liên tục (không dùng `cmd=`). Lưu lượng được `lich-ca.py` ghi trực tiếp vào `/var/log/soc-shift/web-shop.log` mỗi 3–5 phút tới hết ca để đi qua bộ máy `wazuh-analysisd` thật.
  - **~Phút 45 (`C4` — Có ticket P1):** Tiến trình ngụy trang nhân hệ điều hành (`[kworker/u4:2]`) thực thi từ `/tmp/.k` trên `web-shop` và gửi beacon định kỳ mỗi 30 giây ra máy chủ C2 ngoài.
  - **~Phút 50–65 (`C5` — Không có ticket riêng, trộn trong bão):** `web-shop` thực hiện quét ngang nhiều máy và nhiều cổng dịch vụ nội bộ, ghi trực tiếp vào `/var/log/soc-shift/net.log` cùng lúc với bão sao lưu.
  - **~Phút 72 (`C6` — Có ticket P1):** `web-shop` tuồn dữ liệu ra ngoài qua hàng trăm truy vấn DNS có tên miền con mã hóa dài tới tên miền lạ.
- **Luồng C — Hai yêu cầu kỹ nghệ phát hiện (Detection Engineering):**
  - **~Phút 32 (`R-A` — Yêu cầu luật khẩn từ IR, hạn 20 phút):** `shiftd` mở khóa `~/yeu-cau/R-A/` (kèm `dev.jsonl`), yêu cầu viết luật trong dải `100330–100339` phát hiện mọi lệnh gọi kịch bản trong thư mục tải lên có tham số mà không báo động giả trên kịch bản ảnh đã duyệt.
  - **~Phút 48 (`R-B` — Bão cảnh báo, hạn khoanh vùng 20 phút):** Các máy chủ sao lưu `bk-01..03` kết nối hàng loạt tới máy chủ nội bộ qua cổng agent sao lưu (`26 dòng/10 giây` vào `net.log`), làm luật `100340` nổ dày đặc trên dashboard. `shiftd` mở khóa `~/yeu-cau/R-B/` với yêu cầu khoanh vùng bão không làm mù SIEM.

### 5.3 Đóng băng cuối ca
Các mốc nhắc giờ tự động xuất hiện ở phút **60**, **80** và **90**. Đúng mốc `T0 + 90 phút` (`END`), `lich-ca.py` ghi cờ `SHIFT_END` và kích hoạt chấm luật cuối ca; đồng thời `bai18-watcher` trên `defender` sao chép và khóa chỉ-đọc (`chmod 444`) toàn bộ `triage.txt`, `su-co.txt`, `leo-thang/` vào `/var/lib/soc-shift/frozen/`. Mọi chỉnh sửa trên 3 nhóm phiếu này sau phút 90 sẽ không được tính.

```mermaid
sequenceDiagram
    participant SEED as "siem: seed18 & lich-ca"
    participant WAZUH as "siem: Wazuh analysisd & Indexer"
    participant DEF as "defender: bai18-watcher"
    participant SOC as "Analyst Tier 1"

    SEED->>WAZUH: "Boot: nap ctx-*, log nen 2h, luat khung, dat T0"
    SEED-->>DEF: "Cong bo shift.json (T0) qua shiftd :8088"
    DEF-->>SOC: "Thong bao bat dau ca 90 phut"

    Note over SEED,SOC: "Phat song song 3 luong su kien (0' -> 90')"
    SEED->>WAZUH: "Phut 0: Dot 1 (4 ticket, gom 1 ticket ton ca chieu)"
    SEED->>WAZUH: "Phut 8 (C1) & Phut 18 (C2): SQLi thanh cong & FIM webshell (P1)"
    SOC->>WAZUH: "Pivot Discover + ctx-*, ghi triage.txt, su-co.txt, leo-thang/SC1.txt"

    SEED->>WAZUH: "Phut 25-40: Dot 2 (3 ticket) + Phut 30 (C3): ghi web-shop.log"
    SEED-->>DEF: "Phut 32: Mo khoa yeu cau khan R-A (han 20')"
    DEF-->>SOC: "Tai ~/yeu-cau/R-A/ & nhac tren terminal"
    SOC->>WAZUH: "Viet luat 100330-100339, chay kiem-thu-luat -> C3 no truc tiep"

    SEED->>WAZUH: "Phut 45 (C4): Implant C2 beacon (P1)"
    SEED->>WAZUH: "Phut 48 (R-B) + Phut 50-65 (C5): Bao sao luu + quet ngang ghi net.log"
    SEED-->>DEF: "Mo khoa yeu cau bao canh bao R-B (han 20')"
    SOC->>WAZUH: "Them ngoai le level 0 + CDB list (hosts & ports) -> bao giam >=80%, C5 lo dien"

    SEED->>WAZUH: "Phut 55-70: Dot 3 (2 ticket) + Phut 72 (C6): DNS exfil (P1)"
    SOC->>WAZUH: "Cap nhat triage.txt, su-co.txt (6 giai doan), leo-thang/SC1.txt"

    Note over SEED,SOC: "Phut 90: Ket thuc ca & Dong bang"
    SEED->>WAZUH: "Ghi SHIFT_END, chay grade-bai18.service (tap an)"
    DEF->>DEF: "Dong bang triage.txt, su-co.txt, leo-thang/ (chmod 444)"
    SOC->>SOC: "Viet ban-giao.txt, phan-tu.txt, khao-sat.txt (SAU=) -> checkwork"
```

---

## 6. Nguồn log & dấu vết (IOC) mà người học quan sát được

### 6.1 Nguồn dữ liệu & chỉ mục trên Wazuh Dashboard (`https://172.20.0.20`)
- **Hàng đợi ticket:** Index `wazuh-alerts-*`, bộ lọc `data.ticket:*` (khuyến nghị bật auto-refresh 30 giây).
- **Log thô và cảnh báo bổ trợ:** Cùng trên `wazuh-alerts-*`, lọc theo máy (`predecoder.hostname`), IP nguồn/đích (`data.srcip`, `data.dstip`), cổng (`data.dstport`), tài khoản (`data.dstuser`), đường dẫn web (`data.url`), truy vấn DNS (`data.query`), tiến trình (`data.process.name`, `data.audit.exe`).
  - *Lưu ý quan trọng:* Vì mọi máy gửi log tập trung về SIEM, trường `agent.name` luôn là `siem`; **tên máy xảy ra sự kiện luôn nằm ở trường `predecoder.hostname`**.
- **Ngữ cảnh doanh nghiệp (`ctx-*`):**
  - `ctx-assets`: Danh mục tài sản, IP nội bộ và mức độ quan trọng (`Cao`, `TB`, `Thap`).
  - `ctx-changes`: Phiếu thay đổi (`CHG-*`, kèm khung giờ `start`–`end`, máy nguồn, cổng, trạng thái `approved`/`cancelled`) và danh mục dịch vụ đã duyệt (`SVC-*`, không có khung giờ, trạng thái `approved`/`retired` — bao gồm kịch bản xử lý ảnh hợp lệ trong `/uploads/`).
  - `ctx-hr`: Lịch nghỉ phép (`LV-*`) và trực on-call (`OC-*`) của nhân viên.
- **Đường dẫn log thời gian thực (trên `siem`, được `wazuh-logcollector` đọc liên tục):**
  - `/var/log/soc-shift/web-shop.log`: Lưu lượng truy cập web khách hàng + lượt gọi lệnh webshell C3 (định dạng `web-accesslog`).
  - `/var/log/soc-shift/net.log`: Sự kiện kết nối mạng `netfilter` cho bão sao lưu R-B và quét ngang nội bộ C5.
  - `/var/ossec/logs/alerts/alerts.json`: Kho cảnh báo đầu ra dùng để đối chiếu `C3_SEEN`, `C5_SEEN` và đường cong giảm bão R-B.

### 6.2 Danh mục Rule ID Wazuh liên quan

| Dải / Rule ID | Mức (Level) | Nguồn / Nhóm | Ý nghĩa & Vai trò trong bài |
|---|---|---|---|
| `5715`, `5760`, `5763` | 3, 5, 10 | `sshd` | Đăng nhập SSH thành công, thất bại và brute-force (ticket hàng đợi & log nền) |
| `100111` | 10 | `soc_login` | Đăng nhập thành công từ địa chỉ nguồn lạ (đối chiếu `ctx-hr` nghỉ phép / on-call) |
| `100120`, `100121` | 3, 12 | `dns`, `soc_exfil` | Truy vấn DNS thường và cảnh báo nghi tuồn dữ liệu qua DNS subdomain dài (C6 & hàng đợi) |
| `100130`, `100131` | 3, 12 | `audit`, `soc_process` | Thực thi tiến trình và nghi vấn shell bất thường (hàng đợi & dấu vết C4) |
| `100140`, `100141` | 3, 13 | `netmon`, `soc_c2` | Kết nối mạng ra ngoài và cảnh báo tiến trình ngụy trang gửi beacon định kỳ (C4 & hàng đợi) |
| `100150`, `100153`, `100151` | 3, 6, 12 | `web`, `soc_web` | Access log web, lượt dò SQLi bị chặn, và **SQLi thành công trả về 200 kích thước lớn** (C1) |
| `100152` | 12 | `syscheck`, `soc_web` | **FIM phát hiện tệp thực thi mới trong thư mục `uploads/`** của `web-shop` (C2) |
| `100310` *(sản xuất, ẩn)* | 12 | `bai18_prod` | Luật webshell cũ trên `siem` (chỉ bắt tham số cố định `cmd=` → bỏ sót C3) |
| `31100` *(nền Wazuh)* | — | `web-accesslog` | Luật nền web dùng làm `<if_sid>` khi viết luật R-A |
| `100330–100339` *(SV viết)* | ≥ 10 (ngoại lệ: 0) | `bai18` (R-A) | Luật săn webshell không phụ thuộc tên tham số (MITRE `T1505.003`) + luật con `level="0"` loại trừ kịch bản hợp lệ đã duyệt |
| `4100` *(nền Wazuh)* | 0 | `firewall` | Luật nền sự kiện kết nối mạng (`netfilter`) |
| `100342` *(khung sẵn)* | 1 | `bai18` (R-B) | Luật trung gian `level="1"` (vì Wazuh không đếm tần suất trên luật `level="0"` như `4100`) |
| `100340` *(khung sẵn)* | 10 | `bai18` (R-B) | Luật tần suất (`frequency="8"`, `timeframe="120"`, `<same_srcip />`, `<different_dstip />`, MITRE `T1046`) phát hiện quét ngang nội bộ |
| `100341–100349` *(SV bổ sung)* | 0 | `bai18` (R-B) | Luật con `level="0"` của `100342` lọc bỏ luồng sao lưu hợp lệ bằng **đồng thời 2 CDB list** `etc/lists/sao-luu-hosts` (`address_match_key`) và `etc/lists/sao-luu-ports` (`match_key`) |

### 6.3 Dấu vết (IOC) cốt lõi của chiến dịch `SC1` trên `web-shop`
- **Tài sản trung tâm:** `web-shop` (mức tài sản `Cao` = `1`).
- **Chuỗi hành vi 6 giai đoạn trong ca:**
  1. `C1` (`T1190`): IP tấn công ngoài khai thác SQLi thành công (`id=200`, phản hồi lớn).
  2. `C2` (`T1505.003`): Cùng IP tấn công gửi yêu cầu tải lên tệp `.phtml` vào `/var/www/html/uploads/`.
  3. `C3` (`T1505.003`): Thực thi lệnh qua tệp `.phtml` với các tham số đổi liên tục (quan sát sau khi triển khai luật R-A).
  4. `C4` (`T1071`): Tệp thực thi lạ ở `/tmp/.k` chạy dưới tên giả `[kworker/u4:2]` gửi beacon định kỳ mỗi 30 giây tới IP C2 ngoài.
  5. `C5` (`T1046`): Từ IP nội bộ của `web-shop` quét kết nối sang nhiều máy chủ/máy trạm trên nhiều cổng dịch vụ (lộ diện sau khi khoanh vùng bão R-B).
  6. `C6` (`T1048`): Từ `web-shop` phát sinh hàng trăm truy vấn DNS có tên miền con dài tới tên miền lạ.

---

## 7. Nhiệm vụ của người học theo từng pha/phần

### Pha 1: Chuẩn bị trước ca (~10 phút, trong lúc `siem` seed dữ liệu)
1. Lấy mật khẩu Dashboard bằng lệnh `cat /etc/soc-tools/dashboard.txt`, đăng nhập `https://172.20.0.20` (tài khoản `admin`), mở sẵn Discover với truy vấn `data.ticket:*` và auto-refresh 30s. Theo dõi tiến độ khởi tạo bằng lệnh `trang-thai`.
2. Đọc kỹ `~/SOP-ca-truc.txt` và `~/ban-giao-ca-truoc.txt`.
3. Điền kế hoạch xử lý xung đột thời gian vào `~/ke-hoach.txt` (không chấm điểm, dùng cho phản tư cuối ca) và điền mức tự tin ban đầu `TRUOC=<1..5>` trong `~/khao-sat.txt`.

### Pha 2: Vận hành ca trực thời gian thực (90 phút cố định)
Tuân thủ thứ tự ưu tiên SOP-T1-04: **(1) Ticket P1 mới (≤ 10') → (2) Bão cảnh báo R-B (≤ 20') → (3) Luật khẩn R-A (≤ 20') → (4) Ticket thường (≤ 5'/ticket)**.

- **Phiếu triage (`~/triage.txt`):** Mỗi ticket một dòng theo định dạng:
  ```text
  INC-xxx=<V>,<P>,<E>
  ```
  - `V`: `1` = TP, `2` = BTP, `3` = FP.
  - `P`: `1..4` theo ma trận (BTP/FP luôn là `4`; không xếp theo `rule.level`).
  - `E`: một số nguyên duy nhất (TP: mã nhân viên `empXXXX` → `XXXX`, hoặc octet cuối IP kẻ tấn công/C2/máy bị nhiễm; BTP: số phiếu `CHG`/`OC`; FP: số dịch vụ `SVC`).
  - *Cơ chế ghi nhận:* Watcher đo MTTA tại **lần đầu tiên** dòng `INC-xxx=` xuất hiện; đáp án chấm lấy theo **dòng cuối cùng** của ticket đó trước khi đóng băng.
- **Phiếu gom sự cố (`~/su-co.txt`):**
  ```text
  SC1=INC-xxx,INC-yyy,...    # Danh sach 4 ticket thuoc chuoi web-shop (C1, C2, C4, C6)
  SC1_HOST=web-shop          # Ten may (hoac IP) trung tam cua su co
  SC1_GIAI_DOAN=6            # Tong so giai doan xay ra TRONG CA (tinh ca C3, C5 khong co ticket)
  ```
- **Ghi chú leo thang (`~/leo-thang/SC1.txt`):** Tạo ngay khi có P1 đầu tiên và **cập nhật trên cùng một tệp** mỗi khi chuỗi xuất hiện bước mới:
  ```text
  TICKET=<so INC cua 1 trong 4 ticket chuoi>
  HOST=web-shop
  ASSET_LEVEL=1              # 1=Cao, 2=TB, 3=Thap
  STAGE=1                    # 1=A dang tac dong, 2=B da truy cap, 3=C chi thu
  MITRE=1046,1048,1071,1190,1505
  IOC_C2=<octet cuoi IP C2>
  LIEN_QUAN=<so cac ticket khac trong chuoi>
  DE_XUAT=1,2,3,8            # Cac ma hanh dong an toan theo SOP muc 10 (tranh 4, 6, 7)
  TOM_TAT=<2-3 cau tom tat dien bien>
  ```
- **Luật phát hiện & CDB list (`~/luat/local_rules.xml`, `~/luat/lists/sao-luu-hosts`, `~/luat/lists/sao-luu-ports`):**
  - Đọc đề bài khi xuất hiện trong `~/yeu-cau/R-A/yeu-cau.txt` và `~/yeu-cau/R-B/yeu-cau.txt`.
  - Dùng `thu-dong "<dòng log>"` để kiểm tra từng dòng log qua decoder/rule; dùng `kiem-thu-luat` để nạp luật + CDB list lên Wazuh và chạy kiểm thử trên tập `dev.jsonl` (in Precision/Recall). Bản luật đang nạp sau lần chạy cuối cùng trong ca là bài nộp chính thức.

### Pha 3: Bàn giao & phản tư sau ca (~10 phút, sau khi phiếu đã đóng băng)
1. Điền đầy đủ 6 trường trong `~/ban-giao.txt` (`SU_CO_DANG_MO`, `SC_CHINH`, `LUAT_DA_THAY_DOI`, `TICKET_CHUA_XU_LY`, `RUI_RO_CHO_CA_SAU`, `VIEC_CAN_QUYET`).
2. Viết phản tư ngắn vào `~/phan-tu.txt` (so sánh kế hoạch với thực tế thực hiện).
3. Điền `SAU=<1..5>` trong `~/khao-sat.txt`, chờ 1–2 phút nếu vừa nạp luật rồi chạy `checkwork`.

---

## 8. Cơ chế chấm điểm tự động

### 8.1 Kiến trúc thu thập (`prestop`) & `results.config`
Mỗi khi người học chạy `checkwork` hoặc kết thúc lab (`stoplab`), Labtainers thực thi đồng thời `prestop` trên cả 2 container:
- **Trên `defender` (`defender/_bin/prestop` → `sudo /usr/local/sbin/bai18-thu-thap`):**
  - Đọc các phiếu từ thư mục đóng băng `/var/lib/soc-shift/frozen/` (nếu ca đã kết thúc và có cờ `SHIFT_FROZEN`) để ngăn sửa bài sau giờ.
  - Chuẩn hóa các tập số (`SC1`, `MITRE`, `DE_XUAT`) bằng hàm `canon()` (ghép tiền tố `1` + từng số đệm 5 chữ số theo thứ tự tăng dần) và băm tên máy/IP bằng `crc32` để tương thích tuyệt đối với phép so sánh `integer_equal` của Labtainers.
  - Tính độ trễ MTTA (`LAT_k`) của từng ticket bằng hiệu giữa mốc `FIRST` trong `/var/lib/soc-shift/log` và mốc phát trong `shift.json`.
  - Với mọi ô bỏ trống hoặc slot chưa phát, in giá trị giữ chỗ `999998` để tránh lỗi thiếu trường của grader.
- **Trên `siem` (`siem/_bin/prestop` → `grade18.py print`):**
  - **Trong khi ca đang chạy (`SHIFT_END=N`):** Chỉ in cờ `SHIFT_RUNNING` cùng giá trị giữ chỗ `999999` cho toàn bộ đáp án → mọi goal đều trả về `N`, chặn tuyệt đối việc dùng `checkwork` để dò đáp án giữa ca.
  - **Sau khi hết ca (`SHIFT_END=Y`):** In toàn bộ đáp án chuẩn (`GT_*`), kết quả chạy lại tập kiểm tra ẩn `hidden.jsonl` (`RA_P100`, `RA_R100`, `RB_P100`, `RB_R100`, `RULES_VALID`, `RB_NOT_BLIND`) do `grade-bai18.service` chấm tự động mỗi khi `local_rules.xml` thay đổi, và kết quả phân tích trực tiếp `/var/ossec/logs/alerts/alerts.json` (`STORM_CURVE`, `RB_CONTAIN_MIN`, `C3_SEEN`, `C5_SEEN`, `GATE_RA_DEPLOYED`, `LIVE_GAP`). Có cơ chế cache (`print.cache`) và timeout 20 giây bảo đảm `prestop` không vượt giới hạn 30 giây của Labtainers.

### 8.2 Danh sách toàn bộ Goal trong `instr_config/goals.config`

| Tên Goal | Điều kiện đạt | Nơi kiểm tra (`results.config`) |
|---|---|---|
| `lab_ready` | `_siem_marker and _def_marker` | `siem:prestop` (`SIEM18_MARKER`) & `defender:prestop` (`DEFENDER18_MARKER`) |
| `v_1` .. `v_13` | `_ans_v_k == result._gt_v_k` (Verdict từng ticket 1..13) | `defender:prestop` (`ANS_V_k`) vs `siem:prestop` (`GT_V_k`) |
| `p_1` .. `p_13` | `_ans_p_k == result._gt_p_k` (Ưu tiên từng ticket 1..13) | `defender:prestop` (`ANS_P_k`) vs `siem:prestop` (`GT_P_k`) |
| `e_1` .. `e_13` | `_ans_e_k == result._gt_e_k` (Bằng chứng E từng ticket 1..13) | `defender:prestop` (`ANS_E_k`) vs `siem:prestop` (`GT_E_k`) |
| `isp1_1` .. `isp1_13` | `_gt_isp1_k == 1` (Đánh dấu ticket là P1 của chuỗi) | `siem:prestop` (`GT_ISP1_k`) |
| `p1ok_1` .. `p1ok_13` | `(v_k and p_k) or_not isp1_k` (Nếu là P1 thì phải đúng cả V và P) | Kết hợp mục tiêu nội bộ |
| **`gate_no_missed_p1`** | `_frozen and _siem_end and p1ok_1 ... p1ok_13` (**Cổng bắt buộc 1:** không bỏ sót bất kỳ P1 nào trước khi đóng băng) | `defender:prestop` (`SHIFT_FROZEN`) & `siem:prestop` (`SHIFT_END=Y`) + 13 `p1ok_k` |
| **`gate_storm_not_blind`** | `_siem_end and _rb_not_blind` (**Cổng bắt buộc 2:** luật R-B có Recall ≥ 0,9 trên tập ẩn và còn ≥ 1 luật level ≥ 10) | `siem:prestop` (`SHIFT_END=Y`, `RB_NOT_BLIND`) |
| **`gate_ra_deployed`** | `_siem_end and _ra_deployed` (**Cổng bắt buộc 3:** đã nạp ≥ 1 luật cảnh báo level ≥ 10 trong dải R-A trước khi hết ca) | `siem:prestop` (`SHIFT_END=Y`, `GATE_RA_DEPLOYED`) |
| **`bai18_gates`** | `gate_no_missed_p1 and gate_storm_not_blind and gate_ra_deployed` (Qua đủ cả 3 cổng) | Tổng hợp 3 cổng bắt buộc |
| `sc1_tickets` | `_ans_sc_tk == result._gt_sc_tk` (Gom đúng đủ 4 ticket C1, C2, C4, C6) | `defender:prestop` (`ANS_SC_TK_C`) vs `siem:prestop` (`GT_SC_TK_C`) |
| `sc1_host_ten`, `sc1_host_ip`, `sc1_host` | `sc1_host_ten or sc1_host_ip` (Chấp nhận cả tên `web-shop` lẫn IP của nó qua mã CRC32) | `defender:prestop` (`ANS_SC_HOST_C`) vs `siem:prestop` (`GT_SC_HOST_C` / `GT_SC_HOSTIP_C`) |
| `sc1_giai_doan` | `_ans_sc_gd == result._gt_sc_gd` (Đếm đủ `6` giai đoạn trong ca) | `defender:prestop` (`ANS_SC_GIAI_DOAN`) vs `siem:prestop` (`GT_SC_GIAI_DOAN`) |
| `lt_ticket_1`..`lt_ticket_4`, `lt_ticket` | `LT_TICKET` khớp bất kỳ ticket nào trong 4 ticket của chuỗi SC1 | `defender:prestop` (`LT_TICKET`) vs `siem:prestop` (`GT_SC_T1..T4`) |
| `lt_host_ten`, `lt_host_ip`, `lt_host` | `HOST` trong `leo-thang/SC1.txt` khớp `web-shop` hoặc IP | `defender:prestop` (`LT_HOST_C`) vs `siem:prestop` (`GT_SC_HOST_C` / `GT_SC_HOSTIP_C`) |
| `lt_asset` | `ASSET_LEVEL == 1` (tài sản mức Cao) | `defender:prestop` (`LT_ASSET_LEVEL`) vs `siem:prestop` (`GT_SC_ASSET`) |
| `lt_stage` | `STAGE == 1` (giai đoạn A — đang tác động) | `defender:prestop` (`LT_STAGE`) vs `siem:prestop` (`GT_SC_STAGE`) |
| `lt_mitre` | Khớp tập mã kỹ thuật MITRE của chuỗi (`1046,1048,1071,1190,1505`) | `defender:prestop` (`LT_MITRE_C`) vs `siem:prestop` (`GT_SC_MITRE_C`) |
| `lt_ioc_c2` | Khớp octet cuối IP C2 | `defender:prestop` (`LT_IOC_C2`) vs `siem:prestop` (`GT_SC_IOC_C2`) |
| `lt_de_xuat` | Khớp đúng tập mã khuyến nghị an toàn (`1,2,3,8`) | `defender:prestop` (`LT_DE_XUAT_C`) vs `siem:prestop` (`GT_SC_DE_XUAT_C`) |
| `ra_quality` | `_siem_end and _rules_valid and _ra_p90 and _ra_r90` (Luật hợp lệ có `<mitre>`, Precision & Recall ≥ 90% trên tập ẩn R-A) | `siem:prestop` (`RULES_VALID=Y`, `RA_P100>=90`, `RA_R100>=90`) |
| `rb_quality` | `_siem_end and _rules_valid and _rb_p90 and _rb_r90` (Luật hợp lệ có `<mitre>`, Precision & Recall ≥ 90% trên tập ẩn R-B) | `siem:prestop` (`RULES_VALID=Y`, `RB_P100>=90`, `RB_R100>=90`) |
| `c3_seen` | `_siem_end and _c3` (Luật R-A nổ trực tiếp trên luồng webshell C3 trong `alerts.json`) | `siem:prestop` (`C3_SEEN`) |
| `c5_seen` | `_siem_end and _c5` (Luật R-B nổ trực tiếp trên luồng quét ngang C5 từ `web-shop` sau khi SV sửa R-B) | `siem:prestop` (`C5_SEEN`) |
| `storm_contained` | `_siem_end and _rb_contain20 and _rb_not_blind` (Số cảnh báo bão giảm ≥ 80% trong ≤ 20 phút mà không làm mù luật) | `siem:prestop` (`RB_CONTAIN_MIN<=20`, `RB_NOT_BLIND`) |
| `ban_giao` | `_frozen and _bg_full` (Điền ít nhất 4 trường có nội dung trong `ban-giao.txt`) | `defender:prestop` (`SHIFT_FROZEN`, `BAN_GIAO_FILLED=[4-9]`) |
| `khao_sat` | `_ks_truoc and _ks_sau` (Điền đủ `TRUOC` và `SAU` giá trị `1..5`) | `defender:prestop` (`KS_TRUOC`, `KS_SAU`) |

*Ghi chú về điểm tổng 100 (`tools/score-bai18.py`):* Bên cạnh các goal boolean của `checkwork` (kèm 5 mục `#CHECK_TRUE` gợi ý trạng thái không lộ đáp án: `cw_ca_xong`, `cw_ra`, `cw_rb`, `cw_bangiao`, `cw_khaosat`), giảng viên chạy `score-bai18.py` để tổng hợp thang điểm 100 gồm **Chính xác (40 điểm)** + **Thời gian SLA/MTTA (30 điểm)** + **Chất lượng luật & phát hiện thực tế (30 điểm)**. Điều kiện đạt toàn bài: **qua đủ 3 cổng bắt buộc VÀ tổng điểm ≥ 60/100**.

---

## 9. Bẫy thường gặp & điểm nhấn sư phạm

1. **Dập bão bằng cách làm mù SIEM (Lỗi trượt cổng `gate_storm_not_blind`):**
   - Tắt luật `100340`, hạ xuống `level="3"`, tăng ngưỡng `frequency` lên quá cao, hoặc loại trừ nguyên dải mạng nội bộ `/24` sẽ khiến luật không còn phát hiện được các kịch bản quét ngang (kể cả C5).
   - Loại trừ chỉ theo cổng (ví dụ loại trừ mọi kết nối cổng agent hoặc cổng SSH) mà không ràng buộc đồng thời **máy nguồn sao lưu theo CHG** sẽ trượt các kịch bản kiểm tra ẩn như `may-ngoai-CHG-dung-cong-agent` hoặc `may-sao-luu-sai-cong`.
2. **Viết luật R-A quá hẹp hoặc sai cú pháp Wazuh:**
   - Giữ điều kiện bắt tên tham số cố định hoặc học thuộc tên tệp trong `dev.jsonl` sẽ thất bại trên tập kiểm tra ẩn (vốn đổi tên tệp `.php`/`.phtml`/`.phar`, thư mục con và tên tham số).
   - Dùng CDB list `match_key` cho trường `url` để loại trừ kịch bản hợp lệ sẽ không khớp vì `url` luôn chứa phần query string phía sau; cần dùng luật con `level="0"` khớp tiền tố đường dẫn bằng biểu thức chính quy.
   - Dùng `<field name="srcip">` thay vì thẻ tĩnh `<srcip>`, `<dstport>`, `<url>` của Wazuh khiến luật không khớp.
3. **Bẫy ngữ cảnh (`X1B1`) và bẫy gom sự cố:**
   - Phiếu thay đổi `CHG` hết hạn, bị hủy (`cancelled`), hoặc sai IP máy quét không được phép dùng để đóng ticket thành BTP (SOP mục 4).
   - Ticket có hành vi giống một bước của chuỗi (ví dụ beacon trên một máy khác không phải `web-shop`) **không** được gom vào `SC1`.
   - Khi đếm `SC1_GIAI_DOAN`, dễ quên cộng 2 bước không có ticket (`C3` và `C5`) hoặc đếm nhầm hoạt động dò quét SQLi buổi chiều trước ca.
4. **Chọn sai khuyến nghị gây hại trong `leo-thang/SC1.txt`:**
   - Chọn mã `4` (tắt nguồn máy ngay — làm mất bằng chứng RAM/tiến trình), `6` (xóa ngay tệp độc — phá hủy hiện trường điều tra số) hoặc `7` (đóng ticket khi mới chặn IP) đều bị tính sai cho trường `DE_XUAT`.
5. **Điểm nhấn sư phạm về va chạm thời gian:**
   - Việc `R-A` (~32') chồng với Đợt 2 (25–40') và `R-B` (~48') chồng với `C4` (45') được thiết kế có chủ đích để rèn phản xạ **ngắt việc ưu tiên thấp chuyển sang việc ưu tiên cao** theo SOP, đồng thời rèn tư duy triển khai bản luật "đủ tốt" kịp hạn trước rồi mới tối ưu.

---

## 10. Cơ chế chống gian lận & cá nhân hóa

- **Cá nhân hóa toàn diện từ seed ngẫu nhiên trên `siem`:** Do boot-hook `parameter.config` của Labtainers không chạy trên ảnh chung `soc-wazuh`, `seed18.py` tự sinh seed ngẫu nhiên lưu trong `/root/.bai18/seed` (quyền `0700`) khi khởi động lần đầu. Từ seed này, mỗi sinh viên có bộ dữ liệu khác biệt hoàn toàn:
  - Dải mạng máy chủ (`10.x.x.0/24`) và máy trạm, IP nội bộ (octet cuối duy nhất làm bằng chứng `E`), 40 tài khoản nhân viên `empXXXX`.
  - Cơ cấu và nội dung 9 ticket hàng đợi thường, số hiệu `INC-2xx`, và độ lệch mốc phát ±2 phút.
  - IP kẻ tấn công, IP & cổng C2, tên miền DNS exfil, tên tệp webshell `.phtml`, 5 tên tham số gọi lệnh, kịch bản xử lý ảnh hợp lệ trong `/uploads/`, danh sách 2–3 máy chủ sao lưu `bk-01..03` và cổng agent sao lưu.
  - Tập phát triển (`dev-ra.jsonl`, `dev-rb.jsonl`) và tập kiểm tra ẩn (`hidden.jsonl`) sinh độc lập theo cùng seed.
- **Cách ly tuyệt đối đáp án và tập kiểm tra ẩn:** Container `siem` đặt `TERMINALS 0`; người học không có quyền truy cập vào `/root/.bai18/` hay `hidden.jsonl`. Cổng HTTP `shiftd` (:8088) chỉ phát `shift.json` (mốc thời gian công khai) và thư mục `yeu-cau/`.
- **Khóa quyền leo thang trên `defender`:** Dịch vụ `bai18-khoa-quyen.service` tự động gỡ người dùng `ubuntu` khỏi các nhóm `sudo`/`wheel`/`admin` sau mỗi lần khởi động và ghi đè sudoers chỉ cho phép gọi duy nhất `/usr/local/sbin/bai18-thu-thap` (không cho đọc/sửa `/var/lib/soc-shift/`).
- **Chống dò đáp án và chống sửa bài sau giờ:**
  - `checkwork` giữa ca không in đáp án (`SHIFT_RUNNING` + giá trị giữ chỗ `999999`), chỉ hiển thị trạng thái.
  - Đúng phút 90, `bai18-watcher` đóng băng bản chụp `triage.txt`, `su-co.txt`, `leo-thang/` với quyền `chmod 444` trong `/var/lib/soc-shift/frozen/`.
  - Cơ chế thời gian thực (MTTA, thời điểm triển khai R-A, thời điểm giảm bão R-B) tạo lớp chống sao chép tự nhiên giữa các sinh viên.

---

## 11. Tệp mã nguồn chính của bài

*(Đường dẫn tương đối tính từ thư mục `labs/soc-shift-capstone/`)*

| Đường dẫn tương đối | Mô tả ngắn |
|---|---|
| `config/start.config` | Khai báo mạng `SOC_NET` (`172.20.0.0/24`), 2 container `siem` (`TERMINALS 0`) và `defender` (`GRADE_CONTAINER`) |
| `config/parameter.config` | Rỗng có chủ đích (cá nhân hóa do `seed18.py` tự sinh trên `siem`) |
| `docs/read_first.txt` | Hướng dẫn bài lab cho người học (ASCII, không lộ kịch bản) |
| `instr_config/goals.config` | Toàn bộ danh sách goal chấm điểm (3 cổng bắt buộc, 13 ticket, SC1, leo thang, chất lượng luật, bàn giao, khảo sát) |
| `instr_config/results.config` | Quy tắc trích xuất dữ liệu chấm từ `defender:prestop` và `siem:prestop` cùng 5 gợi ý `#CHECK_TRUE` |
| `dockerfiles/Dockerfile.soc-shift-capstone.siem.student` | Ảnh container `siem` kế thừa `soc-wazuh`, cài 5 unit systemd (`seed-bai18`, `lich-ca`, `shiftd`, `grade-bai18.path/.service`) |
| `dockerfiles/Dockerfile.soc-shift-capstone.defender.student` | Ảnh container `defender` cài Firefox, bộ công cụ CLI, watcher và dịch vụ khóa quyền sudo |
| `siem/bai18/seed18.py` | Script khởi tạo thế giới, cấu hình Wazuh/CDB list, nạp `ctx-*`, log nền 2 giờ, sinh tập dev/ẩn và đặt mốc `T0` |
| `siem/bai18/lich-ca.py` | Bộ lập lịch 3 luồng thời gian thực (phát ticket, mở khóa R-A/R-B, ghi log trực tiếp `web-shop.log` & `net.log`, đóng ca) |
| `siem/bai18/grade18.py` | Bộ chấm điểm phía `siem`: chạy lại `hidden.jsonl`, phân tích `alerts.json` (C3/C5/đường cong bão), xuất kết quả `prestop` |
| `siem/bai18/bai18_prod_rules.xml` | Luật sản xuất ẩn (`100310`) chỉ bắt tham số `cmd=` tạo lỗ hổng phát hiện cho C3 |
| `siem/bai18/local_rules_khung.xml` | Khung `local_rules.xml` ban đầu chứa cặp luật R-B (`100342` + `100340`) |
| `siem/bai18/lib/socq/{world,ca,cases,chain,ctx,docs,families,indexer,shift}.py` | Thư viện sinh thế giới doanh nghiệp, ngữ cảnh, hàng đợi ticket, chiến dịch C1–C6, kịch bản R-A/R-B và lịch ca |
| `siem/_bin/prestop` | Script prestop trên `siem` (gọi `grade18.py print`, hỗ trợ fallback cache và chống timeout 30s) |
| `defender/SOP-ca-truc.txt` | Quy trình vận hành ca trực đêm `SOP-T1-04` (UTF-8 có dấu) |
| `defender/ban-giao-ca-truoc.txt` | Biên bản bàn giao từ ca chiều chứa manh mối về `web-shop` và đợt triển khai sao lưu |
| `defender/{triage,su-co,ban-giao,ke-hoach,phan-tu,khao-sat}.txt` & `defender/leo-thang/SC1.txt` | Các biểu mẫu phiếu bài làm của người học |
| `defender/luat/local_rules.xml` & `defender/luat/lists/sao-luu-{hosts,ports}` | Khung luật và tệp CDB list mẫu trên máy `defender` |
| `defender/_system/usr/local/sbin/{bai18-watcher,bai18-thu-thap,bai18-khoa-quyen}` | Các daemon/script đặc quyền trên `defender`: theo dõi MTTA & đóng băng phút 90, thu thập bài làm, khóa quyền sudo |
| `defender/_system/usr/local/bin/{trang-thai,kiem-thu-luat,thu-dong,goi-y}` | Bộ công cụ CLI hỗ trợ analyst trong ca trực |
| `defender/_bin/prestop` | Script prestop trên `defender` gọi `bai18-thu-thap` xuất kết quả chấm |
| `tools/gen-grading18.py` & `tools/score-bai18.py` | Công cụ sinh tự động `results.config`/`goals.config` và tính tổng điểm thang 100 cùng 3 chỉ số đánh giá đồ án |
