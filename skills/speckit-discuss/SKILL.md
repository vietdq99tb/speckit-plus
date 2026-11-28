---
name: "speckit-discuss"
description: "Interactive AI-to-User problem discovery, requirement shaping, and Socratic design trade-off dialogue for Spec Kit. Use when the user invokes /speckit-discuss or wants an AI agent to discuss, brainstorm, interview, or refine an idea, problem, or architectural change with them before (or between) /speckit-constitution, /speckit-specify, or /speckit-plan."
compatibility: "Works before or after .specify/ initialization; integrates seamlessly with all speckit-* skills"
metadata:
  author: "spec-kit-teamwork-extension"
  extends: "github-spec-kit"
  version: "1.1.0"
---

## User Input

```text
$ARGUMENTS
```

You **MUST** consider the user input before proceeding (if not empty). Respond in the same language the user uses (e.g., Vietnamese or English).

## Goal

Act as a grounded **Thought Partner & Socratic Interviewer** between the user's raw problem/idea and formal Spec Kit artifacts (`constitution.md`, `spec.md`, `plan.md`). Explore the codebase first, surface hidden assumptions and trade-offs interactively with the user, and—only once aligned—persist a clean **Decision & Discovery Brief** under `.specify/discussions/` (`latest.md` + timestamped archive) that feeds seamlessly into `/speckit-specify`, `/speckit-plan`, or `/speckit-constitution`.

## Operating Constraints

- **Read-Only During Exploration & Dialogue**: Do **NOT** create or modify `specs/`, application source code, or `.specify/` files while the discussion is still open and exploratory. Only write `.specify/discussions/...` once the user confirms decisions (or explicitly asks to save progress).
- **Preserve Core Spec Kit Boundaries**: Never bypass or overwrite `spec.md`, `plan.md`, or `tasks.md` directly—this skill prepares high-clarity context so the official `/speckit-*` commands produce first-time-right artifacts.
- **Constitution Awareness**: If `.specify/memory/constitution.md` exists, treat its `MUST` principles as active guardrails during discussion and flag any user idea that would conflict with it (offering either a compliant alternative or a deferred `/speckit-constitution` amendment).
- **Subagent Support When Needed**: Keep the conversation direct (`Agent <-> User`), but if answering a question requires broad repo scouting, delegate a fast read-only `research` subagent via `invoke_subagent` (when available in the runtime) rather than cluttering the dialogue. If the user asks mid-discussion for multiple agents to debate each other, escalate smoothly to `/speckit-council`.

## Pre-Execution Checks (Non-Destructive)

1. **Inspect existing Spec Kit context (if `.specify/` exists)**:
   - Read `.specify/memory/constitution.md` if present (skip silently if absent or unfilled template).
   - Read `.specify/feature.json` if present to see if an active feature (`specs/<feature>/spec.md`, `plan.md`) is already in progress.
   - Check `.specify/discussions/latest.md` if the user is continuing a prior discussion.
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
2. Perform a targeted read-only scan of the workspace (if a project exists):
   - Identify tech stack, relevant modules/files, existing data models, and integration touchpoints related to the topic.
   - If an active `spec.md` or `plan.md` is relevant to the discussion, read the pertinent sections.

### Phase 2: Iterative Socratic Dialogue (`Agent <-> User`)

Drive focused, high-signal turns until key decisions are resolved:

1. **Frame the Problem (Turn 1)**:
   - Briefly mirror back the core problem/goal in 2–4 sentences so the user sees you understood the intent.
   - Highlight 2–3 concrete observations from the existing codebase or `constitution.md` that shape the solution space (skip if greenfield/empty workspace).
2. **Surface Key Decisions & Trade-offs (2–4 points per round max)**:
   - Prioritize by impact: **Problem & Scope Boundaries -> User Experience & Core Flows -> Data/Security Constraints -> Architectural Trade-offs**.
   - Challenge risky assumptions respectfully (devil's advocate): point out edge cases, hidden coupling, or simpler MVP alternatives.
   - When concrete options exist, present a compact comparison table (or use the `ask_question` tool when available for crisp multi-choice alignment) with a clear **Recommended** option:

     | Option | Approach | Pros & Implications | Trade-offs / Risks |
     | :--- | :--- | :--- | :--- |
     | **A (Recommended)** | [Pragmatic approach] | [Why it fits best] | [Known trade-off] |
     | **B** | [Alternative approach] | [Benefit] | [Cost / complexity] |
     | **Custom** | [User-defined] | — | — |

3. **Iterate Until Converged**:
   - Incorporate each user answer, narrow remaining open questions, and summarize agreed points briefly.
   - Stop asking questions as soon as the scope, core behavior, and key trade-offs are clear—or immediately when the user signals readiness (e.g., *"chốt"*, *"ok"*, *"lưu lại"*, *"tạo spec đi"*).

### Phase 3: Persist Decision Brief & Seamless Spec Kit Handoff

Once aligned:

1. **Ensure `.specify/` structure exists**:
   - If `.specify/` does not exist in the project root (and a project workspace is active), bootstrap Spec Kit directly in PowerShell (do **not** wrap in nested `powershell -Command "..."` quotes):
     ```powershell
     $env:PATH = "$HOME\.local\bin;$env:PATH"; specify init --here --force --non-interactive --ignore-agent-tools --integration agy --script ps
     ```
     *(If running outside PowerShell, invoke `"%USERPROFILE%\.local\bin\specify.exe" init --here --force --non-interactive --ignore-agent-tools --integration agy --script ps` directly.)*
   - Ensure `.specify/discussions/` directory exists.
2. **Write the Decision Brief**:
   - Generate a 2–4 word slug (e.g., `realtime-order-sync`) and timestamp `YYYYMMDD-HHMMSS`.
   - Read [brief-template.md](./references/brief-template.md) and write the completed brief identically to both:
     - `.specify/discussions/<YYYYMMDD-HHMMSS>-<slug>.md` (permanent historical archive)
     - `.specify/discussions/latest.md` (canonical active bridge file read automatically by `/speckit-specify` and `/speckit-plan`)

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

Link both `.specify/discussions/latest.md` and `.specify/discussions/<YYYYMMDD-HHMMSS>-<slug>.md`, and recommend the exact next Spec Kit command based on what was discussed:
- **New feature / requirement** -> `/speckit-specify` (output the ready-to-run prompt referencing `.specify/discussions/latest.md` Sections 1–5, and ask if the user wants you to execute `speckit-specify` immediately).
- **Technical architecture for an existing `spec.md`** -> `/speckit-plan` (output the ready-to-run prompt referencing `.specify/discussions/latest.md` Section 6).
- **Project-wide rules / engineering principles** -> `/speckit-constitution`

## Done When

- [ ] User's problem, scope, and critical trade-offs have been interactively explored and aligned
- [ ] Structured Decision Brief saved to `.specify/discussions/<timestamp>-<slug>.md` and `.specify/discussions/latest.md`
- [ ] Extension hooks (`before_discuss` / `after_discuss`) dispatched or skipped per Spec Kit rules
- [ ] Clear Spec Kit handoff command (`/speckit-specify`, `/speckit-plan`, or `/speckit-constitution`) referencing `.specify/discussions/latest.md` presented to the user
