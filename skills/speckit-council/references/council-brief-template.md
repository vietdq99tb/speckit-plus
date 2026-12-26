# Council Decision & Discovery Brief: [TOPIC / FEATURE TITLE]

- **Created**: [YYYY-MM-DD HH:MM]
- **Mode**: `speckit-council` (Multi-Agent Council: Explorer, Architect, Challenger[, Product])
- **Status**: Aligned & Ready for Spec Kit Pipeline
- **Related Feature**: [Path to `specs/<dir>` if bound to an existing feature, otherwise `Unbound (New Feature)`]

---

## 1. Problem Statement & Core Goal

[Concise description of WHAT problem is being solved, WHO it affects, and WHY it matters. Used automatically as the feature description if `/speckit-specify` is invoked without inline arguments.]

## 2. Codebase & Constitution Context

- **Existing Touchpoints / Reusable Assets**: [Key files, modules, services discovered by `council-explorer`, or "Greenfield"]
- **Constitution Status & Alignment**: [Active & compliant with `.specify/memory/constitution.md` | Missing / unfilled template | Conflict or amendment required (cite principle)]
- **Constitution Action**: [`None` | `Create` | `Amend` — `Create` when `constitution.md` is missing/unfilled and project-wide rules were agreed; `Amend` when adding, revising, or removing project-wide `MUST`/`SHOULD` principles or governance rules; `None` when all agreed decisions are feature-scoped and compliant]
- **Proposed Constitution Principles / Amendments**: [`None` — or declarative `MUST`/`SHOULD` project-wide principles, rationale, and suggested `MAJOR`/`MINOR`/`PATCH` semver bump for `/speckit-constitution`]

## 3. Agreed Decisions & Trade-offs

| # | Decision Area | Chosen Approach | Rationale | Rejected Alternatives |
| :--- | :--- | :--- | :--- | :--- |
| D1 | [Area] | [Chosen option] | [Why chosen] | [What was rejected & why] |

## 4. Scope Boundaries

### In Scope
- [Concrete capability / scenario 1]
- [Concrete capability / scenario 2]

### Out of Scope (Explicit Non-Goals)
- [Excluded item 1]

## 5. Key User Scenarios, Edge Cases & Success Criteria

- **Primary Flows**:
  1. [Actor -> Action -> Outcome]
- **Critical Edge Cases & Failure Modes** *(Surfaced by Challenger)*:
  - [Edge case & agreed handling]
- **Measurable Success Signals**:
  - [User/business-focused verifiable metric, technology-agnostic]

## 6. Technical Notes (For `/speckit-plan` Only)

> Keep implementation details separate from Sections 1–5 so `/speckit-specify` stays technology-agnostic while `/speckit-plan` automatically loads architectural decisions from `<FEATURE_DIR>/discussion.md`.

- **Chosen Architecture & Stack Decisions**: [Concrete design, patterns, storage/API choices]
- **Data Model & Contract Implications**: [Entities, invariants, concurrency/locking rules]
- **Performance, Security & Rollback Mitigations**: [Mitigations agreed during Round 2 rebuttal]

## Council Debate Summary

- **Consensus Across Agents**: [Key empirical facts & design points agreed by Explorer, Architect, and Challenger]
- **Key Rebuttals Resolved**:
  - *[Challenger Critique]* -> *[Architect Resolution / Design Hardening]*
- **Accepted Residual Trade-offs**: [Known trade-offs consciously accepted by the user]

## 7. Spec-Ready Handoff Prompts

- **For Project Constitution (`/speckit-constitution` — run FIRST when `Constitution Action` is `Create` or `Amend`; omit when `None`)**:
  ```text
  /speckit-constitution Read .specify/discussions/council-<YYYYMMDD-HHMMSS>-<slug>.md (Section 2: Proposed Constitution Principles / Amendments, and project-wide governance decisions in Section 3) and create or amend .specify/memory/constitution.md for: [1-2 sentence summary of agreed project-wide MUST/SHOULD principles or governance updates].
  ```

- **For Feature Specification (`/speckit-specify` — uses Sections 1–5 only)**:
  ```text
  /speckit-specify Read .specify/discussions/council-<YYYYMMDD-HHMMSS>-<slug>.md (Sections 1-5) and create the feature specification for: [1-2 sentence summary of agreed feature scope, actors, and outcomes].
  ```

- **For Technical Planning (`/speckit-plan` — uses `<FEATURE_DIR>/discussion.md` Section 6 & Council Debate Summary)**:
  ```text
  /speckit-plan Incorporate the architectural decisions and mitigations in the feature's discussion.md (Section 6: Technical Notes and Council Debate Summary).
  ```
