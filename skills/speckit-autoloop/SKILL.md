---
name: "speckit-autoloop"
description: "Closed-loop 3-agent autonomous Spec Kit controller (Pure Loop Controller + Fresh Implementer + Fresh Blind Convergence Auditor) that alternates /speckit-implement (or /speckit-team-implement with --team) and cold-start /speckit-converge with a default 2-pass confirmation gate until '✅ Converged' or a safety circuit-breaker triggers. Use when the user invokes /speckit-autoloop or asks to alternate/loop implement and converge automatically until converged."
compatibility: "Cross-platform (PowerShell 7+ / Windows PowerShell 5.1 [deprecated], macOS/Linux Bash, or Python --script py) and multi-agent compatible (Antigravity, Codex CLI, Claude Code, Cursor, Copilot)"
metadata:
  author: "spec-kit-teamwork-extension"
  extends: "github-spec-kit"
  version: "1.7.2"
---

## User Input

```text
$ARGUMENTS
```

You **MUST** consider the user input before proceeding (if not empty). Always communicate in the user's language (e.g., Vietnamese or English).

### Supported Flags & Directives in `$ARGUMENTS`

| Option / Directive | Default | Behavior |
| :--- | :--- | :--- |
| *(none)* | `single`, 2-pass | Phase A spawns fresh `speckit-implementer` (`/speckit-implement`); Phase B runs brand-new blind `speckit-converge-auditor` with `required_confirmations = 2`. |
| `--team` *(or teamwork)* | Off | Phase A runs `/speckit-team-implement` (collision-free waves, parallel workers, `speckit-reviewer` SHA-256 guard). |
| `--max-iterations <N>` *(or `--max-rounds <N>`)* | `5` | Max `Implement <-> Converge` iterations (`1 <= N <= 20`; reject invalid values). Confirmation passes do **not** consume a slot. |
| `--fast` | Off | Sets `required_confirmations = 1` (exits on 1st clean blind audit). |
| `--graph` | Auto if `graph.json` or enabled `speckit-graph` hook | Enables `graph_enabled`: pre-Phase A `/speckit-graph impact` (read-only `tasks.md`) via zero-token `code_tasks_sha256` cache; loop `2+` re-runs only with `--team` + `>= 2` `[P]` tasks; single `/speckit-graph sync` prompt only after `✅ Converged`. |
| `--reset` | Off | Ignores prior `.specify/.autoloop-state.json` and restarts at Iteration `1`. |

---

## Goal & 3-Agent Separation of Powers

Eliminate author confirmation bias, shallow self-audits, and context fatigue via **3 distinct roles** (multi-provider mappings & specialist prompts in [autoloop-protocol.md § 5](./references/autoloop-protocol.md)):

1. **Role 1 — Pure Loop Controller (You / Main Agent)**:
   - **NEVER edit application source code or tests directly** when subagent delegation is available.
   - Exclusively owns `.specify/.autoloop-state.json`, workspace/non-mutation SHA-256 snapshots, the objective **Build/Lint/Typecheck/Test Gate**, strictly **APPEND-ONLY** `## Phase N: Convergence` writes to `tasks.md`, and deterministic circuit-breaker transitions.
   - **Controller Non-Dismissal Rule (CRITICAL)**: NEVER filter, downgrade, or dismiss any `Finding` from `speckit-converge-auditor` based on Phase A reports or intuition. Drop a finding ONLY if you read the cited file on disk and prove with literal `file:line` content that the auditor hallucinated a nonexistent symbol/line — and log every drop in the iteration report.
2. **Role 2 — Fresh Implementer (`speckit-implementer` in `single` mode, or `/speckit-team-implement` in `--team` mode)**:
   - Spawned fresh per iteration with write/test permissions; executes only unchecked `- [ ]` tasks, runs local tests, and marks completed tasks `- [X]`. NEVER runs `/speckit-converge` or declares `✅ Converged`.
3. **Role 3 — Fresh Blind Convergence Auditor (`speckit-converge-auditor`)**:
   - Spawned as a **BRAND-NEW read-only conversation** on every audit and confirmation pass (NEVER reused via `send_message`!).
   - **Strictly Blind to Phase A**: NEVER receives Phase A summaries, implementer claims, `git diff`, prior history, or whether a previous pass succeeded. Audits disk state against `spec.md` + `Edge Cases`, `plan.md`, `tasks.md` (every `T###` regardless of `[X]`), `data-model.md` (`Entity.field` constraints), `contracts/`, and `constitution.md` using a mandatory `file:line` Traceability Evidence Matrix.
   - **SHA-256 Non-Mutation Guard**: Controller checks `(code_fingerprint, tasks_sha256, checklists_sha256, impact_report_sha256)` before and after every audit; any mismatch immediately halts (`audit_mutation_violation`).

*(Single-agent runtimes without subagents: finish Phase A, discard assumptions, run the Build/Test Gate, and perform cold-start disk re-reads using Prompt B's Evidence Matrix for both passes.)*

**Additional Non-Negotiable Constraints**:
- **Never Falsely Report `✅ Converged`**: `[X]` checkboxes and implementer claims are NOT evidence. Under `open_tasks_pending`, leave `tasks.md` **0-byte unchanged** and NEVER report `converged`.
- **Human Safety on `unrequested` Extra Code**: Phase A MUST NEVER auto-delete pre-existing user code solely for an `unrequested` convergence task without explicit consent; Circuit Breaker 1 pauses for user approval.
- **Constitution Authority**: When `.specify/memory/constitution.md` exists and is filled, `MUST` violations are `CRITICAL` and prioritized first.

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

Inspect `.specify/integration.json` (`integration_settings.<integration>.script`: `"ps"`, `"sh"`, or `"py"`) or `.specify/scripts/{powershell,bash,python}/`, run once from repo root, and parse JSON for absolute `FEATURE_DIR` and `AVAILABLE_DOCS`:
- **PowerShell**: `.specify/scripts/powershell/check-prerequisites.ps1 -Json -RequireSpec -RequireTasks -IncludeTasks`
- **Bash / POSIX**: `.specify/scripts/bash/check-prerequisites.sh --json --require-spec --require-tasks --include-tasks`
- **Python (`--script py`)** *(prefer `.venv` Python; `python` on Windows, `python3` on POSIX)*: `python3 .specify/scripts/python/check_prerequisites.py --json --require-spec --require-tasks --include-tasks`

Derive absolute paths:
- `SPEC = FEATURE_DIR/spec.md`, `PLAN = FEATURE_DIR/plan.md`, `TASKS = FEATURE_DIR/tasks.md`
- `DATA_MODEL = FEATURE_DIR/data-model.md` (optional — canonical `Entity.field` constraints)
- `CONTRACTS = FEATURE_DIR/contracts` (optional — API/interface schemas)
- `GRAPH_CONTEXT = FEATURE_DIR/graph-context.md`, `IMPACT_REPORT = FEATURE_DIR/impact-report.md` (optional — passed to Phase A when present)
- `CONSTITUTION = .specify/memory/constitution.md` (if present and not an unfilled template)

If `spec.md`, `plan.md`, or `tasks.md` is missing, **STOP** immediately naming `/speckit-specify`, `/speckit-plan`, or `/speckit-tasks`.

### 2. Enforce Read-Only Checklists Gate (Once Upfront)

If `FEATURE_DIR/checklists/` exists: scan all `.md` files **read-only** (NEVER modify checklists), count total/checked/unchecked items, and print the status table. If any item is unchecked (`✗ FAIL`), **STOP once before Iteration 1** and ask: *"Some checklists have unchecked items. Do you want to proceed with autoloop anyway? (yes/no)"*. Halt if declined; once approved (or all pass), do not re-prompt unless a checklist changes externally.

### 3. Project Ignore Files, Runtime `.gitignore` Preflight & State Initialization

1. Verify/create stack ignore files matching `plan.md` once upfront.
2. In Git repos, run [autoloop-protocol.md § 2](./references/autoloop-protocol.md) so `.specify/.autoloop-state.json` (plus `.specify/.team-implement-state.json` and `.specify/.worktrees/` for `--team`) is untracked and passes `git check-ignore -q`.
3. Read [autoloop-protocol.md](./references/autoloop-protocol.md) and capture initial `ws = Get-AutoloopWorkspaceStatus` / `autoloop_workspace_status`. Set `graph_enabled = true` if `--graph` is passed, OR `<GRAPH_PATH>` (`$GRAPHIFY_OUT/graph.json` when non-empty & not `.`/`..`, else `<REPO_ROOT>/graphify-out/graph.json`) exists, OR `.specify/extensions.yml` has `speckit-graph` (`command: speckit.graph`) enabled. Initialize `.specify/.autoloop-state.json` via `Initialize-AutoloopState` (`-CurrentCodeFingerprint $ws.code_fingerprint -OpenCount $ws.open_count`) or `autoloop_init_state` (`--code-fingerprint` / `--open-count`) with `-Fast`/`--fast` & `-Graph`/`--graph`:
   - Stop/warn if active (`running`/`awaiting_confirmation`) state belongs to a different `feature_dir` without `--reset`.
   - When resuming `"awaiting_confirmation"` for active `FEATURE_DIR`, keep `"awaiting_confirmation"` (jumping to **Phase B**) **ONLY** if `ws.code_fingerprint == confirmed_code_fingerprint` AND `ws.open_count == 0`; otherwise reset to `status: "running"`, `consecutive_clean_audits: 0`, `confirmed_code_fingerprint: null` for Phase A.
4. Register specialist subagents once (Antigravity: `define_subagent` for `speckit-implementer` with `EnableWriteTools=true` when `impl_mode == "single"`, and `speckit-converge-auditor` with `EnableWriteTools=false`, per [autoloop-protocol.md § 5](./references/autoloop-protocol.md)). Update progress UI if available.

---

## Alternating 3-Agent Execution Loop

While status is `"running"` or `"awaiting_confirmation"` (at iteration `k = current_iteration`):

### Phase A — Isolated Implement Pass (Skipped During Confirmation Passes)

- **If `status == "awaiting_confirmation"`**: Re-capture `ws`. Skip Phase A **ONLY** if `ws.code_fingerprint == confirmed_code_fingerprint` AND `ws.open_count == 0` (set `OpenBefore = OpenAfterImplement = ws.open_task_ids`, `CodeFingerprintBefore = CodeFingerprintAfter = ws.code_fingerprint`, jump to **Phase B**); else reset state to `"running"` (`consecutive_clean_audits: 0`, `confirmed_code_fingerprint: null`) and execute Phase A below.
- **Otherwise (`status == "running"`)**:
  1. **Pre-Implement Snapshot**: Capture `OpenBefore` and `CodeFingerprintBefore` via `Get-AutoloopWorkspaceStatus` / `autoloop_workspace_status` on `TASKS`.
  2. **Pre-Phase-A Graph Impact Cache (`graph_enabled == true`, [autoloop-protocol.md § 4.1](./references/autoloop-protocol.md))**:
     - **Crash/Resume Guard**: If `impl_mode == "team"` and `.specify/.team-implement-state.json` has any resumable wave (`dispatched`, `integrated`, `verified`) for `FEATURE_DIR`, defer overwriting `IMPACT_REPORT` until those waves reach `completed` (preserving `Resolve-WaveVerifiedResume`).
     - Otherwise run `Get-AutoloopGraphImpactDecision` / `autoloop_graph_impact_decision` (loop `2+` re-runs ONLY with `--team`, `>= 2` open `[P]` tasks, and `code_tasks_sha256` mismatch): on `reuse`, keep `IMPACT_REPORT`; on `run_impact`, run `/speckit-graph impact` (`tasks.md` strictly **Read-Only**, never `--apply`; on Priority 3 no-backend notice continue normally), then stamp `current_hash` via `Set-AutoloopImpactReportHash` / `autoloop_stamp_impact_hash`. Pass `IMPACT_REPORT` to Phase A.
  3. **Iteration-1 Zero-Open-Task Fast-Forward**: If `k == 1` and `OpenBefore` is empty (`0` open `- [ ]` tasks), log Phase A skipped, set `OpenAfterImplement = []`, `CodeFingerprintAfter = CodeFingerprintBefore`, and jump to Step 5 (**Build/Test Gate**) -> **Phase B**.
  4. **Delegate Open `- [ ]` Tasks**:
     - Dispatch `hooks.before_implement` (+ `hooks.before_team_implement` when `impl_mode == "team"`).
     - **`single` (Default)**: Spawn a fresh `speckit-implementer` (Prompt A in [autoloop-protocol.md § 5](./references/autoloop-protocol.md)) with absolute artifact paths and `REPO_ROOT`. On blocking failure, persist `status: "halted"`, `halt_reason: "implement_blocked"`, run `hooks.after_autoloop`, emit Completion Report, and **STOP**.
     - **`team` (`--team`)**: Run `/speckit-team-implement` (collision-free waves, `.specify/.team-implement-state.json`, `WAVE_BASE_SHA`, merge-before-review, SHA-256 reviewer guard, Orchestrator-only `[X]`). On failure after 3 fix rounds, persist `status: "halted"`, `halt_reason: "team_wave_blocked"`, run `hooks.after_autoloop`, emit Completion Report, and **STOP**.
     - Dispatch `hooks.after_implement` (+ `hooks.after_team_implement` when `impl_mode == "team"`).
  5. **Controller Verification Gate**: Run configured build, typecheck, lint, and test commands (`PYTHONDONTWRITEBYTECODE=1` + temp caches). Record `CONTROLLER_VERIFICATION_GATE` (`"PASS (<commands>)"` or failing output).
  6. **Post-Implement Snapshot**: Re-run workspace status -> record `OpenAfterImplement` and `CodeFingerprintAfter`.

### Phase B — Fresh Blind Converge Audit (`/speckit-converge` + SHA-256 Guard + Bridge Rule 3)

1. **Pre-Audit SHA-256 Guard**: Capture `PreAudit` (`code_fingerprint`, `tasks_sha256`, `checklists_sha256`, `impact_report_sha256`).
2. **Dispatch Brand-New Blind `speckit-converge-auditor`**:
   - Dispatch `hooks.before_converge`.
   - Spawn a **BRAND-NEW `speckit-converge-auditor`** (Prompt B in [autoloop-protocol.md § 5](./references/autoloop-protocol.md)) — NEVER reuse prior auditors, NEVER pass Phase A reports/diffs/history, and NEVER reveal primary vs confirmation pass.
   - Pass ONLY: `REPO_ROOT`, `SPEC`, `PLAN`, `TASKS`, `DATA_MODEL`, `CONTRACTS`, `CONSTITUTION` (when present), and `CONTROLLER_VERIFICATION_GATE` (auditor MUST NEVER invoke `/speckit-graph` or `graphify` CLI or touch `graphify-out/`).
   - Auditor MUST inspect the full Intent Inventory (`FR-###`, buildable `SC-###`, `US#/AC#`, **`Edge Cases`**, `plan.md`, `data-model.md` `Entity.field` constraints, `contracts/`, `constitution.md`, every `T###` regardless of `[X]`), produce the `file:line` Traceability Evidence Matrix, and emit `Convergence Findings` with 4-field keys (`<gap-type>|<severity>|<source-ref>|<gap-key>`).
3. **Post-Audit SHA-256 Verification**: Re-capture `PostAudit`. If any of `(code_fingerprint, tasks_sha256, checklists_sha256, impact_report_sha256)` changed, persist `status: "halted"`, `halt_reason: "audit_mutation_violation"`, run `hooks.after_autoloop`, emit Completion Report, and **HALT** immediately!
4. **Controller Non-Dismissal, Bridge Rule 3 Deduplication & Append-Only `tasks.md` Update**:
   - Print Auditor findings under `### [Iteration k/M — Primary|Confirmation Audit] Convergence Findings` (including metrics and any objective-proof drop log).
   - If `CONTROLLER_VERIFICATION_GATE` failed, ensure a `Finding` covers each failure — `ConvergeOutcome` **CANNOT** be `converged` while build/tests fail.
   - **Pre-Write Open `- [ ]` Deduplication (Bridge Rule 3)**: Scan all open `- [ ]` tasks across every phase (never treat `[X]` as covering an active gap). Exclude findings already covered by an open `- [ ]` task and record covering IDs.
   - Apply one mutually exclusive branch (strictly **APPEND-ONLY**):
     - **`converged`** (`0` findings, `CONTROLLER_VERIFICATION_GATE == PASS`, `0` open `- [ ]` tasks): leave `tasks.md` **0-byte unchanged**.
     - **`tasks_appended`** (`1+` net-new findings): append `## Phase N: Convergence` (`N = max_phase_num + 1`) with zero-padded `- [ ] T{M+1:03d} <imperative description> per <source-ref> (<gap-type>)` items (`CRITICAL` / constitution violations first). Never rewrite, renumber, reorder, or delete existing tasks.
     - **`open_tasks_pending`** (`1+` gaps, all covered by existing open `- [ ]` tasks): leave `tasks.md` **0-byte unchanged**, list covering task IDs, and **NEVER** report `converged`.
   - Dispatch `hooks.after_converge`, **suppressing/deferring any `speckit-graph` entry** (`extension == "speckit-graph"` or `command == "speckit.graph"`) until Phase C declares `✅ Converged` (dispatching unrelated `after_converge` hooks normally).
5. **Post-Converge Snapshot & `FindingSignatures`**: Re-run workspace status -> record `OpenAfterConverge` and `CodeFingerprintAfter` (catching any external edits during confirmation passes), and build canonical 4-field `<gap-type>|<severity>|<source-ref>|<gap-key>` `FindingSignatures` (`[]` when `converged`).

### Phase C — Deterministic Confirmation Gate & Circuit-Breaker Transition

Run `Step-AutoloopState` (PowerShell) or `autoloop_step_state` (Bash) from [autoloop-protocol.md § 4](./references/autoloop-protocol.md):

| Decision Returned | Action |
| :--- | :--- |
| **`confirm_required`** | Clean primary audit (`1 / required_confirmations` on `confirmed_code_fingerprint`). **Do NOT declare `✅ Converged` yet!** Loop immediately to **Phase A (skipped)** -> **Phase B** with a **2nd brand-new blind `speckit-converge-auditor`** (zero knowledge of Pass 1). Any missed gap appends tasks and advances to Iteration `k + 1` Phase A. |
| **`converged`** | Verified by `required_confirmations` consecutive blind audits on unchanged `code_fingerprint` with green build/tests and `0` open tasks. Exit loop, run `hooks.after_autoloop`, emit **`✅ Converged — the implementation satisfies the spec, plan, and tasks.`**, and (at most once) if `graph_enabled == true` or `hooks.after_converge` deferred `speckit-graph`, trigger the single `/speckit-graph sync` confirmation step (explicit user approval required before `remember` or updating `graphify-out/`). |
| **`halt:human_decision_required`** | Exit loop, run `hooks.after_autoloop`, list `unrequested` findings + evidence, and ask user whether to amend `spec.md`/`plan.md` or authorize removal. |
| **`halt:stalled_no_progress`** | Exit loop, run `hooks.after_autoloop`, report stuck open `- [ ]` IDs (`0` completed and `0` code change in Phase A) and root blocker. |
| **`halt:repeated_findings_oscillation`** | Exit loop, run `hooks.after_autoloop`, report exact repeated `<gap-type>|<severity>|<source-ref>|<gap-key>` signatures across prior iterations. |
| **`halt:max_iterations_reached`** | Exit loop, run `hooks.after_autoloop`, list open `- [ ]` tasks, and show resume flags (`/speckit-autoloop --max-iterations <higher-N>` or `--team`). |
| **`continue`** | Advance immediately to **Iteration `k + 1` -> Phase A** with a fresh Implementer for remaining/appended tasks. |

*(NEVER run or prompt `/speckit-graph sync` between iterations — only once after Phase C returns `converged`.)*

---

## Mandatory Post-Execution Hooks

Check `.specify/extensions.yml` for `hooks.after_autoloop` using the same Spec Kit hook rules as Pre-Execution Check #2, reporting final outcome (`converged` or `halted:<halt_reason>`) first.

---

## Completion Report

Summarize in the user's language:
1. **Final Status**: **`✅ Converged — the implementation satisfies the spec, plan, and tasks.`** (`consecutive_clean_audits / required_confirmations` blind audits) or **`⚠️ Halted (<halt_reason>)`**.
2. **Configuration**: `FEATURE_DIR`, `impl_mode`, `graph_enabled`, confirmation mode (`2-pass` / `--fast`), iterations (`executed / max_iterations`).
3. **Per-Pass Summary Table**:

   ```text
   | Iter | Pass | Open Before | Done (A) | Build/Test | Changed | Outcome | Added (B) | Decision |
   |------|------|-------------|----------|------------|---------|---------|-----------|----------|
   | 1 | primary | 6 | 6 | PASS | Yes | tasks_appended | 2 (T007, T008) | continue |
   | 2 | primary | 2 | 2 | PASS | Yes | converged | 0 | confirm_required |
   | 2 | confirmation | 0 | 0 (skipped) | PASS | No | converged | 0 | converged |
   ```

4. **Next Steps**: remaining open tasks (if halted) or — when converged (never suggesting further implementation) — PR readiness, single `/speckit-graph sync` confirmation status, and optional read-only `/speckit-qa` (e.g., `/speckit-qa` or `/speckit-qa dogfood "<task>"`) verification.

---

## Done When

- [ ] Upfront gates (`check-prerequisites`, read-only `checklists/`, ignore files, `.gitignore`, `graph_enabled`, `hooks.before_autoloop`) completed
- [ ] Fresh Phase A implementer and brand-new blind Phase B `speckit-converge-auditor` executed with SHA-256 non-mutation guard (`code_fingerprint`, `tasks_sha256`, `checklists_sha256`, `impact_report_sha256`) and Build/Test Gate
- [ ] Terminated on **`✅ Converged`** (unchanged `code_fingerprint`, `0` open tasks) or a safety circuit breaker, with `hooks.after_converge` `speckit-graph` deferred until convergence and at most one `/speckit-graph sync` confirmation
- [ ] `hooks.after_autoloop` dispatched and Completion Report presented
