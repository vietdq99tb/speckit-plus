# SpecKit Plus (`v1.2.0`)

> 🌐 **Language / Ngôn ngữ:** **English** | [Tiếng Việt](./README.vi.md)

**Cross-Platform, Multi-Provider Spec-Driven Development (SDD) + Multi-Agent Teamwork Suite** built on top of [github/spec-kit](https://github.com/github/spec-kit) — compatible with **Google Antigravity (`agy`)**, **OpenAI Codex CLI**, **Claude Code**, **Cursor**, and **SKILL.md-compatible AI coding agents** on Windows, macOS, and Linux.

---

## Key Capabilities

1. **Top-of-Funnel Socratic Discovery & Adversarial Council** (`/speckit-discuss` & `/speckit-council`)
   - Explore problem scope, real codebase constraints, and architectural trade-offs (recording both chosen and rejected options) *before* locking into `spec.md` and `plan.md`.
2. **Per-Feature Discussion Binding Across Sessions** (`rules/AGENTS.md` + `<FEATURE_DIR>/discussion.md`)
   - Briefs are archived in `.specify/discussions/`, indexed in `.specify/discussions/index.json`, and **automatically bound to each feature directory at `specs/<NNN-feature>/discussion.md`** (plus `"discussion_brief"` in `.specify/feature.json`).
   - Switching from Feature A to Feature B and returning to `/speckit-plan` on Feature A in a brand-new chat window deterministically loads Feature A's own `discussion.md` (`Section 6: Technical Notes` + `Council Debate Summary`) without cross-feature contamination.
   - Invoking `/speckit-specify` with no arguments automatically derives the initial feature goal from `.specify/discussions/latest.md` (Sections 1 & 4) when an unbound brief is waiting.
3. **Bottom-of-Funnel Multi-Agent Teamwork Execution** (`/speckit-team-implement`)
   - Drop-in upgrade for `/speckit-implement`: collision-free Wave Planner, parallel `speckit-worker` execution (disjoint-file `inherit` mode or isolated `branch` / `git worktree` mode with mandatory **merge-before-review**), single-writer `[X]` lock on `tasks.md`, and an independent `speckit-reviewer` gate.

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
    Impl --> Converge["/speckit-converge"]
    TeamImpl --> Converge
    Converge -->|"If tasks_appended"| TeamImpl
```

---

## Included Components

### SpecKit Plus Extensions (`v1.2.0`)
| Component | Purpose |
| :--- | :--- |
| **`speckit-discuss`** | Interactive `Agent <-> User` Socratic discovery grounded in the repo and `constitution.md`; saves indexed briefs and binds `<FEATURE_DIR>/discussion.md`. |
| **`speckit-council`** | Multi-agent `Explorer + Architect + Challenger` parallel investigation and cross-rebuttal council across Antigravity, Claude Code, Codex CLI, and Cursor. |
| **`speckit-team-implement`** | Multi-agent Wave execution of `tasks.md` with cross-platform `.ps1`/`.sh` detection, multi-provider subagent mapping, mandatory merge-before-review for `branch`/`worktree` workers, and independent `speckit-reviewer` verification. |
| **`rules/AGENTS.md`** | Workflow bridge rules: per-feature `discussion.md` resolution for `/speckit-specify` & `/speckit-plan`, empty-arg `/speckit-specify` fallback, and dual `/speckit-implement` + `/speckit-team-implement` recommendations. |

### Bundled Core Spec Kit Skills (UTF-8 without BOM)
Includes BOM-free UTF-8 copies of the 9 core Spec Kit skills (`constitution`, `specify`, `clarify`, `checklist`, `plan`, `tasks`, `analyze`, `implement`, `converge` — baseline `specify-cli 1.4.x`).
> **Tip:** If you prefer `specify-cli` to manage the 9 core skills per project/version (`v1.4.5+`), install with `-AddonOnly` / `--addon-only` so **SpecKit Plus** installs only the 3 Plus skills + Bridge Rule!

---

## Prerequisites

```bash
uv tool install specify-cli --from git+https://github.com/github/spec-kit.git
```

---

## Multi-Provider Installation

### Windows (PowerShell)

```powershell
git clone https://github.com/vietdq99tb/speckit-plus.git
cd speckit-plus

# Google Antigravity (default — full 12 skills + speckit-bridge plugin):
.\install.ps1

# Recommended when Specify CLI manages core skills (3 Plus skills + bridge only):
.\install.ps1 -AddonOnly

# Install for other AI coding agents (antigravity | codex | claude | cursor | workspace):
.\install.ps1 -Target codex -AddonOnly
.\install.ps1 -Target claude -AddonOnly
.\install.ps1 -Target cursor -AddonOnly
.\install.ps1 -Target workspace -WorkspacePath "D:\MyProject"
```

### macOS / Linux (Bash)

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
