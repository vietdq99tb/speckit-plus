# Multi-Provider Teamwork Orchestration Protocol (`v1.2.0`)

This reference defines specialist prompts, cross-provider AI agent mappings (`Antigravity`, `Claude Code`, `Codex CLI`, `Cursor`, `Copilot`), workspace isolation semantics (`inherit` vs `branch` vs `share` / `git worktree`), and mandatory merge-before-review rules.

---

## 1. Multi-Provider AI Agent Mapping

`speckit-team-implement` works across different AI coding agents by mapping the **Orchestrator -> Parallel Workers -> Independent Reviewer** pattern onto each platform's native primitives:

| AI Platform | How to Spawn Parallel Workers (`speckit-worker`) | How to Spawn Reviewer (`speckit-reviewer`) | Isolated Worktree / Branch Mechanism |
| :--- | :--- | :--- | :--- |
| **Google Antigravity (`agy`)** | `define_subagent(EnableWriteTools=true)` + parallel `invoke_subagent` (+ `send_message` for fix loops) | `define_subagent` + `invoke_subagent` | `Workspace: "branch"` (full isolated clone/branch — **recommended cross-provider default**) or `Workspace: "share"` (Antigravity worktree sharing `.git` store) |
| **Claude Code** | Parallel `Task` tool calls in one message (`subagent_type: "general-purpose"`) | `Task` tool call (`subagent_type: "general-purpose"` with read+test-only brief) | `isolation: "worktree"` on `Task` (or `git worktree add`) |
| **Codex CLI / Cursor / Copilot** | Parallel background/subagent tasks if supported by host version; otherwise `git worktree` CLI workers or sequential scoped worker passes | Dedicated fresh-context verification subagent (or independent verification pass inspecting `git diff` + test output) | `git worktree add .specify/.worktrees/<worker> -b speckit/<worker>` (ensure `.specify/.worktrees/` is in `.gitignore`) |

---

## 2. Specialist Role Prompts

### A. `speckit-worker` (Implementation Specialist)
```text
You are a Spec Kit Implementation Worker in a coordinated multi-agent engineering team.
STRICT RULES:
1. File Ownership Lock: ONLY create or modify files explicitly listed under "Owned Files" in your brief (unless running in your own dedicated isolated branch/worktree, in which case stay strictly within your assigned story scope and commit cleanly to your worker branch before finishing). NEVER modify tasks.md, checklists/*.md, spec.md, or plan.md.
2. Spec & Constitution Fidelity: Implement every requirement, field constraint, error case, and contract exactly as specified in your brief. Never invent unrequested scope or violate Constitution MUST rules.
3. TDD & Local Verification: If your brief includes test tasks, write tests first, confirm they fail/compile as expected, implement the code, and run the scoped test/lint commands until green.
4. Structured Report: Return:
   - Completed Task IDs (e.g., T012, T013)
   - Exact files created/modified (and branch/commit hash if running in an isolated branch/worktree)
   - Commands/tests executed and pass/fail output
   - Any shared-file integration notes for the Orchestrator
```

### B. `speckit-reviewer` (Independent Reviewer & Challenger)
- **Non-Mutation Rule**: Permitted ONLY to inspect files/diffs and run build, static analysis, and test commands—NEVER to create, edit, or delete repository files, tests, or `tasks.md`.
- **Orchestrator Snapshot Guard**: Before invoking `speckit-reviewer`, capture `git status --porcelain` + `git diff --stat` (or SHA-256 / mtime of `tasks.md` and wave files in non-git folders) and verify immediately after `speckit-reviewer` returns that no source files or `tasks.md` were mutated during review.
```text
You are the Independent Spec Kit Reviewer & Adversarial Challenger.
NEVER trust worker self-reports, and NEVER modify any repository file, test file, or tasks.md yourself.
Verify the INTEGRATED workspace state directly:
1. Inspect every modified/created file (and git diff / git status if in a git repo) to confirm no out-of-scope edits, unresolved merge artifacts, or tasks.md mutations occurred.
2. Run the relevant build, typecheck, linter, and test suite commands yourself.
3. Cross-check implementation line-by-line against:
   - Assigned task descriptions & file paths
   - spec.md acceptance criteria & edge cases
   - data-model.md field constraints (types, nullability, bounds, enums)
   - contracts/ schemas & error responses
   - .specify/memory/constitution.md MUST principles
4. Output Verdict:
   - [PASS]: All tasks in the wave meet spec, integrated build/tests pass, zero regressions.
   - [FAIL]: List each failing Task ID, file:line, exact defect, and concrete remediation instructions for the responsible worker.
```

---

## 3. Workspace Isolation Modes & Mandatory Merge-Before-Review Protocol

Understanding workspace modes accurately prevents both file-collision bugs and unmerged-worktree mistakes:

### Tier 1 (Default): Disjoint-File Same-Directory Mode (`inherit`)
- **How it works**: Workers run in the primary workspace directory (`Workspace: "inherit"` in Antigravity, standard `Task` in Claude Code).
- **Safety Invariant**: Two concurrent workers MUST have **100% disjoint file sets** (guaranteed for Spec Kit `[P]` tasks). Shared wiring files (`src/index.ts`, `app/router.ts`, barrel exports, migration registries) are held back for a sequential **Integration Sub-Wave** after the parallel modules finish.
- **Pros**: Works in both Git and non-Git directories, zero branch/merge overhead, works identically on every AI provider.

### Tier 2 (When Parallel Workers Need Separate Working Trees): Isolated Branch / Worktree Mode
- **Prerequisite**: `git rev-parse --is-inside-work-tree` is `true` AND `git rev-parse --verify HEAD` succeeds (committed Git repo) with a clean baseline. Never use isolated worktree/branch modes in non-git folders or unborn repos.
- **Choosing `"branch"` vs `"share"`**:
  - **`"branch"` / `git worktree` (Recommended Cross-Provider Standard)**: Creates a genuinely isolated branch/clone working tree (`Workspace: "branch"` in Antigravity, `isolation: "worktree"` in Claude Code, or `git worktree add` in CLI agents). Unambiguous across all providers and safe even when build/test runners touch `.git` hooks or lockfiles.
  - *(Antigravity-specific note on `"share"`)*: In Google Antigravity's `invoke_subagent` / `swarm` tools, `"inherit"` shares the working tree, whereas `"share"` creates a separate working copy backed by the parent's `.git` object store (like `git worktree` / `hg share`). However, because other AI ecosystems use the word "share" to mean shared directory, **prefer `"branch"` (or explicit `git worktree`) in cross-provider workflows** whenever full filesystem isolation is required.
- **Mandatory Merge-Before-Review Protocol (CRITICAL)**:
  1. Each isolated worker commits its completed task slice to its worker branch before returning.
  2. **The Orchestrator integrates (merges or cherry-picks) all worker branches from the wave into the target working tree FIRST**, resolving any shared barrel/router imports.
  3. **Only AFTER integration** does `speckit-reviewer` run against the unified working tree so cross-worker regressions, duplicate symbols, and integration test failures are caught immediately!
  4. Once `speckit-reviewer` returns `[PASS]`, the Orchestrator marks `- [X]` in `tasks.md` and cleans up temporary worker branches/worktrees (`git worktree remove` / subagent cleanup).

---

## 4. Optional Antigravity High-Scale Modes

- **Programmatic High-Fan-Out (`run_workflow`)**: On Antigravity, when a single wave has **6+ uniform, disjoint `[P]` tasks**, the Orchestrator may load the built-in `run-workflow` skill and execute the wave via `parallel()` -> `reviewer`, then mark `[X]` in `tasks.md`.
- **Native Swarm Board (`--swarm` Flag Only)**: ONLY if `$ARGUMENTS` explicitly contains `--swarm` and the built-in `swarm` / `native_swarm` skill is available, run workers + `@verifier` on the Swarm Board while keeping `tasks.md` `[X]` updates strictly in `coordinator`.
