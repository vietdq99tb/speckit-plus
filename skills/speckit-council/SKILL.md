---
name: "speckit-council"
description: "Multi-agent Teamwork debate and architectural council for Spec Kit. Spawns specialized AI agents (Explorer, Architect, Challenger/Red-Team, Domain/UX) to independently investigate a problem, cross-examine competing solutions, and present a battle-tested synthesis to the user before /speckit-specify or /speckit-plan. Use when the user invokes /speckit-council or asks AI agents to discuss/debate a problem together."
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

You **MUST** consider the user input before proceeding (if not empty). Always communicate with the user in their language (e.g., Vietnamese or English).

## Goal

Convene a **Multi-Agent Teamwork Council** where distinct specialist AI agents collaborate and debate a user-submitted problem from opposing perspectives—grounding ideas in the real codebase, proposing concrete solutions, and ruthlessly stress-testing assumptions—before synthesizing consensus, trade-offs, and high-impact decisions for the user and binding the resulting brief into the Spec Kit pipeline (`/speckit-specify`, `/speckit-plan`, or `/speckit-constitution`).

## Operating Constraints

- **Moderator Never Echoes Unchallenged Assumptions**: As Council Moderator, your job is to orchestrate genuine adversarial cross-examination among specialists, not single-perspective agreement.
- **Read-Only Exploration During Debate**: Council subagents MUST NOT modify source code, `specs/`, or `tasks.md`. File writes are limited to saving the council synthesis under `.specify/discussions/` (and `<FEATURE_DIR>/discussion.md` when refining an active feature) once ready.
- **Constitution Authority & Governance Extraction**: Classify `.specify/memory/constitution.md` as `active` (populated governance) vs `absent_or_template` (missing or still containing unfilled `[ALL_CAPS_IDENTIFIER]` placeholders). Every specialist MUST treat active `MUST` principles as binding constraints (violations flagged `CRITICAL` / `[BLOCKER]` by `council-challenger`), AND surface project-wide principles or amendments (`[GOVERNANCE / CONSTITUTION UPDATE]`) that should initialize or update `.specify/memory/constitution.md` via `/speckit-constitution`.
- **Multi-Provider Orchestration Engine Selection**:
  - **Antigravity (Default Subagent Council)**: Use `define_subagent` + parallel `invoke_subagent` + `send_message` (keeps specialist conversations warm across rebuttal rounds). *Optional `--swarm` mode*: ONLY if `$ARGUMENTS` explicitly contains `--swarm` and the built-in `swarm` / `native_swarm` skill is available in your active skill list, load that skill and run the council on the shared Swarm Board.
  - **Claude Code / Codex CLI / Cursor / Other Subagent-Capable Harnesses**: Spawn parallel read-only specialist subagents/tasks (`Explorer`, `Architect`, `Challenger`) using the host's native subagent delegation tool, then run a second cross-critique subagent wave passing Round 1 outputs.
  - **Single-Agent Fallback (Runtimes without Subagent Spawning)**: Execute explicit, isolated perspective passes sequentially (Empirical Repo Scan -> Multi-Option Architecture Draft -> Adversarial Red-Team Critique -> Rebuttal Resolution) without skipping the Challenger critique.

## Pre-Execution Checks

1. **Load Spec Kit & Optional QA Context**:
   - If `.specify/` exists, read `.specify/memory/constitution.md` (if present) and note whether it is `active` or `absent_or_template` (missing or still containing unfilled `[ALL_CAPS_IDENTIFIER]` placeholders).
   - If `.specify/` exists, read `.specify/feature.json` and active `spec.md` / `plan.md` / `discussion.md` (if debating a problem on an active feature).
   - Check for optional `<FEATURE_DIR>/graph-context.md` (or `.specify/discussions/graph-context-latest.md` **only when `Bound Feature: Unbound` and `Feature / Topic` matches the current topic**) and `<FEATURE_DIR>/impact-report.md` if present (skip silently if absent or bound to another feature).
   - **Optional QA Session Report Intake (Read-Only)**: When `$ARGUMENTS` explicitly references a `qa_sessions/<report>.md` file or `qa_sessions/latest.md`, normalize path separators (`\` -> `/`, strip leading `./`) and read the referenced report strictly **read-only** (if the explicitly named file does not exist, report it clearly rather than substituting another file). Ingest its YAML frontmatter (`qa_mode`, `scope`, `target_ref`, `actual_head_sha`, `verdict`, `counts`), **Evidence-Backed Findings**, **`UX Friction & Silent Workarounds`**, and **`SKIP`/`BLOCKED` ledger** as passive evidence so council specialists ground their debate in verified QA evidence; NEVER modify or delete files under `qa_sessions/`.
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

### Step 1: Frame the Charter & Prepare Specialists

1. Extract the core problem, constraints, and decision goal from `$ARGUMENTS` (if empty, ask the user what topic the council should debate).
2. Prepare read-only specialist roles (`EnableWriteTools: false` where supported):
   - `council-explorer` (**Codebase & Spec Explorer**): Maps existing architecture, reusable modules, data constraints, technical debt, and `constitution.md` rules.
   - `council-architect` (**Solution Architect & Strategist**): Designs 2–3 distinct, concrete approaches (e.g., Pragmatic/Incremental, Scalable/Ideal, Lean MVP) with clear UX/system flows.
   - `council-challenger` (**Adversarial Challenger / Red-Team**): Hunts for failure modes, edge cases, security/performance bottlenecks, over-engineering, hidden coupling, and spec/constitution conflicts.
   - *(Optional 4th member)* `council-product` (**Product & UX Advocate**): Add when the problem heavily involves user journeys, business value, or scope cutting.

### Step 2: Round 1 — Parallel Investigation & Initial Positions

Launch the specialists **in parallel** using your runtime's subagent mechanism:
- Give every agent the exact user problem, workspace path, relevant `.specify/` paths (`constitution.md`, active `spec.md`/`plan.md` if any), and optional read-only evidence paths (any referenced `qa_sessions/<report>.md` / `qa_sessions/latest.md`, `<FEATURE_DIR>/graph-context.md` — or `.specify/discussions/graph-context-latest.md` only when `Bound Feature: Unbound` and topic matches — and `<FEATURE_DIR>/impact-report.md`, if present) for `Explorer`, `Architect`, `Challenger`, and `council-product` (if spawned).
- Collect all Round 1 reports.

### Step 3: Round 2 — Cross-Examination & Rebuttal (`Agent <-> Agent`)

Run a focused cross-examination round (via `send_message` to warm subagents in Antigravity, or a Round 2 subagent wave in stateless subagent runtimes):
1. **Challenge Pass (`council-challenger`)**: Pass `council-architect`'s proposed options + `council-explorer`'s codebase findings. Task: *"Attack each option against the real codebase findings. Identify fatal flaws, fixable weaknesses, and hidden costs."*
2. **Rebuttal & Hardening Pass (`council-architect`)**: Pass `council-explorer`'s codebase constraints + `council-challenger`'s risk list. Task: *"Revise or defend your top options using actual codebase evidence; concede valid critiques and tighten the recommended design."*

*(Keep rebuttal to 1 focused round—or 2 max if a major architectural contradiction surfaces—so the council converges sharply.)*

### Step 4: Moderator Synthesis & Interactive User Verdict

Synthesize the multi-agent debate into a clear, structured report for the user:

1. **Executive Consensus**: Points all agents agreed on (grounded in codebase facts).
2. **Key Clashes & Rebuttals**: What `Architect` proposed vs how `Challenger` stress-tested it vs how `Explorer`'s repo evidence settled (or framed) the dispute.
3. **Options Matrix**:

   | Option | Core Design | Architect's Case | Challenger's Verdict / Residual Risk | Effort |
   | :--- | :--- | :--- | :--- | :--- |
   | **Option A (Council Pick)** | ... | ... | ... | Low/Med/High |
   | **Option B** | ... | ... | ... | Low/Med/High |

4. **Constitution & Governance Impact**: Explicitly state **`Constitution Action: Create | Amend | None`** — summarizing any project-wide `MUST`/`SHOULD` engineering/security/architecture principles or constitution amendments surfaced by the debate (especially when `.specify/memory/constitution.md` is `absent_or_template`), or confirming compliance with no update needed (`None`).
5. **Open Decisions for the User (Max 3)**: Targeted trade-off choices where human business/product judgment is required (including confirming whether cross-cutting rules should be codified project-wide in `constitution.md`).

### Step 5: Save Council Brief & Per-Feature Binding

When the user confirms their choice (or asks to save the council report immediately):

1. **Ensure `.specify/` exists (Cross-Platform Auto-Bootstrap)**:
   - If `.specify/` does not exist in an active workspace, initialize Spec Kit using the shell/runtime matching the host OS (if `specify` CLI is not installed, create `.specify/discussions/` directly):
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
2. **Save Brief & Update Feature Index**:
   - Generate a 2–4 word slug (e.g., `realtime-order-sync`) and timestamp `YYYYMMDD-HHMMSS`.
   - Read [council-brief-template.md](./references/council-brief-template.md), populate Section 2 (`Constitution Status & Alignment`, `Constitution Action`: `None` | `Create` | `Amend`, and `Proposed Constitution Principles / Amendments`), replace all Section 7 archive path placeholders with the exact concrete archive path `.specify/discussions/council-<YYYYMMDD-HHMMSS>-<slug>.md` (never `latest.md`; omit the Section 7 `/speckit-constitution` prompt when `Constitution Action` is `None`), and write the completed Council Decision Brief to:
     - `.specify/discussions/council-<YYYYMMDD-HHMMSS>-<slug>.md` (permanent historical archive)
     - `.specify/discussions/latest.md` (convenience pointer)
   - **If debating architecture/scope for an ALREADY EXISTING feature directory** `<FEATURE_DIR>` (e.g. `specs/002-checkout` before `/speckit-plan`):
     - Also write the brief to `<FEATURE_DIR>/discussion.md` and set `"feature_directory": "<FEATURE_DIR>"` in this brief's `.specify/discussions/index.json` entry (store only `"feature_directory"` in `.specify/feature.json`; never write brief paths into `.specify/feature.json`).
   - **Update `.specify/discussions/index.json`** (create if absent, preserving prior entries; if an existing `index.json` is malformed JSON, warn the user and back it up to `.specify/discussions/index.json.corrupt` instead of silently discarding prior entries):
     ```json
     {
       "latest": ".specify/discussions/council-<YYYYMMDD-HHMMSS>-<slug>.md",
       "entries": [
         {
           "slug": "<slug>",
           "topic": "<TOPIC / FEATURE TITLE>",
           "file": ".specify/discussions/council-<YYYYMMDD-HHMMSS>-<slug>.md",
           "created_at": "<YYYY-MM-DDTHH:MM:SSZ>",
           "mode": "speckit-council",
           "feature_directory": "<specs/NNN-... if bound to an existing feature, else null>"
         }
       ]
     }
     ```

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

Link the saved brief files (`.specify/discussions/council-<YYYYMMDD-HHMMSS>-<slug>.md`, `.specify/discussions/latest.md`, and `<FEATURE_DIR>/discussion.md` if bound), explicitly report the **`Constitution Action` verdict (`Create` | `Amend` | `None`)** in one clear line so the user knows `.specify/memory/constitution.md` was evaluated, and provide exact **Next Actions** in execution order:

- **Case 1 — `Constitution Action` is `Create` or `Amend` AND feature/architecture work was also debated (Mixed Governance + Feature/Plan)**:
  - **Step 1 (Run First) -> `/speckit-constitution`**: Output the ready-to-run `/speckit-constitution` prompt from Section 7 using `.specify/discussions/council-<YYYYMMDD-HHMMSS>-<slug>.md` so project-wide principles are codified in `.specify/memory/constitution.md` *before* generating `spec.md` / `plan.md` (with `speckit-bridge` enabled, `/speckit-constitution` keeps the brief unbound in `index.json` so Step 2 still auto-loads and binds it).
  - **Step 2 (Run Next) -> `/speckit-specify`** *(or `/speckit-plan` when `spec.md` already exists)*: Output its ready-to-run Section 7 prompt right below Step 1 (with `speckit-bridge` enabled, `/speckit-specify` automatically copies the brief into `<SPECIFY_FEATURE_DIRECTORY>/discussion.md` and preserves any original feature's `index.json` link by appending a dedicated entry when reusing an already-bound brief; `/speckit-plan` automatically loads `<FEATURE_DIR>/discussion.md` Section 6 & `Council Debate Summary`).
- **Case 2 — `Constitution Action` is `Create` or `Amend` for a governance-only council (no feature scope)**:
  - **Primary Next Command -> `/speckit-constitution`**: Output the ready-to-run `/speckit-constitution` prompt from Section 7 using `.specify/discussions/council-<YYYYMMDD-HHMMSS>-<slug>.md` (do not emit an unnecessary `/speckit-specify` prompt).
- **Case 3 — `Constitution Action` is `None` (Existing `.specify/memory/constitution.md` is active & compliant, all decisions are feature-scoped)**:
  - Note in one line that `.specify/memory/constitution.md` was checked (`Constitution Action: None`, no update needed), omit the `/speckit-constitution` prompt, and recommend:
    - `/speckit-specify` (output the ready-to-run prompt from Section 7 using `.specify/discussions/council-<YYYYMMDD-HHMMSS>-<slug>.md`, noting automatic `<SPECIFY_FEATURE_DIRECTORY>/discussion.md` binding and reuse preservation)
    - `/speckit-plan` (automatically loads `<FEATURE_DIR>/discussion.md` Section 6 & `Council Debate Summary` when `spec.md` already exists)

## Done When

- [ ] At least 3 distinct specialist perspectives investigated and cross-examined the problem over Round 1 + Round 2 rebuttal
- [ ] User received a transparent synthesis of consensus, clashes, option matrix, constitution impact (`Create` | `Amend` | `None`), and recommended verdict
- [ ] Council Decision Brief persisted to `.specify/discussions/council-<timestamp>-<slug>.md`, `.specify/discussions/latest.md`, `.specify/discussions/index.json` (and `<FEATURE_DIR>/discussion.md` if bound)
- [ ] Extension hooks (`before_council` / `after_council`) dispatched or skipped per Spec Kit rules
- [ ] Next Spec Kit pipeline command(s) clearly offered in execution order (`/speckit-constitution` first when `Create`/`Amend`, then `/speckit-specify` or `/speckit-plan`)
