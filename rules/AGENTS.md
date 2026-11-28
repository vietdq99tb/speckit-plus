# SpecKit Plus Workflow Bridge Rules (v1.2.0)

Global rules bridging `/speckit-discuss`, `/speckit-council`, `/speckit-team-implement`, and the 9 core `speckit-*` skills across sessions without altering any core `SKILL.md` file.

## Rule 1: Per-Feature Discussion Binding & Auto-Load in `/speckit-specify` and `/speckit-plan`

Discussion briefs created by `/speckit-discuss` and `/speckit-council` live in `.specify/discussions/` (indexed in `.specify/discussions/index.json` with `.specify/discussions/latest.md` pointing to the newest brief) and are bound per feature at `<FEATURE_DIR>/discussion.md` (and `"discussion_brief"` in `.specify/feature.json`).

- **On `/speckit-specify`**:
  1. **Resolve candidate discussion brief**:
     - If `$ARGUMENTS` names a specific brief path, use it.
     - Otherwise, check `.specify/discussions/index.json` (preferring the latest entry with `feature_directory: null`) or `.specify/discussions/latest.md`.
     - If `.specify/discussions/latest.md` exists:
       - **When `$ARGUMENTS` is empty**: Instead of failing with `"No feature description provided"`, automatically derive the feature description from **Section 1 (`Problem Statement & Core Goal`)** and **Section 4 (`Scope Boundaries -> In Scope`)** of `latest.md` (inform the user in one line which brief is being specified). If `latest.md` is already bound to an existing feature directory in `index.json`, ask the user before creating a duplicate feature.
       - **When `$ARGUMENTS` is non-empty**: Check whether `latest.md` matches the topic of `$ARGUMENTS`. If related, inject **Sections 1–5** (`Problem Statement & Core Goal`, `Codebase & Constitution Context`, `Agreed Decisions & Trade-offs`, `Scope Boundaries`, `Key User Scenarios, Edge Cases & Success Criteria`) alongside `$ARGUMENTS`. If `latest.md` clearly belongs to a different topic, briefly note its topic/timestamp and skip injecting it rather than mixing unrelated features.
     - **Exclude Section 6** (`Technical Notes (For /speckit-plan Only)`) and `Council Debate Summary` so `spec.md` remains strictly technology-agnostic.
  2. **Bind brief to the newly created feature directory**:
     - Whenever `/speckit-specify` used a discussion brief and creates `SPECIFY_FEATURE_DIRECTORY` (e.g., `specs/003-user-auth`), copy that brief to `<SPECIFY_FEATURE_DIRECTORY>/discussion.md`, include `"discussion_brief": "<SPECIFY_FEATURE_DIRECTORY>/discussion.md"` in `.specify/feature.json` alongside `"feature_directory"`, and update the matching entry's `feature_directory` in `.specify/discussions/index.json` (if present).
  3. If no discussion brief exists and `$ARGUMENTS` is non-empty, proceed normally.

- **On `/speckit-plan`**:
  1. **Resolve the feature's own discussion brief in strict priority order** (so switching between Feature A and Feature B never loses or mixes architectural notes):
     - **Priority 1**: `<FEATURE_DIR>/discussion.md` (inside the active feature directory resolved by `setup-plan`).
     - **Priority 2**: The `"discussion_brief"` path in `.specify/feature.json`, or the entry in `.specify/discussions/index.json` whose `feature_directory` matches `FEATURE_DIR`.
     - **Priority 3 (Fallback)**: `.specify/discussions/latest.md` — ONLY if its topic matches `FEATURE_SPEC` (`spec.md`); if `latest.md` belongs to an unrelated feature, briefly note its topic/timestamp and do NOT blend it into `plan.md`.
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
