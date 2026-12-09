# Đồ án: Môi trường huấn luyện SOC & Kỹ nghệ phát hiện trên Labtainers + Wazuh

Nâng cấp nền tảng **Labtainers** thành mô hình **Defender vs. Automated Attacker + SIEM (Wazuh)** — một Security Operations Center (SOC) thu nhỏ khép kín để huấn luyện thực hành phân tích log, điều tra sự cố (IR) và kỹ nghệ phát hiện (Detection Engineering) kèm chấm điểm tự động.

> Tài liệu lộ trình đào tạo chi tiết: [docs/lo-trinh-detection-wazuh.md](docs/lo-trinh-detection-wazuh.md) · Hướng dẫn đồng bộ sang VM Linux: [docs/huong-dan-dong-bo.md](docs/huong-dan-dong-bo.md).

---

## Kiến trúc hệ thống

Hệ thống vận hành trên mạng ảo nội bộ (`172.20.0.0/24`) với hai mô hình triển khai linh hoạt:
- **Mô hình 2 container** (Chặng 0 & các bài nạp seed): `siem` (ẩn, nạp sẵn bộ dữ liệu seed) + `defender`.
- **Mô hình 4 container** (Chặng 1–4 & Hybrid):

| Container  | Vai trò | Ghi chú |
|------------|---------|---------|
| `attacker` | Tấn công tự động *(ẩn, `TERMINALS 0`)* | Chạy ngầm kịch bản sinh traffic/khai thác độc hại |
| `target`   | Máy nạn nhân | Chạy dịch vụ có lỗ hổng + `wazuh-agent` đẩy log về SIEM |
| `siem`     | Máy chủ SIEM (Wazuh All-in-One) | Indexer + Manager + Dashboard, dùng chung ảnh nền `soc-wazuh` |
| `defender` | Trạm analyst của sinh viên | Firefox GUI truy cập Wazuh Dashboard + SSH xử lý trên `target` |

---

## Điểm nổi bật kỹ thuật

- **Tự động hóa 100% & chạy offline:** Môi trường dựng sẵn qua Labtainers, kịch bản tấn công và dữ liệu seed tự động kích hoạt khi khởi động lab.
- **Tối ưu dung lượng đĩa (~85%):** Toàn bộ container `siem` dùng chung ảnh nền `localhost:5000/soc-wazuh:latest` thông qua [labs/make-soc-wazuh.sh](labs/make-soc-wazuh.sh) và [labs/apply-shared-siem-all.sh](labs/apply-shared-siem-all.sh) (xem [docs/huong-dan-toi-uu-dung-luong.md](docs/huong-dan-toi-uu-dung-luong.md)).
- **Cá nhân hóa chống chép bài:** Tham số/IOC/đáp án được sinh ngẫu nhiên theo từng phiên hoặc từng sinh viên (`parameter.config` / self-random seed).
- **Chấm điểm tự động đa lớp:** Kết hợp chấm trạng thái thực thi (`iptables`, phân quyền, vá dịch vụ), chấm phiếu điều tra (`~/dieu-tra.txt` / `~/findings.txt`) và chấm luật phát hiện (`wazuh-logtest` / precision & recall trên tập kiểm thử ẩn).

---

## Danh mục 15 bài lab trong kho mã nguồn

### Chặng 0 — Nền tảng ("Đôi mắt" trên SIEM)
| # | Tên lab | Chủ đề & kỹ năng chính |
|:-:|---------|------------------------|
| 1 | `soc-onboarding` | Làm quen Wazuh Dashboard, truy vấn, lọc field và thống kê sự kiện |
| 2 | `soc-log-to-alert` | Giải phẫu pipeline `log → pre-decoder → decoder → rule → alert` |
| 3 | `soc-baseline` | Phân tích baseline 7 ngày, phát hiện bất thường hành vi (outlier) & dựng biểu đồ |

### Chặng 1 — Điều tra & Ứng phó từng kỹ thuật
| # | Tên lab | Chủ đề & kỹ năng chính |
|:-:|---------|------------------------|
| 4 | `soc-ssh-defense` | Brute-force SSH + duy trì (SSH key backdoor, cron) → điều tra, chặn IP, gỡ persistence |
| 5 | `soc-sqli-waf` | SQL Injection tự động → phân tích web log, viết luật WAF (ModSecurity) |
| 6 | `soc-webshell` | Upload Web shell → RCE → điều tra FIM/chuỗi khai thác & khắc phục |
| 7 | `soc-secrets-leak` | Lộ `.git`/secrets → dựng lại chuỗi chiếm quyền & xoay vòng credential |
| 8 | `soc-ddos` | SYN flood / DDoS → nhận diện bất thường lưu lượng, rate limiting (`iptables`/`sysctl`) |

### Chặng 2 — Săn tìm & Kỹ nghệ phát hiện (Threat Hunting & Detection)
| # | Tên lab | Chủ đề & kỹ năng chính |
|:-:|---------|------------------------|
| 9 | `soc-threathunt` | Reverse shell & implant ngụy trang → săn trong nhiễu, viết custom rule Wazuh, ứng phó phẫu thuật |
| 10 | `soc-dns-exfil` | DNS Tunneling / Data Exfiltration → phát hiện truy vấn DNS bất thường, chặn DNS C2, diệt mã độc |
| 11 | `soc-decoder` | Viết custom `<decoder>` (regex) cho log ứng dụng lạ và xây dựng cây rule phát hiện |

### Chặng 3 — Vận hành SOC (Triage)
| # | Tên lab | Chủ đề & kỹ năng chính |
|:-:|---------|------------------------|
| 12 | `soc-alert-triage` | Triage hàng đợi cảnh báo lẫn false positive theo SOP, phân loại & ra quyết định |

### Chặng 4 — Tổng hợp & Thực chiến
| # | Tên lab | Chủ đề & kỹ năng chính |
|:-:|---------|------------------------|
| 13 | `soc-privesc` | Điều tra sự cố đa giai đoạn (leo thang đặc quyền + duy trì nhiều lớp) + viết luật & báo cáo IR ([chi tiết](docs/bai17-trien-khai.md)) |
| 14 | `soc-shift-capstone` | **Capstone — Ca trực mô phỏng:** triage, gom sự cố và viết luật khẩn dưới áp lực thời gian ([chi tiết](docs/bai18-trien-khai.md)) |
| 15 | `soc-patch-pwn` | **Hybrid "Patch & Pwn":** Blue vá lỗ hổng hệ A + Red khai thác hệ B lấy cờ (UNION SQLi + Stored XSS) |

---

## Cấu trúc thư mục

```text
DOAN/
├── README.md                          # Tổng quan dự án
├── docs/                              # Tài liệu thiết kế, lộ trình và hướng dẫn triển khai
│   ├── lo-trinh-detection-wazuh.md    # Tài liệu lộ trình đào tạo chủ
│   ├── giai-thich-kien-truc-lab.md    # Kiến trúc & vòng đời bài lab Labtainers
│   ├── huong-dan-toi-uu-dung-luong.md # Quy trình dựng & áp ảnh nền chung soc-wazuh
│   ├── huong-dan-dong-bo.md           # Đồng bộ mã nguồn sang VM Linux
│   └── ...
├── labs/                              # Mã nguồn 15 bài lab, công cụ dùng chung và script quản trị
│   ├── _shared/                       # Công cụ dùng chung (soc-tools, socq, make-install.py)
│   ├── soc-onboarding/                # Chặng 0 (Bài 1–3)
│   ├── soc-log-to-alert/
│   ├── soc-baseline/
│   ├── soc-ssh-defense/               # Chặng 1 (Bài 4–9)
│   ├── soc-sqli-waf/
│   ├── soc-webshell/
│   ├── soc-secrets-leak/
│   ├── soc-ddos/
│   ├── soc-threathunt/                # Chặng 2 (Bài 10–13)
│   ├── soc-dns-exfil/
│   ├── soc-decoder/
│   ├── soc-alert-triage/              # Chặng 3 (Bài 14)
│   ├── soc-privesc/                   # Chặng 4 & Hybrid
│   ├── soc-shift-capstone/
│   ├── soc-patch-pwn/
│   ├── install-*.sh                   # Script tự động cài từng lab lên VM Labtainers
│   ├── make-soc-wazuh.sh              # Dựng & push ảnh nền chung localhost:5000/soc-wazuh
│   ├── apply-shared-siem.sh           # Chuyển 1 lab sang dùng ảnh chung soc-wazuh
│   ├── apply-shared-siem-all.sh       # Chuyển tất cả lab có SIEM sang ảnh chung
│   └── optimize-disk.sh               # Dọn dung lượng Docker trên VM
└── templates/                         # Mẫu cấu hình Labtainers tham khảo
```

---

## Hướng dẫn nhanh trên VM Linux (Labtainers)

1. **Chuẩn bị ảnh nền Wazuh dùng chung** *(làm 1 lần trên mỗi VM, xem chi tiết tại [docs/huong-dan-toi-uu-dung-luong.md](docs/huong-dan-toi-uu-dung-luong.md))*:
   ```bash
   cd labs
   bash make-soc-wazuh.sh '<mat_khau_admin_wazuh>'
   ```
2. **Cài đặt và chạy một bài lab bất kỳ** *(ví dụ `soc-baseline` hoặc `soc-ssh-defense`)*:
   ```bash
   bash labs/install-soc-baseline.sh
   cd "$LABTAINER_DIR/scripts/labtainer-student"
   rebuild soc-baseline
   ```
3. **Kiểm tra điểm & nộp bài:**
   ```bash
   checkwork
   stoplab
   ```

---

## Nguyên tắc an toàn

- Đây là **môi trường lab kín, tự động, phục vụ huấn luyện phòng thủ (Blue Team)**. Toàn bộ script mô phỏng tấn công chỉ chạy bên trong mạng ảo nội bộ của Labtainers, không hướng ra ngoài Internet.
- Không sử dụng hoặc đưa payload/công cụ mô phỏng ra ngoài phạm vi thực hành.
