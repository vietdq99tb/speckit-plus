# SpecKit Workflow Bridge Rules

Global always-on rules bridging `/speckit-discuss`, `/speckit-council`, `/speckit-team-implement`, and the 9 core `speckit-*` skills without altering any `SKILL.md` file.

## Rule 1: Auto-Load `.specify/discussions/latest.md` in `/speckit-specify` and `/speckit-plan`

Whenever running `/speckit-specify` or `/speckit-plan` (including in a fresh conversation, before drafting `spec.md` or `plan.md`), check whether `.specify/discussions/latest.md` exists in the project root:

- **On `/speckit-specify`**:
  - If `.specify/discussions/latest.md` exists, automatically read it and inject **Sections 1–5** (`1. Problem Statement & Core Goal`, `2. Codebase & Constitution Context`, `3. Agreed Decisions & Trade-offs`, `4. Scope Boundaries`, `5. Key User Scenarios, Edge Cases & Success Criteria`) as grounding context alongside `$ARGUMENTS`.
  - **Exclude Section 6** (`Technical Notes (For /speckit-plan Only)`) and any implementation-specific council notes so `spec.md` remains strictly technology-agnostic.
  - If `.specify/discussions/latest.md` appears unrelated to explicit `$ARGUMENTS`, briefly note the `latest.md` topic and timestamp to the user before proceeding (do not silently mix unrelated feature scopes).
  - If `.specify/discussions/latest.md` does not exist, skip silently and proceed normally.

- **On `/speckit-plan`**:
  - If `.specify/discussions/latest.md` exists, automatically read it and inject **Section 6** (`Technical Notes (For /speckit-plan Only)`) — plus any technical/architectural rationale under `Council Debate Summary` if present (match by heading title as well as section number) — alongside `FEATURE_SPEC` (`spec.md`) and `.specify/memory/constitution.md`.
  - If `.specify/discussions/latest.md` clearly belongs to an unrelated feature compared to `FEATURE_SPEC` (`spec.md`), briefly note the `latest.md` topic and timestamp to the user rather than silently blending stale Section 6 notes into `plan.md`.
  - If `.specify/discussions/latest.md` or Section 6 is missing or empty, proceed normally.

## Rule 2: Recommend Both `/speckit-implement` and `/speckit-team-implement` Side-by-Side

Whenever `/speckit-tasks`, `/speckit-analyze`, or `/speckit-converge` finishes and presents next steps or completion output, automatically suggest **both** implementation paths side-by-side:

- `/speckit-implement` — standard single-agent sequential execution of `tasks.md`.
- `/speckit-team-implement` — multi-agent Teamwork wave execution (`Orchestrator + parallel Workers + independent Reviewer/Challenger`).

Apply command-specific guardrails:

- **After `/speckit-tasks`**: Always include both `/speckit-implement` and `/speckit-team-implement` in the next-steps section.
- **After `/speckit-analyze`**: Always present both `/speckit-implement` and `/speckit-team-implement` side-by-side when suggesting implementation; if `CRITICAL` issues were detected, state clearly that `CRITICAL` issues should be resolved first before running either `/speckit-implement` or `/speckit-team-implement`.
- **After `/speckit-converge`**: When `tasks_appended` (or unchecked tasks remain in `tasks.md`), present both `/speckit-implement` and `/speckit-team-implement` side-by-side; when `converged` (0 gaps remaining and all tasks complete), respect the `converged` result without pushing unnecessary implementation.
