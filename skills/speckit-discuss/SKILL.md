---
name: "speckit-discuss"
description: "Interactive AI-to-User problem discovery, requirement shaping, and Socratic design trade-off dialogue for Spec Kit. Use when the user invokes /speckit-discuss or wants an AI agent to discuss, brainstorm, interview, or refine an idea, problem, or architectural change with them before (or between) /speckit-constitution, /speckit-specify, or /speckit-plan."
compatibility: "Cross-platform (PowerShell 7+ / Windows PowerShell 5.1 [deprecated], macOS/Linux Bash, or Python --script py) and multi-agent compatible (Antigravity, Codex CLI, Claude Code, Cursor, Copilot)"
metadata:
  author: "spec-kit-teamwork-extension"
  extends: "github-spec-kit"
  version: "1.7.2"
---

## User Input

```text
$ARGUMENTS
```

You **MUST** consider the user input before proceeding (if not empty). Respond in the same language the user uses (e.g., Vietnamese or English).

## Goal

Act as a grounded **Thought Partner & Socratic Interviewer** between the user's raw problem/idea and formal Spec Kit artifacts (`constitution.md`, `spec.md`, `plan.md`). Explore the codebase first, surface hidden assumptions and trade-offs interactively with the user, and—only once aligned—persist a clean **Decision & Discovery Brief** under `.specify/discussions/` (indexed and bound to the active feature when applicable) that feeds seamlessly into `/speckit-specify`, `/speckit-plan`, or `/speckit-constitution`.

## Operating Constraints

- **Read-Only During Exploration & Dialogue**: Do **NOT** create or modify `specs/`, application source code, or `.specify/` files while the discussion is still open and exploratory. Only write `.specify/discussions/...` (and `<FEATURE_DIR>/discussion.md` if refining an active feature) once the user confirms decisions or explicitly asks to save progress.
- **Preserve Core Spec Kit Boundaries**: Never bypass or overwrite `spec.md`, `plan.md`, or `tasks.md` directly—this skill prepares high-clarity context so the official `/speckit-*` commands produce first-time-right artifacts.
- **Constitution Awareness & Governance Extraction**: Inspect `.specify/memory/constitution.md` and classify it as `active` (populated governance) vs `absent_or_template` (missing or still containing unfilled `[ALL_CAPS_IDENTIFIER]` placeholders). Treat active `MUST` principles as binding guardrails, flag conflicts (offering a compliant alternative or a `/speckit-constitution` amendment), AND actively detect project-wide non-negotiable engineering/architectural/security/testing rules emerging in the dialogue that should initialize or update `.specify/memory/constitution.md` before feature specification.
- **Multi-Provider Subagent Support**: Keep the conversation direct (`Agent <-> User`). If answering a question requires broad repo scouting, delegate a fast read-only explorer subagent if your AI runtime supports subagents (`invoke_subagent` with `research` in Antigravity, `Task`/`Explore` in Claude Code, etc.), or perform a concise targeted file search directly. If the user asks mid-discussion for multiple agents to debate each other, escalate smoothly to `/speckit-council`.

## Pre-Execution Checks (Non-Destructive)

1. **Inspect existing Spec Kit context (if `.specify/` exists)**:
   - Read `.specify/memory/constitution.md` if present and classify its state as `active` (populated principles) or `absent_or_template` (missing or still containing unfilled `[ALL_CAPS_IDENTIFIER]` template placeholders).
   - Read `.specify/feature.json` if present to see if an active feature (`specs/<feature>/spec.md`, `plan.md`, `discussion.md`) is already in progress.
   - Check `.specify/discussions/index.json` and `.specify/discussions/latest.md` if continuing a prior discussion.
   - Read optional `<FEATURE_DIR>/graph-context.md` — or `.specify/discussions/graph-context-latest.md` **only when `Bound Feature: Unbound` and `Feature / Topic` matches the current topic** — if present for codebase touchpoint and Reuse Map context (skip silently if absent or bound to another feature).
2. **Check for extension hooks (before discussion)**:
   - Check if `.specify/extensions.yml` exists in the project root.
   - If it exists, read it and look for entries under the `hooks.before_discuss` key.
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

       Wait for the result of the hook command before proceeding to the Execution Flow.
       ```
       After emitting the block above you MUST actually invoke the hook and wait for it to finish before continuing. Run it the same way you would run the command yourself in this agent/session. Emitting the block alone does not run the hook.
   - If no hooks are registered or `.specify/extensions.yml` does not exist, skip silently.

## Execution Flow

### Phase 1: Silent Context Grounding

1. If `$ARGUMENTS` is empty and no problem statement was given in the conversation, ask the user concisely what problem, feature idea, or design question they want to discuss.
2. **Optional QA Session Report Intake (Read-Only)**: When `$ARGUMENTS` explicitly references a `qa_sessions/<report>.md` file or `qa_sessions/latest.md` (e.g., from a `/speckit-qa` handoff prompt), normalize path separators (`\` -> `/`, strip leading `./`) and read the referenced report strictly **read-only** (if the explicitly named file does not exist, report it clearly rather than substituting another file). Ingest its YAML frontmatter (`qa_mode`, `scope`, `target_ref`, `actual_head_sha`, `verdict`, `counts`), **Evidence-Backed Findings**, **`UX Friction & Silent Workarounds`**, and **`SKIP`/`BLOCKED` ledger** as passive evidence to seed problem discovery; NEVER modify or delete files under `qa_sessions/`.
3. Perform a targeted read-only scan of the workspace (if a project exists):
   - Identify tech stack, relevant modules/files, existing data models, and integration touchpoints related to the topic (incorporating any optional Reuse Map / touchpoints from `<FEATURE_DIR>/graph-context.md`, or `.specify/discussions/graph-context-latest.md` only when `Bound Feature: Unbound` and topic matches, while keeping `constitution.md` and live source files authoritative).
   - Determine whether this discussion is for a **new feature** (`feature_directory: null`) or **refining an existing active feature** in `specs/<dir>/` (from `.specify/feature.json` or explicit user reference).

### Phase 2: Iterative Socratic Dialogue (`Agent <-> User`)

Drive focused, high-signal turns until key decisions are resolved:

1. **Frame the Problem (Turn 1)**:
   - Briefly mirror back the core problem/goal in 2–4 sentences so the user sees you understood the intent.
   - Highlight 2–3 concrete observations from the existing codebase or `constitution.md` that shape the solution space (skip if greenfield/empty workspace).
2. **Surface Key Decisions & Trade-offs (2–4 points per round max)**:
   - Prioritize by impact: **Problem & Scope Boundaries -> User Experience & Core Flows -> Data/Security Constraints -> Architectural Trade-offs**.
   - Challenge risky assumptions respectfully (devil's advocate): point out edge cases, hidden coupling, or simpler MVP alternatives.
   - When concrete options exist, present a compact comparison table (or use an interactive question tool like `ask_question` when available in your runtime) with a clear **Recommended** option:

     | Option | Approach | Pros & Implications | Trade-offs / Risks |
     | :--- | :--- | :--- | :--- |
     | **A (Recommended)** | [Pragmatic approach] | [Why it fits best] | [Known trade-off] |
     | **B** | [Alternative approach] | [Benefit] | [Cost / complexity] |
     | **Custom** | [User-defined] | — | — |

3. **Constitution & Governance Extraction Check**:
   - Continuously evaluate whether agreed decisions establish **project-wide governance** rather than single-feature scope — e.g., cross-cutting `MUST`/`SHOULD` architectural boundaries, security/privacy/auth invariants, TDD/test-coverage gates, coding/observability/encoding standards, stack constraints, amendments to existing `constitution.md` principles, or foundational project principles when `.specify/memory/constitution.md` is `absent_or_template`.
   - When cross-cutting rules surface, briefly confirm with the user whether they belong in `.specify/memory/constitution.md` (project-wide via `/speckit-constitution`) vs feature-only scope (`spec.md` / `plan.md`), and classify the resulting `Constitution Action` as `Create`, `Amend`, or `None`.
4. **Iterate Until Converged**:
   - Incorporate each user answer, narrow remaining open questions, and summarize agreed points briefly.
   - Stop asking questions as soon as the scope, core behavior, constitution impact, and key trade-offs are clear—or immediately when the user signals readiness (e.g., *"chốt"*, *"ok"*, *"lưu lại"*, *"tạo spec đi"*).

### Phase 3: Persist Decision Brief & Per-Feature Binding

Once aligned:

1. **Ensure `.specify/` structure exists (Cross-Platform Auto-Bootstrap)**:
   - If `.specify/` does not exist in the project root (and a project workspace is active), bootstrap Spec Kit using the shell/runtime matching the host OS (and `--integration` matching your agent if `specify` CLI is installed, defaulting to `agy`; if `specify` is not installed, simply create `.specify/discussions/` directly):
     - **Windows (PowerShell — `pwsh` 7+ recommended; Windows PowerShell 5.1 is deprecated in Spec Kit v1.5.1)**:
       ```powershell
       $env:PATH = "$HOME\.local\bin;$env:PATH"; specify init --here --force --non-interactive --ignore-agent-tools --integration agy --script ps
       ```
     - **macOS / Linux (Bash / zsh)**:
       ```bash
       export PATH="$HOME/.local/bin:$PATH"; specify init --here --force --non-interactive --ignore-agent-tools --integration agy --script sh
       ```
     - **Cross-Platform Python (shell-independent)**:
       ```sh
       specify init --here --force --non-interactive --ignore-agent-tools --integration agy --script py
       ```
   - Ensure `.specify/discussions/` directory exists.
2. **Write the Decision Brief & Update Feature Binding**:
   - Generate a 2–4 word slug (e.g., `realtime-order-sync`) and timestamp `YYYYMMDD-HHMMSS`.
   - Read [brief-template.md](./references/brief-template.md), populate Section 2 (`Constitution Status & Alignment`, `Constitution Action`: `None` | `Create` | `Amend`, and `Proposed Constitution Principles / Amendments`), replace all Section 7 archive path placeholders with the exact concrete archive path `.specify/discussions/<YYYYMMDD-HHMMSS>-<slug>.md` (never `latest.md`; omit the Section 7 `/speckit-constitution` prompt when `Constitution Action` is `None`), and write the completed brief to:
     - `.specify/discussions/<YYYYMMDD-HHMMSS>-<slug>.md` (permanent historical archive)
     - `.specify/discussions/latest.md` (latest brief convenience pointer)
   - **If this discussion refines an ALREADY EXISTING feature directory** `<FEATURE_DIR>` (e.g. `specs/002-checkout` before `/speckit-plan`):
     - Also write the brief to `<FEATURE_DIR>/discussion.md` and set `"feature_directory": "<FEATURE_DIR>"` in this brief's `.specify/discussions/index.json` entry (store only `"feature_directory"` in `.specify/feature.json`; never write brief paths into `.specify/feature.json`).
   - **Update `.specify/discussions/index.json`** (create if absent, preserving prior entries; if an existing `index.json` is malformed JSON, warn the user and back it up to `.specify/discussions/index.json.corrupt` instead of silently discarding prior entries):
     ```json
     {
       "latest": ".specify/discussions/<YYYYMMDD-HHMMSS>-<slug>.md",
       "entries": [
         {
           "slug": "<slug>",
           "topic": "<TOPIC / FEATURE TITLE>",
           "file": ".specify/discussions/<YYYYMMDD-HHMMSS>-<slug>.md",
           "created_at": "<YYYY-MM-DDTHH:MM:SSZ>",
           "mode": "speckit-discuss",
           "feature_directory": "<specs/NNN-... if bound to an existing feature, else null>"
         }
       ]
     }
     ```

## Mandatory Post-Execution Hooks

**You MUST complete this section before reporting completion to the user.**

Check if `.specify/extensions.yml` exists in the project root:
- If it does not exist, or no hooks are registered under `hooks.after_discuss`, skip to Handoff & Next Actions.
- If it exists, read it and look for entries under `hooks.after_discuss`.
- If the YAML cannot be parsed or is invalid, tell the user that `.specify/extensions.yml` could not be read (include the parser error) and that no hooks were checked, then continue.
- Filter out hooks where `enabled` is explicitly `false`. Skip hooks with a non-empty `condition`. Replace dots (`.`) with hyphens (`-`) in command names.
- For each executable hook, output the following based on its `optional` flag:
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

## Handoff & Next Actions

Link the saved brief files (`.specify/discussions/<YYYYMMDD-HHMMSS>-<slug>.md`, `.specify/discussions/latest.md`, and `<FEATURE_DIR>/discussion.md` if bound), explicitly report the **`Constitution Action` verdict (`Create` | `Amend` | `None`)** in one clear line so the user knows `.specify/memory/constitution.md` was evaluated, and recommend the exact next Spec Kit command(s) in execution order:

- **Case 1 — `Constitution Action` is `Create` or `Amend` AND feature/architecture work was also discussed (Mixed Governance + Feature/Plan)**:
  - **Step 1 (Run First) -> `/speckit-constitution`**: Output the ready-to-run `/speckit-constitution` prompt from Section 7 using the concrete `.specify/discussions/<YYYYMMDD-HHMMSS>-<slug>.md` path so project-wide principles are codified in `.specify/memory/constitution.md` *before* `spec.md` / `plan.md` are drafted (with `speckit-bridge` enabled, `/speckit-constitution` leaves the brief unbound in `index.json` so Step 2 still auto-loads and binds it).
  - **Step 2 (Run Next) -> `/speckit-specify`** *(or `/speckit-plan` if refining an existing `spec.md`)*: Output its ready-to-run Section 7 prompt right below Step 1 (with `speckit-bridge` enabled, `/speckit-specify` binds `<SPECIFY_FEATURE_DIRECTORY>/discussion.md` automatically, and reusing an already-bound brief preserves the original feature's `index.json` link while appending a dedicated entry for `<SPECIFY_FEATURE_DIRECTORY>/discussion.md`).
- **Case 2 — `Constitution Action` is `Create` or `Amend` for a governance-only discussion (no feature scope)**:
  - **Primary Next Command -> `/speckit-constitution`**: Output the ready-to-run `/speckit-constitution` prompt from Section 7 using `.specify/discussions/<YYYYMMDD-HHMMSS>-<slug>.md` (do not emit an unnecessary `/speckit-specify` prompt).
- **Case 3 — `Constitution Action` is `None` (Existing `.specify/memory/constitution.md` is active & compliant, all decisions are feature-scoped)**:
  - Note in one line that `.specify/memory/constitution.md` was checked (`Constitution Action: None`, no update needed), omit the `/speckit-constitution` prompt, and recommend:
    - **New feature / requirement** -> `/speckit-specify` (output the ready-to-run prompt from Section 7 using `.specify/discussions/<YYYYMMDD-HHMMSS>-<slug>.md`, noting automatic `<SPECIFY_FEATURE_DIRECTORY>/discussion.md` binding and original-feature preservation on reuse).
    - **Technical architecture for an existing `spec.md`** -> `/speckit-plan` (automatically reads `<FEATURE_DIR>/discussion.md` Section 6).

## Done When

- [ ] User's problem, scope, constitution impact (`Create` | `Amend` | `None`), and critical trade-offs have been interactively explored and aligned
- [ ] Structured Decision Brief saved to `.specify/discussions/<timestamp>-<slug>.md`, `.specify/discussions/latest.md`, `.specify/discussions/index.json` (and `<FEATURE_DIR>/discussion.md` if bound to an existing feature)
- [ ] Extension hooks (`before_discuss` / `after_discuss`) dispatched or skipped per Spec Kit rules
- [ ] Clear Spec Kit handoff command(s) presented in execution order (`/speckit-constitution` first when `Create`/`Amend`, then `/speckit-specify` or `/speckit-plan`)
