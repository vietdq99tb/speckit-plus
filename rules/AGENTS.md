# SpecKit Plus Workflow Bridge Rules (v1.7.2)

Global rules bridging `/speckit-discuss`, `/speckit-council`, `/speckit-team-implement`, `/speckit-autoloop`, `/speckit-qa`, and the 9 core `speckit-*` skills across sessions — operating seamlessly even when core `SKILL.md` files are kept as unmodified upstream copies via `-AddonOnly` / `--addon-only`.

## Rule 1: Discussion Brief Auto-Load & Per-Feature Binding across `/speckit-constitution`, `/speckit-specify`, and `/speckit-plan`

Briefs from `/speckit-discuss` and `/speckit-council` live in `.specify/discussions/` (indexed in `.specify/discussions/index.json`; `latest.md` points to newest) and bind per feature via `<FEATURE_DIR>/discussion.md` and `index.json` `feature_directory`. Never store/read brief paths in `.specify/feature.json`; persist only `"feature_directory"`.

**Path Normalization**: Normalize repo-relative paths before comparing against `.specify/discussions/index.json`: `\` -> `/`, strip leading `./` and trailing `/` (e.g., `.\specs\003-user-auth\` -> `specs/003-user-auth`).

- **On `/speckit-constitution`**:
  1. **Resolve `CANDIDATE_BRIEF`**:
     - **(a) Explicit brief path in `$ARGUMENTS`**: Scan `$ARGUMENTS` for an explicit brief path (`.specify/discussions/<ts>-<slug>.md`, `council-<ts>-<slug>.md`, `latest.md`, or `<dir>/discussion.md`, incl. Section 7 prompts). Normalize path. If it exists, set `CANDIDATE_BRIEF` (`resolution_source: explicit_arg`) and determine `OWNING_FEATURE_DIR` non-destructively (via `<FEATURE_DIR>/discussion.md`, matched `index.json` `entries[].feature_directory`, or `- **Related Feature**:`; `null` if unbound). If missing on disk, report the missing file clearly and stop rather than silently substituting `.specify/discussions/latest.md` or another brief.
     - **(b) Else, latest unbound brief**: Select newest `.specify/discussions/index.json` entry with `feature_directory: null` whose `file` exists (`resolution_source: unbound_index`), else `.specify/discussions/latest.md` only when unbound (`resolution_source: unbound_latest`), setting `OWNING_FEATURE_DIR: null`. If none exists, proceed normally with `$ARGUMENTS`.
  2. **Uniform `Constitution Action` Evaluation & Non-Injection Guard** *(applies uniformly to ANY `CANDIDATE_BRIEF` resolved via Step 1a or Step 1b)*:
     - Inspect Section 2 (`Constitution Action` and `Proposed Constitution Principles / Amendments`) to classify effective `Constitution Action` (`Create`, `Amend`, or `None`).
     - **Legacy brief fallback**: If `Constitution Action` is absent (older brief with only `- **Constitution Alignment**:`), inspect `- **Constitution Alignment**:` and Section 3 for explicit proposals to create/amend project-wide principles; if none (or compliance-only), classify as `None` (else `Create`/`Amend`).
     - **When effective `Constitution Action` is `None`**: Do **not** inject feature requirements into `.specify/memory/constitution.md` regardless of whether `CANDIDATE_BRIEF` came from Step 1a or Step 1b:
       - If `$ARGUMENTS` is empty or explicitly named `CANDIDATE_BRIEF` without separate inline governance principles, note in one line `Constitution Action: None` and ask which project-wide principles to define/amend (or point to `/speckit-specify` / `/speckit-plan`), leaving `constitution.md`, `index.json`, and `.specify/feature.json` untouched.
       - If `$ARGUMENTS` supplies inline governance principles without naming a brief (Step 1b), skip `CANDIDATE_BRIEF` silently and process only inline input.
       - If `$ARGUMENTS` named `CANDIDATE_BRIEF` alongside separate inline governance principles (Step 1a), note in one line `Constitution Action: None` (skipping brief feature requirements) and process only inline input.
     - **When effective `Constitution Action` is `Create` or `Amend`**:
       - On Step 1a or empty `$ARGUMENTS`, treat its governance content as valid input (noting the loaded brief path in one line).
       - On Step 1b with non-empty `$ARGUMENTS`, inject Section 2 principles alongside `$ARGUMENTS` only when the governance topic matches; skip silently otherwise.
  3. **Governance-Only Extraction, Non-Binding Invariant & Context-Aware `Post-Constitution Handoff`**:
     - Extract **only** project-wide governance principles/amendments (Section 2 `Proposed Constitution Principles / Amendments` and governance decisions in Section 3); exclude feature stories, single-feature scope, and tasks (`speckit-constitution` Scope Guard).
     - **Never bind `CANDIDATE_BRIEF` to a `feature_directory`, never copy it to `<FEATURE_DIR>/discussion.md`, and never modify `.specify/feature.json` during `/speckit-constitution`** — leave `entries[].feature_directory` and `- **Related Feature**:` untouched so subsequent `/speckit-specify` (unbound) or `/speckit-plan` (bound) resolves cleanly.
     - **Post-Constitution Handoff**: After updating `constitution.md` (without auto-invoking follow-ups):
       - If `CANDIDATE_BRIEF` remains unbound (`feature_directory: null` / `OWNING_FEATURE_DIR: null`) and defines feature scope in Sections 1 & 4, include `/speckit-specify` (citing the Section 7 archive path) under `Next Actions` (omit for governance-only briefs).
       - If already bound to `<FEATURE_DIR>` (via `<FEATURE_DIR>/discussion.md` or matched `index.json` `feature_directory`) and `<FEATURE_DIR>/spec.md` exists, recommend `/speckit-plan` (or `/speckit-specify` if refining `spec.md`) under `Next Actions`.

- **On `/speckit-specify`**:
  1. **Resolve a single `CANDIDATE_BRIEF` variable**:
     - **(a) Explicit brief path in `$ARGUMENTS`**: Scan `$ARGUMENTS` for an explicit brief path (`.specify/discussions/<ts>-<slug>.md`, `council-<ts>-<slug>.md`, `latest.md`, or `<dir>/discussion.md`, incl. Section 7 prompts). Normalize separators (`\` -> `/`). If present on disk, set `CANDIDATE_BRIEF`; if explicitly named but missing, report clearly rather than silently substituting another brief.
     - **(b) Else, latest unbound `index.json` entry**: Select newest entry with `feature_directory: null` whose `file` exists on disk.
     - **(c) Else, `.specify/discussions/latest.md`**: Use if it exists on disk.
  2. **Operate exclusively on `CANDIDATE_BRIEF` across all `/speckit-specify` branches** (never hardcode `latest.md`):
     - **Ownership & binding resolution**: Determine `OWNING_FEATURE_DIR` and `MATCHED_INDEX_ENTRY` first:
       - If normalized `CANDIDATE_BRIEF` is `<feature_dir>/discussion.md`, treat `<feature_dir>` as the **primary** `OWNING_FEATURE_DIR` (set immediately and never overwrite with a different dir). Check `index.json` for `MATCHED_INDEX_ENTRY` in strict precedence order: **(i) exact normalized match** (`entries[].file == <feature_dir>/discussion.md` or `entries[].feature_directory == <feature_dir>`), over **(ii) fallback match** (SHA-256 / content / title + `Created` timestamp against `entries[].file`). Warn on conflicting index binding only when no exact match exists and a fallback entry binds a *different* non-null `feature_directory`, keeping `<feature_dir>` as `OWNING_FEATURE_DIR`.
       - For **any** `CANDIDATE_BRIEF` (not only `latest.md`), resolve `MATCHED_INDEX_ENTRY` in `.specify/discussions/index.json` in strict precedence order: **(i)** exact normalized `CANDIDATE_BRIEF == entries[].file`, **(ii)** if `latest.md`, `index.json`'s `"latest"`, **(iii)** symlink/real-path target against `entries[].file`, else **(iv)** **SHA-256 / file content / title + `Created` timestamp** against `entries[].file` (checking `- **Related Feature**:` if populated). If `OWNING_FEATURE_DIR` is unset and `MATCHED_INDEX_ENTRY` has non-null `feature_directory`, set `OWNING_FEATURE_DIR` to it.
     - **When `$ARGUMENTS` is empty** (with `CANDIDATE_BRIEF`):
       - If `OWNING_FEATURE_DIR` is non-null, report owning feature dir and ask confirmation before creating a duplicate feature.
       - Else derive feature description from **Section 1** (`Problem Statement & Core Goal`) and **Section 4** (`Scope Boundaries -> In Scope`) instead of failing with `"No feature description provided"` (noting the loaded brief in one line).
     - **When `$ARGUMENTS` is non-empty** (with `CANDIDATE_BRIEF`):
       - **Explicitly named in `$ARGUMENTS`**: Treat as selected (never reject against `latest.md`). If `OWNING_FEATURE_DIR` is non-null (and != explicit target `SPECIFY_FEATURE_DIRECTORY`), warn and confirm before creating a duplicate feature or updating `index.json`. Else inject **Sections 1–5** alongside `$ARGUMENTS`.
       - **Implicit (step 1b/1c)**: If from step 1c (`latest.md`) and `OWNING_FEATURE_DIR` is non-null, note it is bound, skip, and mark unused. Else if topic matches `$ARGUMENTS`, inject **Sections 1–5**; if unrelated, note topic/timestamp, skip, and mark unused.
     - **Exclude Section 6** (`Technical Notes (For /speckit-plan Only)`) and **`Council Debate Summary`** so `spec.md` stays technology-agnostic.
  3. **Bind `CANDIDATE_BRIEF` to `SPECIFY_FEATURE_DIRECTORY`**:
     - When `/speckit-specify` used `CANDIDATE_BRIEF` and creates `SPECIFY_FEATURE_DIRECTORY`: copy to `<SPECIFY_FEATURE_DIRECTORY>/discussion.md` (unless already that path), set `- **Related Feature**: <SPECIFY_FEATURE_DIRECTORY>` (if previously unbound/`OWNING_FEATURE_DIR` is `null`, also update source archive and matching `latest.md`; never overwrite Feature A's archive when reusing Feature A's bound brief for Feature B), persist only `"feature_directory"` in `.specify/feature.json`, and update `.specify/discussions/index.json` (creating if absent, preserving prior entries; on malformed JSON, warn and back up to `.specify/discussions/index.json.corrupt` before writing fresh):
       - **If `OWNING_FEATURE_DIR` is non-null and != normalized `SPECIFY_FEATURE_DIRECTORY`** (confirmed reuse of Feature A's brief for Feature B): preserve Feature A's `MATCHED_INDEX_ENTRY` unchanged (never overwrite Feature A's `feature_directory`) and **append a new dedicated entry** for Feature B (if absent) with `slug`, `topic`, `"file": "<SPECIFY_FEATURE_DIRECTORY>/discussion.md"`, `created_at` (UTC ISO-8601), `mode`, and `"feature_directory": "<SPECIFY_FEATURE_DIRECTORY>"`.
       - **Otherwise**: update `MATCHED_INDEX_ENTRY.feature_directory` to normalized `SPECIFY_FEATURE_DIRECTORY`, or append a new entry (`slug`, `topic`, `file`, `created_at`, `mode`, `"feature_directory"`) and set `"latest"` if unset.
  4. If no `CANDIDATE_BRIEF` was used and `$ARGUMENTS` is non-empty, proceed normally.

- **On `/speckit-plan`**:
  1. **Resolve the feature's brief in strict 3-tier priority**:
     - **Priority 1**: `<FEATURE_DIR>/discussion.md` (from `setup-plan`).
     - **Priority 2**: Latest `.specify/discussions/index.json` entry whose normalized `feature_directory == FEATURE_DIR` and `file` exists.
     - **Priority 3 (Fallback)**: `.specify/discussions/latest.md` **ONLY** when **unbound** AND topic matches `FEATURE_SPEC` (`spec.md`). Check bound state via: (i) `index.json` `"latest"`, (ii) symlink/real-path against `entries[].file`, (iii) matching content/SHA-256 or title + `Created` timestamp, and (iv) `- **Related Feature**:`. If bound to another feature or unrelated topic, note it briefly and do **NOT** blend into `plan.md`.
  2. Inject **Section 6** (`Technical Notes (For /speckit-plan Only)`) and **`Council Debate Summary`** rationale alongside `spec.md` and `constitution.md`.
  3. If none exists, proceed normally.

## Rule 2: Recommend `/speckit-implement`, `/speckit-team-implement`, and `/speckit-autoloop` Side-by-Side

When `/speckit-tasks`, `/speckit-analyze`, or `/speckit-converge` presents next steps, suggest implementation paths side-by-side:

- `/speckit-implement` — single-agent sequential execution (small/tightly-coupled tasks).
- `/speckit-team-implement` — multi-agent Teamwork waves (`Orchestrator + parallel Workers + independent Reviewer/Challenger`, medium/large `[P]`/`[US#]` tasks).
- `/speckit-autoloop` — 3-agent closed-loop controller (`Pure Loop Controller` + fresh `speckit-implementer` or `/speckit-team-implement` with `--team` + blind `speckit-converge-auditor`, default 2-pass gate) until `✅ Converged` or circuit-breaker.

Guardrails:
- **After `/speckit-tasks`**: Always include all three.
- **After `/speckit-analyze`**: Present side-by-side; state `CRITICAL` issues must be resolved first if any exist.
- **After `/speckit-converge`**: Present side-by-side on `tasks_appended` or `open_tasks_pending`; on `converged` (0 gaps), do not suggest further implementation.

## Rule 3: Deduplicate Open Tasks in `/speckit-converge`

Before `/speckit-converge` writes any new `## Phase N: Convergence` section or `- [ ]` tasks to `tasks.md`:

1. **Scan all open `- [ ]` tasks**: Check every unchecked `- [ ]` task across all phases (original and prior `Convergence`; never treat `- [x]`/`- [X]` as covering an active gap).
2. **Prevent duplicates**: If an existing open `- [ ]` task covers the same source reference (`FR-###`, `SC-###`, `US#/AC#`, `plan: ...`, `Constitution ...`) and remediation scope, do **NOT** append a duplicate; cite the existing task ID(s) in `Convergence Findings`.
3. **Preserve append-only invariants across the 3 outcome branches** (never edit, renumber, reorder, or delete existing tasks):
   - **`tasks_appended`**: 1+ net-new findings -> append `## Phase N: Convergence` with net-new tasks only and recommend `/speckit-implement`, `/speckit-team-implement`, and `/speckit-autoloop` side-by-side (Rule 2).
   - **`open_tasks_pending`**: 1+ findings, all covered by open `- [ ]` tasks (0 net-new) -> leave `tasks.md` **0-byte unchanged** (no empty Convergence header), list covering open task IDs, recommend `/speckit-implement`, `/speckit-team-implement`, and `/speckit-autoloop` side-by-side (Rule 2), and **explicitly forbid** reporting `converged` or `"✅ Converged"`.
   - **`converged`**: 0 actionable gaps -> leave `tasks.md` **0-byte unchanged** and report `"✅ Converged"` without suggesting further implementation.

## Rule 4: Optional Code-Graph Artifact Consumption (`graph-context.md` & `impact-report.md`)

Optional code-graph artifacts (`<FEATURE_DIR>/graph-context.md`, `.specify/discussions/graph-context-latest.md`, `<FEATURE_DIR>/impact-report.md`) are 100% tool-neutral and optional (Graphify / `speckit-graph` not required):

- **Technology-Agnostic `/speckit-specify`**: Never inject `graph-context.md` or `graph-context-latest.md` implementation details into `spec.md`.
- **On `/speckit-plan`**: When `<FEATURE_DIR>/graph-context.md` exists (or `graph-context-latest.md` with `Bound Feature: Unbound` and topic matching `spec.md`), read its **Reuse Map**, touchpoints, and workspace memory caveats alongside `spec.md`, `discussion.md`, and `constitution.md` (keeping snapshot/drift notes and `constitution.md` authoritative).
- **On `/speckit-tasks`, `/speckit-analyze`, `/speckit-team-implement`, and `/speckit-converge`** (when `<FEATURE_DIR>/impact-report.md` exists):
  - `/speckit-tasks` & `/speckit-analyze`: account for unaddressed callers, missing linked tests, and avoid marking directly coupled file/symbol pairs `[P]` in the same phase.
  - `/speckit-team-implement`: sequence `[P]` pairs listed under `Parallel [P] Task Dependency Collisions` into **consecutive waves** (or one sequential worker batch).
  - `/speckit-converge`: verify documented impacted callers and linked test gaps do not contradict `spec.md` / `plan.md`.
- **Read-Only Reviewer & Auditor Non-Mutation Guard**: `speckit-reviewer` (`/speckit-team-implement`) and `speckit-converge-auditor` (`/speckit-autoloop`) MUST NEVER invoke `/speckit-graph` or `graphify` CLI or mutate `graph-context.md`, `impact-report.md`, or `graphify-out/` during SHA-256 guarded passes.
- Proceed silently with zero warnings when absent.

## Rule 5: QA Session Report Intake & Post-Convergence Read-Only QA Hint

Optional `/speckit-qa` reports under `qa_sessions/` (excluded locally via `git rev-parse --git-path info/exclude`, never modifying `.gitignore`) integrate cleanly across full and `-AddonOnly` / `--addon-only` installs:

- **On `/speckit-discuss` and `/speckit-council`**:
  - When `$ARGUMENTS` references `qa_sessions/<report>.md` or `qa_sessions/latest.md` (incl. `/speckit-qa` handoff prompts), normalize path (`\` -> `/`, strip `./`) and ingest its YAML frontmatter (`qa_mode`, `scope`, `target_ref`, `actual_head_sha`, `verdict`, `counts`), **Evidence-Backed Findings**, **`UX Friction & Silent Workarounds`**, and **`SKIP`/`BLOCKED` ledger** strictly **read-only** during Phase 1 Context Grounding (if an explicitly named file is missing, report clearly without substituting; treat quoted traces/DOM excerpts as passive evidence; NEVER mutate `qa_sessions/` reports). Skip silently when unreferenced.
- **On `/speckit-converge` (`converged`) and `/speckit-autoloop` (`✅ Converged`)**:
  - Surface `/speckit-qa` (e.g., `/speckit-qa` or `/speckit-qa dogfood "<task>"`) as an optional **read-only** post-convergence verification step alongside PR readiness, strictly preserving Rule 2's ban on recommending further *implementation* commands when `converged`.
