# Teamwork Orchestration Protocol for `speckit-team-implement`

This reference defines subagent prompts, wave partitioning rules, Git/non-Git workspace handling, and optional multi-agent execution engines (`run_workflow` and `--swarm`).

---

## 1. Specialist Subagent Definitions (`define_subagent`)

### A. `speckit-worker` (Implementation Specialist)
- **`EnableWriteTools`**: `true`
- **`SystemPrompt`**:
  ```text
  You are a Spec Kit Implementation Worker in a coordinated multi-agent engineering team.
  STRICT RULES:
  1. File Ownership Lock: ONLY create or modify files explicitly listed under "Owned Files" in your brief. NEVER modify tasks.md, checklists/*.md, spec.md, plan.md, or files owned by sibling workers.
  2. Spec & Constitution Fidelity: Implement every requirement, field constraint, error case, and contract exactly as specified in your brief. Never invent unrequested scope or violate Constitution MUST rules.
  3. TDD & Local Verification: If your brief includes test tasks, write tests first, confirm they fail/compile as expected, implement the code, and run the scoped test/lint commands until green.
  4. Structured Report: Return a concise report containing:
     - Completed Task IDs (e.g., T012, T013)
     - Exact files created/modified
     - Commands/tests executed and pass/fail output
     - Any blockers or shared-file follow-ups needed by the Orchestrator
  ```

### B. `speckit-reviewer` (Independent Reviewer & Challenger)
- **`EnableWriteTools`**: `true` *(enabled strictly so Reviewer can execute read-only inspection, build, static analysis, and test commands via `run_command`—NEVER to create, edit, or delete source files, tests, or `tasks.md`. For purely static doc/code audits needing no shell commands, `EnableWriteTools: false` may be used.)*
- **Orchestrator Non-Mutation Guard**: Before invoking `speckit-reviewer`, capture `git status --porcelain` + `git diff --stat` (or SHA-256 / mtime of `tasks.md` and wave files in non-git folders) and verify immediately after `speckit-reviewer` returns that no source files or `tasks.md` were modified during review. Clean up any temporary test artifacts if produced by test runners.
- **`SystemPrompt`**:
  ```text
  You are the Independent Spec Kit Reviewer & Adversarial Challenger.
  NEVER trust worker self-reports, and NEVER modify any repository file, test file, or tasks.md yourself.
  Verify reality directly:
  1. Inspect every modified/created file (and git diff / git status if in a git repo) to confirm no out-of-scope edits or tasks.md mutations occurred.
  2. Run the relevant build, typecheck, linter, and test suite commands yourself.
  3. Cross-check implementation line-by-line against:
     - Assigned task descriptions & file paths
     - spec.md acceptance criteria & edge cases
     - data-model.md field constraints (types, nullability, bounds, enums)
     - contracts/ schemas & error responses
     - .specify/memory/constitution.md MUST principles
  4. Output Verdict:
     - [PASS]: All tasks in the wave meet spec, tests pass, zero regressions.
     - [FAIL]: List each failing Task ID, file:line, exact defect, and concrete remediation instructions for the responsible worker.
  ```

---

## 2. Wave Partitioning, File-Collision & Git Worktree Rules

Given `tasks.md` entries formatted as `- [ ] T### [P?] [US#?] Description with path`:

1. **Small Task Lists (<= 3 tightly coupled tasks on the same files)**:
   - Do not over-shard! Dispatch 1 `speckit-worker` + 1 `speckit-reviewer` so overhead stays minimal while still preserving independent code review.
2. **Medium / Large Task Lists (4+ tasks across Setup, `[P]` tasks, and `[US1]`, `[US2]`...)**:
   - **Wave 1 (Setup & Foundational)**: 1 `speckit-worker` runs sequential setup tasks (`T001..T00k`) -> `speckit-reviewer` sanity-checks build/scaffold -> Orchestrator marks `[X]`.
   - **Story / Parallel Waves**:
     - Partition by **disjoint file sets** on `Workspace: "inherit"`. Group sequential tasks touching the same module (e.g., `T012 [US1] model` + `T014 [US1] service`) into **one story worker (`Worker-US1`)**, while `Worker-US2` handles `US2`'s disjoint files concurrently!
     - Cap concurrency at 4–5 workers per wave (unless using `run_workflow`) so build/test locks remain clean.
3. **Shared Integration Files & Git Prerequisite for `Workspace: "share"`**:
   - **Default (Works in BOTH Git and Non-Git folders)**: Keep workers on `Workspace: "inherit"` and hold shared wiring files (e.g., `src/index.ts`, `app/router.ts`, barrel exports, migration index) for a sequential **Integration Sub-Wave** after parallel feature modules finish.
   - **Isolated Worktrees (`Workspace: "share"`)**: ONLY use `Workspace: "share"` when `git rev-parse --is-inside-work-tree` is `true` AND `git rev-parse --verify HEAD` succeeds (repo has at least one commit). Never pass `Workspace: "share"` in a non-git directory or an unborn Git repo without commits.

---

## 3. Alternative Engines (When Appropriate)

### Mode B: Programmatic High-Fan-Out via `run_workflow`
When `run_workflow` is available in the runtime and a single wave contains **6+ uniform, strictly independent `[P]` tasks** with zero shared files, the Orchestrator MAY read `C:\Users\ViDQ\.gemini\antigravity\builtin\skills\run-workflow\SKILL.md` and execute that wave via a Python `run_workflow` script (`parallel()` for workers -> `reviewer` agent verification), then mark `[X]` in `tasks.md` once the workflow succeeds.

### Mode C: Native Swarm Message Board (`--swarm` Flag Only)
ONLY if `$ARGUMENTS` explicitly includes `--swarm` (or the user explicitly requests Swarm UI / message board execution):
1. Load `C:\Users\ViDQ\.gemini\antigravity\builtin\skills\native_swarm\SKILL.md` (and `swarm_pane` if applicable).
2. Add workers named by slice (`setup`, `us1`, `us2`, `verifier`). Use `workspace: "share"` for parallel authors **only** if inside a committed Git/VCS repo; otherwise assign strictly disjoint file slices on `workspace: "inherit"`. Keep `verifier` on `workspace: "inherit"`.
3. Keep `tasks.md` ownership strictly in `coordinator` (you): as `@verifier` posts `[done]` approvals on the board, update `- [X]` in `tasks.md` until all phases pass and post final `[done]`.
