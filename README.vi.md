# SpecKit Plus (`v1.7.2`)

> 🌐 **Ngôn ngữ / Language:** [English](./README.md) | **Tiếng Việt**

**Bộ công cụ Phát triển Hướng Đặc tả (Spec-Driven Development — SDD) kết hợp Đa Agent (Multi-Agent Teamwork)** mở rộng từ [github/spec-kit](https://github.com/github/spec-kit) — chạy đa nền tảng (**Windows, macOS, Linux**) và tương thích nhiều nhà cung cấp AI (**Google Antigravity (`agy`)**, **OpenAI Codex CLI**, **Claude Code**, **Cursor**, **GitHub Copilot**, và các **AI coding agent hỗ trợ chuẩn SKILL.md**).

> **Điểm mới ở bản `v1.7.2`:** Gia cố `/speckit-qa` với băm 3 trạng thái tệp thường tất định và đọc luồng giới hạn bộ nhớ trên 5 runtime (`QA-001`), duyệt thư mục chịu lỗi (`QA-002`), thu hẹp `GlobalConfigPaths` mặc định về đúng 9 đích do bộ cài quản lý (`QA-003`), quy trình ẩn bí mật trước khi cắt `3.000` byte UTF-8 cho `GateSummary` (`QA-004`), ranh giới định danh ASCII tường minh kèm 2 lượt `sed` POSIX (`QA-005`), chạy kiểm thử từng lô nhỏ cho `qa-challenger`, dò `find` không phân biệt hoa/thường (`QA-REV-004`) và dọn sạch vệ sinh giao thức (`QA-REV-005`).

---

## Điểm nhấn cốt lõi ở bản `v1.7.2`

1. **Thảo luận Socratic & Hội đồng Phản biện Đa Agent ở đầu phễu (`/speckit-discuss` & `/speckit-council`):**
   - Khảo sát mã nguồn thực tế, đánh giá **tác động hiến pháp dự án (`Constitution Action: None | Create | Amend`)**, phân tích đánh đổi (ghi lại cả phương án được chọn lẫn phương án bị loại) và phản biện chéo trước khi chốt thành `constitution.md`, `spec.md` hay `plan.md`.
   - Mục 2 ghi rõ `Constitution Status & Alignment`, `Constitution Action` và `Proposed Constitution Principles / Amendments`; Mục 7 ghi rõ đường dẫn lưu trữ cụ thể theo dấu thời gian (`.specify/discussions/<YYYYMMDD-HHMMSS>-<slug>.md` hoặc `council-<YYYYMMDD-HHMMSS>-<slug>.md`) và chủ động gợi ý chạy `/speckit-constitution` **trước** `/speckit-specify` / `/speckit-plan` khi phát sinh nguyên tắc cấp dự án.
2. **Nạp Hiến pháp & Gắn Biên bản Thảo luận riêng theo từng Tính năng (`<FEATURE_DIR>/discussion.md` + `index.json`):**
   - Mỗi biên bản được lưu lịch sử tại `.specify/discussions/`, đánh chỉ mục trong `.specify/discussions/index.json`, được `/speckit-constitution` nạp riêng phần nguyên tắc quản trị (**không** gắn `feature_directory`) khi `Constitution Action` là `Create`/`Amend`, và **tự động gắn cố định vào thư mục tính năng tại `specs/<NNN-feature>/discussion.md`** khi chạy `/speckit-specify` (không phụ thuộc khóa trong `.specify/feature.json`).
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
5. **Kiểm thử Độc lập Đa hình & Giám sát Dogfooding (`/speckit-qa` + Cầu nối Quy tắc 5):**
   - **Tự động phân giải không tham số (`auto`) & 4 Chế độ thực chiến:** Tự phân giải phạm vi (`feature` với `SPECIFY_FEATURE_NO_PERSIST=1` và tuyệt đối không gọi `specify init` → `diff` → `repo`) và hỗ trợ đủ 4 chế độ kiểm thử:
     - `team` *(mặc định)*: Kiểm định độc lập đa vai trò (`Controller` Cổng 0 + Cổng 1 canonical runner + `qa-challenger` mù mới tinh chạy Cổng 2 kiểm toán test-integrity/nới lỏng kiểm tra & probe hộp đen), tự động kiểm thử nâng cấp/tương thích ngược `vOld -> vNew` trong `%TEMP%` khi phạm vi là `release` hoặc `diff`.
     - `dogfood "<task>"`: Agent vận hành (`qa-actor`, ràng buộc bởi **Anti-Workaround Contract** và chỉ được ghi trong `WORKLOAD_SURFACE`) thực hiện tác vụ `<task>` trọn vẹn đúng tài liệu vào `%TEMP%/speckit-qa-<uuid>/trace.jsonl`, được `qa-supervisor` độc lập kiểm toán lạnh để vạch rõ cả lỗi chức năng lẫn **`UX Friction & Silent Workarounds`**.
     - `watch [--url <url>]`: Khóa mốc `T0` + con trỏ telemetry thụ động (log / DevTools console & network / snapshot trạng thái), nhường toàn bộ luồng cho người dùng thao tác không gián đoạn và kiểm toán sai khác `T0 -> Tn` khi người dùng báo chốt (`"check"` / `"xong"` / `"done"`), không bao giờ xóa sản phẩm người dùng tạo ra.
     - `repro "<symptom|QA-ID|report>"`: Tạo bộ tái hiện tối thiểu tất định kèm root-cause trace cho lỗi mới HOẶC chạy lại chọn lọc đúng các mục `FAIL`/`BLOCKED` và lân cận trực tiếp từ báo cáo `qa_sessions/` được trích dẫn.
   - **6 Hồ sơ Dự án Kết hợp (Composable Profiles):** Kết hợp đồng thời `web-frontend`, `backend-api-data`, `cli-library-script`, `ai-skill-plugin-mcp` có điều kiện theo hợp đồng dự án đích (chỉ áp dụng `agy plugin validate --strict` và khóa `< 24,000 B`/LF/SHA-256 khi dự án đích khai báo), `mobile-data-generic`, và `docs-content-research` trên repo đa ngôn ngữ, kèm bậc thang năng lực duyên dáng (không tự ý cài nhị phân toàn cục).
   - **Co giãn Linh hoạt `1 / 2 / 3` Vai trò, Bản tóm tắt Ngữ cảnh Dựng sẵn & Phán quyết Trung thực 4 Trạng thái:** Co giãn theo `--fast` (`1-role`), mặc định (`2-role`), và `release <ver>` / `--deep` (`3-role` song song gồm `qa-challenger` + `qa-reviewer` chỉ đọc `EnableWriteTools=false`, giữ nguyên `Model="inherit"`), có dự phòng tuần tự cold-read cho nền tảng đơn agent. Trước khi điều phối Gate 2 đa vai trò, Controller dựng sẵn `<WORKLOAD_SURFACE>/qa-context-digest.md` (`<= 24,000 B`, đã che bí mật) và áp dụng giới hạn đọc cửa sổ `<= 250` dòng/lượt (cấm đọc nguyên tệp `> 40,000 B`) giúp `qa-reviewer` chỉ đọc kiểm chứng release/diff mà không tràn cửa sổ ngữ cảnh. Áp dụng **Honest 4-State Verdict** (`PASS` / `PASS_WITH_SKIPS` / `FAIL` / `BLOCKED` — tuyệt đối **không** tính `SKIP` thành `PASS`), chặn sớm `BLOCKED` cho bản phát hành ảo (phantom release), cùng cổng bằng chứng thực thi (Execution-Trace Precision Gate) và phân loại flake 1 lần thử lại (`DETERMINISTIC_FAIL` vs `FLAKY_FAIL`).
   - **Niêm phong Bất biến SUT Hai Bề mặt (Dual-Surface Seal) & Tường lửa An toàn Cổng 0 (Gate 0 Safety Firewalls):** Xác minh mã băm SHA-256 `PRE_SUT_SEAL == POST_SUT_SEAL` (biến đổi `0`-byte trên `SUT_SURFACE` với quy tắc loại trừ `GlobalConfigPaths` thống nhất 1:1 trên 5 runtime `pwsh 7.7+`, `PS 5.1`, `python3`, `node`, `bash`) và cô lập mọi bản dựng/ghi thử nghiệm trong `%TEMP%/speckit-qa-<uuid>` `WORKLOAD_SURFACE` (bảo vệ junction `ReparsePoint`, cấp cổng loopback tự do `127.0.0.1:0` và dọn toàn cây tiến trình trong `finally`). Tường lửa Gate 0 kiểm duyệt trước các script/hook `package.json`/`Makefile`/`pyproject.toml`/`conftest.py` theo danh sách cấm lệnh phá hủy, ép `CI=1` & `NODE_ENV=test`, tự tách `1..N` UTF-8 BOM ở đầu `.env*`, che bí mật (`[REDACTED]`), chặn `BLOCKED` nếu URI DB ghi được nằm ngoài loopback hoặc chứa khóa live `sk_live_*`, chuẩn hóa đồng nhất 5 runtime dấu chấm cuối FQDN & IPv4 `inet_aton` 1–4 phần cho `--url` (chặn `169.254.0.0/16`, `0.0.0.0/8`, `fe80::/10`, `metadata.google.internal`, IPv4-mapped IMDS/unspecified và host sai định dạng, khóa `GET`/`HEAD` thụ động ngoài loopback), và coi toàn bộ tệp repo/DOM là dữ liệu thụ động không đáng tin cậy.
   - **Báo cáo Hai Tầng & Vòng khép kín `qa_sessions/` -> `/speckit-discuss` (Cầu nối Quy tắc 5):** Trả Executive Digest `<= 45` dòng trong chat kèm báo cáo YAML đầy đủ tại `qa_sessions/<YYYY-MM-DD>_<HHMMSS>_<slug>.md` (+ `qa_sessions/latest.md`) tự động loại trừ an toàn cho git worktree qua `git rev-parse --git-path info/exclude` + `git check-ignore -q` (không bao giờ sửa `.gitignore`, tự dự phòng sang `%TEMP%/speckit-qa/` nếu chưa được ignore, `--no-save` ghi `0` file), nạp chỉ đọc trực tiếp vào `/speckit-discuss` & `/speckit-council` (Quy tắc 5) và gợi ý kiểm định chỉ đọc tùy chọn sau `✅ Converged`.
6. **Gói Addon Đồ thị Mã nguồn Kép Tùy chọn (`addons/speckit-graph/` — `/speckit-graph` + Cầu nối Quy tắc 4):**
   - **Đóng gói Tách biệt Không Xung đột & Tự động Nâng cấp An toàn:** Đặt tại `addons/speckit-graph/` (ngoài thư mục `skills/` gốc) và **tuyệt đối không kèm `mcp_config.json`**, giúp không bao giờ gây lỗi trùng MCP server với plugin `graphify` chính thức (`https://api.graphify.com/mcp`). Cài mới không có `-WithGraphify` / `--with-graphify` sẽ giữ `speckit-graph` vắng mặt, còn khi cài lại trên máy đã có sẵn `speckit-graph`, `install.ps1` / `install.sh` sẽ tự động nâng cấp gói hiện hữu (ngay cả khi không truyền `-WithGraphify` / `--with-graphify`) để tránh lệch phiên bản.
   - **Kiến trúc Dual-Backend 3 Tầng:** Ưu tiên **Hosted Graphify MCP** (`graphify_graphify` / `graphify` kèm kiểm tra độ lệch `commitSha` so với `HEAD`, xác minh gợi ý `[semantic suggestion]` trên đĩa và xin phép người dùng tường minh trước khi gọi `set_workspace` hoặc `remember`), tự động chuyển sang **Open-Source Graphify CLI & `graphify-out/graph.json` cục bộ** (hỗ trợ cả khóa `links` lẫn `edges` qua helper PowerShell 5.1/7+ và Bash Python/Node tất định), hoặc thoát êm 1 dòng thông báo khi chưa cấu hình cả hai.
   - **3 Chế độ + Smart Auto-Select:** `scout` sinh `<FEATURE_DIR>/graph-context.md` (điểm chạm xếp hạng, Reuse Map, bộ nhớ workspace); `impact` sinh `<FEATURE_DIR>/impact-report.md` (phân tích bán kính ảnh hưởng 2 bước file->symbol, caller chưa xử lý, thiếu test liên kết và bảng xung đột phụ thuộc trực tiếp `Parallel [P] Task Dependency Collisions`, giữ `tasks.md` mặc định **Read-Only** và hỗ trợ `--apply` chỉ nối thêm + khử trùng task `- [ ]` đang mở theo Quy tắc 3); `sync` lưu quyết định kiến trúc có xác nhận của người dùng (Graphify Memory v2 `Memory > Needs review`) hoặc làm mới đồ thị AST cục bộ.
   - **Quản lý 3 Hook Xương sống cấp Dự án (`/speckit-graph hooks on | off | status`):** Quản lý `<REPO_ROOT>/.specify/extensions.yml` độc lập với `<FEATURE_DIR>`, không cần Hosted MCP hay `graphify` CLI. `hooks on` đăng ký lũy đẳng 3 hook xương sống chuẩn Spec Kit `v1.5.1` (`command: speckit.graph`, `condition: null`, `optional: false`, `enabled: true`, `priority: 10`) gồm **`before_plan` → `scout`**, **`after_tasks` → `impact`** (`tasks.md` chỉ đọc) và **`after_converge` → `sync`** — bao phủ trọn vẹn cả luồng rút gọn (`specify -> plan -> tasks -> implement/autoloop -> converge`) lẫn luồng đầy đủ (`specify -> clarify -> plan -> tasks -> analyze -> implement/autoloop -> converge`) mà không chạy trùng, đồng thời tự động chuyển đổi (auto-migrate) các hook cũ `after_clarify` / `before_analyze`. Do cơ chế hook cấp skill của Spec Kit bỏ qua các mục có `condition` khác rỗng, `after_converge` được **tự kiểm soát (self-gated) bên trong chính `/speckit-graph`** (chỉ chạy `sync` khi đạt `✅ Converged` với `0` task `- [ ]` mở, `>= 1` task `[x]`/`[X]` và không đang nằm trong phiên `/speckit-autoloop`, tự bỏ qua êm ái khi `tasks_appended` hoặc `open_tasks_pending`); `hooks off` gỡ chọn lọc chỉ các hook `speckit-graph` mà giữ nguyên các hook, khóa và chú thích YAML khác; `hooks status` kiểm tra chỉ đọc (`on` / `partial` / `off`, `active` / `disabled` / `skipped_by_condition` / `missing`).
   - **Cầu nối Trung lập Công cụ (Rule 4):** `/speckit-specify` giữ `spec.md` thuần nghiệp vụ độc lập công nghệ; `/speckit-plan` đọc Reuse Map từ `graph-context.md` (nếu có); `/speckit-team-implement` tách các cặp task `[P]` phụ thuộc trực tiếp trong `impact-report.md` sang các wave kế tiếp; đồng thời cấm tuyệt đối các agent kiểm định chỉ đọc (`speckit-reviewer`, `speckit-converge-auditor`) gọi `/speckit-graph` hay `graphify` CLI trong phiên khóa SHA-256.
7. **Đồng bộ đầy đủ GitHub Spec Kit `v1.5.1`:**
   - **Trích dẫn ràng buộc trường chuẩn từ `data-model.md` & Phân tích sai lệch:** `/speckit-tasks` trích dẫn trực tiếp `data-model.md` cùng `Entity.field` (bao gồm ràng buộc gắn trong kiểu dữ liệu) thay vì sao chép nguyên văn ràng buộc chưa đổi; `/speckit-analyze` thiết lập `SPECIFY_FEATURE_NO_PERSIST=1` (upstream `#5851`) để ghi đè `SPECIFY_FEATURE_DIRECTORY` một lần không bao giờ sửa `.specify/feature.json`, kiểm tra bảng bao phủ `Constrained-Field Coverage` và gắn mức `HIGH` cho trích dẫn thiếu/không phân giải được hoặc ràng buộc mâu thuẫn (upstream `#5458`); `/speckit-team-implement` và `/speckit-autoloop` truyền & đối chiếu đầy đủ ràng buộc `Entity.field` giữa Worker và Reviewer.
   - **Bắt buộc có `spec.md` trước khi tạo checklist:** `/speckit-checklist` bật cờ `-RequireSpec` / `--require-spec` trên cả PowerShell, Bash và Python, đồng thời nạp `plan.md` như tài liệu ngữ cảnh bắt buộc (upstream `#5785`).
   - **Nguồn gốc phiên bản rõ ràng cho Skill (`metadata.version` & `speckit_plus_version`):** Toàn bộ 9 skill cốt lõi được gắn `metadata.version: "1.5.1"` và `metadata.speckit_plus_version: "1.7.2"` song hành cùng `metadata.author` và `metadata.source` (upstream `#5456`), phân tách minh bạch bản nâng cấp đóng gói sẵn với 9 skill gốc không chỉnh sửa khi dùng `-AddonOnly` / `--addon-only`.
   - **Hỗ trợ đủ 3 môi trường script (`ps` / `sh` / `py`) & Sẵn sàng PowerShell 7+ (`pwsh`):** Mọi skill tự động nhận diện `.specify/scripts/powershell/`, `.specify/scripts/bash/` và `.specify/scripts/python/` (`--script py`), đồng thời cập nhật cảnh báo ngừng hỗ trợ Windows PowerShell 5.1 ở bản minor kế tiếp của Spec Kit (upstream `#5662`, `#5788`, `#5789`).
   - **Chống lỗi UTF-8 BOM, Chuẩn hóa LF Tuyệt đối, SHA-256 trực tiếp trên PS 5.1 & Đường dẫn `[...]`:** Các bộ cài đặt (`install.ps1` / `install.sh`) chuẩn hóa toàn bộ file text cài đặt về UTF-8 không BOM thuần LF (kèm `assets/logo.svg` cho `speckit-bridge`), kiểm tra hợp lệ `-WorkspacePath` / `--workspace-path`, đọc an toàn tệp có UTF-8 BOM và đường dẫn chứa `[...]` (như `proj[v1.7]`), đồng thời tính SHA-256 trực tiếp qua `[System.Security.Cryptography.SHA256]::Create()` mà không phụ thuộc tự động nạp module dưới `PSModulePath` của PowerShell 7.

---

## Sơ đồ Luồng Làm Việc Liền Mạch

```mermaid
flowchart TD
    Idea["Ý tưởng thô / Bài toán kiến trúc"] --> Discuss["/speckit-discuss<br/>(AI ↔ Người dùng hỏi đáp Socratic)"]
    Idea --> Council["/speckit-council<br/>(Hội đồng AI: Explorer + Architect + Challenger)"]
    Discuss --> Brief[".specify/discussions/index.json + latest.md"]
    Council --> Brief
    Brief -.->|"Constitution Action: Create / Amend (Mục 2)"| Constitution["/speckit-constitution (constitution.md)"]
    Constitution -.->|"Giữ biên bản chưa gắn tính năng"| Specify
    Brief -->|"Mục 1–5 + Gắn vào specs/NNN/discussion.md"| Specify["/speckit-specify (spec.md)"]
    Specify --> Clarify["/speckit-clarify (Tùy chọn)"]
    Specify -.->|"Luồng rút gọn"| Plan["/speckit-plan (plan.md)"]
    Clarify --> Plan
    Specify -.->|"specs/NNN/discussion.md<br/>(Mục 6 Kỹ thuật + Council)"| Plan
    GraphScout["/speckit-graph scout (Tùy chọn / before_plan)<br/>(graph-context.md Reuse Map)"] -.-> Plan
    Plan --> Checklist["/speckit-checklist (Tùy chọn)"]
    Plan --> Tasks["/speckit-tasks (tasks.md)"]
    Tasks -.->|"after_tasks"| GraphImpact["/speckit-graph impact (Tùy chọn)<br/>(impact-report.md Blast Radius & [P] Waves)"]
    Tasks --> Analyze["/speckit-analyze (Tùy chọn)"]
    GraphImpact -.-> Analyze
    GraphImpact -.-> TeamImpl
    Tasks -.->|"Luồng rút gọn"| Impl["/speckit-implement<br/>(1 Agent — Ít task / Sửa nhỏ)"]
    Tasks -.->|"Luồng rút gọn"| TeamImpl["/speckit-team-implement<br/>(Workers song song -> Merge -> Reviewer độc lập)"]
    Tasks -.->|"Luồng rút gọn"| AutoLoop["/speckit-autoloop [--team] [--graph]<br/>(Vòng lặp tự động Implement ↔ Converge đến ✅ Converged)"]
    Analyze --> Impl
    Analyze --> TeamImpl
    Analyze --> AutoLoop
    Impl --> Converge["/speckit-converge"]
    TeamImpl --> Converge
    Converge -->|"Nếu còn task phát sinh / đang mở"| AutoLoop
    AutoLoop -->|"✅ Converged"| Done["Sẵn sàng Review / Tạo PR"]
    Done -.->|"Kiểm định chỉ đọc tùy chọn (Quy tắc 5)"| QA["/speckit-qa [team | dogfood | watch | repro]<br/>(Niêm phong Dual-Surface & Phán quyết 4 Trạng thái)"]
    QA -.->|"Báo cáo qa_sessions/ -> Khắc phục (Quy tắc 5)"| Discuss
    Done -.->|"after_converge (✅ Converged)"| GraphSync["/speckit-graph sync (Tùy chọn)<br/>(Đồng bộ Memory / AST Cục bộ có xác nhận)"]
```

---

## Danh sách Thành phần

### 1. Bộ mở rộng SpecKit Plus (`v1.7.2`)
| Thành phần | Vai trò & Nâng cấp trong `v1.7.2` |
| :--- | :--- |
| **`/speckit-discuss`** | Đối thoại Socratic `Agent <-> User` bám sát repo, `constitution.md` (`active` vs `absent_or_template`), Reuse Map từ `graph-context.md` và báo cáo chỉ đọc `qa_sessions/` (Quy tắc 5); đánh giá `Constitution Action` (`None \| Create \| Amend`), xuất prompt Mục 7 theo thứ tự (`/speckit-constitution` trước nếu cần, sau đó `/speckit-specify`/`/speckit-plan`), lưu `index.json` và gắn `<FEATURE_DIR>/discussion.md`. |
| **`/speckit-council`** | Hội đồng `Explorer + Architect + Challenger` (+ tùy chọn `council-product`) khảo sát song song và phản biện chéo đa nền tảng AI (Antigravity, Claude Code, Codex CLI, Cursor, có nạp bằng chứng chỉ đọc `graph-context.md`, `impact-report.md` và `qa_sessions/` nếu có), phân tách `[GOVERNANCE / CONSTITUTION UPDATE]` và xuất prompt Mục 7 theo thứ tự (`/speckit-constitution` trước khi `Create`/`Amend`). |
| **`/speckit-team-implement`** | Điều phối đa Agent thực thi `tasks.md` theo từng Wave: tự nhận diện `.ps1`/`.sh`/`.py`, truyền & kiểm định ràng buộc chuẩn `data-model.md` `Entity.field`, tách wave an toàn cho các cặp task `[P]` va chạm phụ thuộc trong `impact-report.md`, chụp `WAVE_BASE_SHA` + `git diff <WAVE_BASE_SHA> HEAD`, kiểm tra toàn vẹn bằng **SHA-256 `.NET`**, lưu/khôi phục `.specify/.team-implement-state.json` và kiểm định độc lập bởi `speckit-reviewer`. |
| **`/speckit-autoloop`** | Bộ điều khiển vòng lặp khép kín **3-Agent** (`Pure Loop Controller` + `speckit-implementer` mới / `/speckit-team-implement` với `--team` + `speckit-converge-auditor` mù mới tinh) kèm **Cổng Xác nhận 2 lớp** mặc định (`--fast` để tắt), `--graph` & tự động phát hiện `graphify-out/graph.json` (cache SHA-256 `code_tasks_sha256`, cổng vòng `2+` `--team` + `>= 2` `[P]`, `sync` 1 lần sau hội tụ), cổng Build/Test, khóa SHA-256 chống sửa ngầm, chữ ký lỗi 4 trường, 4 cầu chì an toàn và gợi ý kiểm định `/speckit-qa` chỉ đọc tùy chọn sau hội tụ. |
| **`/speckit-qa`** | Bộ kiểm thử độc lập đa hình & giám sát dogfooding (`team`, `dogfood "<task>"`, `watch [--url <url>]`, `repro "<symptom\|QA-ID\|report>"`) với 6 hồ sơ dự án kết hợp (`web-frontend`, `backend-api-data`, `cli-library-script`, `ai-skill-plugin-mcp` theo hợp đồng đích, `mobile-data-generic`, `docs-content-research`), co giãn `1 / 2 / 3` vai trò (`--fast`, mặc định, `release`/`--deep`), niêm phong bất biến SUT Dual-Surface SHA-256 5 runtime, tường lửa an toàn Gate 0, phán quyết trung thực 4 trạng thái (`PASS`/`PASS_WITH_SKIPS`/`FAIL`/`BLOCKED`) và báo cáo hai tầng `qa_sessions/` an toàn cho git worktree. |
| **`rules/AGENTS.md`** | Cầu nối tự động (Quy tắc 1–5): nạp riêng nội dung quản trị không gắn tính năng ở `/speckit-constitution`, phân giải thống nhất `CANDIDATE_BRIEF` cho `/speckit-specify`, tra cứu 3 tầng cho `/speckit-plan` không phụ thuộc `.specify/feature.json`, chống nối trùng task `- [ ]` đang mở ở `/speckit-converge`, gợi ý song song `/speckit-implement`/`/speckit-team-implement`/`/speckit-autoloop`, tiêu thụ tùy chọn trung lập `graph-context.md`/`impact-report.md` (Quy tắc 4), và nạp báo cáo chỉ đọc `qa_sessions/` + gợi ý kiểm định `/speckit-qa` sau `✅ Converged` (Quy tắc 5) — hoạt động mượt ngay cả khi giữ nguyên 9 skill gốc qua `-AddonOnly` / `--addon-only`. |
| **`addons/speckit-graph`** *(Tùy chọn)* | Gói addon đồ thị mã nguồn Dual-Backend (`/speckit-graph` `scout`, `impact`, `sync`, Smart Auto-Select và quản lý 3 hook xương sống cấp dự án `hooks on \| off \| status` cho `.specify/extensions.yml`: `before_plan`, `after_tasks`, `after_converge`) hỗ trợ Hosted Graphify MCP và `graphify-out/graph.json` cục bộ mà không kèm `mcp_config.json`; cài đặt qua `-WithGraphify` / `--with-graphify` và tự động nâng cấp khi chạy lại bộ cài nếu đã cài sẵn. |

#### Sử dụng nhanh: Kiểm thử Độc lập (`/speckit-qa`)

```text
# 1. Tự động phân giải không tham số ở chế độ team (auto: feature -> diff -> repo)
/speckit-qa
/speckit-qa team release <ver> --deep

# 2. Giám sát AI dogfooding & chế độ watch không làm gián đoạn người dùng
/speckit-qa dogfood "<tác vụ người dùng đầu-cuối>"
/speckit-qa watch --url <url>

# 3. Tái hiện lỗi mục tiêu hoặc chạy lại nhanh chỉ các mục FAIL/BLOCKED từ báo cáo cũ
/speckit-qa repro "<symptom|QA-ID|qa_sessions/latest.md>"
/speckit-qa repro qa_sessions/latest.md --fast --no-save
```

#### Sử dụng nhanh: Graph Hooks & Autoloop `--graph`

```text
# 1. Quản lý 3 hook xương sống Spec Kit v1.5.1 trong .specify/extensions.yml
#    (before_plan -> scout, after_tasks -> impact, after_converge -> tự kiểm soát sync chỉ khi ✅ Converged;
#     phủ cả luồng rút gọn & đầy đủ không chạy trùng và tự chuyển đổi hook cũ after_clarify/before_analyze)
/speckit-graph hooks on
/speckit-graph hooks status
/speckit-graph hooks off

# 2. Chạy vòng lặp tự động với --graph (hoặc tự bật khi dự án có sẵn graphify-out/graph.json)
/speckit-autoloop --graph
/speckit-autoloop --team --graph
```

### 2. Bộ 9 Skills cốt lõi từ GitHub Spec Kit (UTF-8 không BOM, Đa nền tảng `.ps1` / `.sh` / `.py`)
Đóng gói kèm bản chuẩn UTF-8 **không BOM** nâng cấp cho SpecKit Plus của 9 skill lõi (`constitution`, `specify`, `clarify`, `checklist`, `plan`, `tasks`, `analyze`, `implement`, `converge` — đồng bộ chuẩn **`specify-cli v1.5.1`** với `metadata.version: "1.5.1"` và `metadata.speckit_plus_version: "1.7.2"`, bảo vệ chỉ đọc `SPECIFY_FEATURE_NO_PERSIST=1` ở `analyze`, trích dẫn ràng buộc `data-model.md` ở `tasks`/`analyze` và `checklist --require-spec`), hỗ trợ **đồng thời `.ps1` (PowerShell), `.sh` (macOS/Linux/Git Bash) và `.py` (Python)** từ auto-bootstrap đến thực thi script trong `.specify/scripts/`, tương thích 100% với `Codex CLI`, `Claude Code`, `Cursor` và `Antigravity`.
> **Mẹo khuyên dùng:** Nếu máy bạn đã cài `specify-cli` (`v1.5.1+`) và muốn giữ nguyên 9 skill lõi gốc của GitHub không chỉnh sửa, hãy dùng cờ `-AddonOnly` / `--addon-only` khi cài đặt để chỉ cài 5 skill Plus (`speckit-discuss`, `speckit-council`, `speckit-team-implement`, `speckit-autoloop`, `speckit-qa`) + Cầu nối (`rules/AGENTS.md` vẫn kết nối toàn bộ quy trình tự động)!

---

## Yêu cầu Tiên quyết

```bash
# Cài đặt Specify CLI v1.5.1+ (thêm --force nếu nâng cấp từ bản cũ)
uv tool install specify-cli --from git+https://github.com/github/spec-kit.git@v1.5.1

# Tùy chọn (chỉ cần nếu dùng /speckit-graph chế độ AST cục bộ offline ngoài Hosted Graphify MCP):
# Lưu ý: Tên gói trên PyPI là `graphifyy` (2 chữ 'y'); lệnh CLI là `graphify`
uv tool install graphifyy
```

> **Lưu ý PowerShell trên Windows (Spec Kit `v1.5.1`):** Windows PowerShell 5.1 (`powershell.exe`) vẫn chạy được ở bản `v1.5.1` nhưng đã được đánh dấu **deprecated** — kể từ bản minor kế tiếp của Spec Kit, **PowerShell 7 trở lên (`pwsh`)** sẽ là yêu cầu bắt buộc cho các script `.ps1` (hoặc bạn có thể dùng `--script py` độc lập shell). Để cài song song PowerShell 7 trên Windows:
> ```powershell
> winget install --id Microsoft.PowerShell --source winget
> ```

---

## Hướng dẫn Cài đặt cho Nhiều Nhà Cung Cấp AI

> **Đóng gói Mặc định 6 Nền tảng (`v1.7.2`) & Tự động Nâng cấp `speckit-graph`:** Cài đặt đầy đủ gồm **14 skills** (`9` lõi + `5` Plus gồm cả `/speckit-qa`) không thêm cờ bắt buộc nào (`-AddonOnly` / `--addon-only` chỉ cài **5 skill Plus** + Cầu nối). Khi bật `-WithGraphify` / `--with-graphify`, bộ cài tạo đúng **28 tệp** trên `antigravity`/`agy` và **23 tệp** trên `claude`/`cursor`/`codex`/`workspace`. Cài mới không truyền `-WithGraphify` / `--with-graphify` sẽ giữ `speckit-graph` vắng mặt; nếu thư mục đích đã cài sẵn `speckit-graph`, các lần chạy lại `install.ps1` / `install.sh` tự động nâng cấp tại chỗ để tránh lệch phiên bản với `rules/AGENTS.md` và `/speckit-autoloop`.

### Trên Windows (PowerShell)

Chạy đầy đủ trọn bộ 14 skills + plugin `speckit-bridge`, chế độ `-AddonOnly` (5 skill Plus + cầu nối khi `specify-cli` quản lý 9 skill lõi), kèm gói tùy chọn `-WithGraphify` (`plugins\speckit-graph` trên Antigravity/`agy`, `skills\speckit-graph` trên nền tảng khác), hoặc cài cho `codex`, `claude`, `cursor`, `workspace`:

```powershell
git clone https://github.com/vietdq99tb/speckit-plus.git
cd speckit-plus

# 1. Google Antigravity (default: full 14 skills + speckit-bridge plugin):
.\install.ps1

# 5 Plus skills + bridge only (let specify-cli manage the 9 core skills):
.\install.ps1 -AddonOnly

# Include optional code-graph addon speckit-graph:
.\install.ps1 -AddonOnly -WithGraphify

# 2. Other AI coding agents (antigravity | agy | codex | claude | cursor | workspace):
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

# 1. Google Antigravity (full 14 skills, 5 Plus skills --addon-only, or with optional speckit-graph):
./install.sh
./install.sh --addon-only
./install.sh --addon-only --with-graphify

# 2. Other AI coding agents (antigravity | agy | codex | claude | cursor | workspace):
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
