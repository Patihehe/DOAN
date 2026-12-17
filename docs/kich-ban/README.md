# Mục lục Kịch bản Chi tiết 16 Bài Lab SOC (Labtainers + Wazuh)

Thư mục này chứa tài liệu đặc tả kịch bản chi tiết cho từng bài lab trong hệ thống huấn luyện SOC của **Công ty X** (triển khai trên mạng ảo nội bộ `172.20.0.0/24` của Labtainers kết hợp Wazuh SIEM).

---

## 1. Lộ trình đào tạo SOC chính (13 bài)

| # | Mã lab | Chặng | Tài liệu chi tiết |
|:-:|:---|:---|:---|
| 1 | `soc-onboarding` | Chặng 0 — Nhập môn SIEM | [01-soc-onboarding.md](01-soc-onboarding.md) |
| 2 | `soc-log-to-alert` | Chặng 0 — Nhập môn SIEM | [02-soc-log-to-alert.md](02-soc-log-to-alert.md) |
| 3 | `soc-baseline` | Chặng 0 — Nhập môn SIEM | [03-soc-baseline.md](03-soc-baseline.md) |
| 4 | `soc-ssh-defense` | Chặng 1 — Tấn công cơ bản & Ứng phó | [04-soc-ssh-defense.md](04-soc-ssh-defense.md) |
| 5 | `soc-sqli-waf` | Chặng 1 — Tấn công cơ bản & Ứng phó | [05-soc-sqli-waf.md](05-soc-sqli-waf.md) |
| 6 | `soc-webshell` | Chặng 1 — Hybrid (Phòng thủ & Kiểm chứng) | [06-soc-webshell.md](06-soc-webshell.md) |
| 7 | `soc-threathunt` | Chặng 2 — Săn tìm & Kỹ nghệ phát hiện | [07-soc-threathunt.md](07-soc-threathunt.md) |
| 8 | `soc-dns-exfil` | Chặng 2 — Săn tìm & Kỹ nghệ phát hiện | [08-soc-dns-exfil.md](08-soc-dns-exfil.md) |
| 9 | `soc-decoder` | Chặng 2 — Săn tìm & Kỹ nghệ phát hiện | [09-soc-decoder.md](09-soc-decoder.md) |
| 10 | `soc-alert-triage` | Chặng 3 — Vận hành & Tinh chỉnh SOC | [10-soc-alert-triage.md](10-soc-alert-triage.md) |
| 11 | `soc-detection-tuning` | Chặng 3 — Vận hành & Tinh chỉnh SOC | [11-soc-detection-tuning.md](11-soc-detection-tuning.md) |
| 12 | `soc-privesc` | Chặng 4 — Ứng phó sự cố (Flagship IR) | [12-soc-privesc.md](12-soc-privesc.md) |
| 13 | `soc-shift-capstone` | Chặng 4 — Ca trực SOC mô phỏng (Capstone) | [13-soc-shift-capstone.md](13-soc-shift-capstone.md) |

---

## 2. Các bài lab mở rộng (3 bài)

| # | Mã lab | Chủ đề | Tài liệu chi tiết |
|:-:|:---|:---|:---|
| MR-1 | `soc-ddos` | Phòng thủ TCP SYN Flood & Rate Limiting | [MR1-soc-ddos.md](MR1-soc-ddos.md) |
| MR-2 | `soc-secrets-leak` | Điều tra rò rỉ `.git`/backup & xoay khóa bí mật | [MR2-soc-secrets-leak.md](MR2-soc-secrets-leak.md) |
| MR-3 | `soc-patch-pwn` | Hybrid bảo mật ứng dụng web NoteBox | [MR3-soc-patch-pwn.md](MR3-soc-patch-pwn.md) |

---

## 3. Cấu trúc chuẩn của mỗi tài liệu

Mỗi file kịch bản được biên soạn dựa trên mã nguồn thực tế của bài lab và thống nhất theo 11 phần:
1. **Thông tin chung** (chặng, thời lượng, độ khó, số container, kỹ năng, MITRE ATT&CK)
2. **Mục tiêu học tập**
3. **Bối cảnh & câu chuyện tại Công ty X**
4. **Kiến trúc hệ thống** (bảng container + sơ đồ Mermaid `flowchart LR`)
5. **Cơ chế tự động & luồng sự kiện** (seed / luồng kiểm thử / nhiễu nền / cá nhân hóa + sơ đồ `sequenceDiagram`)
6. **Nguồn log & dấu vết (IOC)**
7. **Nhiệm vụ của người học theo từng pha**
8. **Cơ chế chấm điểm tự động** (ánh xạ đầy đủ `goals.config` và `results.config`)
9. **Bẫy thường gặp & điểm nhấn sư phạm**
10. **Cơ chế chống gian lận & cá nhân hóa**
11. **Tệp mã nguồn chính của bài**
