---
name: "speckit-team-implement"
description: "Upgraded multi-agent Teamwork implementation engine for Spec Kit. Preserves 100% of /speckit-implement checks (prerequisites, checklists gate, ignore files, constitution, extension hooks) while executing tasks.md via coordinated AI Agent Teamwork (Orchestrator + parallel Workers + independent Reviewer/Challenger). Use when the user invokes /speckit-team-implement or wants a team of agents to implement Spec Kit tasks."
compatibility: "Cross-platform (PowerShell 7+ / Windows PowerShell 5.1 [deprecated], macOS/Linux Bash, or Python --script py) and multi-agent compatible (Antigravity, Codex CLI, Claude Code, Cursor, Copilot)"
metadata:
  author: "spec-kit-teamwork-extension"
  extends: "github-spec-kit"
  source_base: "templates/commands/implement.md"
  version: "1.6.10"
---

## User Input

```text
$ARGUMENTS
```

You **MUST** consider the user input before proceeding (if not empty). Communicate with the user in their language (e.g., Vietnamese or English).

## Goal

Execute `tasks.md` with **100% Spec Kit compliance** (`checklists/` gates, `constitution.md` authority, `.gitignore`/ignore verification, `.specify/extensions.yml` pre/post hooks, and `[X]` task tracking) powered by an autonomous **Multi-Agent Teamwork Architecture**:
- **Orchestrator (You)**: Plans collision-free execution waves, persists resumable wave state (`.specify/.team-implement-state.json`), captures `WAVE_BASE_SHA`, dispatches workers, integrates isolated branches/worktrees when used, verifies reviewer non-mutation via SHA-256 snapshots, owns `tasks.md` `[X]` updates, and reports live progress.
- **Parallel Workers (`speckit-worker`)**: Execute scoped task batches with strict file ownership (or isolated Git branch/worktree) and TDD discipline.
- **Independent Verifier (`speckit-reviewer`)**: Audits integrated diffs (`git diff <WAVE_BASE_SHA> HEAD` and `inherit` working-tree/untracked changes), runs tests, and challenges compliance against `spec.md`, `plan.md`, `data-model.md`, `contracts/`, and `constitution.md` before any wave is accepted.

## Pre-Execution Checks (100% Parity with `speckit-implement`)

1. **Check for `.specify/` project structure (Cross-Platform Auto-Bootstrap)**:
   - If `.specify/` is absent in the project root, initialize it for the host OS (`--integration` matching your agent, default `agy`):
     - **PowerShell** (`pwsh` 7+ recommended; Windows PowerShell 5.1 deprecated): `$env:PATH = "$HOME\.local\bin;$env:PATH"; specify init --here --force --non-interactive --ignore-agent-tools --integration agy --script ps`
     - **Bash / zsh**: `export PATH="$HOME/.local/bin:$PATH"; specify init --here --force --non-interactive --ignore-agent-tools --integration agy --script sh`
     - **Python (`--script py`)**: `specify init --here --force --non-interactive --ignore-agent-tools --integration agy --script py`

2. **Check for extension hooks (`hooks.before_implement` and `hooks.before_team_implement`)**:
   - Check if `.specify/extensions.yml` exists in the project root.
   - If it exists, read entries under `hooks.before_implement` (for full drop-in compatibility with standard Spec Kit extensions) and `hooks.before_team_implement` (deduplicated).
   - If the YAML cannot be parsed or is invalid, do not skip silently: tell the user that `.specify/extensions.yml` could not be read (include the parser error) and that no hooks were checked, including any mandatory (`optional: false`) hooks registered there, then continue normally.
   - Filter out hooks where `enabled` is explicitly `false`. Treat hooks without an `enabled` field as enabled by default.
   - For each remaining hook, do **not** attempt to interpret or evaluate hook `condition` expressions:
     - If the hook has no `condition` field, or it is null/empty, treat the hook as executable.
     - If the hook defines a non-empty `condition`, skip the hook and leave condition evaluation to the HookExecutor implementation.
   - When constructing command invocations from hook command names, replace dots (`.`) with hyphens (`-`). For example, `speckit.git.commit` -> `/speckit-git-commit`.
   - For each executable hook, output the following based on its `optional` flag:
     - **Optional hook** (`optional: true`):
       ```text
       ## Extension Hooks

       **Optional Pre-Hook**: {extension}
       Command: `/{command}`
       Description: {description}

       Prompt: {prompt}
       To execute: `/{command}`
       ```
     - **Mandatory hook** (`optional: false`):
       ```text
       ## Extension Hooks

       **Automatic Pre-Hook**: {extension}
       Executing: `/{command}`
       EXECUTE_COMMAND: {command}

       Wait for the result of the hook command before proceeding to the Execution Outline.
       ```
       After emitting the block above you MUST actually invoke the hook and wait for it to finish before continuing. Run it the same way you would run the command yourself in this agent/session. Emitting the block alone does not run the hook.
   - If no hooks are registered or `.specify/extensions.yml` does not exist, skip silently.

## Execution Outline

### 1. Resolve Feature Prerequisites (Cross-Platform Script Resolution)

Check `.specify/integration.json` (`integration_settings.<integration>.script`: `"ps"`/`"sh"`/`"py"`) or `.specify/scripts/{powershell,bash,python}/`, run once from repo root, and parse `FEATURE_DIR` and `AVAILABLE_DOCS` (all paths absolute):
- **PowerShell**: `.specify/scripts/powershell/check-prerequisites.ps1 -Json -RequireTasks -IncludeTasks`
- **Bash**: `.specify/scripts/bash/check-prerequisites.sh --json --require-tasks --include-tasks`
- **Python** (`.venv`, Windows `python`, macOS/Linux `python3`): `python3 .specify/scripts/python/check_prerequisites.py --json --require-tasks --include-tasks`
If `tasks.md` is missing or incomplete, stop and instruct the user to run `/speckit-tasks` first.

### 2. Enforce Read-Only Checklists Gate

If `FEATURE_DIR/checklists/` exists:
- Treat all checklist files as a **strictly read-only gate** (NEVER modify checklist files or checkbox states here).
- Scan every `.md` file in `FEATURE_DIR/checklists/`, count total (`- [ ]` / `- [x]` / `- [X]`), checked, and unchecked items, and display the status table:

  ```text
  | Checklist | Total | Checked | Unchecked | Status |
  |-----------|-------|---------|-----------|--------|
  | ux.md     | 12    | 12      | 0         | ✓ PASS |
  | test.md   | 8     | 5       | 3         | ✗ FAIL |
  ```

- If **any** checklist has unchecked items: **STOP** and ask the user: *"Some checklists have unchecked items (`✗ FAIL`). Do you want to proceed with team implementation anyway? (yes/no)"* — halt if they decline.
- If all checklists pass (`0` unchecked): display the table and proceed automatically.

### 3. Load Complete Spec Kit Context

Read from `FEATURE_DIR` and `.specify/`:
- **REQUIRED**: `tasks.md` (task IDs, phases, `[P]` markers, `[US#]` labels, file paths, completion state)
- **REQUIRED**: `plan.md` (tech stack, architecture, directory layout)
- **REQUIRED**: `spec.md` (user stories, functional requirements, acceptance criteria)
- **IF EXISTS**: `data-model.md` (entities, exact field constraints), `contracts/` (API/interface schemas), `research.md` (technical decisions), `discussion.md` (agreed architectural context), `quickstart.md` (integration scenarios), `graph-context.md` (existing reuse touchpoints), `impact-report.md` (blast-radius callers, linked tests, and `[P]` dependency collisions), and `.specify/memory/constitution.md` (non-negotiable governance rules).

### 4. Project Setup & Ignore-File Verification

1. Verify or create ignore files matching the detected stack in `plan.md` and repo root (`.gitignore` if inside a git repo, `.dockerignore`, `.eslintignore` / `eslint.config.*`, `.prettierignore`, `.npmignore`, `.terraformignore`, `.helmignore`)—preserving existing entries and appending missing critical technology and test-runner cache patterns (`node_modules/`, `dist/`, `.env*`, `__pycache__/`, `.pytest_cache/`, `.venv/`, `target/`, `bin/`, `obj/`, `coverage/`, `.DS_Store`, `Thumbs.db`, etc., exactly as required by `speckit-implement`) so test execution during review does not generate unignored untracked artifacts.
2. **Team Implementation `.gitignore` Preflight (Mandatory in Git Repos)**:
   - When `git rev-parse --is-inside-work-tree` is `true`, run the `.gitignore` preflight in [teamwork-orchestration.md § 4.1](./references/teamwork-orchestration.md) to untrack `.specify/.team-implement-state.json` and `.specify/.worktrees/` if previously tracked, append any still-unignored entries without duplicating existing rules, and verify both pass `git check-ignore -q`.

### 5. Build the Collision-Free Wave Plan & Select Workspace Isolation

Read [teamwork-orchestration.md](./references/teamwork-orchestration.md) for multi-provider subagent mappings (`Antigravity`, `Claude Code`, `Codex CLI`, `Cursor`), SHA-256 snapshot verification, workspace isolation tiers, merge-before-review rules, and crash-safe state resume.

1. **Reconcile Persisted State & Filter Unchecked Tasks**:
   - Check if `.specify/.team-implement-state.json` exists. If present:
     - Verify its normalized `feature_dir` / `tasks_file` matches the active `FEATURE_DIR` (if incomplete waves belong to a different feature, stop/warn before switching; if all prior waves are `"completed"`, initialize fresh state for the active feature).
     - Reconcile existing wave records (`"dispatched"`, `"integrated"`, `"verified"`, `"completed"`) against `tasks.md` using the resume router in Step 7.0 and [teamwork-orchestration.md § 4.3](./references/teamwork-orchestration.md).
   - Filter remaining unchecked `- [ ]` tasks in `tasks.md` not already covered by an active wave in state (supporting clean resume on partially completed `tasks.md` and `## Phase N: Convergence` tasks appended by `/speckit-converge`).
2. Group unchecked tasks into ordered **Execution Waves**:
   - **Wave 1 — Setup & Foundational Phases**: Sequential execution via **1 Lead Worker** so shared configs (`package.json`, build files, DB schema base, shared utilities) settle cleanly before fan-out.
   - **Waves 2..K — Parallel `[P]` Tasks & Independent `[USx]` Story Slices**:
     - **Default Mode — Disjoint-File Same-Workspace (`inherit`)**: Works across ALL AI providers and both Git & non-Git projects (including unborn Git repos with 0 commits). Two concurrent workers in the same working directory MUST NEVER create or edit the same file path; sequence any shared wiring file (`router`, `index`) into an **Integration Sub-Wave**. If `git status --porcelain` is non-empty before Wave 1, warn the user and record pre-existing dirty files in the Reviewer brief.
     - **Isolated Branch / Worktree Mode (`branch` / `git worktree`)**: When parallel story workers genuinely need isolated working trees (e.g., overlapping files or concurrent build/test artifacts) AND the project is a committed Git repo (`git rev-parse --verify HEAD` succeeds) with a **clean baseline** (`git status --porcelain` empty after `.gitignore` preflight), spawn workers in isolated branches/worktrees (`Workspace: "branch"` in Antigravity, `isolation: "worktree"` in Claude Code, or `git worktree add` in CLI agents — see [teamwork-orchestration.md](./references/teamwork-orchestration.md) for exact details on `"branch"` vs Antigravity's `"share"`).
     - **Optional Impact Collision Sequencing**: If `FEATURE_DIR/impact-report.md` exists and lists coupled `[P]` task pairs under `Parallel [P] Task Dependency Collisions`, sequence those coupled tasks into consecutive waves (or a single sequential worker brief) even if their file paths are disjoint.
     - Preserve **TDD Ordering**: Within any story/wave, test tasks run before or alongside their paired implementation in the same worker brief.
3. When live progress UI tools (`update_steps` / `update_focus` or `TodoWrite`) exist in your runtime, use them to display wave progress; omit gracefully otherwise.

### 6. Define & Dispatch the Agent Team

Use your host AI platform's subagent delegation tools as mapped in [teamwork-orchestration.md](./references/teamwork-orchestration.md):

1. Establish two distinct roles:
   - `speckit-worker`: Focused implementation engineer with write/test permissions scoped strictly to its owned files (or isolated branch/worktree).
   - `speckit-reviewer`: Independent code & spec auditor + adversarial challenger (permitted to run build/lint/test commands with bytecode emission disabled via `PYTHONDONTWRITEBYTECODE=1` and Python/pytest/ruff/mypy caches redirected to OS temp directories, strictly forbidden from editing source files, tests, `tasks.md`, or invoking `/speckit-graph` / `graphify` CLI).
2. **Single-Writer & SHA-256 Non-Mutation Invariants (CRITICAL)**:
   - **Workers and Reviewers MUST NEVER modify `tasks.md` or `checklists/*.md`**.
   - Before and immediately after `speckit-reviewer` runs, the Orchestrator captures and compares cryptographic **SHA-256 content hashes** (`Get-WaveReviewSnapshot` / `wave_review_snapshot` in [teamwork-orchestration.md § 2.B](./references/teamwork-orchestration.md)) across `tasks.md`, `checklists/*.md`, `HEAD`, serialized diff streams (`<WAVE_BASE_SHA>..HEAD`, working tree, staged), and raw bytes of all touched/untracked/scoped files (plus full non-excluded files in Non-Git folders). Any mismatch **fails non-mutation verification immediately**.
   - **ONLY the Orchestrator** marks `- [X] T###` in `tasks.md` after verification passes.

### 7. Execute Wave Loop (`Anchor -> Workers -> Integrate -> Reviewer Gate -> Fix Loop -> Checkpoint`)

For each Wave (recorded in `.specify/.team-implement-state.json` with `wave_id`, `task_ids`, `base_sha`, `integrated_sha`, `status`, `wave_files`, `worker_commits`, `integrated_workers`, `verified_head_sha`, `verified_fingerprint`, and `verified_uncommitted`):

0. **Resume Check & Pre-Wave Anchor (`WAVE_BASE_SHA` + `"dispatched"`)**:
   - **If wave already exists in `.specify/.team-implement-state.json`** (follow exact resume rules in [teamwork-orchestration.md § 4.3](./references/teamwork-orchestration.md)):
     - `status == "completed"`: Skip this wave.
     - `status == "verified"`: **NEVER blindly mark `[X]`**. Run `Resolve-WaveVerifiedResume` / `resolve_verified_resume` (validating `HEAD`, `verified_fingerprint`, and `verified_uncommitted` via `-ExcludeTasks`/`--exclude-tasks`). On 100% match, jump to Step 7.5; on mismatch, clear verified fields and downgrade (`"dispatched"` if branched `integrated_sha` is not an ancestor of `HEAD`, else `"integrated"` for Step 7.3 re-audit).
     - `status == "integrated"`: **DO NOT** re-dispatch workers. Restore `WAVE_BASE_SHA = wave.base_sha` (verify `git cat-file -e` if non-null) and jump directly to Step 7.3 (`speckit-reviewer`).
     - `status == "dispatched"`: Reconcile via `Invoke-WaveWorkerIntegration` / `integrate_wave_workers` ([teamwork-orchestration.md § 4.4](./references/teamwork-orchestration.md)) and re-run only unfinished unintegrated tasks.
   - **If starting a new wave**: Capture `WAVE_BASE_SHA` (`git rev-parse --verify HEAD`, or `null` if unborn/non-Git) BEFORE dispatching workers and persist `"dispatched"` state with `base_sha`, `wave_files`, empty `worker_commits`/`integrated_workers`, `null` verified fields, and `fix_round: 0`.
1. **Dispatch Workers in Parallel**:
   - Launch all `speckit-worker` instances for the current wave in parallel with self-contained briefs (Task IDs, owned vs off-limits files, `plan.md` patterns, `spec.md` acceptance criteria, canonical `data-model.md` `Entity.field` constraints cited in `tasks.md` including type-encoded constraints, `contracts/` schemas, `constitution.md` MUST rules, and local test command).
2. **Mandatory Per-Worker Integration & `"integrated"` Checkpoint**:
   - In `branch` / `git worktree` mode: integrate each worker branch sequentially via `Invoke-WaveWorkerIntegration` / `integrate_wave_workers` (§ 4.4) with per-worker checkpointing and conflict-stop diagnostics; once all succeed, persist `integrated_sha` and `status: "integrated"`.
   - In `inherit` mode: once workers finish, persist `status: "integrated"` (with `integrated_sha: null` or current `HEAD` if committed).
3. **Independent Reviewer & Challenger Audit (with Complete Diff Inputs & SHA-256 Guard)**:
   - Pass exact review inputs to `speckit-reviewer`: `git diff <WAVE_BASE_SHA> HEAD` (committed Git), plus working-tree `git diff`, `git diff --cached`, and untracked files from `git -c core.quotepath=false ls-files --others --exclude-standard` (`inherit` / uncommitted / unborn), or scoped wave files (Non-Git). Flag empty waves in `branch` mode instead of returning `[PASS]`.
   - Run pre- and post-review **SHA-256 snapshots** (`Get-WaveReviewSnapshot` / `wave_review_snapshot`), invoking `speckit-reviewer` with `PYTHONDONTWRITEBYTECODE=1` and `PYTHONPYCACHEPREFIX` / `PYTEST_ADDOPTS` / `RUFF_CACHE_DIR` / `MYPY_CACHE_DIR` redirected to temp dirs. Halt immediately on any snapshot mismatch.
   - On `[PASS]` + clean SHA-256 non-mutation, capture and persist `Get-WaveVerifiedTrace` / `capture_verified_trace` (`-ExcludeTasks` / `--exclude-tasks`) and set `status: "verified"`.
4. **Self-Healing Remediation (Up to 3 Rounds — Pinned `WAVE_BASE_SHA`)**:
   - **Keep `WAVE_BASE_SHA` (`wave.base_sha`) pinned** across all fix rounds — NEVER overwrite `base_sha` during remediation.
   - If `speckit-reviewer` reports `[FAIL]` on any task: keep `status: "integrated"` (increment `fix_round`), route the exact defect list back to the responsible `speckit-worker` to fix (and re-integrate if branched, updating `integrated_sha`), then re-run Step 7.3.
   - If a non-parallel blocking task still fails after 3 fix attempts, halt cleanly, mark separately verified parallel tasks `[X]` if applicable, preserve `.specify/.team-implement-state.json` for resume, and report exact diagnostics + options to the user.
5. **Update `tasks.md` Checkpoint & `"completed"` Transition**:
   - Mark every verified task in `wave.task_ids` as `- [X]` in `tasks.md`.
   - Ensure the Orchestrator shell cwd is outside `.specify/.worktrees/` (preventing Windows folder locks) before removing temporary worker worktrees/branches (`git worktree remove` / `git branch -d` or `-D`).
   - Transition wave `status` to `"completed"` in `.specify/.team-implement-state.json`.

### 8. Final End-to-End Verification

After all waves complete:
1. Run a final end-to-end project build, linter, and full test suite check (directly or via `speckit-reviewer`).
2. Confirm every task in `tasks.md` is marked `[X]`, every wave in `.specify/.team-implement-state.json` has `status: "completed"`, `.specify/.team-implement-state.json` and `.specify/.worktrees/` remain ignored (not untracked/staged in `git status --porcelain`), and no unintended changes leaked outside planned scope.

## Mandatory Post-Execution Hooks

**You MUST complete this section before reporting completion to the user.**

Check if `.specify/extensions.yml` exists in the project root:
- If it does not exist, or no hooks are registered under `hooks.after_implement` or `hooks.after_team_implement`, skip to the Completion Report.
- Check both `hooks.after_implement` and `hooks.after_team_implement` (deduplicated).
- Follow the exact Spec Kit post-hook rules: report invalid YAML if unreadable, filter out `enabled: false`, skip non-empty `condition`, map `.` to `-`, execute mandatory hooks (`optional: false`) with `EXECUTE_COMMAND:` and wait for completion, and display optional hooks (`optional: true`):
  - **Mandatory hook** (`optional: false`) — **You MUST emit `EXECUTE_COMMAND:` for each mandatory hook**:
    ```text
    ## Extension Hooks

    **Automatic Hook**: {extension}
    Executing: `/{command}`
    EXECUTE_COMMAND: {command}
    ```
    After emitting the block above you MUST actually invoke the hook and wait for it to finish before continuing.
  - **Optional hook** (`optional: true`):
    ```text
    ## Extension Hooks

    **Optional Hook**: {extension}
    Command: `/{command}`
    Description: {description}

    Prompt: {prompt}
    To execute: `/{command}`
    ```

## Completion Report

Report final Teamwork status to the user:
- Summary of waves executed, parallel workers dispatched, branch/worktree integrations (if any), and reviewer/challenger catches resolved
- `tasks.md` completion count (`[X]` / Total)
- Build & test suite verification summary
- Next recommended step: suggest running `/speckit-converge` for a one-shot independent post-implementation Spec Kit gap check, or `/speckit-autoloop --team` to alternate `/speckit-team-implement` and `/speckit-converge` automatically until `✅ Converged`.

## Done When

- [ ] Pre-execution gates (`checklists/`, `.specify/extensions.yml`, stack ignore files, `.gitignore` protection for `.specify/.team-implement-state.json` & `.specify/.worktrees/`) verified
- [ ] All tasks in `tasks.md` executed across collision-free waves, integrated (when branched), independently reviewed by `speckit-reviewer` against `WAVE_BASE_SHA..HEAD` / `inherit` working-tree & untracked diffs (with SHA-256 non-mutation verified), persisted to `"completed"` in `.specify/.team-implement-state.json`, and marked `[X]` by the Orchestrator
- [ ] End-to-end build and tests validated against `spec.md`, `plan.md`, and `constitution.md`
- [ ] Mandatory post-execution hooks (`after_implement` / `after_team_implement`) dispatched or skipped cleanly
