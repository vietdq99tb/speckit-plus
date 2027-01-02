# SpecKit Plus (`v1.7.2`)

> 🌐 **Language / Ngôn ngữ:** **English** | [Tiếng Việt](./README.vi.md)

**Cross-Platform, Multi-Provider Spec-Driven Development (SDD) + Multi-Agent Teamwork Suite** built on top of [github/spec-kit](https://github.com/github/spec-kit) — compatible with **Google Antigravity (`agy`)**, **OpenAI Codex CLI**, **Claude Code**, **Cursor**, **GitHub Copilot**, and **SKILL.md-compatible AI coding agents** on Windows, macOS, and Linux.

> **What's New in `v1.7.2`:** Hardens `/speckit-qa` with deterministic 5-runtime 3-state regular-file hashing and bounded streaming (`QA-001`), fault-tolerant directory walks (`QA-002`), scoped 9-target default `GlobalConfigPaths` (`QA-003`), redact-before-truncate `3,000` UTF-8-byte `GateSummary` digests (`QA-004`), explicit ASCII identifier boundaries with two-pass POSIX `sed` parity (`QA-005`), incremental `qa-challenger` write-and-execute probe batching, POSIX case-insensitive `find` pruning probes (`QA-REV-004`), and protocol hygiene cleanup (`QA-REV-005`).

---

## Key Capabilities

1. **Top-of-Funnel Socratic Discovery & Adversarial Council** (`/speckit-discuss` & `/speckit-council`)
   - Explore problem scope, real codebase constraints, **project-wide governance / constitution impact (`Constitution Action: None | Create | Amend`)**, and architectural trade-offs (recording both chosen and rejected options) *before* locking into `constitution.md`, `spec.md`, and `plan.md`.
   - Section 2 explicitly records `Constitution Status & Alignment`, `Constitution Action`, and `Proposed Constitution Principles / Amendments`, while Section 7 outputs concrete timestamped archive paths (`.specify/discussions/<YYYYMMDD-HHMMSS>-<slug>.md` or `council-<YYYYMMDD-HHMMSS>-<slug>.md`) — recommending `/speckit-constitution` **first** before `/speckit-specify` / `/speckit-plan` whenever project-wide principles are created or amended.
2. **Cross-Session Constitution & Per-Feature Discussion Binding** (`rules/AGENTS.md` + `<FEATURE_DIR>/discussion.md`)
   - Briefs are archived in `.specify/discussions/`, indexed in `.specify/discussions/index.json`, auto-loaded (governance-only, **without** binding `feature_directory`) by `/speckit-constitution` when `Constitution Action` is `Create`/`Amend`, and **automatically bound to each feature directory at `specs/<NNN-feature>/discussion.md`** by `/speckit-specify` (zero dependency on `.specify/feature.json`).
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
5. **Polymorphic Independent QA & Supervised Dogfooding** (`/speckit-qa` + `rules/AGENTS.md` Rule 5)
   - **Zero-Argument Auto-Resolution & 4 Real-World Modes**: Auto-resolves scope (`feature` via `SPECIFY_FEATURE_NO_PERSIST=1` without ever invoking `specify init` → `diff` → `repo`) and supports 4 distinct QA modes:
     - `team` *(default)*: Independent multi-role audit (`Controller` Gate 0 + Gate 1 canonical runner + fresh blind `qa-challenger` Gate 2 test-integrity/loosened-check & black-box probes), automatically running `vOld -> vNew` upgrade/backward-compatibility verification inside `%TEMP%` on `release` / `diff`.
     - `dogfood "<task>"`: Supervised AI operator (`qa-actor`, bound by the **Anti-Workaround Contract** and write-scoped strictly to `WORKLOAD_SURFACE`) executing `<task>` end-to-end as documented into `%TEMP%/speckit-qa-<uuid>/trace.jsonl`, audited cold by independent `qa-supervisor` to expose both functional defects and **`UX Friction & Silent Workarounds`**.
     - `watch [--url <url>]`: Locks `T0` baseline + passive telemetry cursors (logs / DevTools console & network / state snapshot), yields the turn cleanly to the human operator without interruption, and audits the `T0 -> Tn` delta on user checkpoint (`"check"` / `"xong"` / `"done"`) while never deleting user-created work.
     - `repro "<symptom|QA-ID|report>"`: Builds a minimal deterministic bug reproducer + root-cause trace OR selectively re-verifies only prior `FAIL`/`BLOCKED` checks and impacted neighbors from a cited `qa_sessions/` report.
   - **6 Composable Project Profiles**: Composes `web-frontend`, `backend-api-data`, `cli-library-script`, contract-conditional `ai-skill-plugin-mcp` (running `agy plugin validate --strict` and `< 24,000 B`/LF/SHA-256 locks *only* when declared by the target repository), `mobile-data-generic`, and `docs-content-research` simultaneously on polyglot repositories, using graceful capability ladders without unconsented global installs.
   - **Adaptive `1 / 2 / 3`-Role Scaling, Pre-Staged Context Digests & Honest 4-State Verdict**: Scales across `--fast` (`1-role` cold read), default (`2-role`), and `release <ver>` / `--deep` (`3-role` parallel `qa-challenger` + read-only `qa-reviewer` with `EnableWriteTools=false` and `Model="inherit"`), with cold-read sequential fallback on single-agent runtimes. Prior to multi-role Gate 2 dispatch, the Controller stages a compact, secret-redacted `<WORKLOAD_SURFACE>/qa-context-digest.md` (`<= 24,000 B`) and enforces bounded `<= 250`-line `read_file` budgets (prohibiting unwindowed raw reads `> 40,000 B`) so shell-less reviewers verify release/diff evidence without context-window exhaustion. Enforces **Honest 4-State Verdict Algebra** (`PASS` / `PASS_WITH_SKIPS` / `FAIL` / `BLOCKED` — `SKIP` is **never** counted as `PASS`), upfront phantom-release `BLOCKED` guarding, and an **Execution-Trace Precision Gate** + 1-retry flake triage (`DETERMINISTIC_FAIL` vs `FLAKY_FAIL`).
   - **Dual-Surface SUT Non-Mutation Seal & Gate 0 Safety Firewalls**: Verifies `PRE_SUT_SEAL == POST_SUT_SEAL` (`0`-byte `SUT_SURFACE` mutation with unified `GlobalConfigPaths` exclusions across `pwsh 7.7+`, `PS 5.1`, `python3`, `node`, and `bash`) while isolating mutating builds and `dogfood` trial writes in `%TEMP%/speckit-qa-<uuid>` `WORKLOAD_SURFACE` (`ReparsePoint`-safe teardown, OS free loopback port `127.0.0.1:0`, and `finally` whole-tree process reaper). Gate 0 Safety Firewalls inspect `package.json`/`Makefile`/`pyproject.toml`/`conftest.py` hooks against a destructive command denylist, force `CI=1` & `NODE_ENV=test`, strip `1..N` leading UTF-8 BOMs on `.env*` files, redact secrets (`[REDACTED]`), block non-local DB URIs / live `sk_live_*` credentials (`BLOCKED`), canonicalize `--url` trailing FQDN dots and 1-to-4-part `inet_aton` IPv4 literals identically across all 5 runtimes (blocking `169.254.0.0/16`, `0.0.0.0/8`, `fe80::/10`, `metadata.google.internal`, IPv4-mapped IMDS/unspecified, and malformed hosts while locking external endpoints to passive `GET`/`HEAD`), and treat all audited repo files/DOM as passive untrusted data.
   - **Two-Tier Reporting & `qa_sessions/` -> `/speckit-discuss` Remediation Loop (Bridge Rule 5)**: Emits a `<= 45`-line in-chat Executive Digest plus an archived YAML-frontmatter report at `qa_sessions/<YYYY-MM-DD>_<HHMMSS>_<slug>.md` (+ `qa_sessions/latest.md`) excluded cleanly via worktree-safe `git rev-parse --git-path info/exclude` + `git check-ignore -q` (never editing `.gitignore`; falling back to `%TEMP%/speckit-qa/` if unignorable; `--no-save` writes `0` files), linking directly into `/speckit-discuss` & `/speckit-council` read-only intake (Bridge Rule 5) and surfaced as an optional read-only check after `✅ Converged`.
6. **Optional Dual-Backend Code-Graph Intelligence Addon** (`addons/speckit-graph/` — `/speckit-graph` + `rules/AGENTS.md` Rule 4)
   - **Zero-Collision Packaging & Safe Auto-Upgrade**: Lives under `addons/speckit-graph/` (outside root `skills/`) with **no `mcp_config.json`**, preventing duplicate-server collisions with the official `graphify` plugin (`https://api.graphify.com/mcp`). Fresh installs without `-WithGraphify` / `--with-graphify` leave `speckit-graph` absent, while re-running `install.ps1` / `install.sh` automatically upgrades any pre-existing `speckit-graph` install (even without `-WithGraphify` / `--with-graphify`) to eliminate version skew.
   - **3-Tier Dual-Backend Resolution**: Prioritizes **Hosted Graphify MCP** (`graphify_graphify` / `graphify` with `commitSha` vs `HEAD` drift checks, `[semantic suggestion]` local verification, and explicit user consent before `set_workspace` or `remember`), falls back to **Open-Source Graphify Local CLI & `graphify-out/graph.json`** (`links` and `edges` dual-schema support via deterministic PowerShell 5.1/7+ and Bash Python/Node helpers), and exits cleanly in 1 informational line when neither backend is available.
   - **3 Modes + Smart Auto-Select**: `scout` writes `<FEATURE_DIR>/graph-context.md` (ranked touchpoints, Reuse Map, prior memory); `impact` writes `<FEATURE_DIR>/impact-report.md` (2-step file->symbol blast radius, unaddressed callers, missing linked tests, and same-phase `Parallel [P] Task Dependency Collisions`, keeping `tasks.md` strictly Read-Only by default with `--apply` Append-Only + Bridge Rule 3 open `- [ ]` deduplication); `sync` runs user-confirmed durable memory intake (Graphify Memory v2 `Memory > Needs review`) or local AST graph refresh.
   - **Project-Level Backbone Hook Management (`/speckit-graph hooks on | off | status`)**: Manages `<REPO_ROOT>/.specify/extensions.yml` without requiring `<FEATURE_DIR>`, Hosted MCP, or `graphify` CLI. `hooks on` idempotently registers 3 Spec Kit `v1.5.1`-compatible backbone hooks (`command: speckit.graph`, `condition: null`, `optional: false`, `enabled: true`, `priority: 10`) — **`before_plan` → `scout`**, **`after_tasks` → `impact`** (read-only `tasks.md`), and **`after_converge` → `sync`** — covering both streamlined (`specify -> plan -> tasks -> implement/autoloop -> converge`) and full (`specify -> clarify -> plan -> tasks -> analyze -> implement/autoloop -> converge`) workflows with zero duplicate runs, and automatically migrating legacy `after_clarify` / `before_analyze` entries. Because Spec Kit's skill-level hook protocol skips non-empty `condition` expressions, `after_converge` is self-gated inside `/speckit-graph` itself (executing `sync` **only** when `✅ Converged` with `0` open `- [ ]` tasks, `>= 1` `[x]`/`[X]` task, and no active `/speckit-autoloop` session, and immediately skipping cleanly on `tasks_appended` or `open_tasks_pending`); `hooks off` selectively removes only `speckit-graph` entries while preserving unrelated keys, hooks, and YAML comments; `hooks status` performs read-only inspection (`on` / `partial` / `off`, `active` / `disabled` / `skipped_by_condition` / `missing`).
   - **Tool-Neutral Core Bridge (Rule 4)**: `/speckit-specify` stays strictly technology-agnostic; `/speckit-plan` consumes optional `graph-context.md` Reuse Maps; `/speckit-team-implement` sequences coupled `[P]` task pairs from `impact-report.md` into consecutive waves; and read-only `speckit-reviewer` / `speckit-converge-auditor` agents are strictly forbidden from invoking `/speckit-graph` or `graphify` CLI during SHA-256 guarded audits.
7. **Synced with GitHub Spec Kit `v1.5.1`**
   - **Citation-First Canonical Field Constraints & Drift Analysis**: `/speckit-tasks` cites canonical `data-model.md` `Entity.field` definitions (including type-encoded constraints) instead of duplicating unchanged constraint prose; `/speckit-analyze` sets `SPECIFY_FEATURE_NO_PERSIST=1` (upstream `#5851`) so one-off `SPECIFY_FEATURE_DIRECTORY` overrides never mutate `.specify/feature.json`, audits constrained-field citations (`Constrained-Field Coverage` table), and flags missing/unresolved citations or contradictory task constraints as `HIGH` (upstream `#5458`); `/speckit-team-implement` and `/speckit-autoloop` pass/verify cited `data-model.md` constraints across Workers and Reviewers.
   - **Spec-Required Checklist Guard**: `/speckit-checklist` enforces `-RequireSpec` / `--require-spec` across PowerShell, Bash, and Python setup scripts and loads `plan.md` directly as a required context artifact (upstream `#5785`).
   - **Explicit Skill Version Provenance**: All 9 bundled core skills include `metadata.version: "1.5.1"` and `metadata.speckit_plus_version: "1.7.2"` alongside `metadata.author` and `metadata.source` (upstream `#5456`), clearly distinguishing SpecKit Plus-enhanced bundles from untouched upstream cores managed via `-AddonOnly` / `--addon-only`.
   - **Full 3-Runtime Script Support (`ps` / `sh` / `py`) & PowerShell 7+ (`pwsh`) Readiness**: Every skill resolves `.specify/scripts/powershell/`, `.specify/scripts/bash/`, and `.specify/scripts/python/` (`--script py`), and documents Spec Kit `v1.5.1`'s deprecation of Windows PowerShell 5.1 (upstream `#5662`, `#5788`, `#5789`).
   - **UTF-8 BOM Tolerance, Strict LF Normalization, PS 5.1 Direct SHA-256 & Literal Bracketed-Path Safety**: Installers (`install.ps1` / `install.sh`) normalize all installed skill, rule, and plugin text files to strict BOM-free UTF-8 LF (with `assets/logo.svg` bundled into `speckit-bridge`), validate `-WorkspacePath` / `--workspace-path`, tolerate UTF-8 BOM inputs and literal bracketed directory paths (e.g., `proj[v1.7]`), and compute SHA-256 directly via `[System.Security.Cryptography.SHA256]::Create()` without utility module-autoload failures under inherited PowerShell 7 `PSModulePath`.

---

## End-to-End Workflow

```mermaid
flowchart TD
    Idea["Raw Idea / Architectural Problem"] --> Discuss["/speckit-discuss<br/>(AI ↔ User Socratic Alignment)"]
    Idea --> Council["/speckit-council<br/>(Explorer + Architect + Challenger Debate)"]
    Discuss --> Brief[".specify/discussions/index.json + latest.md"]
    Council --> Brief
    Brief -.->|"Constitution Action: Create / Amend (Section 2)"| Constitution["/speckit-constitution (constitution.md)"]
    Constitution -.->|"Unbound brief preserved"| Specify
    Brief -->|"Sections 1–5 + Bind specs/NNN/discussion.md"| Specify["/speckit-specify (spec.md)"]
    Specify --> Clarify["/speckit-clarify (Optional)"]
    Specify -.->|"Streamlined flow"| Plan["/speckit-plan (plan.md)"]
    Clarify --> Plan
    Specify -.->|"specs/NNN/discussion.md<br/>(Section 6 + Council)"| Plan
    GraphScout["/speckit-graph scout (Optional / before_plan)<br/>(graph-context.md Reuse Map)"] -.-> Plan
    Plan --> Checklist["/speckit-checklist (Optional)"]
    Plan --> Tasks["/speckit-tasks (tasks.md)"]
    Tasks -.->|"after_tasks"| GraphImpact["/speckit-graph impact (Optional)<br/>(impact-report.md Blast Radius & [P] Waves)"]
    Tasks --> Analyze["/speckit-analyze (Optional)"]
    GraphImpact -.-> Analyze
    GraphImpact -.-> TeamImpl
    Tasks -.->|"Streamlined flow"| Impl["/speckit-implement<br/>(Single Agent - Small Scope)"]
    Tasks -.->|"Streamlined flow"| TeamImpl["/speckit-team-implement<br/>(Parallel Workers -> Merge -> Reviewer Gate)"]
    Tasks -.->|"Streamlined flow"| AutoLoop["/speckit-autoloop [--team] [--graph]<br/>(Closed-Loop Implement ↔ Converge until ✅ Converged)"]
    Analyze --> Impl
    Analyze --> TeamImpl
    Analyze --> AutoLoop
    Impl --> Converge["/speckit-converge"]
    TeamImpl --> Converge
    Converge -->|"If tasks_appended / open_tasks_pending"| AutoLoop
    AutoLoop -->|"✅ Converged"| Done["Ready for Review / PR"]
    Done -.->|"Optional read-only QA (Rule 5)"| QA["/speckit-qa [team | dogfood | watch | repro]<br/>(Dual-Surface Seal & Honest 4-State Verdict)"]
    QA -.->|"qa_sessions/ report -> Remediation (Rule 5)"| Discuss
    Done -.->|"after_converge (✅ Converged)"| GraphSync["/speckit-graph sync (Optional)<br/>(User-Confirmed Memory / Local AST Refresh)"]
```

---

## Included Components

### SpecKit Plus Extensions (`v1.7.2`)
| Component | Purpose |
| :--- | :--- |
| **`speckit-discuss`** | Interactive `Agent <-> User` Socratic discovery grounded in the repo, `constitution.md` (`active` vs `absent_or_template`), optional `graph-context.md` Reuse Maps, and optional read-only `qa_sessions/` reports (Bridge Rule 5); evaluates `Constitution Action` (`None \| Create \| Amend`), outputs concrete Section 7 prompts (`/speckit-constitution` first when needed, then `/speckit-specify`/`/speckit-plan`), and binds `<FEATURE_DIR>/discussion.md`. |
| **`speckit-council`** | Multi-agent `Explorer + Architect + Challenger` (+ optional `council-product`) parallel investigation and cross-rebuttal council across Antigravity, Claude Code, Codex CLI, and Cursor (consuming optional read-only `graph-context.md`, `impact-report.md`, and `qa_sessions/` reports), surfacing `[GOVERNANCE / CONSTITUTION UPDATE]` impacts and concrete Section 7 prompts (`/speckit-constitution` first when `Create`/`Amend`). |
| **`speckit-team-implement`** | Multi-agent Wave execution of `tasks.md` with cross-platform `.ps1`/`.sh`/`.py` detection, canonical `data-model.md` `Entity.field` constraint enforcement, optional `impact-report.md` `[P]` dependency-collision wave sequencing, `WAVE_BASE_SHA` + `git diff <WAVE_BASE_SHA> HEAD` review, direct `.NET` SHA-256 non-mutation verification, resumable `.specify/.team-implement-state.json` state, and independent `speckit-reviewer` verification. |
| **`speckit-autoloop`** | 3-agent closed-loop controller (`Pure Loop Controller` + fresh `speckit-implementer` or `/speckit-team-implement` with `--team` + brand-new blind `speckit-converge-auditor`) with default 2-pass cold-start confirmation gate (`--fast` to opt out), `--graph` & `graphify-out/graph.json` auto-detection (`code_tasks_sha256` impact caching, loop `2+` `--team` + `>= 2` `[P]` gate, single post-convergence `sync`), Controller Build/Test Gate, SHA-256 audit non-mutation guard, 4-field `finding_signatures`, 4 safety circuit breakers, and an optional post-convergence `/speckit-qa` verification hint. |
| **`speckit-qa`** | Polymorphic independent QA & supervised dogfooding engine (`team`, `dogfood "<task>"`, `watch [--url <url>]`, `repro "<symptom\|QA-ID\|report>"`) across 6 composable profiles (`web-frontend`, `backend-api-data`, `cli-library-script`, contract-conditional `ai-skill-plugin-mcp`, `mobile-data-generic`, `docs-content-research`), adaptive `1 / 2 / 3`-role scaling (`--fast`, default, `release`/`--deep`), Dual-Surface 5-runtime SHA-256 SUT non-mutation seal, Gate 0 Safety Firewalls, Honest 4-State Verdict (`PASS`/`PASS_WITH_SKIPS`/`FAIL`/`BLOCKED`), and worktree-safe `qa_sessions/` Two-Tier reporting. |
| **`rules/AGENTS.md`** | Workflow bridge rules (Rules 1–5): governance-only non-binding brief auto-load in `/speckit-constitution`, unified `CANDIDATE_BRIEF` resolution in `/speckit-specify`, 3-tier `/speckit-plan` brief resolution without `.specify/feature.json` coupling, `/speckit-converge` open `- [ ]` task deduplication, side-by-side `/speckit-implement`/`/speckit-team-implement`/`/speckit-autoloop` recommendations, tool-neutral optional `graph-context.md`/`impact-report.md` consumption (Rule 4), and read-only `qa_sessions/` intake + optional post-convergence `/speckit-qa` verification hints (Rule 5) — operating seamlessly even when core skills stay unmodified via `-AddonOnly` / `--addon-only`. |
| **`addons/speckit-graph`** *(Optional)* | Opt-in Dual-Backend code-graph intelligence addon (`/speckit-graph` `scout`, `impact`, `sync`, Smart Auto-Select, plus project-level `hooks on \| off \| status` for `.specify/extensions.yml` backbone hooks `before_plan`, `after_tasks`, `after_converge`) across Hosted Graphify MCP and local `graphify-out/graph.json` without `mcp_config.json` collision; installed via `-WithGraphify` / `--with-graphify` and auto-upgraded on subsequent reinstalls when already present. |

#### Quick Usage: Independent QA (`/speckit-qa`)

```text
# 1. Zero-argument auto-resolved independent QA (auto: feature -> diff -> repo)
/speckit-qa
/speckit-qa team release <ver> --deep

# 2. Supervised AI dogfooding & uninterrupted human watchdog modes
/speckit-qa dogfood "<end-to-end user task>"
/speckit-qa watch --url <url>

# 3. Targeted bug reproducer or selective re-verification of prior FAIL/BLOCKED checks
/speckit-qa repro "<symptom|QA-ID|qa_sessions/latest.md>"
/speckit-qa repro qa_sessions/latest.md --fast --no-save
```

#### Quick Usage: Project Graph Hooks & Autoloop `--graph`

```text
# 1. Manage Spec Kit v1.5.1 backbone project hooks in .specify/extensions.yml
#    (before_plan -> scout, after_tasks -> impact, after_converge -> self-gated sync on ✅ Converged;
#     covers both streamlined & full workflows with zero duplicate runs and auto-migrates legacy after_clarify/before_analyze hooks)
/speckit-graph hooks on
/speckit-graph hooks status
/speckit-graph hooks off

# 2. Run closed-loop automation with explicit --graph (also auto-enabled when graphify-out/graph.json exists)
/speckit-autoloop --graph
/speckit-autoloop --team --graph
```

### Bundled Core Spec Kit Skills (UTF-8 without BOM, Cross-OS `.ps1` / `.sh` / `.py`)
Includes BOM-free UTF-8 SpecKit Plus-enhanced copies of the 9 core Spec Kit skills (`constitution`, `specify`, `clarify`, `checklist`, `plan`, `tasks`, `analyze`, `implement`, `converge` — synced with **`specify-cli v1.5.1`** with `metadata.version: "1.5.1"` and `metadata.speckit_plus_version: "1.7.2"`, `SPECIFY_FEATURE_NO_PERSIST=1` read-only analysis guard, citation-first `tasks`/`analyze` field constraints, and `checklist --require-spec`), each upgraded for **cross-OS PowerShell (`.ps1`), macOS/Linux/Git Bash (`.sh`), and Python (`.py`)** auto-bootstrap, `.specify/scripts/` runtime detection, and bridge handoff alignment.
> **Tip:** If you prefer `specify-cli` (`v1.5.1+`) to manage the 9 unmodified upstream core skills per project/version, install with `-AddonOnly` / `--addon-only` so **SpecKit Plus** leaves core skills untouched and installs only the 5 Plus skills (`speckit-discuss`, `speckit-council`, `speckit-team-implement`, `speckit-autoloop`, `speckit-qa`) + Bridge Rule (which bridges all workflows automatically)!

---

## Prerequisites

```bash
# Install Specify CLI v1.5.1+ (add --force if upgrading an existing install)
uv tool install specify-cli --from git+https://github.com/github/spec-kit.git@v1.5.1

# Optional (only for offline /speckit-graph AST mode alongside Hosted Graphify MCP):
# Note: PyPI package name is `graphifyy` (two 'y's); CLI binary is `graphify`
uv tool install graphifyy
```

> **Windows PowerShell Support Notice (Spec Kit `v1.5.1`):** Windows PowerShell 5.1 (`powershell.exe`) remains supported in `v1.5.1` but is **deprecated** — starting with the next minor release of Spec Kit, **PowerShell 7 or later (`pwsh`)** will be required to run Spec Kit's `.ps1` scripts (alternatively, initialize projects with `--script py`). To install PowerShell 7 on Windows alongside 5.1:
> ```powershell
> winget install --id Microsoft.PowerShell --source winget
> ```

---

## Multi-Provider Installation

> **Default 6-Target Packaging (`v1.7.2`) & Auto-Upgrade Hygiene for `speckit-graph`:** Full installation bundles all **14 skills** (`9` core + `5` Plus skills including `/speckit-qa`) with zero new mandatory flags (`-AddonOnly` / `--addon-only` installs the **5 Plus skills** + Bridge). Adding `-WithGraphify` / `--with-graphify` produces **28 installed files** on `antigravity`/`agy` and **23 installed files** on `claude`/`cursor`/`codex`/`workspace`. Fresh installations without `-WithGraphify` / `--with-graphify` leave `speckit-graph` absent, while re-running `install.ps1` / `install.sh` automatically upgrades any pre-existing `speckit-graph` installation in place so it never drifts behind `rules/AGENTS.md` or `/speckit-autoloop`.

### Windows (PowerShell)

```powershell
git clone https://github.com/vietdq99tb/speckit-plus.git
cd speckit-plus

# Google Antigravity (default - full 14 skills + speckit-bridge plugin):
.\install.ps1

# Recommended when Specify CLI manages core skills (5 Plus skills + bridge only):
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

# Google Antigravity (full 14 skills, 5 Plus skills addon-only, or with optional speckit-graph plugin):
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
