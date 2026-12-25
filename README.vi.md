# SpecKit Plus (`v1.6.1`)

> 🌐 **Ngôn ngữ / Language:** [English](./README.md) | **Tiếng Việt**

**Bộ công cụ Phát triển Hướng Đặc tả (Spec-Driven Development — SDD) kết hợp Đa Agent (Multi-Agent Teamwork)** mở rộng từ [github/spec-kit](https://github.com/github/spec-kit) — chạy đa nền tảng (**Windows, macOS, Linux**) và tương thích nhiều nhà cung cấp AI (**Google Antigravity (`agy`)**, **OpenAI Codex CLI**, **Claude Code**, **Cursor**, **GitHub Copilot**).

---

## Điểm nhấn cốt lõi ở bản `v1.6.1`

1. **Thảo luận Socratic & Hội đồng Phản biện Đa Agent ở đầu phễu (`/speckit-discuss` & `/speckit-council`):**
   - Khảo sát mã nguồn thực tế, phân tích đánh đổi (ghi lại cả phương án được chọn lẫn phương án bị loại) và phản biện chéo trước khi chốt thành `spec.md` hay `plan.md`.
   - Mục 7 của mọi biên bản ghi rõ đường dẫn lưu trữ cụ thể theo dấu thời gian (`.specify/discussions/<YYYYMMDD-HHMMSS>-<slug>.md` hoặc `council-<YYYYMMDD-HHMMSS>-<slug>.md`) thay vì trỏ gián tiếp qua `latest.md`.
2. **Gắn Biên bản Thảo luận riêng theo từng Tính năng (`<FEATURE_DIR>/discussion.md` + `index.json`):**
   - Mỗi biên bản được lưu lịch sử tại `.specify/discussions/`, đánh chỉ mục trong `.specify/discussions/index.json` và **tự động gắn cố định vào thư mục tính năng tại `specs/<NNN-feature>/discussion.md`** (không phụ thuộc khóa trong `.specify/feature.json`).
   - `/speckit-specify` phân giải thống nhất biến `CANDIDATE_BRIEF` (đường dẫn chỉ định trong `$ARGUMENTS` → mục mới nhất có `feature_directory: null` trong `index.json` → `latest.md`), nhận diện chủ sở hữu cho cả `<feature_dir>/discussion.md` và đối chiếu SHA-256/nội dung/tiêu đề+timestamp (ưu tiên khớp chính xác đường dẫn/`feature_directory`), chấp nhận mô tả rút từ biên bản khi `$ARGUMENTS` rỗng, chèn Mục 1–5 (loại Mục 6 & `Council Debate Summary`), sao chép sang `<FEATURE_DIR>/discussion.md` và cập nhật `index.json` (bảo toàn `feature_directory` của tính năng gốc và thêm mới mục riêng khi tái sử dụng biên bản đã gắn tính năng).
   - Dù bạn bàn Tính năng A ➔ chuyển sang bàn Tính năng B ➔ mở cửa sổ chat mới chạy `/speckit-plan` cho Tính năng A, hệ thống vẫn nạp chính xác biên bản của Tính năng A theo 3 tầng ưu tiên (`<FEATURE_DIR>/discussion.md` → khớp `feature_directory` chuẩn hóa trong `index.json` → `latest.md` chưa gắn tính năng và khớp chủ đề `spec.md`) mà không bị trộn lẫn.
3. **Thực thi Đa Agent Bền vững & Kiểm chứng Toàn vẹn (`/speckit-team-implement`):**
   - Tương thích đa agent (`Antigravity`, `Claude Code`, `Codex CLI`, `Cursor`) và tự động nhận diện cả 3 môi trường script `.ps1` (Windows), `.sh` (macOS/Linux) và `.py` (`--script py`).
   - Phân tách rõ 2 tầng cô lập không gian làm việc: **Chế độ mặc định khác file (`inherit`)** và **Chế độ tách nhánh/worktree cô lập (`branch` / `git worktree`)** kèm quy tắc bắt buộc **Orchestrator phải tích hợp (merge) thay đổi về nhánh chính trước khi `speckit-reviewer` kiểm định tổng thể**.
   - Ghi nhận `WAVE_BASE_SHA` (`git rev-parse HEAD`) trước mỗi wave, truyền `git diff <WAVE_BASE_SHA> HEAD` (kèm `git diff` working tree và file untracked qua `git ls-files --others --exclude-standard` ở chế độ `inherit`) cho `speckit-reviewer` (cấu hình `PYTHONDONTWRITEBYTECODE=1` và cache tạm), đồng thời đối chiếu **mã băm SHA-256** nội dung file, diff, `tasks.md` và toàn bộ file nguồn ngoài cache ở thư mục Non-Git (`GIT|NONE`) để chống chỉnh sửa ngầm.
   - Lưu trạng thái từng đợt (`dispatched | integrated | verified | completed`) vào `.specify/.team-implement-state.json` (kèm `worker_commits`/`integrated_workers`, kiểm tra lại toàn bộ commit worker đối với `HEAD`, bảo vệ `--abort` theo sở hữu wave + xung đột chưa phân giải, đối chiếu `git merge-base --is-ancestor` + `git cherry -v` + `git patch-id --verbatim` giữ khoảng trắng, báo lỗi xung đột tường minh, và kiểm tra dấu vết `verified_fingerprint` + `verified_head_sha` + `verified_uncommitted` trước khi đánh `[X]`); kết hợp nhánh `open_tasks_pending` ở `/speckit-converge` giữ nguyên `tasks.md` 0-byte mà không báo nhầm `Converged`.
4. **Vòng lặp Khép kín 3-Agent Implement ↔ Converge (`/speckit-autoloop`):**
   - Tách biệt hoàn toàn **3 vai trò AI Agent độc lập** để triệt tiêu thiên kiến tác giả và phình context: **Pure Loop Controller** (main agent — không trực tiếp sửa code ứng dụng khi nền tảng hỗ trợ subagent, quản lý `.specify/.autoloop-state.json`, trực tiếp chạy cổng Build/Lint/Test, khóa SHA-256 không biến đổi cho Pha B và cấm tự ý gạt bỏ finding của Auditor), **Fresh Implementer** (`speckit-implementer` khởi tạo mới mỗi vòng theo mặc định, hoặc `/speckit-team-implement` khi có `--team`), và **Brand-New Blind Convergence Auditor** (`speckit-converge-auditor` khởi tạo mới tinh mỗi lượt, mù hoàn toàn báo cáo/diff Pha A, kiểm toán toàn bộ `spec.md` + `Edge Cases`, `plan.md`, `data-model.md`, `contracts/`, `constitution.md` và mọi task `[X]` cũ theo Ma trận Bằng chứng `file:line`).
   - Áp dụng mặc định **Cổng Xác nhận 2 lớp (2-Pass Cold-Start Confirmation Gate)** (`required_confirmations = 2`, hỗ trợ `--fast` để tắt): chỉ chốt `✅ Converged` khi **2 lượt Auditor mù độc lập liên tiếp** cùng cho `0` lỗ hổng trên cùng một `code_fingerprint` kèm build/test xanh; nếu lượt 2 phát hiện thêm lỗi → tự động nối task vào `tasks.md` và chạy tiếp vòng kế!
   - Lưu trạng thái khôi phục tại `.specify/.autoloop-state.json` (kèm preflight `.gitignore`), theo dõi `tasks_sha256`, `checklists_sha256` và `impact_report_sha256` chống sửa ngầm ở Pha B, dùng chữ ký lỗi 4 trường `<gap-type>|<severity>|<source-ref>|<gap-key>` tránh dừng sớm giả khi thu hẹp dần yêu cầu `partial`, cùng 4 cầu chì an toàn (`human_decision_required`, `stalled_no_progress`, `repeated_findings_oscillation`, `max_iterations_reached`).
   - **Hỗ trợ `--graph` & Tự động nhận diện `graphify-out/graph.json`:** Tự động bật khi truyền `--graph` hoặc có sẵn `graphify-out/graph.json` (hoặc `$GRAPHIFY_OUT/graph.json`). Tính mã băm SHA-256 `code + tasks.md` không tốn token (`code_tasks_sha256`) và gắn lên `<FEATURE_DIR>/impact-report.md`: khớp 100% thì tái sử dụng ngay, lệch byte mới chạy lại `impact` (`tasks.md` chỉ đọc); từ vòng lặp `2+`, chỉ chạy lại `impact` khi bật `--team` và còn `>= 2` task `[P]` mở. Loại trừ `impact-report.md` khỏi `code_fingerprint`, hoãn ghi đè khi `.specify/.team-implement-state.json` còn wave dở dang (bảo toàn `Get-WaveReviewSnapshot` / Pha B), hoãn hook `after_converge` của `speckit-graph` trong Pha B và chỉ gợi ý/xác nhận `/speckit-graph sync` đúng 1 lần sau khi đạt `✅ Converged`.
5. **Gói Addon Đồ thị Mã nguồn Kép Tùy chọn (`addons/speckit-graph/` — `/speckit-graph` + Cầu nối Quy tắc 4):**
   - **Đóng gói Tách biệt Không Xung đột:** Đặt tại `addons/speckit-graph/` (ngoài thư mục `skills/` gốc) và **tuyệt đối không kèm `mcp_config.json`**, giúp không bao giờ gây lỗi trùng MCP server với plugin `graphify` chính thức (`https://api.graphify.com/mcp`) và giữ nguyên hành vi cài đặt mặc định trừ khi bật `-WithGraphify` / `--with-graphify`.
   - **Kiến trúc Dual-Backend 3 Tầng:** Ưu tiên **Hosted Graphify MCP** (`graphify_graphify` / `graphify` kèm kiểm tra độ lệch `commitSha` so với `HEAD`, xác minh gợi ý `[semantic suggestion]` trên đĩa và xin phép người dùng tường minh trước khi gọi `set_workspace` hoặc `remember`), tự động chuyển sang **Open-Source Graphify CLI & `graphify-out/graph.json` cục bộ** (hỗ trợ cả khóa `links` lẫn `edges` qua helper PowerShell 5.1/7+ và Bash Python/Node tất định), hoặc thoát êm 1 dòng thông báo khi chưa cấu hình cả hai.
   - **3 Chế độ + Smart Auto-Select:** `scout` sinh `<FEATURE_DIR>/graph-context.md` (điểm chạm xếp hạng, Reuse Map, bộ nhớ workspace); `impact` sinh `<FEATURE_DIR>/impact-report.md` (phân tích bán kính ảnh hưởng 2 bước file->symbol, caller chưa xử lý, thiếu test liên kết và bảng xung đột phụ thuộc trực tiếp `Parallel [P] Task Dependency Collisions`, giữ `tasks.md` mặc định **Read-Only** và hỗ trợ `--apply` chỉ nối thêm + khử trùng task `- [ ]` đang mở theo Quy tắc 3); `sync` lưu quyết định kiến trúc có xác nhận của người dùng (Graphify Memory v2 `Memory > Needs review`) hoặc làm mới đồ thị AST cục bộ.
   - **Quản lý Hook cấp Dự án (`/speckit-graph hooks on | off | status`):** Quản lý `<REPO_ROOT>/.specify/extensions.yml` độc lập với `<FEATURE_DIR>`, không cần Hosted MCP hay `graphify` CLI. `hooks on` đăng ký lũy đẳng 3 hook chuẩn Spec Kit `v1.5.0` (`command: speckit.graph`, `condition: null`, `optional: false`, `enabled: true`, `priority: 10`) gồm `after_clarify` → `scout`, `before_analyze` → `impact` (`tasks.md` chỉ đọc) và `after_converge` → `sync` **chỉ khi `✅ Converged`** (`0` task `- [ ]` mở và `>= 1` task `[x]`/`[X]`, không kích hoạt ở `tasks_appended` / `open_tasks_pending` hay giữa vòng `/speckit-autoloop`); `hooks off` gỡ chọn lọc chỉ các hook `speckit-graph` mà giữ nguyên các hook và khóa khác; `hooks status` kiểm tra chỉ đọc (`on` / `partial` / `off`, `active` / `disabled` / `skipped_by_condition` / `missing`).
   - **Cầu nối Trung lập Công cụ (Rule 4):** `/speckit-specify` giữ `spec.md` thuần nghiệp vụ độc lập công nghệ; `/speckit-plan` đọc Reuse Map từ `graph-context.md` (nếu có); `/speckit-team-implement` tách các cặp task `[P]` phụ thuộc trực tiếp trong `impact-report.md` sang các wave kế tiếp; đồng thời cấm tuyệt đối các agent kiểm định chỉ đọc (`speckit-reviewer`, `speckit-converge-auditor`) gọi `/speckit-graph` hay `graphify` CLI trong phiên khóa SHA-256.
6. **Đồng bộ đầy đủ GitHub Spec Kit `v1.5.0` (Upstream `v1.4.1`–`v1.5.0`):**
   - **Trích dẫn ràng buộc trường chuẩn từ `data-model.md` & Phân tích sai lệch:** `/speckit-tasks` trích dẫn trực tiếp `data-model.md` cùng `Entity.field` (bao gồm ràng buộc gắn trong kiểu dữ liệu) thay vì sao chép nguyên văn ràng buộc chưa đổi; `/speckit-analyze` kiểm tra bảng bao phủ `Constrained-Field Coverage` và gắn mức `HIGH` cho trích dẫn thiếu/không phân giải được hoặc ràng buộc mâu thuẫn (upstream `#5458`); `/speckit-team-implement` và `/speckit-autoloop` truyền & đối chiếu đầy đủ ràng buộc `Entity.field` giữa Worker và Reviewer.
   - **Bắt buộc có `spec.md` trước khi tạo checklist:** `/speckit-checklist` bật cờ `-RequireSpec` / `--require-spec` trên cả PowerShell, Bash và Python, đồng thời nạp `plan.md` như tài liệu ngữ cảnh bắt buộc (upstream `#5785`).
   - **Nguồn gốc phiên bản cho Skill (`metadata.version`):** Toàn bộ 9 skill cốt lõi được gắn `metadata.version: "1.5.0"` song hành cùng `metadata.author` và `metadata.source` (upstream `#5456`).
   - **Hỗ trợ đủ 3 môi trường script (`ps` / `sh` / `py`) & Sẵn sàng PowerShell 7+ (`pwsh`):** Mọi skill tự động nhận diện `.specify/scripts/powershell/`, `.specify/scripts/bash/` và `.specify/scripts/python/` (`--script py`), đồng thời cập nhật cảnh báo ngừng hỗ trợ Windows PowerShell 5.1 ở bản minor kế tiếp của Spec Kit (upstream `#5662`, `#5788`, `#5789`).
   - **Chống lỗi UTF-8 BOM, SHA-256 trực tiếp trên PS 5.1 & Đường dẫn chứa dấu ngoặc vuông `[...]`:** Các bộ cài đặt (`install.ps1` / `install.sh`) cùng các hàm helper Bash/PowerShell trong orchestration, autoloop và graph đọc an toàn tệp có UTF-8 BOM, tính SHA-256 trực tiếp qua `[System.Security.Cryptography.SHA256]::Create()` (không phụ thuộc tự động nạp module tiện ích khi kế thừa `PSModulePath` từ PowerShell 7), và xử lý chính xác đường dẫn chứa `[...]` (như `proj[v1.6]`) trên Windows mà vẫn xuất UTF-8 không BOM chuẩn LF.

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
    GraphScout["/speckit-graph scout (Tùy chọn)<br/>(graph-context.md Reuse Map)"] -.-> Plan
    Plan --> Checklist["/speckit-checklist"]
    Plan --> Tasks["/speckit-tasks (tasks.md)"]
    Tasks -.-> GraphImpact["/speckit-graph impact (Tùy chọn)<br/>(impact-report.md Blast Radius & [P] Waves)"]
    Tasks --> Analyze["/speckit-analyze"]
    GraphImpact -.-> Analyze
    GraphImpact -.-> TeamImpl
    Analyze --> Impl["/speckit-implement<br/>(1 Agent — Ít task / Sửa nhỏ)"]
    Analyze --> TeamImpl["/speckit-team-implement<br/>(Workers song song -> Merge -> Reviewer độc lập)"]
    Analyze --> AutoLoop["/speckit-autoloop [--team] [--graph]<br/>(Vòng lặp tự động Implement ↔ Converge đến ✅ Converged)"]
    Impl --> Converge["/speckit-converge"]
    TeamImpl --> Converge
    Converge -->|"Nếu còn task phát sinh / đang mở"| AutoLoop
    AutoLoop -->|"✅ Converged"| Done["Sẵn sàng Review / Tạo PR"]
    Done -.-> GraphSync["/speckit-graph sync (Tùy chọn)<br/>(Đồng bộ Memory / AST Cục bộ có xác nhận)"]
```

---

## Danh sách Thành phần

### 1. Bộ mở rộng SpecKit Plus (`v1.6.1`)
| Thành phần | Vai trò & Nâng cấp trong `v1.6.1` |
| :--- | :--- |
| **`/speckit-discuss`** | Đối thoại Socratic `Agent <-> User` bám sát repo, `constitution.md` và Reuse Map từ `graph-context.md` (nếu có); lưu chỉ mục `index.json`, ghi đường dẫn lưu cụ thể ở Mục 7 và gắn `<FEATURE_DIR>/discussion.md`. |
| **`/speckit-council`** | Hội đồng `Explorer + Architect + Challenger` khảo sát song song và phản biện chéo đa nền tảng AI (Antigravity, Claude Code, Codex CLI, Cursor, có nạp bằng chứng chỉ đọc `graph-context.md` / `impact-report.md` nếu có), ghi đường dẫn cụ thể ở Mục 7. |
| **`/speckit-team-implement`** | Điều phối đa Agent thực thi `tasks.md` theo từng Wave: tự nhận diện `.ps1`/`.sh`/`.py`, truyền & kiểm định ràng buộc chuẩn `data-model.md` `Entity.field`, tách wave an toàn cho các cặp task `[P]` va chạm phụ thuộc trong `impact-report.md`, chụp `WAVE_BASE_SHA` + `git diff <WAVE_BASE_SHA> HEAD`, kiểm tra toàn vẹn bằng **SHA-256 `.NET`**, lưu/khôi phục `.specify/.team-implement-state.json` và kiểm định độc lập bởi `speckit-reviewer`. |
| **`/speckit-autoloop`** | Bộ điều khiển vòng lặp khép kín **3-Agent** (`Pure Loop Controller` + `speckit-implementer` mới / `/speckit-team-implement` với `--team` + `speckit-converge-auditor` mù mới tinh) kèm **Cổng Xác nhận 2 lớp** mặc định (`--fast` để tắt), `--graph` & tự động phát hiện `graphify-out/graph.json` (cache SHA-256 `code_tasks_sha256`, cổng vòng `2+` `--team` + `>= 2` `[P]`, `sync` 1 lần sau hội tụ), cổng Build/Test, khóa SHA-256 chống sửa ngầm, chữ ký lỗi 4 trường và 4 cầu chì an toàn. |
| **`rules/AGENTS.md`** | Cầu nối tự động (Quy tắc 1–4): phân giải thống nhất `CANDIDATE_BRIEF` cho `/speckit-specify`, tra cứu 3 tầng cho `/speckit-plan` không phụ thuộc `.specify/feature.json`, chống nối trùng task `- [ ]` đang mở ở `/speckit-converge`, gợi ý song song `/speckit-implement`, `/speckit-team-implement`, `/speckit-autoloop`, và tiêu thụ tùy chọn trung lập `graph-context.md` & `impact-report.md`. |
| **`addons/speckit-graph`** *(Tùy chọn)* | Gói addon đồ thị mã nguồn Dual-Backend (`/speckit-graph` `scout`, `impact`, `sync`, Smart Auto-Select và quản lý hook cấp dự án `hooks on \| off \| status` cho `.specify/extensions.yml`) hỗ trợ Hosted Graphify MCP và `graphify-out/graph.json` cục bộ mà không kèm `mcp_config.json`; cài đặt qua `-WithGraphify` / `--with-graphify`. |

#### Sử dụng nhanh: Graph Hooks & Autoloop `--graph`

```text
# 1. Quản lý hook Spec Kit v1.5.0 trong .specify/extensions.yml (after_clarify -> scout, before_analyze -> impact, after_converge -> sync chỉ khi ✅ Converged)
/speckit-graph hooks on
/speckit-graph hooks status
/speckit-graph hooks off

# 2. Chạy vòng lặp tự động với --graph (hoặc tự bật khi dự án có sẵn graphify-out/graph.json)
/speckit-autoloop --graph
/speckit-autoloop --team --graph
```

### 2. Bộ 9 Skills cốt lõi từ GitHub Spec Kit (UTF-8 không BOM, Đa nền tảng `.ps1` / `.sh` / `.py`)
Đóng gói kèm bản chuẩn UTF-8 **không BOM** của 9 skill lõi (`constitution`, `specify`, `clarify`, `checklist`, `plan`, `tasks`, `analyze`, `implement`, `converge` — đồng bộ chuẩn **`specify-cli v1.5.0`** với `metadata.version: "1.5.0"`, trích dẫn ràng buộc `data-model.md` ở `tasks`/`analyze` và `checklist --require-spec`), hỗ trợ **đồng thời `.ps1` (PowerShell), `.sh` (macOS/Linux/Git Bash) và `.py` (Python)** từ auto-bootstrap đến thực thi script trong `.specify/scripts/`, tương thích 100% với `Codex CLI`, `Claude Code`, `Cursor` và `Antigravity`.
> **Mẹo khuyên dùng:** Nếu máy bạn đã cài `specify-cli` (`v1.5.0+`) và muốn `specify init` tự quản lý 9 skill lõi theo bản mới nhất của GitHub, hãy dùng cờ `-AddonOnly` / `--addon-only` khi cài đặt để chỉ cài 4 skill Plus + Cầu nối!

---

## Yêu cầu Tiên quyết

```bash
# Cài mới hoặc nâng cấp Specify CLI lên bản v1.5.0+
uv tool install specify-cli --force --from git+https://github.com/github/spec-kit.git@v1.5.0

# Tùy chọn (chỉ cần nếu dùng /speckit-graph chế độ AST cục bộ offline ngoài Hosted Graphify MCP):
# Lưu ý: Tên gói trên PyPI là `graphifyy` (2 chữ 'y'); lệnh CLI là `graphify`
uv tool install graphifyy
```

> **Lưu ý PowerShell trên Windows (Spec Kit `v1.5.0`):** Windows PowerShell 5.1 (`powershell.exe`) vẫn chạy được ở bản `v1.5.0` nhưng đã được đánh dấu **deprecated** — kể từ bản minor kế tiếp của Spec Kit, **PowerShell 7 trở lên (`pwsh`)** sẽ là yêu cầu bắt buộc cho các script `.ps1` (hoặc bạn có thể dùng `--script py` độc lập shell). Để cài song song PowerShell 7 trên Windows:
> ```powershell
> winget install --id Microsoft.PowerShell --source winget
> ```

---

## Hướng dẫn Cài đặt cho Nhiều Nhà Cung Cấp AI

### Trên Windows (PowerShell)

```powershell
git clone https://github.com/vietdq99tb/speckit-plus.git
cd speckit-plus

# 1. Google Antigravity (mặc định — trọn bộ 13 skills + plugin speckit-bridge):
.\install.ps1

# Chỉ cài 4 skill Plus + cầu nối (để specify-cli quản lý 9 skill lõi):
.\install.ps1 -AddonOnly

# Cài kèm gói tùy chọn đồ thị mã nguồn speckit-graph (plugins\speckit-graph trên Antigravity/agy, skills\speckit-graph trên các nền tảng khác):
.\install.ps1 -AddonOnly -WithGraphify

# 2. Cài cho các công cụ AI khác (antigravity | agy | codex | claude | cursor | workspace):
.\install.ps1 -Target codex -AddonOnly -WithGraphify
.\install.ps1 -Target claude -AddonOnly
.\install.ps1 -Target cursor -AddonOnly
.\install.ps1 -Target workspace -WorkspacePath "D:\DuAnCuaToi" -WithGraphify
```

### Trên macOS / Linux / Windows Git Bash (Bash)

Hoạt động trên macOS, Linux và Windows Git Bash (dùng `python3` hoặc `python` [Python 3] và tự động dự phòng sang `node` nếu hệ thống chưa có Python 3 khi dùng `--target codex` hoặc `--target workspace`).

```bash
git clone https://github.com/vietdq99tb/speckit-plus.git
cd speckit-plus

# 1. Google Antigravity (trọn bộ, chỉ phần mở rộng Plus, hoặc kèm plugin tùy chọn speckit-graph):
./install.sh
./install.sh --addon-only
./install.sh --addon-only --with-graphify

# 2. Cài cho các công cụ AI khác (antigravity | agy | codex | claude | cursor | workspace):
./install.sh --target codex --addon-only --with-graphify
./install.sh --target claude --addon-only
./install.sh --target cursor --addon-only
./install.sh --target workspace --workspace-path /duong/dan/du-an --with-graphify
```

### Cài trực tiếp dạng gói Plugin chuẩn trên Antigravity

Clone thẳng repo vào `~/.gemini/config/plugins/speckit-plus` (hoặc `.agents/plugins/speckit-plus`), và tùy chọn sao chép `addons/speckit-graph` vào `~/.gemini/config/plugins/speckit-graph` — cả hai gói đều chuẩn hóa 100% theo `https://antigravity.google/schemas/v1/plugin.json` và đạt `agy plugin validate --strict` không một cảnh báo.

---

## Bản quyền & Ghi nhận

- Phát triển dựa trên nền tảng [github/spec-kit](https://github.com/github/spec-kit) của GitHub, Inc. (Giấy phép MIT — xem [THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md)).
- Bộ mở rộng **SpecKit Plus** & điều phối đa Agent bởi [@vietdq99tb](https://github.com/vietdq99tb), phát hành theo [Giấy phép MIT](./LICENSE).
