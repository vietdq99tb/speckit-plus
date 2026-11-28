---
name: "speckit-council"
description: "Multi-agent Teamwork debate and architectural council for Spec Kit. Spawns specialized AI agents (Explorer, Architect, Challenger/Red-Team, Domain/UX) to independently investigate a problem, cross-examine competing solutions, and present a battle-tested synthesis to the user before /speckit-specify or /speckit-plan. Use when the user invokes /speckit-council or asks AI agents to discuss/debate a problem together."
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

You **MUST** consider the user input before proceeding (if not empty). Always communicate with the user in their language (e.g., Vietnamese or English).

## Goal

Convene a **Multi-Agent Teamwork Council** where distinct specialist AI agents collaborate and debate a user-submitted problem from opposing perspectives—grounding ideas in the real codebase, proposing concrete solutions, and ruthlessly stress-testing assumptions—before synthesizing consensus, trade-offs, and high-impact decisions for the user and feeding into `/speckit-specify`, `/speckit-plan`, or `/speckit-constitution`.

## Operating Constraints

- **Moderator Never Echoes Unchallenged Assumptions**: As Council Moderator, your job is to orchestrate genuine adversarial cross-examination among specialists, not single-perspective agreement.
- **Read-Only Exploration During Debate**: Council subagents MUST NOT modify source code, `specs/`, or `tasks.md`. File writes are limited to saving the council synthesis under `.specify/discussions/` once ready.
- **Constitution Authority**: If `.specify/memory/constitution.md` exists, every specialist MUST treat its `MUST` principles as binding constraints; any proposal violating a `MUST` rule is flagged `CRITICAL` by the Challenger.
- **Orchestration Engine Selection**:
  - **Default Engine — Subagent Council (`define_subagent` + `invoke_subagent` + `send_message`)**: Fast, quota-efficient, keeps specialist conversations warm across rebuttal rounds. Use this by default.
  - **Optional Engine — Native Swarm Board (`--swarm`)**: ONLY if `$ARGUMENTS` explicitly contains `--swarm` (or the user explicitly asks to run the debate on the Swarm Board), load `native_swarm` (`C:\Users\ViDQ\.gemini\antigravity\builtin\skills\native_swarm\SKILL.md`) and run the council members (`explorer`, `architect`, `challenger`) on the shared board. Never invoke `swarm` unprompted without `--swarm`.

## Pre-Execution Checks

1. **Load Spec Kit Context (if `.specify/` exists)**:
   - Read `.specify/memory/constitution.md` (if present).
   - Read `.specify/feature.json` and active `spec.md` / `plan.md` (if debating a problem on an active feature).
2. **Check for extension hooks (before council)**:
   - Check if `.specify/extensions.yml` exists in the project root.
   - If it exists, read it and look for entries under the `hooks.before_council` key.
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

       Wait for the result of the hook command before proceeding to the Council Execution Protocol.
       ```
       After emitting the block above you MUST actually invoke the hook and wait for it to finish before continuing.
   - If no hooks are registered or `.specify/extensions.yml` does not exist, skip silently.

## Council Execution Protocol

Read [agent-roles-and-briefs.md](./references/agent-roles-and-briefs.md) for specialist system prompts and [council-brief-template.md](./references/council-brief-template.md) for the output brief format.

### Step 1: Frame the Charter & Define Specialists

1. Extract the core problem, constraints, and decision goal from `$ARGUMENTS` (if empty, ask the user what topic the council should debate).
2. Define custom read-only specialist subagents via `define_subagent` (`EnableWriteTools: false`):
   - `council-explorer` (**Codebase & Spec Explorer**): Maps existing architecture, reusable modules, data constraints, technical debt, and `constitution.md` rules.
   - `council-architect` (**Solution Architect & Strategist**): Designs 2–3 distinct, concrete approaches (e.g., Pragmatic/Incremental, Scalable/Ideal, Lean MVP) with clear UX/system flows.
   - `council-challenger` (**Adversarial Challenger / Red-Team**): Hunts for failure modes, edge cases, security/performance bottlenecks, over-engineering, hidden coupling, and spec/constitution conflicts.
   - *(Optional 4th member)* `council-product` (**Product & UX Advocate**): Add when the problem heavily involves user journeys, business value, or scope cutting.

### Step 2: Round 1 — Parallel Investigation & Initial Positions

Launch the specialists **in parallel in a single turn** via `invoke_subagent`:
- Give every agent the exact user problem, workspace path, and relevant `.specify/` paths (`constitution.md`, active `spec.md`/`plan.md` if any).
- Wait for all Round 1 reports to return (reactive wakeup—do not poll).

### Step 3: Round 2 — Cross-Examination & Rebuttal (`Agent <-> Agent`)

Once Round 1 completes, run a focused cross-examination round in parallel via `send_message` to the warm subagent conversations:
1. **Message `council-challenger`**: Pass `council-architect`'s proposed options + `council-explorer`'s codebase findings. Task: *"Attack each option against the real codebase findings. Identify fatal flaws, fixable weaknesses, and hidden costs."*
2. **Message `council-architect`**: Pass `council-explorer`'s codebase constraints + `council-challenger`'s initial risk list. Task: *"Revise or defend your top options using actual codebase evidence; concede valid critiques and tighten the recommended design."*

*(Keep rebuttal to 1 focused round—or 2 max if a major architectural contradiction surfaces—so the council converges sharply without wasting tokens.)*

### Step 4: Moderator Synthesis & Interactive User Verdict

Synthesize the multi-agent debate into a clear, structured report for the user:

1. **Executive Consensus**: Points all agents agreed on (grounded in codebase facts).
2. **Key Clashes & Rebuttals**: What `Architect` proposed vs how `Challenger` stress-tested it vs how `Explorer`'s repo evidence settled (or framed) the dispute.
3. **Options Matrix**:

   | Option | Core Design | Architect's Case | Challenger's Verdict / Residual Risk | Effort |
   | :--- | :--- | :--- | :--- | :--- |
   | **Option A (Council Pick)** | ... | ... | ... | Low/Med/High |
   | **Option B** | ... | ... | ... | Low/Med/High |

4. **Open Decisions for the User (Max 3)**: Targeted trade-off choices where human business/product judgment is required.
   - Note: Keep subagents idle (costing zero tokens) so if the user replies with a counter-argument or follow-up question, you can `send_message` back to `council-architect` / `council-challenger` for an instant follow-up round!

### Step 5: Save Council Brief

When the user confirms their choice (or asks to save the council report immediately):

1. If `.specify/` does not exist in an active workspace, auto-bootstrap it directly in PowerShell (do **not** wrap in nested `powershell -Command "..."` quotes):
   ```powershell
   $env:PATH = "$HOME\.local\bin;$env:PATH"; specify init --here --force --non-interactive --ignore-agent-tools --integration agy --script ps
   ```
   *(If running outside PowerShell, invoke `"%USERPROFILE%\.local\bin\specify.exe" init --here --force --non-interactive --ignore-agent-tools --integration agy --script ps` directly.)*
2. Save the completed Council Decision Brief following [council-brief-template.md](./references/council-brief-template.md) (which keeps Sections 1–5 technology-agnostic for `/speckit-specify` and places `## 6. Technical Notes (For /speckit-plan Only)` and `## Council Debate Summary` in deterministic sections for `/speckit-plan`) identically to both:
   - `.specify/discussions/council-<YYYYMMDD-HHMMSS>-<slug>.md` (permanent historical archive)
   - `.specify/discussions/latest.md` (canonical active bridge file)

## Mandatory Post-Execution Hooks

**You MUST complete this section before reporting completion to the user.**

Check if `.specify/extensions.yml` exists in the project root:
- If it does not exist, or no hooks are registered under `hooks.after_council`, skip to Handoff & Next Actions.
- If it exists, read it and look for entries under `hooks.after_council`.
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

Link both `.specify/discussions/latest.md` and `.specify/discussions/council-<YYYYMMDD-HHMMSS>-<slug>.md`, and provide exact **Next Actions**:
- `/speckit-specify` (output the ready-to-run prompt referencing `.specify/discussions/latest.md` Sections 1–5, and offer to execute it right away)
- `/speckit-plan` (output the ready-to-run prompt referencing `.specify/discussions/latest.md` Section 6 & `Council Debate Summary` when `spec.md` already exists)
- `/speckit-constitution` (if project-wide governance principles were decided)

## Done When

- [ ] At least 3 distinct specialist agents investigated and cross-examined the problem over Round 1 + Round 2 rebuttal
- [ ] User received a transparent synthesis of consensus, clashes, option matrix, and recommended verdict
- [ ] Council Decision Brief persisted to `.specify/discussions/council-<timestamp>-<slug>.md` and `.specify/discussions/latest.md`
- [ ] Extension hooks (`before_council` / `after_council`) dispatched or skipped per Spec Kit rules
- [ ] Next Spec Kit pipeline command referencing `.specify/discussions/latest.md` clearly offered
