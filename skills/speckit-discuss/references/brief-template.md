# Decision & Discovery Brief: [TOPIC / FEATURE TITLE]

- **Created**: [YYYY-MM-DD HH:MM]
- **Mode**: `speckit-discuss` (AI-User Alignment)
- **Status**: Aligned & Ready for Spec Kit Pipeline
- **Related Feature**: [Path to `specs/<dir>` if bound to an existing feature, otherwise `Unbound (New Feature)`]

---

## 1. Problem Statement & Core Goal

[Concise description of WHAT problem is being solved, WHO it affects, and WHY it matters. Used automatically as the feature description if `/speckit-specify` is invoked without inline arguments.]

## 2. Codebase & Constitution Context

- **Existing Touchpoints / Reusable Assets**: [Key files, modules, services, or "Greenfield"]
- **Constitution Alignment**: [Confirmed compliant with `.specify/memory/constitution.md`, or list specific amendment needed]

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
- **Critical Edge Cases & Failure Modes**:
  - [Edge case & agreed handling]
- **Measurable Success Signals**:
  - [User/business-focused verifiable metric]

## 6. Technical Notes (For `/speckit-plan` Only)

> Keep implementation details separate from business requirements so `/speckit-specify` stays technology-agnostic while `/speckit-plan` retains architectural decisions via `<FEATURE_DIR>/discussion.md`.

- [Architectural choices, data model notes, performance/security constraints]

## 7. Spec-Ready Handoff Prompts

- **For Feature Specification (`/speckit-specify`)**:
  ```text
  /speckit-specify Read .specify/discussions/<YYYYMMDD-HHMMSS>-<slug>.md (Sections 1-5) and create the feature specification for: [1-2 sentence summary of agreed feature scope, actors, and outcomes].
  ```

- **For Technical Planning (`/speckit-plan`, once `spec.md` exists)**:
  ```text
  /speckit-plan Incorporate the architectural decisions in the feature's discussion.md (Section 6: Technical Notes).
  ```
