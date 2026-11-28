# SpecKit Plus (`v1.2.0`)

> 🌐 **Ngôn ngữ / Language:** [English](./README.md) | **Tiếng Việt**

**Bộ công cụ Phát triển Hướng Đặc tả (Spec-Driven Development — SDD) kết hợp Đa Agent (Multi-Agent Teamwork)** mở rộng từ [github/spec-kit](https://github.com/github/spec-kit) — chạy đa nền tảng (**Windows, macOS, Linux**) và tương thích nhiều nhà cung cấp AI (**Google Antigravity (`agy`)**, **OpenAI Codex CLI**, **Claude Code**, **Cursor**, **GitHub Copilot**).

---

## Điểm nhấn cốt lõi ở bản `v1.2.0`

1. **Thảo luận Socratic & Hội đồng Phản biện Đa Agent ở đầu phễu (`/speckit-discuss` & `/speckit-council`):**
   - Khảo sát mã nguồn thực tế, phân tích đánh đổi (ghi lại cả phương án được chọn lẫn phương án bị loại) và phản biện chéo trước khi chốt thành `spec.md` hay `plan.md`.
2. **Gắn Biên bản Thảo luận riêng theo từng Tính năng (`<FEATURE_DIR>/discussion.md` + `index.json`):**
   - Mỗi biên bản được lưu lịch sử tại `.specify/discussions/`, đánh chỉ mục trong `.specify/discussions/index.json` và **tự động gắn cố định vào thư mục tính năng tại `specs/<NNN-feature>/discussion.md`** (cùng khóa `"discussion_brief"` trong `.specify/feature.json`).
   - Dù bạn bàn Tính năng A ➔ chuyển sang bàn Tính năng B (`latest.md` đổi thành B) ➔ mở cửa sổ chat mới chạy `/speckit-plan` cho Tính năng A, hệ thống vẫn đọc chính xác `specs/<NNN-feature-a>/discussion.md` (Mục 6 + Tóm tắt Hội đồng) mà không bao giờ bị trộn lẫn.
   - Hỗ trợ gọi `/speckit-specify` không tham số khi vừa chốt `latest.md`: cầu nối tự rút mục tiêu từ Mục 1 & Mục 4 của biên bản để tạo `spec.md`.
3. **Thực thi Đa Agent Chuẩn hóa Đa Nhà Cung Cấp (`/speckit-team-implement`):**
   - Tương thích đa agent (`Antigravity`, `Claude Code`, `Codex CLI`, `Cursor`) và tự động nhận diện cả script `.ps1` (Windows) lẫn `.sh` (macOS/Linux).
   - Phân tách rõ 2 tầng cô lập không gian làm việc: **Chế độ mặc định khác file (`inherit`)** và **Chế độ tách nhánh/worktree cô lập (`branch` / `git worktree`)** kèm quy tắc bắt buộc **Orchestrator phải tích hợp (merge) thay đổi về nhánh chính trước khi `speckit-reviewer` kiểm định tổng thể**.

---

## Sơ đồ Luồng Làm Việc Liền Mạch

```mermaid
flowchart TD
    Idea["Ý tưởng thô / Bài toán kiến trúc"] --> Discuss["/speckit-discuss<br/>(AI ↔ Người dùng hỏi đáp Socratic)"]
    Idea --> Council["/speckit-council<br/>(Hội đồng AI: Explorer + Architect + Challenger)"]
    Discuss --> Brief[".specify/discussions/index.json + latest.md"]
    Council --> Brief
    Brief -->|"Mục 1–5 + Gắn vào specs/NNN/discussion.md"| Specify["/speckit-specify (spec.md)"]
    Specify --> Clarify["/speckit-clarify"]
    Clarify --> Plan["/speckit-plan (plan.md)"]
    Specify -.->|"specs/NNN/discussion.md<br/>(Mục 6 Kỹ thuật + Council)"| Plan
    Plan --> Checklist["/speckit-checklist"]
    Plan --> Tasks["/speckit-tasks (tasks.md)"]
    Tasks --> Analyze["/speckit-analyze"]
    Analyze --> Impl["/speckit-implement<br/>(1 Agent — Ít task / Sửa nhỏ)"]
    Analyze --> TeamImpl["/speckit-team-implement<br/>(Workers song song -> Merge -> Reviewer độc lập)"]
    Impl --> Converge["/speckit-converge"]
    TeamImpl --> Converge
    Converge -->|"Nếu còn task phát sinh"| TeamImpl
```

---

## Danh sách Thành phần

### 1. Bộ mở rộng SpecKit Plus (`v1.2.0`)
| Thành phần | Vai trò & Nâng cấp trong `v1.2.0` |
| :--- | :--- |
| **`/speckit-discuss`** | Đối thoại Socratic `Agent <-> User` bám sát repo & `constitution.md`; lưu chỉ mục `index.json` và gắn `<FEATURE_DIR>/discussion.md`. |
| **`/speckit-council`** | Hội đồng `Explorer + Architect + Challenger` khảo sát song song và phản biện chéo; tương thích đa nền tảng AI (Antigravity, Claude Code, Codex CLI, Cursor). |
| **`/speckit-team-implement`** | Điều phối đa Agent thực thi `tasks.md` theo từng Wave: tự nhận diện `.ps1`/`.sh`, hỗ trợ tách nhánh cô lập `branch`/`git worktree` kèm bước **tích hợp trước khi review**, khóa ghi tập trung `[X]` trên `tasks.md` và kiểm định độc lập bởi `speckit-reviewer`. |
| **`rules/AGENTS.md`** | Cầu nối tự động: tra cứu `<FEATURE_DIR>/discussion.md` theo từng tính năng cho `/speckit-specify` & `/speckit-plan`, hỗ trợ gọi `/speckit-specify` rỗng từ `latest.md`, và gợi ý song song `/speckit-implement` + `/speckit-team-implement`. |

### 2. Bộ 9 Skills cốt lõi từ GitHub Spec Kit (UTF-8 chuẩn không BOM)
Đóng gói kèm bản chuẩn UTF-8 **không BOM** của 9 skill lõi (`constitution`, `specify`, `clarify`, `checklist`, `plan`, `tasks`, `analyze`, `implement`, `converge`) để tương thích 100% với cả `Codex CLI`, `Claude Code`, `Cursor` và `Antigravity`.
> **Mẹo khuyên dùng:** Nếu máy bạn đã cài `specify-cli` (`v1.4.5+`) và muốn `specify init` tự quản lý 9 skill lõi theo bản mới nhất của GitHub, hãy dùng cờ `-AddonOnly` / `--addon-only` khi cài đặt để chỉ cài 3 skill Plus + Cầu nối!

---

## Yêu cầu Tiên quyết

```bash
uv tool install specify-cli --from git+https://github.com/github/spec-kit.git
```

---

## Hướng dẫn Cài đặt cho Nhiều Nhà Cung Cấp AI

### Trên Windows (PowerShell)

```powershell
git clone https://github.com/vietdq99tb/speckit-plus.git
cd speckit-plus

# 1. Google Antigravity (mặc định — trọn bộ 12 skills + plugin speckit-bridge):
.\install.ps1

# Chỉ cài 3 skill Plus + cầu nối (để specify-cli quản lý 9 skill lõi):
.\install.ps1 -AddonOnly

# 2. Cài cho các công cụ AI khác (antigravity | codex | claude | cursor | workspace):
.\install.ps1 -Target codex -AddonOnly
.\install.ps1 -Target claude -AddonOnly
.\install.ps1 -Target cursor -AddonOnly
.\install.ps1 -Target workspace -WorkspacePath "D:\DuAnCuaToi"
```

### Trên macOS / Linux (Bash)

```bash
git clone https://github.com/vietdq99tb/speckit-plus.git
cd speckit-plus

# 1. Google Antigravity (trọn bộ hoặc chỉ phần mở rộng Plus):
./install.sh
./install.sh --addon-only

# 2. Cài cho các công cụ AI khác (antigravity | codex | claude | cursor | workspace):
./install.sh --target codex --addon-only
./install.sh --target claude --addon-only
./install.sh --target cursor --addon-only
./install.sh --target workspace --workspace-path /duong/dan/du-an
```

### Cài trực tiếp dạng gói Plugin chuẩn trên Antigravity

Clone thẳng repo vào `~/.gemini/config/plugins/speckit-plus` (hoặc `.agents/plugins/speckit-plus`) — đã chuẩn hóa 100% theo `https://antigravity.google/schemas/v1/plugin.json` và đạt `agy plugin validate --strict` không một cảnh báo.

---

## Bản quyền & Ghi nhận

- Phát triển dựa trên nền tảng [github/spec-kit](https://github.com/github/spec-kit) của GitHub, Inc. (Giấy phép MIT — xem [THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md)).
- Bộ mở rộng **SpecKit Plus** & điều phối đa Agent bởi [@vietdq99tb](https://github.com/vietdq99tb), phát hành theo [Giấy phép MIT](./LICENSE).
