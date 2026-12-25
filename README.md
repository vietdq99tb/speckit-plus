# SpecKit Plus (`v1.6.1`)

> 🌐 **Language / Ngôn ngữ:** **English** | [Tiếng Việt](./README.vi.md)

**Cross-Platform, Multi-Provider Spec-Driven Development (SDD) + Multi-Agent Teamwork Suite** built on top of [github/spec-kit](https://github.com/github/spec-kit) — compatible with **Google Antigravity (`agy`)**, **OpenAI Codex CLI**, **Claude Code**, **Cursor**, and **SKILL.md-compatible AI coding agents** on Windows, macOS, and Linux.

---

## Key Capabilities

1. **Top-of-Funnel Socratic Discovery & Adversarial Council** (`/speckit-discuss` & `/speckit-council`)
   - Explore problem scope, real codebase constraints, and architectural trade-offs (recording both chosen and rejected options) *before* locking into `spec.md` and `plan.md`.
   - Section 7 of every generated brief outputs concrete timestamped archive paths (`.specify/discussions/<YYYYMMDD-HHMMSS>-<slug>.md` or `council-<YYYYMMDD-HHMMSS>-<slug>.md`) rather than mutable `latest.md` pointers.
2. **Per-Feature Discussion Binding Across Sessions** (`rules/AGENTS.md` + `<FEATURE_DIR>/discussion.md`)
   - Briefs are archived in `.specify/discussions/`, indexed in `.specify/discussions/index.json`, and **automatically bound to each feature directory at `specs/<NNN-feature>/discussion.md`** (zero dependency on `.specify/feature.json`).
   - `/speckit-specify` resolves a single unified `CANDIDATE_BRIEF` variable (explicit path in `$ARGUMENTS` → latest unbound entry in `index.json` → `latest.md`) across empty-arg derivation (accepting resolved brief input), generalized `<feature_dir>/discussion.md` and SHA-256/content/title+timestamp ownership detection (with exact path/feature matches taking precedence), Sections 1–5 injection (excluding Section 6 & `Council Debate Summary`), `<FEATURE_DIR>/discussion.md` binding, and `index.json` updates (preserving the original feature's `feature_directory` and appending a dedicated entry when reusing an already-bound brief).
   - Switching from Feature A to Feature B and returning to `/speckit-plan` on Feature A in a brand-new chat window deterministically resolves Feature A's brief using strict 3-tier priority (`<FEATURE_DIR>/discussion.md` → normalized `feature_directory` match in `index.json` → unbound `latest.md` matching `spec.md`) without cross-feature contamination.
3. **Bottom-of-Funnel Multi-Agent Teamwork Execution** (`/speckit-team-implement`)
   - Drop-in upgrade for `/speckit-implement`: collision-free Wave Planner, parallel `speckit-worker` execution (disjoint-file `inherit` mode or isolated `branch` / `git worktree` mode with mandatory **merge-before-review**), single-writer `[X]` lock on `tasks.md`, and an independent `speckit-reviewer` gate.
   - Captures `WAVE_BASE_SHA` (`git rev-parse HEAD`) before each wave, passes `git diff <WAVE_BASE_SHA> HEAD` (plus working-tree `git diff` and untracked files via `git ls-files --others --exclude-standard` in `inherit` mode) to `speckit-reviewer` (with `PYTHONDONTWRITEBYTECODE=1` and temp cache redirection), and enforces **SHA-256 content-hash non-mutation verification** across touched/untracked files, wave diffs, `tasks.md`, and all non-excluded files in Non-Git folders (`GIT|NONE`, excluding `__pycache__/`, `*.pyc`, `.pytest_cache/`, etc.).
   - Persists wave state (`dispatched | integrated | verified | completed`) in `.specify/.team-implement-state.json` (with `.gitignore` preflight check), tracks per-worker `worker_commits`/`integrated_workers` with full `HEAD` re-check, ownership- and conflict-guarded `--abort`, `git merge-base --is-ancestor` + `git cherry -v` + verbatim `git patch-id --verbatim` idempotent resume (zero `empty cherry-pick` errors without blind whitespace skips), explicit conflict exit diagnostics, and `verified_fingerprint` + `verified_head_sha` + `verified_uncommitted` validation before marking `[X]`.
   - Paired with `/speckit-converge` open `- [ ]` task deduplication and its explicit `open_tasks_pending` outcome (leaving `tasks.md` byte-for-byte unchanged without falsely reporting `Converged`).
4. **3-Agent Closed-Loop Implement ↔ Converge Automation** (`/speckit-autoloop`)
   - Enforces strict **3-Role Separation of Powers** to prevent author confirmation bias and context fatigue: **Pure Loop Controller** (main agent — never edits application code directly when subagents are supported, owns `.specify/.autoloop-state.json`, runs the objective Build/Lint/Test Gate, enforces SHA-256 audit non-mutation, and never dismisses valid auditor findings), **Fresh Implementer** (`speckit-implementer` per iteration by default, or `/speckit-team-implement` with `--team`), and **Brand-New Blind Convergence Auditor** (`speckit-converge-auditor` spawned fresh every audit with zero Phase-A context, inspecting `spec.md` + `Edge Cases`, `plan.md`, `data-model.md`, `contracts/`, `constitution.md`, and all `T###` tasks regardless of `[X]` via an item-by-item `file:line` Evidence Matrix).
   - Enforces a **default 2-Pass Cold-Start Confirmation Gate** (`required_confirmations = 2`, opt out with `--fast`): `✅ Converged` is declared only after **2 consecutive independent blind audits** return `0` findings on the exact same `code_fingerprint` with green build/tests; if the 2nd blind pass catches any missed gap, it automatically appends tasks and runs another implement iteration!
   - Persists resumable state in `.specify/.autoloop-state.json` (with `.gitignore` preflight), tracks `tasks_sha256`, `checklists_sha256`, and `impact_report_sha256` for Phase B non-mutation verification, uses 4-field canonical `finding_signatures` (`<gap-type>|<severity>|<source-ref>|<gap-key>`) so partial requirement narrowing never triggers false oscillation halts, and enforces 4 safety circuit breakers (`human_decision_required`, `stalled_no_progress`, `repeated_findings_oscillation`, `max_iterations_reached`).
   - **Optional `--graph` & `graphify-out/graph.json` Auto-Detection**: Automatically enables graph-assisted impact caching when `--graph` is passed or `graphify-out/graph.json` (or `$GRAPHIFY_OUT/graph.json`) exists. Computes a zero-token `code + tasks.md` SHA-256 (`code_tasks_sha256`) stamped onto `<FEATURE_DIR>/impact-report.md`: reuses the report on 100% match, re-runs `impact` (with `tasks.md` read-only) on mismatch, and on iterations `2+` re-runs only when `--team` is active with `>= 2` open `[P]` tasks. Excludes `impact-report.md` from `code_fingerprint`, defers `impact-report.md` rewrites when `.specify/.team-implement-state.json` has resumable waves (`Get-WaveReviewSnapshot` / Phase B isolation), suppresses `hooks.after_converge` `speckit-graph` triggers during Phase B, and triggers `/speckit-graph sync` confirmation once only after `✅ Converged`.
5. **Optional Dual-Backend Code-Graph Intelligence Addon** (`addons/speckit-graph/` — `/speckit-graph` + `rules/AGENTS.md` Rule 4)
   - **Zero-Collision Packaging**: Lives under `addons/speckit-graph/` (outside root `skills/`) with **no `mcp_config.json`**, preventing duplicate-server collisions with the official `graphify` plugin (`https://api.graphify.com/mcp`) while keeping default installs unchanged unless `-WithGraphify` / `--with-graphify` is passed.
   - **3-Tier Dual-Backend Resolution**: Prioritizes **Hosted Graphify MCP** (`graphify_graphify` / `graphify` with `commitSha` vs `HEAD` drift checks, `[semantic suggestion]` local verification, and explicit user consent before `set_workspace` or `remember`), falls back to **Open-Source Graphify Local CLI & `graphify-out/graph.json`** (`links` and `edges` dual-schema support via deterministic PowerShell 5.1/7+ and Bash Python/Node helpers), and exits cleanly in 1 informational line when neither backend is available.
   - **3 Modes + Smart Auto-Select**: `scout` writes `<FEATURE_DIR>/graph-context.md` (ranked touchpoints, Reuse Map, prior memory); `impact` writes `<FEATURE_DIR>/impact-report.md` (2-step file->symbol blast radius, unaddressed callers, missing linked tests, and same-phase `Parallel [P] Task Dependency Collisions`, keeping `tasks.md` strictly Read-Only by default with `--apply` Append-Only + Bridge Rule 3 open `- [ ]` deduplication); `sync` runs user-confirmed durable memory intake (Graphify Memory v2 `Memory > Needs review`) or local AST graph refresh.
   - **Project-Level Hook Management (`/speckit-graph hooks on | off | status`)**: Manages `<REPO_ROOT>/.specify/extensions.yml` without requiring `<FEATURE_DIR>`, Hosted MCP, or `graphify` CLI. `hooks on` idempotently registers Spec Kit `v1.5.0`-compatible entries (`command: speckit.graph`, `condition: null`, `optional: false`, `enabled: true`, `priority: 10`) for `after_clarify` → `scout`, `before_analyze` → `impact` (read-only `tasks.md`), and `after_converge` → `sync` **only when `✅ Converged`** (`0` open `- [ ]` and `>= 1` `[x]`/`[X]` task, never triggering on `tasks_appended` / `open_tasks_pending` or mid-loop inside `/speckit-autoloop`); `hooks off` selectively removes only `speckit-graph` entries while preserving unrelated keys and hooks; `hooks status` performs read-only inspection (`on` / `partial` / `off`, `active` / `disabled` / `skipped_by_condition` / `missing`).
   - **Tool-Neutral Core Bridge (Rule 4)**: `/speckit-specify` stays strictly technology-agnostic; `/speckit-plan` consumes optional `graph-context.md` Reuse Maps; `/speckit-team-implement` sequences coupled `[P]` task pairs from `impact-report.md` into consecutive waves; and read-only `speckit-reviewer` / `speckit-converge-auditor` agents are strictly forbidden from invoking `/speckit-graph` or `graphify` CLI during SHA-256 guarded audits.
6. **Synced with GitHub Spec Kit `v1.5.0` (Upstream `v1.4.1`–`v1.5.0`)**
   - **Citation-First Canonical Field Constraints & Drift Analysis**: `/speckit-tasks` cites canonical `data-model.md` `Entity.field` definitions (including type-encoded constraints) instead of duplicating unchanged constraint prose; `/speckit-analyze` audits constrained-field citations (`Constrained-Field Coverage` table) and flags missing/unresolved citations or contradictory task constraints as `HIGH` (upstream `#5458`); `/speckit-team-implement` and `/speckit-autoloop` pass/verify cited `data-model.md` constraints across Workers and Reviewers.
   - **Spec-Required Checklist Guard**: `/speckit-checklist` enforces `-RequireSpec` / `--require-spec` across PowerShell, Bash, and Python setup scripts and loads `plan.md` directly as a required context artifact (upstream `#5785`).
   - **Skill Version Provenance**: All 9 bundled core skills include `metadata.version: "1.5.0"` alongside `metadata.author` and `metadata.source` (upstream `#5456`).
   - **Full 3-Runtime Script Support (`ps` / `sh` / `py`) & PowerShell 7+ (`pwsh`) Readiness**: Every skill resolves `.specify/scripts/powershell/`, `.specify/scripts/bash/`, and `.specify/scripts/python/` (`--script py`), and documents Spec Kit `v1.5.0`'s deprecation of Windows PowerShell 5.1 (upstream `#5662`, `#5788`, `#5789`).
   - **UTF-8 BOM Tolerance, PS 5.1 Direct SHA-256 & Literal Bracketed-Path Safety**: Installers (`install.ps1` / `install.sh`) and Bash/PowerShell orchestration, autoloop, and graph helpers safely handle UTF-8 BOM inputs and literal bracketed directory paths (e.g., `proj[v1.6]`), compute SHA-256 directly via `[System.Security.Cryptography.SHA256]::Create()` without utility module-autoload failures under inherited PowerShell 7 `PSModulePath`, and emit strict BOM-free UTF-8 LF outputs.

---

## End-to-End Workflow

```mermaid
flowchart TD
    Idea["Raw Idea / Architectural Problem"] --> Discuss["/speckit-discuss<br/>(AI ↔ User Socratic Alignment)"]
    Idea --> Council["/speckit-council<br/>(Explorer + Architect + Challenger Debate)"]
    Discuss --> Brief[".specify/discussions/index.json + latest.md"]
    Council --> Brief
    Brief -->|"Sections 1–5 + Bind specs/NNN/discussion.md"| Specify["/speckit-specify (spec.md)"]
    Specify --> Clarify["/speckit-clarify"]
    Clarify --> Plan["/speckit-plan (plan.md)"]
    Specify -.->|"specs/NNN/discussion.md<br/>(Section 6 + Council)"| Plan
    GraphScout["/speckit-graph scout (Optional)<br/>(graph-context.md Reuse Map)"] -.-> Plan
    Plan --> Checklist["/speckit-checklist"]
    Plan --> Tasks["/speckit-tasks (tasks.md)"]
    Tasks -.-> GraphImpact["/speckit-graph impact (Optional)<br/>(impact-report.md Blast Radius & [P] Waves)"]
    Tasks --> Analyze["/speckit-analyze"]
    GraphImpact -.-> Analyze
    GraphImpact -.-> TeamImpl
    Analyze --> Impl["/speckit-implement<br/>(Single Agent - Small Scope)"]
    Analyze --> TeamImpl["/speckit-team-implement<br/>(Parallel Workers -> Merge -> Reviewer Gate)"]
    Analyze --> AutoLoop["/speckit-autoloop [--team] [--graph]<br/>(Closed-Loop Implement ↔ Converge until ✅ Converged)"]
    Impl --> Converge["/speckit-converge"]
    TeamImpl --> Converge
    Converge -->|"If tasks_appended / open_tasks_pending"| AutoLoop
    AutoLoop -->|"✅ Converged"| Done["Ready for Review / PR"]
    Done -.-> GraphSync["/speckit-graph sync (Optional)<br/>(User-Confirmed Memory / Local AST Refresh)"]
```

---

## Included Components

### SpecKit Plus Extensions (`v1.6.1`)
| Component | Purpose |
| :--- | :--- |
| **`speckit-discuss`** | Interactive `Agent <-> User` Socratic discovery grounded in the repo, `constitution.md`, and optional `graph-context.md` Reuse Maps; saves indexed briefs with concrete Section 7 archive paths and binds `<FEATURE_DIR>/discussion.md`. |
| **`speckit-council`** | Multi-agent `Explorer + Architect + Challenger` parallel investigation and cross-rebuttal council across Antigravity, Claude Code, Codex CLI, and Cursor (consuming optional read-only `graph-context.md` / `impact-report.md` evidence), with concrete Section 7 brief paths. |
| **`speckit-team-implement`** | Multi-agent Wave execution of `tasks.md` with cross-platform `.ps1`/`.sh`/`.py` detection, canonical `data-model.md` `Entity.field` constraint enforcement, optional `impact-report.md` `[P]` dependency-collision wave sequencing, `WAVE_BASE_SHA` + `git diff <WAVE_BASE_SHA> HEAD` review, direct `.NET` SHA-256 non-mutation verification, resumable `.specify/.team-implement-state.json` state, and independent `speckit-reviewer` verification. |
| **`speckit-autoloop`** | 3-agent closed-loop controller (`Pure Loop Controller` + fresh `speckit-implementer` or `/speckit-team-implement` with `--team` + brand-new blind `speckit-converge-auditor`) with default 2-pass cold-start confirmation gate (`--fast` to opt out), `--graph` & `graphify-out/graph.json` auto-detection (`code_tasks_sha256` impact caching, loop `2+` `--team` + `>= 2` `[P]` gate, single post-convergence `sync`), Controller Build/Test Gate, SHA-256 audit non-mutation guard, 4-field `finding_signatures`, and 4 safety circuit breakers. |
| **`rules/AGENTS.md`** | Workflow bridge rules (Rules 1–4): unified `CANDIDATE_BRIEF` resolution in `/speckit-specify`, 3-tier `/speckit-plan` brief resolution without `.specify/feature.json` coupling, `/speckit-converge` open `- [ ]` task deduplication, side-by-side `/speckit-implement`, `/speckit-team-implement`, and `/speckit-autoloop` recommendations, and tool-neutral optional consumption of `graph-context.md` & `impact-report.md`. |
| **`addons/speckit-graph`** *(Optional)* | Opt-in Dual-Backend code-graph intelligence addon (`/speckit-graph` `scout`, `impact`, `sync`, Smart Auto-Select, plus project-level `hooks on \| off \| status` for `.specify/extensions.yml`) across Hosted Graphify MCP and local `graphify-out/graph.json` without `mcp_config.json` collision; installed via `-WithGraphify` / `--with-graphify`. |

#### Quick Usage: Project Graph Hooks & Autoloop `--graph`

```text
# 1. Manage Spec Kit v1.5.0 project hooks in .specify/extensions.yml (after_clarify -> scout, before_analyze -> impact, after_converge -> sync on ✅ Converged only)
/speckit-graph hooks on
/speckit-graph hooks status
/speckit-graph hooks off

# 2. Run closed-loop automation with explicit --graph (also auto-enabled when graphify-out/graph.json exists)
/speckit-autoloop --graph
/speckit-autoloop --team --graph
```

### Bundled Core Spec Kit Skills (UTF-8 without BOM, Cross-OS `.ps1` / `.sh` / `.py`)
Includes BOM-free UTF-8 copies of the 9 core Spec Kit skills (`constitution`, `specify`, `clarify`, `checklist`, `plan`, `tasks`, `analyze`, `implement`, `converge` — synced with **`specify-cli v1.5.0`** including `metadata.version: "1.5.0"`, citation-first `tasks`/`analyze` field constraints, and `checklist --require-spec`), each upgraded for **cross-OS PowerShell (`.ps1`), macOS/Linux/Git Bash (`.sh`), and Python (`.py`)** auto-bootstrap and `.specify/scripts/` runtime detection.
> **Tip:** If you prefer `specify-cli` (`v1.5.0+`) to manage the 9 core skills per project/version, install with `-AddonOnly` / `--addon-only` so **SpecKit Plus** installs only the 4 Plus skills + Bridge Rule!

---

## Prerequisites

```bash
# Install or upgrade Specify CLI to v1.5.0+
uv tool install specify-cli --force --from git+https://github.com/github/spec-kit.git@v1.5.0

# Optional (only for offline /speckit-graph AST mode alongside Hosted Graphify MCP):
# Note: PyPI package name is `graphifyy` (two 'y's); CLI binary is `graphify`
uv tool install graphifyy
```

> **Windows PowerShell Support Notice (Spec Kit `v1.5.0`):** Windows PowerShell 5.1 (`powershell.exe`) remains supported in `v1.5.0` but is **deprecated** — starting with the next minor release of Spec Kit, **PowerShell 7 or later (`pwsh`)** will be required to run Spec Kit's `.ps1` scripts (alternatively, initialize projects with `--script py`). To install PowerShell 7 on Windows alongside 5.1:
> ```powershell
> winget install --id Microsoft.PowerShell --source winget
> ```

---

## Multi-Provider Installation

### Windows (PowerShell)

```powershell
git clone https://github.com/vietdq99tb/speckit-plus.git
cd speckit-plus

# Google Antigravity (default — full 13 skills + speckit-bridge plugin):
.\install.ps1

# Recommended when Specify CLI manages core skills (4 Plus skills + bridge only):
.\install.ps1 -AddonOnly

# Include optional Dual-Backend code-graph addon (plugins\speckit-graph on Antigravity/agy, skills\speckit-graph on other targets):
.\install.ps1 -AddonOnly -WithGraphify

# Install for other AI coding agents (antigravity | agy | codex | claude | cursor | workspace):
.\install.ps1 -Target codex -AddonOnly -WithGraphify
.\install.ps1 -Target claude -AddonOnly
.\install.ps1 -Target cursor -AddonOnly
.\install.ps1 -Target workspace -WorkspacePath "D:\MyProject" -WithGraphify
```

### macOS / Linux / Windows Git Bash (Bash)

Works on macOS, Linux, and Windows Git Bash (uses `python3` or `python` [Python 3] and automatically falls back to `node` when Python 3 is unavailable for `--target codex` or `--target workspace`).

```bash
git clone https://github.com/vietdq99tb/speckit-plus.git
cd speckit-plus

# Google Antigravity (full suite, addon-only, or with optional speckit-graph plugin):
./install.sh
./install.sh --addon-only
./install.sh --addon-only --with-graphify

# Other AI coding agents (antigravity | agy | codex | claude | cursor | workspace):
./install.sh --target codex --addon-only --with-graphify
./install.sh --target claude --addon-only
./install.sh --target cursor --addon-only
./install.sh --target workspace --workspace-path /path/to/project --with-graphify
```

### Native Antigravity Plugin Bundle

Clone directly into `~/.gemini/config/plugins/speckit-plus` (or `.agents/plugins/speckit-plus`), and optionally copy `addons/speckit-graph` into `~/.gemini/config/plugins/speckit-graph` — both bundles pass `agy plugin validate --strict` and the official `https://antigravity.google/schemas/v1/plugin.json` schema.

---

## Credits & License

- Built upon [github/spec-kit](https://github.com/github/spec-kit) by GitHub, Inc. (MIT License — see [THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md)).
- SpecKit Plus extensions & multi-agent orchestration by [@vietdq99tb](https://github.com/vietdq99tb), released under the [MIT License](./LICENSE).
