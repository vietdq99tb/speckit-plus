# SpecKit Plus Workflow Bridge Rules (v1.3.0)

Global rules bridging `/speckit-discuss`, `/speckit-council`, `/speckit-team-implement`, and the 9 core `speckit-*` skills across sessions without altering any core `SKILL.md` file.

## Rule 1: Per-Feature Discussion Binding & Auto-Load in `/speckit-specify` and `/speckit-plan`

Discussion briefs created by `/speckit-discuss` and `/speckit-council` live in `.specify/discussions/` (indexed in `.specify/discussions/index.json` with `.specify/discussions/latest.md` pointing to the newest brief) and are bound per feature via `<FEATURE_DIR>/discussion.md` and `feature_directory` in `.specify/discussions/index.json`. Never store or read brief paths in `.specify/feature.json`; persist only `"feature_directory"` in `.specify/feature.json`.

**Path Normalization**: When comparing feature or brief paths against `.specify/discussions/index.json`, normalize both paths relative to the repository root by converting `\` to `/`, stripping any leading `./`, and stripping any trailing `/` (e.g., `.\specs\003-user-auth\` -> `specs/003-user-auth`).

- **On `/speckit-specify`**:
  1. **Resolve a single `CANDIDATE_BRIEF` variable**:
     - **(a) Explicit brief path in `$ARGUMENTS`**: Scan `$ARGUMENTS` for an explicit brief path (e.g., `.specify/discussions/<timestamp>-<slug>.md`, `.specify/discussions/council-<timestamp>-<slug>.md`, `.specify/discussions/latest.md`, or `<dir>/discussion.md`, including inside Section 7 prompts such as `/speckit-specify Read .specify/discussions/<ts>-<slug>.md (Sections 1-5) and create the feature specification for: ...`). Normalize separators (`\` -> `/`). If found and the file exists on disk, set `CANDIDATE_BRIEF` to that normalized path. If `$ARGUMENTS` explicitly names a brief path that does not exist on disk, report the missing file clearly rather than silently substituting a different brief.
     - **(b) Else, latest unbound entry in `index.json`**: Check `.specify/discussions/index.json` and select the newest entry with `feature_directory: null` whose `file` exists on disk; set `CANDIDATE_BRIEF` to that normalized `file` path.
     - **(c) Else, `.specify/discussions/latest.md`**: If `.specify/discussions/latest.md` exists on disk, set `CANDIDATE_BRIEF` to `.specify/discussions/latest.md`.
  2. **Operate exclusively on `CANDIDATE_BRIEF` across all `/speckit-specify` branches** (never hardcode `latest.md`):
     - To check whether `CANDIDATE_BRIEF` is already bound in `.specify/discussions/index.json`, match normalized `CANDIDATE_BRIEF` against `entries[].file` (if `CANDIDATE_BRIEF` is `.specify/discussions/latest.md`, resolve its underlying archive entry via `index.json`'s `"latest"` field, symlink/real-path target, or matching content/SHA-256 / title + `Created` timestamp against `entries[].file`).
     - **When `$ARGUMENTS` is empty** (if `CANDIDATE_BRIEF` is set):
       - If `CANDIDATE_BRIEF` is already bound to a non-null `feature_directory` in `index.json`, inform the user which existing feature directory it is bound to and ask for confirmation before creating a duplicate feature.
       - Otherwise, instead of failing with `"No feature description provided"`, automatically derive the feature description from **Section 1 (`Problem Statement & Core Goal`)** and **Section 4 (`Scope Boundaries -> In Scope`)** of `CANDIDATE_BRIEF` (inform the user in one line which brief path is being specified).
     - **When `$ARGUMENTS` is non-empty** (if `CANDIDATE_BRIEF` is set):
       - **If `$ARGUMENTS` explicitly named `CANDIDATE_BRIEF`**: Treat `CANDIDATE_BRIEF` as explicitly selected (do not reject it against `latest.md`). If `CANDIDATE_BRIEF` is already bound to a non-null `feature_directory` in `index.json` (and does not match an explicitly targeted `SPECIFY_FEATURE_DIRECTORY`), warn the user of the existing binding and confirm before creating a duplicate feature or updating `index.json`. Otherwise, inject **Sections 1–5** (`Problem Statement & Core Goal`, `Codebase & Constitution Context`, `Agreed Decisions & Trade-offs`, `Scope Boundaries`, `Key User Scenarios, Edge Cases & Success Criteria`) of `CANDIDATE_BRIEF` alongside any inline description/summary in `$ARGUMENTS`.
       - **If `$ARGUMENTS` did NOT explicitly name a brief path** (resolved via step 1b or 1c):
         - If `CANDIDATE_BRIEF` came from step 1c (`.specify/discussions/latest.md`) and is already bound to a non-null `feature_directory` in `index.json`, briefly note that `latest.md` is already bound to that feature, skip injecting it, and mark `CANDIDATE_BRIEF` as unused.
         - Otherwise, check whether `CANDIDATE_BRIEF`'s topic matches `$ARGUMENTS`. If related, inject **Sections 1–5** of `CANDIDATE_BRIEF` alongside `$ARGUMENTS`. If `CANDIDATE_BRIEF` clearly belongs to a different topic, briefly note its topic/timestamp, skip injecting it, and mark `CANDIDATE_BRIEF` as unused rather than mixing unrelated features.
     - **Exclude Section 6** (`Technical Notes (For /speckit-plan Only)`) and **`Council Debate Summary`** whenever injecting `CANDIDATE_BRIEF` into `/speckit-specify`, so `spec.md` remains strictly technology-agnostic.
  3. **Bind `CANDIDATE_BRIEF` to the newly created feature directory**:
     - Whenever `/speckit-specify` used `CANDIDATE_BRIEF` and creates `SPECIFY_FEATURE_DIRECTORY` (e.g., `specs/003-user-auth`), copy `CANDIDATE_BRIEF` to `<SPECIFY_FEATURE_DIRECTORY>/discussion.md`, persist only `"feature_directory"` in `.specify/feature.json` (never write brief paths into `.specify/feature.json`), and update the matching entry's `feature_directory` in `.specify/discussions/index.json` (if present, matching normalized `CANDIDATE_BRIEF` or the archive entry resolved for `latest.md` in step 2 above) to normalized `SPECIFY_FEATURE_DIRECTORY`.
  4. If no `CANDIDATE_BRIEF` was used and `$ARGUMENTS` is non-empty, proceed normally.

- **On `/speckit-plan`**:
  1. **Resolve the feature's own discussion brief in strict 3-tier priority order** (so switching between Feature A and Feature B never loses or mixes architectural notes):
     - **Priority 1**: `<FEATURE_DIR>/discussion.md` (inside the active `FEATURE_DIR` resolved by `setup-plan`).
     - **Priority 2**: The latest entry in `.specify/discussions/index.json` whose normalized `feature_directory` exactly matches normalized `FEATURE_DIR`, provided its `file` exists on disk.
     - **Priority 3 (Fallback)**: `.specify/discussions/latest.md` — **ONLY** when it is **unbound** AND its topic matches `FEATURE_SPEC` (`spec.md`). To detect whether `latest.md` is already bound (whether `latest.md` is a file copy or symlink), check: (i) the `index.json` entry referenced by `"latest"`, (ii) symlink/real-path target resolution against `entries[].file`, (iii) any `index.json` entry whose `file` has identical content/SHA-256 or matching title + `Created` timestamp, and (iv) `latest.md`'s `- **Related Feature**:` line. If `latest.md` is bound to a non-null `feature_directory` (other than normalized `FEATURE_DIR`) or belongs to an unrelated topic, briefly note its topic/timestamp (and bound feature, if any) and do **NOT** blend it into `plan.md`.
  2. When a matching brief is found, inject **Section 6** (`Technical Notes (For /speckit-plan Only)`) plus any technical/architectural rationale under **`Council Debate Summary`** alongside `FEATURE_SPEC` (`spec.md`) and `.specify/memory/constitution.md`.
  3. If no matching brief or technical section exists, proceed normally.

## Rule 2: Recommend Both `/speckit-implement` and `/speckit-team-implement` Side-by-Side

Whenever `/speckit-tasks`, `/speckit-analyze`, or `/speckit-converge` finishes and presents next steps or completion output, automatically suggest **both** implementation paths side-by-side:

- `/speckit-implement` — standard single-agent sequential execution of `tasks.md` (best for small/tightly-coupled task lists).
- `/speckit-team-implement` — multi-agent Teamwork wave execution (`Orchestrator + parallel Workers + independent Reviewer/Challenger`, best for medium/large `[P]` and `[US#]` task lists).

Apply command-specific guardrails:
- **After `/speckit-tasks`**: Always include both `/speckit-implement` and `/speckit-team-implement` in next steps.
- **After `/speckit-analyze`**: Present both side-by-side; if `CRITICAL` issues were detected, state clearly that `CRITICAL` issues must be resolved before running either command.
- **After `/speckit-converge`**: Present both side-by-side when `tasks_appended` (or unchecked tasks remain in `tasks.md`); when `converged` (0 gaps remaining), respect the `converged` result without suggesting further implementation.

## Rule 3: Deduplicate Open Tasks in `/speckit-converge`

Before `/speckit-converge` appends any new `## Phase N: Convergence` section or `- [ ]` tasks to `tasks.md`:

1. **Scan all currently open `- [ ]` tasks**: Inspect every unchecked `- [ ]` task across all phases of `tasks.md` — covering **both** initial/original phases and any prior `Convergence` phases. (Do not treat completed `- [x]` / `- [X]` tasks as covering an active codebase gap, since completion claims are not evidence and `/speckit-converge` is append-only.)
2. **Prevent duplicate task creation**: For each actionable finding, check whether an existing open `- [ ]` task already covers the same requirement/source reference (e.g., `FR-###`, `SC-###`, `US#/AC#`, `plan: ...`, `Constitution ...`) **and** the same underlying gap/remediation scope. If so, do **NOT** append a duplicate `- [ ]` task; instead, reference the existing open task ID(s) in the in-session `Convergence Findings` summary.
3. **Preserve append-only and no-empty-header invariants**: Never edit, renumber, reorder, or delete existing tasks in `tasks.md`. If all actionable findings are already covered by existing open `- [ ]` tasks (zero net-new tasks to append), leave `tasks.md` **byte-for-byte unchanged** (do not append an empty `## Phase N: Convergence` header), report the existing open task IDs covering those gaps, and follow Rule 2 by suggesting both `/speckit-implement` and `/speckit-team-implement` since unchecked tasks remain in `tasks.md`.
