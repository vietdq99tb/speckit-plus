---
name: "speckit-autoloop"
description: "Closed-loop 3-agent autonomous Spec Kit controller (Pure Loop Controller + Fresh Implementer + Fresh Blind Convergence Auditor) that alternates /speckit-implement (or /speckit-team-implement with --team) and cold-start /speckit-converge with a default 2-pass confirmation gate until '✅ Converged' or a safety circuit-breaker triggers. Use when the user invokes /speckit-autoloop or asks to alternate/loop implement and converge automatically until converged."
compatibility: "Cross-platform (PowerShell 7+ / Windows PowerShell 5.1 [deprecated], macOS/Linux Bash, or Python --script py) and multi-agent compatible (Antigravity, Codex CLI, Claude Code, Cursor, Copilot)"
metadata:
  author: "spec-kit-teamwork-extension"
  extends: "github-spec-kit"
  version: "1.6.3"
---

## User Input

```text
$ARGUMENTS
```

You **MUST** consider the user input before proceeding (if not empty). Always communicate with the user in their language (e.g., Vietnamese or English).

### Supported Flags & Directives in `$ARGUMENTS`

| Option / Directive | Default | Behavior |
| :--- | :--- | :--- |
| *(none)* | `single`, 2-pass | Phase A delegates open `- [ ]` tasks to fresh `speckit-implementer` (`/speckit-implement`); Phase B runs brand-new blind `speckit-converge-auditor` + 2-pass confirmation gate (`required_confirmations = 2`). |
| `--team` *(or teamwork)* | Off | Phase A executes `/speckit-team-implement` (collision-free waves + parallel workers + `speckit-reviewer` SHA-256 guard). |
| `--max-iterations <N>` *(or `--max-rounds <N>`)* | `5` | Max `Implement <-> Converge` iterations (`1 <= N <= 20`). Reject non-int or outside `1..20`. Confirmation passes do **not** consume a slot. |
| `--fast` | Off | Sets `required_confirmations = 1` (exits on 1st clean blind audit). |
| `--graph` | Auto if `graph.json` or enabled `speckit-graph` hook | Sets `graph_enabled`: runs `/speckit-graph impact` (read-only `tasks.md`) pre-Phase A via zero-token `code + tasks.md` SHA-256 cache; loop `2+` re-runs only with `--team` + `>= 2` `[P]` tasks; single `sync` prompt only after `✅ Converged`. |
| `--reset` | Off | Ignores prior `.specify/.autoloop-state.json` and starts at Iteration `1`. |

---

## Goal & 3-Agent Separation of Powers

Eliminate author confirmation bias, shallow self-audits, and context-window fatigue by separating loop orchestration from coding and convergence verification across **3 distinct roles** (full multi-provider mappings and specialist prompts live in [autoloop-protocol.md § 5](./references/autoloop-protocol.md)):

1. **Role 1 — Pure Loop Controller (You / Main Agent)**:
   - **NEVER edit application source code or tests directly** whenever your host AI runtime supports subagent delegation. Your context stays lean across every iteration.
   - You exclusively own `.specify/.autoloop-state.json`, workspace/non-mutation SHA-256 snapshots, the objective **Build/Lint/Typecheck/Test Gate**, strictly **APPEND-ONLY** `## Phase N: Convergence` writes to `tasks.md`, and deterministic circuit-breaker transitions.
   - **Controller Non-Dismissal Rule (CRITICAL)**: NEVER filter out, downgrade, or dismiss any `Finding` returned by `speckit-converge-auditor` based on Phase A's report or intuition. You may drop an auditor finding ONLY if you directly read the cited file on disk and prove with literal `file:line` content that the auditor hallucinated a nonexistent symbol/line—and you MUST log any such drop transparently in the iteration report.
2. **Role 2 — Fresh Implementer Agent (`speckit-implementer` in `single` mode, or `/speckit-team-implement` in `--team` mode)**:
   - Spawned fresh for each iteration's Phase A with write/test permissions; executes only unchecked `- [ ]` tasks, runs local tests, and marks completed work `- [X]`. NEVER runs `/speckit-converge` or declares `✅ Converged`.
3. **Role 3 — Fresh Blind Convergence Auditor (`speckit-converge-auditor`)**:
   - Spawned as a **BRAND-NEW read-only conversation** on every audit and every confirmation pass (NEVER reused via `send_message`!).
   - **Strictly Blind to Phase A**: NEVER receives Phase A summaries, implementer claims, `git diff`, prior iteration history, or whether a previous auditor passed. Inspects the live codebase on disk against the full `/speckit-converge` artifact set (`spec.md` + `Edge Cases`, `plan.md`, `tasks.md` every `T###` regardless of `[X]`, `data-model.md` canonical `Entity.field` constraints, `contracts/`, `constitution.md`) using a mandatory `file:line` Traceability Evidence Matrix.
   - **SHA-256 Non-Mutation Guard**: Controller checks `(code_fingerprint, tasks_sha256, checklists_sha256, impact_report_sha256)` before and after every auditor run; any mutation halts immediately (`audit_mutation_violation`).

*(Single-agent runtimes with zero subagent tools fall back cleanly: finish Phase A, discard assumptions, run the Build/Test Gate, and perform a full cold-start disk re-read using Prompt B's Evidence Matrix for both passes.)*

**Additional Non-Negotiable Constraints**:
- **Never Falsely Report `✅ Converged`**: Checkboxes (`[X]`) and implementer claims are NOT evidence. Under `open_tasks_pending`, leave `tasks.md` **0-byte unchanged** and NEVER report `converged`.
- **Human Safety on `unrequested` Extra Code**: Phase A MUST NEVER auto-delete pre-existing user code solely to satisfy an `unrequested` convergence task without explicit user consent; Circuit Breaker 1 pauses and asks the user.
- **Constitution Authority**: If `.specify/memory/constitution.md` exists and is not an unfilled template, `MUST` violations are `CRITICAL` and prioritized first.

---

## Pre-Execution Checks

1. **Bootstrap `.specify/` if missing** (`--integration` matching agent, default `agy`):
   - **PowerShell (`pwsh` 7+ recommended; Windows PowerShell 5.1 deprecated)**: `$env:PATH = "$HOME\.local\bin;$env:PATH"; specify init --here --force --non-interactive --ignore-agent-tools --integration agy --script ps`
   - **Bash / zsh**: `export PATH="$HOME/.local/bin:$PATH"; specify init --here --force --non-interactive --ignore-agent-tools --integration agy --script sh`
   - **Python (`--script py`)**: `specify init --here --force --non-interactive --ignore-agent-tools --integration agy --script py`

2. **Extension pre-hooks (`hooks.before_autoloop`)**: Check `.specify/extensions.yml` using standard Spec Kit rules (report invalid YAML without silent skip; ignore `enabled: false`; skip non-empty `condition`; map `.` -> `-`; invoke `optional: false` via `EXECUTE_COMMAND: {command}` and wait; display `optional: true`; skip if absent).

---

## Upfront Setup (Run Once Before Iteration 1)

### 1. Resolve Feature Prerequisites (Cross-Platform Script Resolution)

Inspect `.specify/integration.json` (`integration_settings.<integration>.script`, i.e. `"ps"` vs `"sh"` vs `"py"`) or `.specify/scripts/{powershell,bash,python}/`, run once from repo root, and parse JSON for `FEATURE_DIR` and `AVAILABLE_DOCS` (all paths absolute):
- **PowerShell**: `.specify/scripts/powershell/check-prerequisites.ps1 -Json -RequireSpec -RequireTasks -IncludeTasks`
- **Bash / POSIX**: `.specify/scripts/bash/check-prerequisites.sh --json --require-spec --require-tasks --include-tasks`
- **Python (`--script py`)** *(prefer `.venv` Python; `python` on Windows, `python3` on POSIX)*: `python3 .specify/scripts/python/check_prerequisites.py --json --require-spec --require-tasks --include-tasks`

Derive absolute paths:
- `SPEC = FEATURE_DIR/spec.md`
- `PLAN = FEATURE_DIR/plan.md`
- `TASKS = FEATURE_DIR/tasks.md`
- `DATA_MODEL = FEATURE_DIR/data-model.md` (optional — canonical `Entity.field` constraints)
- `CONTRACTS = FEATURE_DIR/contracts` (optional — API/interface schemas)
- `GRAPH_CONTEXT = FEATURE_DIR/graph-context.md` (optional — passed to Phase A when present)
- `IMPACT_REPORT = FEATURE_DIR/impact-report.md` (optional — passed to Phase A / `--team` wave planner when present)
- `CONSTITUTION = .specify/memory/constitution.md` (if present and not an unfilled template)

If `spec.md`, `plan.md`, or `tasks.md` is missing, **STOP** immediately naming `/speckit-specify`, `/speckit-plan`, or `/speckit-tasks`.

### 2. Enforce Read-Only Checklists Gate (Once Upfront)

If `FEATURE_DIR/checklists/` exists: scan all `.md` files **read-only** (NEVER modify checklists), count total/checked/unchecked items, and print the status table. If any item is unchecked (`✗ FAIL`), **STOP once before Iteration 1** and ask: *"Some checklists have unchecked items. Do you want to proceed with autoloop anyway? (yes/no)"*. Halt if declined; once approved (or all pass), do not re-prompt unless a checklist changes externally.

### 3. Project Ignore Files, Runtime `.gitignore` Preflight & State Initialization

1. Verify/create technology stack ignore files matching `plan.md` once upfront.
2. Run the cross-OS `.gitignore` preflight in [autoloop-protocol.md § 2](./references/autoloop-protocol.md) when inside a Git repo so `.specify/.autoloop-state.json` (plus `.specify/.team-implement-state.json` and `.specify/.worktrees/` when `--team` is enabled) is untracked if previously tracked and passes `git check-ignore -q`.
3. Read [autoloop-protocol.md](./references/autoloop-protocol.md) and capture initial `ws = Get-AutoloopWorkspaceStatus` / `autoloop_workspace_status`. Resolve `graph_enabled = true` if `--graph` is passed, OR `<GRAPH_PATH>` (`$GRAPHIFY_OUT/graph.json` when non-empty & not `.`/`..`, else `<REPO_ROOT>/graphify-out/graph.json`) exists on disk, OR `.specify/extensions.yml` has `speckit-graph` (`command: speckit.graph`) enabled. Initialize/reconcile `.specify/.autoloop-state.json` via `Initialize-AutoloopState` (`-CurrentCodeFingerprint $ws.code_fingerprint -OpenCount $ws.open_count`) or `autoloop_init_state` (`--code-fingerprint` / `--open-count`) with `-Fast`/`--fast` & `-Graph`/`--graph`:
   - Stop/warn if active (`running`/`awaiting_confirmation`) state belongs to a **different** `feature_dir` without `--reset`.
   - When resuming `"awaiting_confirmation"` for active `FEATURE_DIR`, init keeps `"awaiting_confirmation"` (jumping to **Phase B**) **ONLY** if `ws.code_fingerprint == confirmed_code_fingerprint` AND `ws.open_count == 0`; otherwise init resets to `status: "running"`, `consecutive_clean_audits: 0`, `confirmed_code_fingerprint: null` to run Phase A.
4. Register specialist subagents once (Antigravity: `define_subagent` for `speckit-implementer` with `EnableWriteTools=true` when `impl_mode == "single"`, and `speckit-converge-auditor` with `EnableWriteTools=false`, using prompts in [autoloop-protocol.md § 5](./references/autoloop-protocol.md)). Update progress UI if available.

---

## Alternating 3-Agent Execution Loop

While loop status is `"running"` or `"awaiting_confirmation"` (at iteration `k = current_iteration`):

### Phase A — Isolated Implement Pass (Skipped During Confirmation Passes)

- **If `status == "awaiting_confirmation"`**: Capture `ws = Get-AutoloopWorkspaceStatus` / `autoloop_workspace_status`. Skip Phase A **ONLY** when `ws.code_fingerprint == confirmed_code_fingerprint` AND `ws.open_count == 0` (set `OpenBefore = OpenAfterImplement = ws.open_task_ids`, `CodeFingerprintBefore = CodeFingerprintAfter = ws.code_fingerprint`, then jump to **Phase B**); otherwise reset state to `status: "running"`, `consecutive_clean_audits: 0`, `confirmed_code_fingerprint: null` and run Phase A below.
- **Otherwise (`status == "running"`)**:
  1. **Capture Pre-Implement Snapshot**: Run `Get-AutoloopWorkspaceStatus` / `autoloop_workspace_status` on `TASKS` -> record `OpenBefore` and `CodeFingerprintBefore`.
  2. **Pre-Phase-A Graph Impact Cache (`graph_enabled == true`, [autoloop-protocol.md § 4.1](./references/autoloop-protocol.md))**:
     - **Crash/Resume Guard**: If `impl_mode == "team"` and `.specify/.team-implement-state.json` exists for `FEATURE_DIR` with any uncompleted/resumable wave (`dispatched`, `integrated`, `verified`), defer overwriting `IMPACT_REPORT` until resuming waves reach `completed` (preserving `Resolve-WaveVerifiedResume`).
     - Otherwise run `Get-AutoloopGraphImpactDecision` / `autoloop_graph_impact_decision` (loop `2+` re-runs ONLY when `--team`, `>= 2` open `[P]` tasks, and `code_tasks_sha256` mismatches): on `reuse`, keep existing `IMPACT_REPORT`; on `run_impact`, run `/speckit-graph impact` (`tasks.md` strictly **Read-Only**, never `--apply`; on Priority 3 no-backend notice continue normally), then stamp `current_hash` via `Set-AutoloopImpactReportHash` / `autoloop_stamp_impact_hash`. Pass `IMPACT_REPORT` to Phase A.
  3. **Iteration-1 Zero-Open-Task Fast-Forward**: If `k == 1` and `OpenBefore` is empty (`0` open `- [ ]` tasks), log that Phase A is skipped on Iteration 1, set `OpenAfterImplement = []`, `CodeFingerprintAfter = CodeFingerprintBefore`, and jump to Step 5 (**Controller Verification Gate**) -> **Phase B**.
  4. **Delegate Open `- [ ]` Tasks**:
     - Dispatch `hooks.before_implement` (+ `hooks.before_team_implement` when `impl_mode == "team"`).
     - **If `impl_mode == "single"` (Default)**: Spawn a **fresh `speckit-implementer` subagent** (Prompt Template A in [autoloop-protocol.md § 5](./references/autoloop-protocol.md)) with absolute artifact paths and `REPO_ROOT`. On blocking failure, persist `status: "halted"`, `halt_reason: "implement_blocked"`, dispatch `hooks.after_autoloop`, emit the Completion Report, and **STOP**.
     - **If `impl_mode == "team"` (`--team`)**: Execute open `- [ ]` tasks via `/speckit-team-implement` (collision-free waves, `.specify/.team-implement-state.json`, `WAVE_BASE_SHA`, merge-before-review, SHA-256 reviewer guard, Orchestrator-only `[X]`). On failure after 3 fix rounds, persist `status: "halted"`, `halt_reason: "team_wave_blocked"`, dispatch `hooks.after_autoloop`, emit the Completion Report, and **STOP**.
     - Dispatch `hooks.after_implement` (+ `hooks.after_team_implement` when `impl_mode == "team"`).
  5. **Controller Objective Build / Lint / Typecheck / Test Gate**: Execute configured build, typecheck, lint, and test commands (`PYTHONDONTWRITEBYTECODE=1` + temp cache dirs). Record `CONTROLLER_VERIFICATION_GATE` (`"PASS (<commands>)"` or failing command + output).
  6. **Capture Post-Implement Snapshot**: Re-run `Get-AutoloopWorkspaceStatus` / `autoloop_workspace_status` -> record `OpenAfterImplement` and `CodeFingerprintAfter`.

### Phase B — Fresh Blind Converge Audit (`/speckit-converge` + SHA-256 Guard + Bridge Rule 3)

1. **Pre-Audit SHA-256 Guard**: Capture `PreAudit = Get-AutoloopWorkspaceStatus` / `autoloop_workspace_status` (`code_fingerprint`, `tasks_sha256`, `checklists_sha256`, `impact_report_sha256`).
2. **Dispatch Brand-New Blind `speckit-converge-auditor` Subagent**:
   - Dispatch `hooks.before_converge`.
   - Spawn a **BRAND-NEW `speckit-converge-auditor`** instance (Prompt Template B in [autoloop-protocol.md § 5](./references/autoloop-protocol.md)) — **NEVER** reuse a previous auditor's conversation, **NEVER** pass Phase A reports/diffs/history, and **NEVER** reveal whether this is a primary or confirmation pass.
   - Pass ONLY: `REPO_ROOT`, `SPEC`, `PLAN`, `TASKS`, `DATA_MODEL` (if present), `CONTRACTS` (if present), `CONSTITUTION` (if present), and `CONTROLLER_VERIFICATION_GATE` (auditor stays cold-start against canonical Spec Kit artifacts and MUST NEVER invoke `/speckit-graph` or `graphify` CLI or touch `graphify-out/`).
   - Auditor MUST build the complete Intent Inventory (`FR-###`, buildable `SC-###`, `US#/AC#`, **`Edge Cases`**, `plan.md` decisions/touch-points, `data-model.md` canonical `Entity.field` constraints, `contracts/`, `constitution.md` MUST/SHOULD, and every `T###` task regardless of `[X]`), produce the item-by-item **`file:line` Traceability Evidence Matrix**, and emit structured `Convergence Findings` with 4-field canonical keys (`<gap-type>|<severity>|<source-ref>|<gap-key>`).
3. **Post-Audit SHA-256 Non-Mutation Verification**:
   - Re-run `PostAudit = Get-AutoloopWorkspaceStatus` / `autoloop_workspace_status`.
   - If any of `(code_fingerprint, tasks_sha256, checklists_sha256, impact_report_sha256)` differs from `PreAudit`: persist `status: "halted"`, `halt_reason: "audit_mutation_violation"`, dispatch `hooks.after_autoloop`, emit the Completion Report, and **HALT** immediately!
4. **Controller Non-Dismissal Check, Rule 3 Deduplication & Append-Only `tasks.md` Update**:
   - Output the Auditor's findings table under `### [Iteration k/M — Primary|Confirmation Audit] Convergence Findings` (including summary metrics and any objective-proof drop log).
   - If `CONTROLLER_VERIFICATION_GATE` failed, ensure at least one actionable `Finding` covers every failing build/lint/test check — `ConvergeOutcome` **CANNOT** be `converged` while build/tests fail.
   - **Mandatory Pre-Write Open `- [ ]` Deduplication (Bridge Rule 3)**: Scan all unchecked `- [ ]` tasks across every phase of `tasks.md` (never treat `[X]` as covering an active gap). Exclude findings whose `source-ref` and remediation scope are already tracked by an open `- [ ]` task, recording covering task IDs.
   - Apply the matching mutually exclusive outcome branch (strictly **APPEND-ONLY**):
     - **`converged`** (`0` actionable findings, `CONTROLLER_VERIFICATION_GATE == PASS`, and `0` open `- [ ]` tasks): leave `tasks.md` **0-byte unchanged**.
     - **`tasks_appended`** (`1+` net-new findings after deduplication): append `## Phase N: Convergence` (`N = max_phase_num + 1`) at the bottom of `tasks.md` with zero-padded `- [ ] T{M+1:03d} <imperative description> per <source-ref> (<gap-type>)` items (`CRITICAL` / constitution violations first). Never rewrite, renumber, reorder, or delete existing tasks.
     - **`open_tasks_pending`** (`1+` actionable gaps remain and all are covered by existing open `- [ ]` tasks): leave `tasks.md` **0-byte unchanged**, explicitly list covering open task IDs, and **NEVER** report `converged`.
   - Dispatch `hooks.after_converge`, **suppressing/deferring any `speckit-graph` entry** (`extension == "speckit-graph"` or `command == "speckit.graph"`) until Phase C declares `✅ Converged` (while still dispatching unrelated `after_converge` hooks normally).
5. **Capture Post-Converge Snapshot & 4-Field `FindingSignatures`**:
   - Re-run `Get-AutoloopWorkspaceStatus` / `autoloop_workspace_status` -> record `OpenAfterConverge` and `CodeFingerprintAfter` (re-check `code_fingerprint` on confirmation passes so any external code change is caught!).
   - Build `FindingSignatures` as canonical 4-field `<gap-type>|<severity>|<source-ref>|<gap-key>` strings (`[]` when `converged`).

### Phase C — Deterministic Confirmation Gate & Circuit-Breaker Transition

Run `Step-AutoloopState` (PowerShell) or `autoloop_step_state` (Bash) from [autoloop-protocol.md § 4](./references/autoloop-protocol.md):

| Decision Returned | Action |
| :--- | :--- |
| **`confirm_required`** | Clean primary audit (`1 / required_confirmations` on `confirmed_code_fingerprint`). **Do NOT declare `✅ Converged` yet!** Immediately loop back to **Phase A (skipped)** -> **Phase B** to spawn a **2nd brand-new blind `speckit-converge-auditor`** (zero knowledge of Pass 1's verdict). If Pass 2 finds any missed gap, it automatically appends tasks and advances to Iteration `k + 1` Phase A! |
| **`converged`** | Verified by `required_confirmations` consecutive independent blind audits on the exact same `code_fingerprint` with green build/tests and `0` open tasks. Exit loop, run `hooks.after_autoloop`, emit **`✅ Converged — the implementation satisfies the spec, plan, and tasks.`**, and (at most once) if `graph_enabled == true` or `hooks.after_converge` deferred `speckit-graph`, trigger the single `/speckit-graph sync` suggestion/confirmation step (requiring explicit user approval before calling `remember` or updating `graphify-out/`). |
| **`halt:human_decision_required`** | Exit loop, run `hooks.after_autoloop`, list every `unrequested` finding and evidence, and ask the user whether to amend `spec.md`/`plan.md` or authorize removal. |
| **`halt:stalled_no_progress`** | Exit loop, run `hooks.after_autoloop`, report stuck open `- [ ]` task IDs (`0` completed and `0` code change in Phase A) and root blocker. |
| **`halt:repeated_findings_oscillation`** | Exit loop, run `hooks.after_autoloop`, report the exact stubborn `<gap-type>|<severity>|<source-ref>|<gap-key>` signatures repeated across prior iterations. |
| **`halt:max_iterations_reached`** | Exit loop, run `hooks.after_autoloop`, list remaining open `- [ ]` tasks, and show how to resume (`/speckit-autoloop --max-iterations <higher-N>` or `/speckit-autoloop --team`). |
| **`continue`** | Advance immediately to **Iteration `k + 1` -> Phase A** with a fresh Implementer agent to complete the open / newly appended `## Phase N: Convergence` tasks. |

*(NEVER run or prompt `/speckit-graph sync` between iterations — only once after Phase C returns `converged`.)*

---

## Mandatory Post-Execution Hooks

Check `.specify/extensions.yml` for `hooks.after_autoloop` using standard Spec Kit rules (report invalid YAML; ignore `enabled: false`; skip non-empty `condition`; map `.` -> `-`; invoke `optional: false` via `EXECUTE_COMMAND: {command}` and wait; display `optional: true`), reporting final outcome (`converged` or `halted:<halt_reason>`) first.

---

## Completion Report

Summarize in the user's language:
1. **Final Status**: **`✅ Converged — the implementation satisfies the spec, plan, and tasks.`** (`consecutive_clean_audits / required_confirmations` blind audits) or **`⚠️ Halted (<halt_reason>)`**.
2. **Configuration**: `FEATURE_DIR`, `impl_mode` (`single` or `team`), `graph_enabled`, confirmation mode (`2-pass` or `--fast`), and iterations (`executed / max_iterations`).
3. **Per-Pass Summary Table**:

   ```text
   | Iter | Pass | Open Before | Done (A) | Build/Test | Changed | Outcome | Added (B) | Decision |
   |------|------|-------------|----------|------------|---------|---------|-----------|----------|
   | 1 | primary | 6 | 6 | PASS | Yes | tasks_appended | 2 (T007, T008) | continue |
   | 2 | primary | 2 | 2 | PASS | Yes | converged | 0 | confirm_required |
   | 2 | confirmation | 0 | 0 (skipped) | PASS | No | converged | 0 | converged |
   ```

4. **Next Steps**: remaining open tasks (if halted) or PR/review readiness + single `/speckit-graph sync` confirmation status (if converged).

---

## Done When

- [ ] Upfront gates (`check-prerequisites`, read-only `checklists/`, stack ignore files, `.gitignore` for runtime state, `graph_enabled` check, `hooks.before_autoloop`) completed
- [ ] Pure Controller isolated coding in fresh Phase A implementer (`--team` or `single`) and auditing in brand-new blind Phase B `speckit-converge-auditor` instances with SHA-256 non-mutation guard (`code_fingerprint`, `tasks_sha256`, `checklists_sha256`, `impact_report_sha256`) and Build/Test Gate
- [ ] Loop terminated on **`✅ Converged`** (after `required_confirmations` clean blind audits on unchanged `code_fingerprint` with `0` open tasks) or a safety circuit breaker, with `hooks.after_converge` `speckit-graph` suppressed until convergence and at most one post-convergence `sync` confirmation
- [ ] `hooks.after_autoloop` dispatched and per-pass Completion Report presented
