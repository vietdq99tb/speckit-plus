# SpecKit Plus

> 🌐 **Ngôn ngữ / Language:** [English](./README.md) | **Tiếng Việt**

**Bộ công cụ Phát triển Hướng Đặc tả (Spec-Driven Development — SDD) kết hợp Đa Agent (Multi-Agent Teamwork)** phát triển mở rộng từ [github/spec-kit](https://github.com/github/spec-kit), tối ưu cho **Google Antigravity (AGY)** và các AI coding agent hỗ trợ chuẩn `SKILL.md`.

---

## Tại sao cần SpecKit Plus?

**SpecKit Plus** giữ nguyên **100% (không thay đổi bất kỳ byte nào)** toàn bộ 9 skill chính thức của GitHub Spec Kit, đồng thời giải quyết triệt để **2 điểm nghẽn lớn nhất** khi làm dự án thực tế:

1. **Ở đầu phễu — Thiếu bước Thảo luận & Phản biện trước khi viết Spec (`/speckit-discuss` & `/speckit-council`):**
   - Spec Kit gốc buộc tạo ngay `spec.md` khi ý tưởng còn sơ khai, dễ dẫn đến tình trạng *"Đầu vào mơ hồ → Tài liệu hoành tráng nhưng lệch hướng"*.
   - **SpecKit Plus** bổ sung chế độ **đối thoại Socratic 1-1 với người dùng** và **Hội đồng AI đa góc nhìn tự tranh biện với nhau** (Khảo sát codebase thực tế + Kiến trúc sư đề xuất + Chuyên gia phản biện Red-Team) trước khi chốt thành đặc tả.
2. **Ở cuối phễu — Nghẽn cổ chai 1-Agent khi thực thi code (`/speckit-team-implement`):**
   - Dù `tasks.md` của Spec Kit đã phân chia sẵn nhãn song song `[P]`, lát cắt độc lập `[US1]`, `[US2]` và đường dẫn file rõ ràng, lệnh `/speckit-implement` gốc vẫn bắt **1 agent duy nhất** chạy tuần tự từ đầu đến cuối (chậm, tốn ngữ cảnh, tự code tự chấm dễ lọt lỗi).
   - **SpecKit Plus** nâng cấp lên mô hình **Teamwork Đa Agent**: **Orchestrator** chia đợt (Wave) chống đụng độ file, điều phối nhiều **Worker** code song song, khóa ghi tập trung `tasks.md` chống xung đột, và có **Reviewer/Challenger độc lập** chạy test + kiểm tra chéo trước khi nghiệm thu từng đợt.
3. **Cầu nối Tự động Xuyên Phiên Chat (`rules/AGENTS.md`):**
   - Tự động nối biên bản thảo luận `.specify/discussions/latest.md` vào `/speckit-specify` (Mục 1–5: Nghiệp vụ) và `/speckit-plan` (Mục 6 + Tóm tắt Hội đồng: Kiến trúc kỹ thuật) **kể cả khi bạn tắt chat mở sang cửa sổ trò chuyện mới**, đồng thời gợi ý song song cả 2 chế độ thực thi sau khi sinh task.

---

## Sơ đồ Luồng Làm Việc Liền Mạch

```mermaid
flowchart TD
    Idea["Ý tưởng thô / Bài toán kiến trúc"] --> Discuss["/speckit-discuss<br/>(AI ↔ Người dùng hỏi đáp Socratic)"]
    Idea --> Council["/speckit-council<br/>(Hội đồng AI: Explorer + Architect + Challenger)"]
    Discuss --> Brief[".specify/discussions/latest.md<br/>(Mục 1–5: Nghiệp vụ | Mục 6: Kỹ thuật)"]
    Council --> Brief
    Brief -->|"Cầu nối tự động (Mục 1–5)"| Specify["/speckit-specify (spec.md)"]
    Specify --> Clarify["/speckit-clarify"]
    Clarify --> Plan["/speckit-plan (plan.md)"]
    Brief -->|"Cầu nối tự động (Mục 6 + Council)"| Plan
    Plan --> Checklist["/speckit-checklist"]
    Plan --> Tasks["/speckit-tasks (tasks.md)"]
    Tasks --> Analyze["/speckit-analyze"]
    Analyze --> Impl["/speckit-implement<br/>(1 Agent — Sửa nhỏ / Ít task)"]
    Analyze --> TeamImpl["/speckit-team-implement<br/>(Đa Agent song song + Reviewer độc lập)"]
    Impl --> Converge["/speckit-converge"]
    TeamImpl --> Converge
    Converge -->|"Nếu còn task phát sinh"| TeamImpl
```

---

## Danh sách trọn bộ 12 Skills & Cầu nối

### 1. Bộ mở rộng SpecKit Plus (`v1.1.0`)

| Lệnh / Thành phần | Vai trò & Cơ chế hoạt động |
| :--- | :--- |
| **`/speckit-discuss`** | **AI Agent ↔ Người dùng:** Quét nhanh codebase + `constitution.md` ở chế độ chỉ đọc, hỏi đáp phản biện từng vòng (kèm bảng so sánh phương án & đánh đổi). Khi chốt sẽ xuất `.specify/discussions/latest.md`. |
| **`/speckit-council`** | **Hội đồng AI tự thảo luận (Teamwork):** Triệu tập song song `council-explorer` (đào sâu repo), `council-architect` (đề xuất 2–3 hướng thiết kế), `council-challenger` (phản biện Red-Team soi lỗi bảo mật, hiệu năng, edge cases) và cho tranh biện chéo trước khi trình phương án tối ưu cho bạn duyệt. Hỗ trợ thêm cờ `--swarm` nếu muốn chạy trên bảng Swarm Board. |
| **`/speckit-team-implement`** | **Thực thi Đa Agent (Nâng cấp từ `speckit-implement`):** Bảo toàn 100% cổng kiểm tra `checklists/`, `.gitignore`, `constitution.md` và `.specify/extensions.yml` hooks; thực thi `tasks.md` theo từng Wave song song với `speckit-worker` + kiểm định độc lập qua `speckit-reviewer` (có kiểm tra chống tự sửa code và tối đa 3 vòng tự sửa lỗi). |
| **`rules/AGENTS.md`** | **Cầu nối tự động (`speckit-bridge`):** Tự động nạp đúng phần ngữ cảnh từ `latest.md` vào `/speckit-specify` và `/speckit-plan` xuyên các phiên chat; tự động gợi ý song song `/speckit-implement` và `/speckit-team-implement`. |

### 2. Bộ 9 Skills cốt lõi từ GitHub Spec Kit (Giữ nguyên 100% chuẩn gốc)

| Lệnh | Vai trò |
| :--- | :--- |
| **`/speckit-constitution`** | Thiết lập hoặc cập nhật "hiến pháp" dự án: nguyên tắc kiến trúc, quy chuẩn code & kiểm thử (`.specify/memory/constitution.md`). |
| **`/speckit-specify`** | Chuyển mô tả tính năng thành đặc tả nghiệp vụ phi công nghệ (`spec.md`: user stories, yêu cầu chức năng, tiêu chí đo lường). |
| **`/speckit-clarify`** | Quét các điểm mơ hồ trong `spec.md` và hỏi tối đa 5 câu hỏi trọng tâm để làm rõ. |
| **`/speckit-checklist`** | Tạo bộ câu hỏi kiểm định chất lượng đặc tả theo chuyên đề (UX, API, bảo mật...). |
| **`/speckit-plan`** | Lập kế hoạch kiến trúc kỹ thuật chi tiết (`plan.md`, `research.md`, `data-model.md`, `contracts/`). |
| **`/speckit-tasks`** | Bóc tách thiết kế thành danh sách công việc có thứ tự phụ thuộc, nhãn `[P]` và `[US#]` (`tasks.md`). |
| **`/speckit-analyze`** | Kiểm tra chéo tính nhất quán, trùng lặp và độ phủ giữa `spec.md`, `plan.md` và `tasks.md` trước khi viết code. |
| **`/speckit-implement`** | Thực thi tuần tự các task trong `tasks.md` bằng 1 Agent đơn lẻ. |
| **`/speckit-converge`** | Đối chiếu codebase thực tế với `spec.md` + `plan.md` + `tasks.md`, tự động nối thêm các task còn sót vào cuối `tasks.md` để khép kín 100% yêu cầu. |

---

## Yêu cầu Tiên quyết

Cài đặt công cụ dòng lệnh chính thức [Specify CLI](https://github.com/github/spec-kit) thông qua `uv`:

```bash
uv tool install specify-cli --from git+https://github.com/github/spec-kit.git
```

---

## Hướng dẫn Cài đặt

### Cách 1: Cài đặt trên Windows (PowerShell — Khuyên dùng cho Antigravity)

```powershell
git clone https://github.com/vietdq99tb/speckit-plus.git
cd speckit-plus

# Cài đặt trọn bộ 12 skills + plugin cầu nối tự động speckit-bridge:
.\install.ps1

# Hoặc CHỈ cài đặt 3 skill Plus + cầu nối (giữ nguyên các skill speckit-* gốc đã có trên máy):
.\install.ps1 -AddonOnly
```

### Cách 2: Cài đặt trên macOS / Linux (Bash)

```bash
git clone https://github.com/vietdq99tb/speckit-plus.git
cd speckit-plus

# Cài đặt trọn bộ 12 skills + plugin cầu nối tự động speckit-bridge:
./install.sh

# Hoặc CHỈ cài đặt 3 skill Plus + cầu nối:
./install.sh --addon-only
```

> **Lưu ý kích hoạt lần đầu:** Sau khi chạy script cài đặt, mở mục **Customizations -> Plugins** trên Antigravity để đảm bảo plugin `speckit-bridge` đang bật (**Enabled**), sau đó mở một cuộc trò chuyện mới để toàn bộ 12 skills và cầu nối tự động có hiệu lực.

### Cách 3: Cài đặt như một gói Plugin duy nhất trên Antigravity

Sao chép hoặc `git clone` thẳng kho lưu trữ này vào `~/.gemini/config/plugins/speckit-plus` (cài global toàn máy) hoặc `.agents/plugins/speckit-plus` (cài riêng cho từng dự án), sau đó bật trong bảng **Customizations -> Plugins**.

---

## Gợi ý Quy trình Sử dụng Thực tế

1. **Khởi tạo quy tắc dự án (1 lần đầu dự án):**
   `/speckit-constitution Dự án dùng TypeScript strict, ưu tiên kiến trúc module sạch và bắt buộc có unit test cho tầng nghiệp vụ.`
2. **Bàn luận ý tưởng hoặc bài toán khó:**
   - Muốn trao đổi tương tác với AI: `/speckit-discuss Tôi muốn xây hệ thống đồng bộ tồn kho đa sàn theo thời gian thực...`
   - Muốn các chuyên gia AI tự tranh biện tìm kiến trúc tối ưu: `/speckit-council So sánh giải pháp hàng đợi sự kiện và polling cho đồng bộ 50.000 đơn/ngày`
3. **Sinh đặc tả & Kế hoạch kỹ thuật (tự động nhận ngữ cảnh từ bước 2):**
   `/speckit-specify` ➔ `/speckit-clarify` ➔ `/speckit-plan` ➔ `/speckit-tasks` ➔ `/speckit-analyze`
4. **Triển khai code bằng đội ngũ AI Teamwork & Nghiệm thu:**
   `/speckit-team-implement` ➔ `/speckit-converge`

---

## Bản quyền & Ghi nhận

- Phát triển dựa trên nền tảng [github/spec-kit](https://github.com/github/spec-kit) của GitHub, Inc. (Giấy phép MIT — xem [THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md)).
- Các skill mở rộng **SpecKit Plus** & cơ chế điều phối Teamwork bởi [@vietdq99tb](https://github.com/vietdq99tb), phát hành theo [Giấy phép MIT](./LICENSE).
