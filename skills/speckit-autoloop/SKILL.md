---
name: "speckit-autoloop"
description: "Closed-loop autonomous Spec Kit controller that alternates running /speckit-implement (or /speckit-team-implement with --team) and /speckit-converge until the feature reaches '✅ Converged' or a safety circuit-breaker triggers. Use when the user invokes /speckit-autoloop or asks to alternate/loop implement and converge automatically until converged."
compatibility: "Cross-platform (PowerShell 7+ / Windows PowerShell 5.1 [deprecated], macOS/Linux Bash, or Python --script py) and multi-agent compatible (Antigravity, Codex CLI, Claude Code, Cursor, Copilot)"
metadata:
  author: "spec-kit-teamwork-extension"
  extends: "github-spec-kit"
  version: "1.5.0"
---

## User Input

```text
$ARGUMENTS
```

You **MUST** consider the user input before proceeding (if not empty). Always communicate with the user in their language (e.g., Vietnamese or English).

### Supported Flags & Directives in `$ARGUMENTS`

| Option / Directive | Default | Behavior |
| :--- | :--- | :--- |
| *(none)* | `single` | Phase A executes `/speckit-implement` (single-agent sequential execution of open `- [ ]` tasks). |
| `--team` *(or explicit teamwork request)* | Off | Phase A switches to `/speckit-team-implement` (multi-agent collision-free waves + independent `speckit-reviewer` with SHA-256 non-mutation verification). |
| `--max-iterations <N>` *(or `--max-rounds <N>`)* | `5` | Maximum full `Implement <-> Converge` iterations (`1 <= N <= 20`). Reject non-integer or `< 1` values clearly before starting. |
| `--reset` | Off | Ignores any prior `.specify/.autoloop-state.json` and starts fresh at Iteration `1`. |

---

## Goal & Operating Constraints

Run a deterministic, resumable **Closed-Loop Convergence Controller** that alternates:
- **Phase A — Implement Pass** (`/speckit-implement` by default, or `/speckit-team-implement` when `--team` is requested) to execute open `- [ ]` tasks and mark completed work `- [X]`, and
- **Phase B — Independent Converge Pass** (`/speckit-converge` + Bridge Rule 3 open `- [ ]` deduplication) to audit the actual codebase against `spec.md`, `plan.md`, `tasks.md`, and `.specify/memory/constitution.md`,

repeating automatically until the feature reaches **`✅ Converged`** (`0` actionable gaps and `0` open `- [ ]` tasks) or one of the four deterministic **Safety Circuit Breakers** halts cleanly.

**Non-Negotiable Constraints**:
1. **Strict Phase Separation**:
   - **Phase A (Implement)** writes application code, tests, ignore files, and updates completed tasks `- [ ]` -> `- [X]` in `tasks.md`. It MUST NOT edit `spec.md`, `plan.md`, or `checklists/*.md`.
   - **Phase B (Converge)** is strictly **APPEND-ONLY to `tasks.md`**. It MUST NEVER edit `spec.md`, `plan.md`, existing tasks, `checklists/*.md`, or application source code.
2. **Never Falsely Report `✅ Converged`**:
   - Completion checkboxes (`[X]`) and Phase A's own report are **NOT** evidence. Every Converge pass MUST inspect live code on disk against the full intent inventory.
   - When actionable findings remain and all are already covered by open `- [ ]` tasks (`open_tasks_pending`), leave `tasks.md` **0-byte unchanged** and **NEVER** report `converged` or `"✅ Converged"`.
3. **Human Safety on `unrequested` Extra Code**:
   - During Phase A, **NEVER** auto-delete pre-existing user code solely to satisfy an `unrequested` convergence task without explicit user authorization.
   - If Phase B finds that every remaining gap is `unrequested`, Circuit Breaker 1 pauses and asks the user whether to update `spec.md`/`plan.md` to justify keeping the code or explicitly approve removing it.
4. **Constitution Authority**:
   - If `.specify/memory/constitution.md` exists and is not an unfilled template, its `MUST` principles are non-negotiable; any violation is classified `CRITICAL` and prioritized first.

---

## Pre-Execution Checks

1. **Check for `.specify/` project structure (Cross-Platform Auto-Bootstrap)**:
   - If `.specify/` does not exist in the project root, initialize it using the shell/runtime matching the host OS:
     - **Windows (PowerShell — `pwsh` 7+ recommended; Windows PowerShell 5.1 is deprecated in Spec Kit v1.5.0)**:
       ```powershell
       $env:PATH = "$HOME\.local\bin;$env:PATH"; specify init --here --force --non-interactive --ignore-agent-tools --integration agy --script ps
       ```
     - **macOS / Linux (Bash / zsh)**:
       ```bash
       export PATH="$HOME/.local/bin:$PATH"; specify init --here --force --non-interactive --ignore-agent-tools --integration agy --script sh
       ```
     - **Cross-Platform Python (shell-independent)**:
       ```sh
       specify init --here --force --non-interactive --ignore-agent-tools --integration agy --script py
       ```

2. **Check for extension pre-hooks (`hooks.before_autoloop`)**:
   - Check if `.specify/extensions.yml` exists in the project root.
   - If it exists, read entries under `hooks.before_autoloop`.
   - If the YAML cannot be parsed or is invalid, do not skip silently: tell the user that `.specify/extensions.yml` could not be read (include the parser error) and that no hooks were checked, including any mandatory (`optional: false`) hooks registered there, then continue normally.
   - Filter out hooks where `enabled` is explicitly `false`. Treat hooks without an `enabled` field as enabled by default.
   - Do **not** evaluate hook `condition` expressions: execute only hooks with no/null/empty `condition`; skip hooks with a non-empty `condition`.
   - Replace dots (`.`) with hyphens (`-`) when constructing command names (e.g., `speckit.git.commit` -> `/speckit-git-commit`).
   - Emit and actually invoke mandatory hooks (`optional: false`) with `EXECUTE_COMMAND: {command}` and wait for completion before proceeding; display optional hooks (`optional: true`) as standard Spec Kit hook blocks.
   - If no hooks are registered or `.specify/extensions.yml` does not exist, skip silently.

---

## Upfront Setup (Run Once Before Iteration 1)

### 1. Resolve Feature Prerequisites (Cross-Platform Script Resolution)

Inspect `.specify/integration.json` (`integration_settings.<integration>.script`, i.e. `"ps"` vs `"sh"` vs `"py"`) or check `.specify/scripts/powershell/`, `.specify/scripts/bash/`, or `.specify/scripts/python/`, then run once from repo root and parse JSON for `FEATURE_DIR` and `AVAILABLE_DOCS` (all paths absolute):
- **PowerShell projects**:
  ```powershell
  .specify/scripts/powershell/check-prerequisites.ps1 -Json -RequireSpec -RequireTasks -IncludeTasks
  ```
- **Bash / POSIX projects**:
  ```bash
  .specify/scripts/bash/check-prerequisites.sh --json --require-spec --require-tasks --include-tasks
  ```
- **Python projects (`--script py`)** *(prefer `.venv/Scripts/python.exe` or `.venv/bin/python` if present; on Windows use `python` to avoid the Store `python3` alias stub, on macOS/Linux use `python3`)*:
  ```sh
  python3 .specify/scripts/python/check_prerequisites.py --json --require-spec --require-tasks --include-tasks
  ```
Derive absolute paths:
- `SPEC = FEATURE_DIR/spec.md`
- `PLAN = FEATURE_DIR/plan.md`
- `TASKS = FEATURE_DIR/tasks.md`
- `DATA_MODEL = FEATURE_DIR/data-model.md` (optional — canonical `Entity.field` constraints)
- `CONSTITUTION = .specify/memory/constitution.md` (if present and not an unfilled template)

If `spec.md`, `plan.md`, or `tasks.md` is missing, **STOP** immediately with an actionable message naming `/speckit-specify`, `/speckit-plan`, or `/speckit-tasks`.

### 2. Enforce Read-Only Checklists Gate (Once Upfront)

If `FEATURE_DIR/checklists/` exists:
- Scan all `.md` checklist files **read-only** (NEVER modify checklist files or checkboxes).
- Count total, checked (`- [x]` / `- [X]`), and unchecked (`- [ ]`) items and print the status table:

  ```text
  | Checklist | Total | Checked | Unchecked | Status |
  |-----------|-------|---------|-----------|--------|
  | ux.md     | 12    | 12      | 0         | ✓ PASS |
  | test.md   | 8     | 5       | 3         | ✗ FAIL |
  ```

- If **any** checklist has unchecked items (`✗ FAIL`): **STOP once before Iteration 1** and ask: *"Some checklists have unchecked items. Do you want to proceed with autoloop anyway? (yes/no)"*. Halt if the user declines. Once approved (or if all checklists pass with `0` unchecked items), do **NOT** re-prompt on subsequent iterations unless a checklist file changes externally.

### 3. Project Ignore Files & Runtime-State `.gitignore` Preflight

1. Verify or create technology stack ignore files matching `plan.md` and repo root (`.gitignore`, `.dockerignore`, `.eslintignore` / `eslint.config.*`, `.prettierignore`, `.npmignore`, `.terraformignore`, `.helmignore`) once upfront, preserving existing entries and adding missing critical build/cache patterns.
2. **Mandatory Git Runtime-State Ignore Preflight**: When inside a Git work tree (`git rev-parse --is-inside-work-tree`), run the `.gitignore` preflight in [autoloop-protocol.md § 2](./references/autoloop-protocol.md) so `.specify/.autoloop-state.json` (plus `.specify/.team-implement-state.json` and `.specify/.worktrees/` when `--team` is enabled) is untracked if previously tracked and passes `git check-ignore -q`. This ensures loop metadata never pollutes `git status`, `code_fingerprint`, or `/speckit-converge` audits.

### 4. Initialize or Reconcile `.specify/.autoloop-state.json`

Read [autoloop-protocol.md](./references/autoloop-protocol.md) and initialize `.specify/.autoloop-state.json` using `Initialize-AutoloopState` (PowerShell) or `autoloop_init_state` (Bash):
- If an active (`status == "running"`) autoloop state belongs to a **different** `feature_dir` and `--reset` was not passed, **STOP** and warn the user before touching it.
- If a `"running"` or `"halted"` state exists for the active `FEATURE_DIR` (and `--reset` was not passed), resume cleanly from `current_iteration` (or `history.length + 1` if resuming from `max_iterations_reached` with a higher `--max-iterations`).
- If live progress UI tools (`update_steps` / `update_focus` or `TodoWrite`) are available in your runtime, update them at each iteration boundary.

---

## Alternating Execution Loop (`Iteration k = current_iteration .. max_iterations`)

For each iteration `k`:

### Phase A — Implement Pass (`/speckit-implement` or `/speckit-team-implement`)

1. **Capture Pre-Implement Snapshot**:
   - Run `Get-AutoloopWorkspaceStatus` (PowerShell) or `autoloop_workspace_status` (Bash) from [autoloop-protocol.md § 3](./references/autoloop-protocol.md) on `TASKS` to record `OpenBefore` (`open_task_ids`) and `CodeFingerprintBefore` (`code_fingerprint`).
2. **Iteration-1 Fast-Forward When `OpenBefore` Is Empty**:
   - If `k == 1` and `OpenBefore` has `0` open `- [ ]` tasks (e.g., the user already ran `/speckit-implement` before calling `/speckit-autoloop`), log: *"Iteration 1: 0 unchecked `- [ ]` tasks in `tasks.md` — skipping Phase A and proceeding directly to Phase B (`/speckit-converge`)."* Set `OpenAfterImplement = []` and `CodeFingerprintAfter = CodeFingerprintBefore`, and jump directly to Phase B.
3. **Execute Open `- [ ]` Tasks**:
   - Dispatch `hooks.before_implement` (plus `hooks.before_team_implement` when `impl_mode == "team"`) from `.specify/extensions.yml` using standard Spec Kit hook rules.
   - **If `impl_mode == "single"` (Default)**:
     - Load `tasks.md`, `plan.md`, `spec.md`, and optional context (`data-model.md` for canonical `Entity.field` constraints cited in `tasks.md`, `contracts/`, `research.md`, `discussion.md`, `quickstart.md`, `constitution.md`).
     - Execute every unchecked `- [ ]` task following `/speckit-implement` rules strictly: phase-by-phase order, TDD (tests before implementation), file-based coordination, constitution compliance, and running build/lint/test validation.
     - Skip any task whose sole purpose is deleting pre-existing `unrequested` user code without explicit user consent (leave it unchecked and record why so Circuit Breaker 1 can ask the user).
     - Mark every genuinely completed and verified task as `- [X]` in `tasks.md`.
     - If a blocking non-parallel task fails and cannot be resolved within the pass, update `.specify/.autoloop-state.json` (`status: "halted"`, `halt_reason: "implement_blocked"`), report exact diagnostics, and **HALT**.
   - **If `impl_mode == "team"` (`--team`)**:
     - Execute all unchecked `- [ ]` tasks following `/speckit-team-implement` rules strictly: collision-free wave planning in `.specify/.team-implement-state.json`, `WAVE_BASE_SHA` anchoring, parallel `speckit-worker` dispatch, merge-before-review integration when branched, independent `speckit-reviewer` verification with SHA-256 non-mutation guard, up to 3 fix rounds per wave, and Orchestrator-only `- [X]` updates.
     - If a blocking wave halts after 3 failed remediation rounds, update `.specify/.autoloop-state.json` (`status: "halted"`, `halt_reason: "team_wave_blocked"`), report exact diagnostics, and **HALT**.
   - Dispatch `hooks.after_implement` (plus `hooks.after_team_implement` when `impl_mode == "team"`).
4. **Capture Post-Implement Snapshot**:
   - Re-run `Get-AutoloopWorkspaceStatus` / `autoloop_workspace_status` on `TASKS` to record `OpenAfterImplement` and `CodeFingerprintAfter`.

### Phase B — Independent Converge Pass (`/speckit-converge` + Bridge Rule 3)

1. **Anti-Confirmation-Bias Independent Audit (CRITICAL)**:
   - Never rely on `[X]` checkboxes or Phase A's summary as evidence.
   - **When your runtime supports subagent delegation** (e.g., `invoke_subagent` with `research` or a dedicated read-only auditor in Antigravity, read-only `Task` in Claude Code, etc.), spawn a **fresh-context read-only Convergence Auditor subagent** with absolute paths to `SPEC`, `PLAN`, `TASKS`, `DATA_MODEL` (if present), `CONSTITUTION`, and the repo root, instructing it to inspect live code/tests on disk (including canonical `data-model.md` `Entity.field` constraints cited in `tasks.md`) and return structured findings without modifying any files. Verify its findings before deciding `tasks.md` updates.
   - **On single-agent runtimes without subagents**, explicitly re-read `spec.md`, `plan.md`, `tasks.md`, `data-model.md` (if present), `constitution.md`, and the actual implementation/test files on disk from scratch before classifying findings.
2. **Execute Full `/speckit-converge` Protocol**:
   - Dispatch `hooks.before_converge` from `.specify/extensions.yml`.
   - Build the Intent Inventory (`FR-###`, buildable `SC-###`, `US#/AC#`, `plan.md` decisions/touch-points, `constitution.md` MUST/SHOULD rules) and Code-Scope Map.
   - Inspect live code on disk and classify every genuine gap by `gap-type` (`missing`, `partial`, `contradicts`, `unrequested`) and `severity` (`CRITICAL`, `HIGH`, `MEDIUM`, `LOW`).
   - Output the compact in-session summary table headed `### [Iteration k/M] Convergence Findings` (`| ID | Gap Type | Severity | Source | Evidence | Remaining Work |`) plus summary metrics.
   - **Mandatory Pre-Write Open `- [ ]` Deduplication (Bridge Rule 3)**:
     - Scan all currently unchecked `- [ ]` tasks across every phase of `tasks.md` (original phases + any prior `Convergence` phases). Never treat `- [x]` / `- [X]` as covering an active gap.
     - Exclude any finding whose `source-ref` and underlying remediation scope are already covered by an existing open `- [ ]` task, recording the covering open task ID(s).
   - Apply the matching mutually exclusive outcome branch (strictly **APPEND-ONLY**):
     - **`converged`** (`0` actionable findings across the codebase and `0` open `- [ ]` tasks): leave `tasks.md` **0-byte unchanged** (no empty Convergence header).
     - **`tasks_appended`** (`1+` net-new actionable findings after deduplication): append `## Phase N: Convergence` (`N = max_phase_num + 1`) at the bottom of `tasks.md` with zero-padded `- [ ] T{M+1:03d} <imperative description> per <source-ref> (<gap-type>)` items (`CRITICAL` / constitution violations first). Never rewrite, renumber, reorder, or delete existing tasks.
     - **`open_tasks_pending`** (`1+` actionable gaps remain and all are covered by existing open `- [ ]` tasks): leave `tasks.md` **0-byte unchanged**, explicitly list the covering open `- [ ]` task IDs, and **NEVER** report `converged`.
   - Dispatch `hooks.after_converge` from `.specify/extensions.yml`.
3. **Capture Post-Converge Snapshot & Finding Signatures**:
   - Re-run `Get-AutoloopWorkspaceStatus` / `autoloop_workspace_status` on `TASKS` to record `OpenAfterConverge`.
   - Construct `FindingSignatures` as canonical `<gap-type>|<severity>|<source-ref>` strings (e.g., `"missing|HIGH|FR-003"`, `"unrequested|MEDIUM|src/extra.py"`) for every actionable finding observed in Phase B (`[]` when `converged`).

### Phase C — Deterministic State Transition & Circuit Breakers

Run `Step-AutoloopState` (PowerShell) or `autoloop_step_state` (Bash) from [autoloop-protocol.md § 4](./references/autoloop-protocol.md) with `(StatePath, ConvergeOutcome, OpenBefore, OpenAfterImplement, OpenAfterConverge, CodeFingerprintBefore, CodeFingerprintAfter, FindingSignatures)`:

| Decision Returned | Action |
| :--- | :--- |
| **`converged`** | Exit the loop immediately, run `hooks.after_autoloop`, and emit **`✅ Converged — the implementation satisfies the spec, plan, and tasks.`** with the Completion Report below. |
| **`halt:human_decision_required`** | Exit the loop, run `hooks.after_autoloop`, list every `unrequested` finding and evidence, and ask the user whether to amend `spec.md`/`plan.md` to keep the code or explicitly authorize removing it. |
| **`halt:stalled_no_progress`** | Exit the loop, run `hooks.after_autoloop`, report the stuck open `- [ ]` task IDs (zero tasks completed and zero code bytes changed during Phase A) and root-cause blocker so the user can unblock them. |
| **`halt:repeated_findings_oscillation`** | Exit the loop, run `hooks.after_autoloop`, report the exact stubborn `<source-ref>` finding signatures that persisted unchanged across 2 consecutive Converge passes, and ask the user for clarification/intervention. |
| **`halt:max_iterations_reached`** | Exit the loop, run `hooks.after_autoloop`, list all remaining open `- [ ]` tasks in `tasks.md`, and show how to resume (`/speckit-autoloop --max-iterations <higher-N>` or `/speckit-autoloop --team`). |
| **`continue`** | Advance immediately to **Iteration `k + 1` -> Phase A** to implement the open / newly appended `## Phase N: Convergence` tasks. |

---

## Mandatory Post-Execution Hooks

**You MUST complete this section before presenting the final Completion Report.**

Check `.specify/extensions.yml` for `hooks.after_autoloop` (following the exact Spec Kit hook rules: report invalid YAML without skipping silently, ignore `enabled: false`, skip non-empty `condition`, map `.` -> `-`, invoke mandatory `optional: false` hooks with `EXECUTE_COMMAND: {command}` and wait for completion, and display optional `optional: true` hooks). Report the final autoloop outcome (`converged` or `halted:<halt_reason>`) before listing optional hooks.

---

## Completion Report

Present a clear summary in the user's language containing:
1. **Final Status**: either **`✅ Converged — the implementation satisfies the spec, plan, and tasks.`** or **`⚠️ Halted (<halt_reason>)`** with exact next steps.
2. **Configuration**: feature directory (`FEATURE_DIR`), implement mode (`single` via `/speckit-implement` or `team` via `/speckit-team-implement`), and iterations executed (`executed / max_iterations`).
3. **Per-Iteration Summary Table**:

   ```text
   | Iteration | Open Before | Completed (Phase A) | Code Changed | Converge Outcome | Appended (Phase B) | Decision |
   |-----------|-------------|---------------------|--------------|------------------|--------------------|----------|
   | 1         | 6           | 6                   | Yes          | tasks_appended   | 2 (T007, T008)     | continue |
   | 2         | 2           | 2                   | Yes          | converged        | 0                  | converged |
   ```

4. **Remaining Open Tasks / Actionable Next Steps** (if halted) or **Ready for Review / PR** (if `✅ Converged`).

---

## Done When

- [ ] Upfront gates (`check-prerequisites`, read-only `checklists/`, stack ignore files, `.gitignore` protection for `.specify/.autoloop-state.json`, and `hooks.before_autoloop`) completed
- [ ] Loop alternated Phase A (`/speckit-implement` or `/speckit-team-implement` with `--team`) and independent Phase B (`/speckit-converge` + Bridge Rule 3 open `- [ ]` deduplication) with state persisted to `.specify/.autoloop-state.json`
- [ ] Loop terminated cleanly on **`✅ Converged`** (verified `0` findings and `0` open `- [ ]` tasks) or a deterministic safety circuit breaker with actionable diagnostics
- [ ] Mandatory post-execution hooks (`hooks.after_autoloop`) dispatched or skipped cleanly and final per-iteration Completion Report presented
