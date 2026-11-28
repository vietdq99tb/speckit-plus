---
name: "speckit-team-implement"
description: "Upgraded multi-agent Teamwork implementation engine for Spec Kit. Preserves 100% of /speckit-implement checks (prerequisites, checklists gate, ignore files, constitution, extension hooks) while executing tasks.md via coordinated AI Agent Teamwork (Orchestrator + parallel Workers + independent Reviewer/Challenger). Use when the user invokes /speckit-team-implement or wants a team of agents to implement Spec Kit tasks."
compatibility: "Cross-platform (Windows PowerShell & macOS/Linux Bash) and multi-agent compatible (Antigravity, Codex CLI, Claude Code, Cursor, Copilot)"
metadata:
  author: "spec-kit-teamwork-extension"
  extends: "github-spec-kit"
  source_base: "templates/commands/implement.md"
  version: "1.2.0"
---

## User Input

```text
$ARGUMENTS
```

You **MUST** consider the user input before proceeding (if not empty). Communicate with the user in their language (e.g., Vietnamese or English).

## Goal

Execute `tasks.md` with **100% Spec Kit compliance** (`checklists/` gates, `constitution.md` authority, `.gitignore`/ignore verification, `.specify/extensions.yml` pre/post hooks, and `[X]` task tracking) powered by an autonomous **Multi-Agent Teamwork Architecture**:
- **Orchestrator (You)**: Plans collision-free execution waves, dispatches workers, integrates isolated branches/worktrees when used, verifies reviewer non-mutation, owns `tasks.md` `[X]` updates, and reports live progress.
- **Parallel Workers (`speckit-worker`)**: Execute scoped task batches with strict file ownership (or isolated Git branch/worktree) and TDD discipline.
- **Independent Verifier (`speckit-reviewer`)**: Audits integrated diffs, runs tests, and challenges compliance against `spec.md`, `plan.md`, `data-model.md`, `contracts/`, and `constitution.md` before any wave is accepted.

## Pre-Execution Checks (100% Parity with `speckit-implement`)

1. **Check for `.specify/` project structure (Cross-Platform Auto-Bootstrap)**:
   - If `.specify/` does not exist in the project root, initialize it using the shell matching the host OS:
     - **Windows (PowerShell)**:
       ```powershell
       $env:PATH = "$HOME\.local\bin;$env:PATH"; specify init --here --force --non-interactive --ignore-agent-tools --integration agy --script ps
       ```
     - **macOS / Linux (Bash / zsh)**:
       ```bash
       export PATH="$HOME/.local/bin:$PATH"; specify init --here --force --non-interactive --ignore-agent-tools --integration agy --script sh
       ```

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

Inspect `.specify/integration.json` (`"script"` field) or check which script directory exists under `.specify/scripts/`, then run once from repo root and parse `FEATURE_DIR` and `AVAILABLE_DOCS` (all paths absolute):
- **PowerShell projects (`.specify/scripts/powershell/check-prerequisites.ps1`)**:
  ```powershell
  .specify/scripts/powershell/check-prerequisites.ps1 -Json -RequireTasks -IncludeTasks
  ```
- **Bash / POSIX projects (`.specify/scripts/bash/check-prerequisites.sh`)**:
  ```bash
  .specify/scripts/bash/check-prerequisites.sh --json --require-tasks --include-tasks
  ```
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
- **IF EXISTS**: `data-model.md` (entities, exact field constraints), `contracts/` (API/interface schemas), `research.md` (technical decisions), `discussion.md` (agreed architectural context), `quickstart.md` (integration scenarios), and `.specify/memory/constitution.md` (non-negotiable governance rules).

### 4. Project Setup & Ignore-File Verification

Verify or create ignore files matching the detected stack in `plan.md` and repo root (`.gitignore` if inside a git repo, `.dockerignore`, `.eslintignore` / `eslint.config.*`, `.prettierignore`, `.npmignore`, `.terraformignore`, `.helmignore`)—preserving existing entries and appending missing critical technology patterns (`node_modules/`, `dist/`, `.env*`, `__pycache__/`, `.venv/`, `target/`, `bin/`, `obj/`, `.DS_Store`, `Thumbs.db`, etc., exactly as required by `speckit-implement`).

### 5. Build the Collision-Free Wave Plan & Select Workspace Isolation

Read [teamwork-orchestration.md](./references/teamwork-orchestration.md) for multi-provider subagent mappings (`Antigravity`, `Claude Code`, `Codex CLI`, `Cursor`), workspace isolation tiers, and merge-before-review rules.

1. Filter `tasks.md` to **unchecked** `- [ ]` tasks (supporting clean resume on partially completed `tasks.md` and `## Phase N: Convergence` tasks appended by `/speckit-converge`).
2. Group unchecked tasks into ordered **Execution Waves**:
   - **Wave 1 — Setup & Foundational Phases**: Sequential execution via **1 Lead Worker** so shared configs (`package.json`, build files, DB schema base, shared utilities) settle cleanly before fan-out.
   - **Waves 2..K — Parallel `[P]` Tasks & Independent `[USx]` Story Slices**:
     - **Default Mode — Disjoint-File Same-Workspace (`inherit`)**: Works across ALL AI providers and both Git & non-Git projects. Two concurrent workers in the same working directory MUST NEVER create or edit the same file path; sequence any shared wiring file (`router`, `index`) into an **Integration Sub-Wave**.
     - **Isolated Branch / Worktree Mode (`branch` / `git worktree`)**: When parallel story workers genuinely need isolated working trees (e.g., overlapping files or concurrent build/test artifacts) AND the project is a committed Git repo (`git rev-parse --verify HEAD`), spawn workers in isolated branches/worktrees (`Workspace: "branch"` in Antigravity, `isolation: "worktree"` in Claude Code, or `git worktree add` in CLI agents — see [teamwork-orchestration.md](./references/teamwork-orchestration.md) for exact details on `"branch"` vs Antigravity's `"share"`).
     - Preserve **TDD Ordering**: Within any story/wave, test tasks run before or alongside their paired implementation in the same worker brief.
3. When live progress UI tools (`update_steps` / `update_focus` or `TodoWrite`) exist in your runtime, use them to display wave progress; omit gracefully otherwise.

### 6. Define & Dispatch the Agent Team

Use your host AI platform's subagent delegation tools as mapped in [teamwork-orchestration.md](./references/teamwork-orchestration.md):

1. Establish two distinct roles:
   - `speckit-worker`: Focused implementation engineer with write/test permissions scoped strictly to its owned files (or isolated branch/worktree).
   - `speckit-reviewer`: Independent code & spec auditor + adversarial challenger (permitted to run build/lint/test commands, strictly forbidden from editing source files, tests, or `tasks.md`).
2. **Single-Writer & Non-Mutation Invariants (CRITICAL)**:
   - **Workers and Reviewers MUST NEVER modify `tasks.md` or `checklists/*.md`**.
   - Before and after `speckit-reviewer` runs, the Orchestrator verifies non-mutation (`git status --porcelain` / `git diff`, or file mtimes/hashes in non-git folders) to guarantee Reviewer never altered product files or `tasks.md`.
   - **ONLY the Orchestrator** marks `- [X] T###` in `tasks.md` after verification passes.

### 7. Execute Wave Loop (`Workers -> Integrate (if branched) -> Reviewer Gate -> Fix Loop -> Checkpoint`)

For each Wave:

1. **Dispatch Workers in Parallel**:
   - Launch all `speckit-worker` instances for the current wave in parallel.
   - Every Worker Brief MUST be 100% self-contained (Task IDs, owned vs off-limits files, `plan.md` stack patterns, `spec.md` acceptance criteria, `data-model.md` constraints, `contracts/` schemas, `constitution.md` MUST rules, and local test command).
2. **Mandatory Integration Step (ONLY when isolated branches/worktrees were used)**:
   - Before running wave review, the Orchestrator MUST merge/cherry-pick each worker's isolated branch/worktree changes into the active integration workspace (resolving any shared barrel/router imports cleanly) so `speckit-reviewer` audits the **integrated wave state**, never disconnected branches!
3. **Independent Reviewer & Challenger Audit**:
   - Capture pre-review workspace snapshot, invoke `speckit-reviewer` to inspect the integrated `git diff` / changed files, run unit/integration tests and static analysis, and check strict adherence to `spec.md`, `data-model.md`, `contracts/`, and `constitution.md`, then confirm Reviewer left working files untouched.
4. **Self-Healing Remediation (Up to 3 Rounds)**:
   - If `speckit-reviewer` reports `[FAIL]` on any task: route the exact defect list back to the responsible `speckit-worker` to fix (and re-integrate if branched), then re-verify with `speckit-reviewer`.
   - If a non-parallel blocking task still fails after 3 fix attempts, halt cleanly, mark passed parallel tasks `[X]`, and report exact diagnostics + options to the user.
5. **Update `tasks.md` Checkpoint**:
   - Once `speckit-reviewer` returns `[PASS]`, edit `tasks.md` in the Orchestrator to mark every verified task in the wave as `- [X]` (and clean up any temporary worker worktrees/branches).

### 8. Final End-to-End Verification

After all waves complete:
1. Run a final end-to-end project build, linter, and full test suite check (directly or via `speckit-reviewer`).
2. Confirm every task in `tasks.md` is marked `[X]` and no unintended changes leaked outside planned scope.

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
- Next recommended step: suggest running `/speckit-converge` if they want an independent post-implementation Spec Kit gap check.

## Done When

- [ ] Pre-execution gates (`checklists/`, `.specify/extensions.yml`, ignore files) verified
- [ ] All tasks in `tasks.md` executed across collision-free waves, integrated (when branched), independently reviewed by `speckit-reviewer` (with non-mutation verified), and marked `[X]` by the Orchestrator
- [ ] End-to-end build and tests validated against `spec.md`, `plan.md`, and `constitution.md`
- [ ] Mandatory post-execution hooks (`after_implement` / `after_team_implement`) dispatched or skipped cleanly
