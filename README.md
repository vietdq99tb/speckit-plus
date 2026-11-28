# SpecKit Plus

> 🌐 **Language / Ngôn ngữ:** **English** | [Tiếng Việt](./README.vi.md)

**Spec-Driven Development (SDD) + Multi-Agent Teamwork Suite** built on top of [github/spec-kit](https://github.com/github/spec-kit) for **Google Antigravity (AGY)** and skills-compatible AI coding agents.

**SpecKit Plus** preserves **100% byte-for-byte compatibility** with all 9 official Spec Kit skills while resolving the two biggest bottlenecks of standard SDD:
1. **Top-of-Funnel Ideation & Adversarial Stress-Testing** (`/speckit-discuss` & `/speckit-council`) — explore requirements, codebase constraints, and architectural trade-offs *before* locking into `spec.md` and `plan.md`.
2. **Bottom-of-Funnel Multi-Agent Execution** (`/speckit-team-implement`) — execute `tasks.md` using collision-free parallel **Worker** waves and an independent **Reviewer/Challenger** gate instead of a single sequential agent.
3. **Cross-Session Workflow Bridge** (`rules/AGENTS.md`) — automatically injects `.specify/discussions/latest.md` into `/speckit-specify` (Sections 1–5) and `/speckit-plan` (Section 6 + Council Debate Summary) even in fresh chat windows, and recommends `/speckit-implement` alongside `/speckit-team-implement`.

---

## End-to-End Workflow

```mermaid
flowchart TD
    Idea["Raw Idea / Architectural Problem"] --> Discuss["/speckit-discuss<br/>(AI ↔ User Socratic Alignment)"]
    Idea --> Council["/speckit-council<br/>(Explorer + Architect + Challenger Debate)"]
    Discuss --> Brief[".specify/discussions/latest.md<br/>(Sections 1–5 Business | Section 6 Technical)"]
    Council --> Brief
    Brief -->|"Auto-Bridge (Sections 1–5)"| Specify["/speckit-specify (spec.md)"]
    Specify --> Clarify["/speckit-clarify"]
    Clarify --> Plan["/speckit-plan (plan.md)"]
    Brief -->|"Auto-Bridge (Section 6 + Council)"| Plan
    Plan --> Checklist["/speckit-checklist"]
    Plan --> Tasks["/speckit-tasks (tasks.md)"]
    Tasks --> Analyze["/speckit-analyze"]
    Analyze --> Impl["/speckit-implement<br/>(Single Agent - Small Scope)"]
    Analyze --> TeamImpl["/speckit-team-implement<br/>(Multi-Agent Waves + Reviewer Gate)"]
    Impl --> Converge["/speckit-converge"]
    TeamImpl --> Converge
    Converge -->|"If tasks_appended"| TeamImpl
```

---

## Included Components (12 Skills + 1 Bridge Rule)

### Plus Extensions (`v1.1.0`)
| Skill / Component | Purpose |
| :--- | :--- |
| **`speckit-discuss`** | Interactive `Agent <-> User` Socratic discovery grounded in the repo and `constitution.md`; outputs `.specify/discussions/latest.md`. |
| **`speckit-council`** | Multi-agent `Explorer + Architect + Challenger` parallel investigation and cross-rebuttal council (supports subagents by default and `--swarm` board mode). |
| **`speckit-team-implement`** | Drop-in Teamwork upgrade for `speckit-implement`: collision-free Wave Planner, parallel `speckit-worker` execution, single-writer lock on `tasks.md`, and independent `speckit-reviewer` verification. |
| **`rules/AGENTS.md`** | Always-on bridge rule connecting `.specify/discussions/latest.md` to `/speckit-specify` & `/speckit-plan` across sessions, and surfacing both implementation modes. |

### Core GitHub Spec Kit Skills (100% Upstream-Compatible)
| Skill | Purpose |
| :--- | :--- |
| **`speckit-constitution`** | Create or update project governing principles (`.specify/memory/constitution.md`). |
| **`speckit-specify`** | Generate technology-agnostic feature specifications (`spec.md`). |
| **`speckit-clarify`** | Resolve underspecified areas in `spec.md` with up to 5 targeted questions. |
| **`speckit-checklist`** | Generate domain requirements-quality checklists ("unit tests for English"). |
| **`speckit-plan`** | Produce technical architecture, `research.md`, `data-model.md`, and `contracts/`. |
| **`speckit-tasks`** | Break down `plan.md` and `spec.md` into dependency-ordered `[P]` / `[US#]` tasks (`tasks.md`). |
| **`speckit-analyze`** | Run read-only cross-artifact consistency and coverage checks across `spec.md`, `plan.md`, and `tasks.md`. |
| **`speckit-implement`** | Standard single-agent sequential implementation of `tasks.md`. |
| **`speckit-converge`** | Audit live codebase against `spec.md`/`plan.md`/`tasks.md` and append missing gap tasks. |

---

## Prerequisites

Install the official [Specify CLI](https://github.com/github/spec-kit) via `uv`:

```bash
uv tool install specify-cli --from git+https://github.com/github/spec-kit.git
```

---

## Installation

### Option 1: PowerShell Installer (Windows — Antigravity)

```powershell
git clone https://github.com/vietdq99tb/speckit-plus.git
cd speckit-plus

# Install full 12-skill suite + speckit-bridge plugin rule:
.\install.ps1

# Or install ONLY the 3 Plus skills + bridge rule (leaving existing core speckit-* untouched):
.\install.ps1 -AddonOnly
```

### Option 2: Bash Installer (macOS / Linux — Antigravity)

```bash
git clone https://github.com/vietdq99tb/speckit-plus.git
cd speckit-plus

# Install full 12-skill suite + speckit-bridge plugin rule:
./install.sh

# Or install ONLY the 3 Plus skills + bridge rule:
./install.sh --addon-only
```

### Option 3: Install directly as a single Antigravity Plugin Bundle

Copy or clone this repository directly into `~/.gemini/config/plugins/speckit-plus` (or `.agents/plugins/speckit-plus` inside a workspace) and enable it from Antigravity's **Customizations -> Plugins** panel.

---

## Credits & License

- Built upon [github/spec-kit](https://github.com/github/spec-kit) by GitHub, Inc. (MIT License).
- SpecKit Plus extensions & Teamwork orchestration by [@vietdq99tb](https://github.com/vietdq99tb), released under the [MIT License](./LICENSE).
