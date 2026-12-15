# SpecKit Plus (`v1.5.0`)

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
4. **Closed-Loop Implement ↔ Converge Automation** (`/speckit-autoloop`)
   - Automatically alternates **Phase A** (`/speckit-implement` by default, or `/speckit-team-implement` with `--team`) and **Phase B** (independent `/speckit-converge` audit + Bridge Rule 3 open `- [ ]` deduplication) until **`✅ Converged`** (`0` findings and `0` open tasks).
   - Persists resumable iteration state in `.specify/.autoloop-state.json` (with `.gitignore` preflight), runs upfront read-only `checklists/` verification once before Iteration 1, fast-forwards straight to `/speckit-converge` on Iteration 1 if `tasks.md` already has `0` open tasks, and enforces 4 deterministic safety circuit breakers: `human_decision_required` (never auto-deletes `unrequested` user code), `stalled_no_progress` (SHA-256 `code_fingerprint` + checkbox progress check), `repeated_findings_oscillation`, and `max_iterations_reached` (default `5`, override via `--max-iterations <N>`).
5. **Synced with GitHub Spec Kit `v1.5.0` (Upstream `v1.4.1`–`v1.5.0`)**
   - **Citation-First Canonical Field Constraints & Drift Analysis**: `/speckit-tasks` cites canonical `data-model.md` `Entity.field` definitions (including type-encoded constraints) instead of duplicating unchanged constraint prose; `/speckit-analyze` audits constrained-field citations (`Constrained-Field Coverage` table) and flags missing/unresolved citations or contradictory task constraints as `HIGH` (upstream `#5458`); `/speckit-team-implement` and `/speckit-autoloop` pass/verify cited `data-model.md` constraints across Workers and Reviewers.
   - **Spec-Required Checklist Guard**: `/speckit-checklist` enforces `-RequireSpec` / `--require-spec` across PowerShell, Bash, and Python setup scripts and loads `plan.md` directly as a required context artifact (upstream `#5785`).
   - **Skill Version Provenance**: All 9 bundled core skills include `metadata.version: "1.5.0"` alongside `metadata.author` and `metadata.source` (upstream `#5456`).
   - **Full 3-Runtime Script Support (`ps` / `sh` / `py`) & PowerShell 7+ (`pwsh`) Readiness**: Every skill resolves `.specify/scripts/powershell/`, `.specify/scripts/bash/`, and `.specify/scripts/python/` (`--script py`), and documents Spec Kit `v1.5.0`'s deprecation of Windows PowerShell 5.1 (upstream `#5662`, `#5788`, `#5789`).
   - **UTF-8 BOM Tolerance & Literal Bracketed-Path Safety**: Installers (`install.ps1` / `install.sh`) and Bash/PowerShell orchestration & autoloop helpers safely handle UTF-8 BOM inputs and literal bracketed directory paths (e.g., `proj[1]`) while continuing to emit strict BOM-free UTF-8 LF outputs.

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
    Plan --> Checklist["/speckit-checklist"]
    Plan --> Tasks["/speckit-tasks (tasks.md)"]
    Tasks --> Analyze["/speckit-analyze"]
    Analyze --> Impl["/speckit-implement<br/>(Single Agent - Small Scope)"]
    Analyze --> TeamImpl["/speckit-team-implement<br/>(Parallel Workers -> Merge -> Reviewer Gate)"]
    Analyze --> AutoLoop["/speckit-autoloop [--team]<br/>(Closed-Loop Implement ↔ Converge until ✅ Converged)"]
    Impl --> Converge["/speckit-converge"]
    TeamImpl --> Converge
    Converge -->|"If tasks_appended / open_tasks_pending"| AutoLoop
    AutoLoop -->|"✅ Converged"| Done["Ready for Review / PR"]
```

---

## Included Components

### SpecKit Plus Extensions (`v1.5.0`)
| Component | Purpose |
| :--- | :--- |
| **`speckit-discuss`** | Interactive `Agent <-> User` Socratic discovery grounded in the repo and `constitution.md`; saves indexed briefs with concrete Section 7 archive paths and binds `<FEATURE_DIR>/discussion.md`. |
| **`speckit-council`** | Multi-agent `Explorer + Architect + Challenger` parallel investigation and cross-rebuttal council across Antigravity, Claude Code, Codex CLI, and Cursor, with concrete Section 7 brief paths. |
| **`speckit-team-implement`** | Multi-agent Wave execution of `tasks.md` with cross-platform `.ps1`/`.sh`/`.py` detection, canonical `data-model.md` `Entity.field` constraint enforcement, `WAVE_BASE_SHA` + `git diff <WAVE_BASE_SHA> HEAD` review, SHA-256 non-mutation verification, resumable `.specify/.team-implement-state.json` state (with `.gitignore` guard), and independent `speckit-reviewer` verification. |
| **`speckit-autoloop`** | Closed-loop controller alternating `/speckit-implement` (default, or `/speckit-team-implement` with `--team`) and independent `/speckit-converge` until `✅ Converged`, with `.ps1`/`.sh`/`.py` script resolution, resumable `.specify/.autoloop-state.json`, SHA-256 `code_fingerprint` tracking, and 4 safety circuit breakers. |
| **`rules/AGENTS.md`** | Workflow bridge rules: unified `CANDIDATE_BRIEF` resolution in `/speckit-specify`, 3-tier `/speckit-plan` brief resolution without `.specify/feature.json` coupling, `/speckit-converge` open `- [ ]` task deduplication, and side-by-side `/speckit-implement`, `/speckit-team-implement`, and `/speckit-autoloop` recommendations. |

### Bundled Core Spec Kit Skills (UTF-8 without BOM, Cross-OS `.ps1` / `.sh` / `.py`)
Includes BOM-free UTF-8 copies of the 9 core Spec Kit skills (`constitution`, `specify`, `clarify`, `checklist`, `plan`, `tasks`, `analyze`, `implement`, `converge` — synced with **`specify-cli v1.5.0`** including `metadata.version: "1.5.0"`, citation-first `tasks`/`analyze` field constraints, and `checklist --require-spec`), each upgraded for **cross-OS PowerShell (`.ps1`), macOS/Linux/Git Bash (`.sh`), and Python (`.py`)** auto-bootstrap and `.specify/scripts/` runtime detection.
> **Tip:** If you prefer `specify-cli` (`v1.5.0+`) to manage the 9 core skills per project/version, install with `-AddonOnly` / `--addon-only` so **SpecKit Plus** installs only the 4 Plus skills + Bridge Rule!

---

## Prerequisites

```bash
# Install or upgrade Specify CLI to v1.5.0+
uv tool install specify-cli --force --from git+https://github.com/github/spec-kit.git@v1.5.0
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

# Install for other AI coding agents (antigravity | codex | claude | cursor | workspace):
.\install.ps1 -Target codex -AddonOnly
.\install.ps1 -Target claude -AddonOnly
.\install.ps1 -Target cursor -AddonOnly
.\install.ps1 -Target workspace -WorkspacePath "D:\MyProject"
```

### macOS / Linux / Windows Git Bash (Bash)

Works on macOS, Linux, and Windows Git Bash (uses `python3` or `python` [Python 3] and automatically falls back to `node` when Python 3 is unavailable for `--target codex` or `--target workspace`).

```bash
git clone https://github.com/vietdq99tb/speckit-plus.git
cd speckit-plus

# Google Antigravity (full suite or addon-only):
./install.sh
./install.sh --addon-only

# Other AI coding agents (antigravity | codex | claude | cursor | workspace):
./install.sh --target codex --addon-only
./install.sh --target claude --addon-only
./install.sh --target cursor --addon-only
./install.sh --target workspace --workspace-path /path/to/project
```

### Native Antigravity Plugin Bundle

Clone directly into `~/.gemini/config/plugins/speckit-plus` (or `.agents/plugins/speckit-plus`) — passes `agy plugin validate --strict` and the official `https://antigravity.google/schemas/v1/plugin.json` schema.

---

## Credits & License

- Built upon [github/spec-kit](https://github.com/github/spec-kit) by GitHub, Inc. (MIT License — see [THIRD_PARTY_NOTICES.md](./THIRD_PARTY_NOTICES.md)).
- SpecKit Plus extensions & multi-agent orchestration by [@vietdq99tb](https://github.com/vietdq99tb), released under the [MIT License](./LICENSE).
