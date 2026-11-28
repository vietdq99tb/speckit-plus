---
name: "speckit-team-implement"
description: "Upgraded multi-agent Teamwork implementation engine for Spec Kit. Preserves 100% of /speckit-implement checks (prerequisites, checklists gate, ignore files, constitution, extension hooks) while executing tasks.md via coordinated AI Agent Teamwork (Orchestrator + parallel Workers + independent Reviewer/Challenger). Use when the user invokes /speckit-team-implement or wants a team of agents to implement Spec Kit tasks."
compatibility: "Requires spec-kit project structure with .specify/ directory and tasks.md; 100% compatible drop-in upgrade to speckit-implement"
metadata:
  author: "spec-kit-teamwork-extension"
  extends: "github-spec-kit"
  source_base: "templates/commands/implement.md"
  version: "1.1.0"
---

## User Input

```text
$ARGUMENTS
```

You **MUST** consider the user input before proceeding (if not empty). Communicate with the user in their language (e.g., Vietnamese or English).

## Goal

Execute `tasks.md` with **100% Spec Kit compliance** (`checklists/` gates, `constitution.md` authority, `.gitignore`/ignore verification, `.specify/extensions.yml` pre/post hooks, and `[X]` task tracking) powered by an autonomous **Multi-Agent Teamwork Architecture**:
- **Orchestrator (You)**: Plans collision-free execution waves, dispatches workers, verifies reviewer non-mutation, owns `tasks.md` `[X]` updates, and reports live progress.
- **Parallel Workers (`speckit-worker`)**: Execute scoped task batches with strict file ownership boundaries and TDD discipline.
- **Independent Verifier (`speckit-reviewer`)**: Audits diffs, runs tests, and challenges compliance against `spec.md`, `plan.md`, `data-model.md`, `contracts/`, and `constitution.md` before any wave is accepted.

## Pre-Execution Checks (100% Parity with `speckit-implement`)

1. **Check for `.specify/` project structure (Auto-Bootstrap)**:
   - If `.specify/` does not exist in the project root, initialize it directly in PowerShell (do **not** wrap in nested `powershell -Command "..."` quotes):
     ```powershell
     $env:PATH = "$HOME\.local\bin;$env:PATH"; specify init --here --force --non-interactive --ignore-agent-tools --integration agy --script ps
     ```
     *(If running outside PowerShell, invoke `"%USERPROFILE%\.local\bin\specify.exe" init --here --force --non-interactive --ignore-agent-tools --integration agy --script ps` directly.)*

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

### 1. Resolve Feature Prerequisites

Run `.specify/scripts/powershell/check-prerequisites.ps1 -Json -RequireTasks -IncludeTasks` from the repo root and parse `FEATURE_DIR` and `AVAILABLE_DOCS` (all paths absolute). If `tasks.md` is missing or incomplete, stop and instruct the user to run `/speckit-tasks` first.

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
- **IF EXISTS**: `data-model.md` (entities, exact field constraints), `contracts/` (API/interface schemas), `research.md` (technical decisions), `quickstart.md` (integration scenarios), and `.specify/memory/constitution.md` (non-negotiable governance rules).

### 4. Project Setup & Ignore-File Verification

Verify or create ignore files matching the detected stack in `plan.md` and repo root (`.gitignore` if inside a git repo, `.dockerignore`, `.eslintignore` / `eslint.config.*`, `.prettierignore`, `.npmignore`, `.terraformignore`, `.helmignore`)—preserving existing entries and appending missing critical technology patterns (`node_modules/`, `dist/`, `.env*`, `__pycache__/`, `.venv/`, `target/`, `bin/`, `obj/`, `.DS_Store`, `Thumbs.db`, etc., exactly as required by `speckit-implement`).

### 5. Build the Collision-Free Wave Plan

Read [teamwork-orchestration.md](./references/teamwork-orchestration.md) for detailed wave-planning rules, specialist definitions, VCS checks, and optional `--swarm` / `run_workflow` modes.

1. Filter `tasks.md` to **unchecked** `- [ ]` tasks (supporting clean resume on partially completed `tasks.md` and `## Phase N: Convergence` tasks appended by `/speckit-converge`).
2. Check Git worktree readiness (`git rev-parse --is-inside-work-tree` and `git rev-parse --verify HEAD`):
   - **Important**: `Workspace: "share"` requires an initialized Git/VCS repository with at least one commit. In non-git workspaces or unborn git repositories without an initial commit, ALWAYS keep workers on `Workspace: "inherit"` and sequence shared integration files into a dedicated sub-wave.
3. Group unchecked tasks into ordered **Execution Waves**:
   - **Wave 1 — Setup & Foundational Phases**: Sequential execution via **1 Lead Worker** (or Orchestrator if trivial 1–2 file bootstrap) so shared configs (`package.json`, build files, DB schema base, shared utilities) settle cleanly before fan-out.
   - **Waves 2..K — Parallel `[P]` Tasks & Independent `[USx]` Story Slices**:
     - Enforce the **Zero File-Collision Rule**: Two workers running concurrently in `"inherit"` workspace MUST NEVER create or edit the same file path.
     - Preserve **TDD Ordering**: Within any story/wave, test tasks run before or alongside their paired implementation in the same worker brief.
4. When `update_steps` and `update_focus` tools are available in the current runtime, use them to display live wave progress (skip gracefully in headless CLI runtimes where UI progress tools are absent).

### 6. Define & Dispatch the Agent Team

Unless `$ARGUMENTS` explicitly requests `--swarm` (see [teamwork-orchestration.md](./references/teamwork-orchestration.md)), orchestrate using custom subagents (`define_subagent` + `invoke_subagent` + `send_message`):

1. Define two specialist subagent types once per session:
   - `speckit-worker` (`EnableWriteTools: true`): Focused implementation engineer.
   - `speckit-reviewer` (`EnableWriteTools: true` solely so it can execute build/lint/test commands via `run_command`; forbidden from editing source files or `tasks.md`. If a wave requires static spec/code inspection only with zero shell test execution, `EnableWriteTools: false` or `research` may be used).
2. **Single-Writer & Non-Mutation Invariants (CRITICAL)**:
   - **Workers and Reviewers MUST NEVER modify `tasks.md` or `checklists/*.md`**.
   - Before and after `speckit-reviewer` runs, the Orchestrator verifies non-mutation (via `git status --porcelain` / `git diff` in Git repos, or file mtimes/hashes in non-git workspaces) to guarantee Reviewer never altered product files or `tasks.md`.
   - **ONLY the Orchestrator** marks `- [X] T###` in `tasks.md` after verification passes.

### 7. Execute Wave Loop (`Workers -> Reviewer Gate -> Fix Loop -> Checkpoint`)

For each Wave:

1. **Dispatch Workers in Parallel**:
   - Launch all `speckit-worker` instances for the current wave in **one parallel turn** via `invoke_subagent`.
   - Every Worker Brief MUST be 100% self-contained:
     - Assigned Task IDs & exact descriptions from `tasks.md`
     - Owned files (allowed to create/edit) & off-limits files (must not touch, including `tasks.md`)
     - Relevant `plan.md` stack patterns, `spec.md` acceptance criteria, verbatim `data-model.md` constraints, `contracts/` specs, and `constitution.md` MUST rules
     - Local test/lint command to verify before returning
2. **Independent Reviewer & Challenger Audit**:
   - Record workspace snapshot before verification, invoke `speckit-reviewer` to inspect changed files / `git diff`, run unit/integration tests and static analysis, and check strict adherence to `spec.md`, `data-model.md`, `contracts/`, and `constitution.md`, then confirm Reviewer left working files untouched.
3. **Self-Healing Remediation (Up to 3 Rounds)**:
   - If `speckit-reviewer` reports `[FAIL]` on any task: send the exact findings via `send_message` back to the responsible `speckit-worker` conversation to fix, then re-verify with `speckit-reviewer`.
   - If a non-parallel blocking task still fails after 3 fix attempts, halt cleanly, mark passed parallel tasks `[X]`, and report exact diagnostics + options to the user.
4. **Update `tasks.md` Checkpoint**:
   - Once `speckit-reviewer` returns `[PASS]`, edit `tasks.md` in the Orchestrator to mark every verified task in the wave as `- [X]`.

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
- Summary of waves executed, parallel workers dispatched, and reviewer/challenger catches resolved
- `tasks.md` completion count (`[X]` / Total)
- Build & test suite verification summary
- Next recommended step: suggest running `/speckit-converge` if they want an independent post-implementation Spec Kit gap check.

## Done When

- [ ] Pre-execution gates (`checklists/`, `.specify/extensions.yml`, ignore files) verified
- [ ] All tasks in `tasks.md` executed across collision-free waves, independently reviewed by `speckit-reviewer` (with non-mutation verified), and marked `[X]` by the Orchestrator
- [ ] End-to-end build and tests validated against `spec.md`, `plan.md`, and `constitution.md`
- [ ] Mandatory post-execution hooks (`after_implement` / `after_team_implement`) dispatched or skipped cleanly
