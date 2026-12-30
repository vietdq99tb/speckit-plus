# SpecKit Graph (`v1.7.0`) — Optional Code-Graph Intelligence Addon

**SpecKit Graph** (`addons/speckit-graph/`) is an optional Dual-Backend code-graph intelligence addon for **SpecKit Plus (`v1.7.0`)** built on top of Spec Kit `v1.5.1`. It connects `/speckit-graph` to either **Hosted Graphify MCP** or the **Open-Source Graphify Local CLI** (`graphify-out/graph.json`) so planning, task breakdown, parallel wave execution, and convergence stay grounded in real symbol/dependency edges.

---

## Non-Collision Package Design

- **Isolated under `addons/speckit-graph/`**: Keeping `speckit-graph` outside the root `skills/` directory preserves 100% backwards-compatible default installations (`14` skills by default, or `5` Plus skills — `/speckit-discuss`, `/speckit-council`, `/speckit-team-implement`, `/speckit-autoloop`, `/speckit-qa` — with `-AddonOnly` / `--addon-only`) on fresh installs whenever `-WithGraphify` / `--with-graphify` is omitted. If `speckit-graph` is already installed at the target path, re-running `install.ps1` / `install.sh` automatically upgrades it in place even without `-WithGraphify` / `--with-graphify` so it never drifts out of sync.
- **No bundled `mcp_config.json`**: Hosted Graphify MCP (`https://api.graphify.com/mcp`) is provided by the user's official `graphify` plugin or MCP configuration. Omitting `mcp_config.json` from `addons/speckit-graph/` prevents duplicate MCP server collisions in Antigravity while still discovering `graphify_graphify` / `graphify` tools automatically when active.

---

## 3-Tier Dual-Backend Priority Order

1. **Priority 1 — Hosted Graphify MCP (`graphify_graphify` or `graphify`)**:
   - Queries promoted repository/workspace code graphs (`query_graph`, `graphify_rank_files`, `graphify_patterns`, `graphify_impact`, `graphify_callers`, `graphify_file_neighbors`, `graphify_imports_exports`, `graphify_tests_for`, `recall`, `remember`).
   - Enforces `commitSha` vs local `HEAD` drift checks (verifying changed files directly on disk), labels `resolved: "semantic"` matches as verified/unverified suggestions, treats `recall` records as untrusted context data, and requires explicit user consent before calling `set_workspace` or `remember`.
2. **Priority 2 — Open-Source Graphify Local CLI (`graphify` / PyPI `graphifyy`) & `graphify-out/graph.json`**:
   - Reads `graphify-out/graph.json` (or `$GRAPHIFY_OUT/graph.json` / `--graph-path <path>`), or runs `graphify extract . --code-only` when `graphify` is on `PATH` (never inside read-only reviewer/auditor passes).
   - Uses deterministic cross-OS helpers (`PowerShell 7+` / `Windows PowerShell 5.1` and `Bash` with `Python 3` or `Node.js` fallback) supporting both `links` and `edges` NetworkX schemas.
3. **Priority 3 — Clean 1-Line Graceful Exit & Interactive Setup Guidance**:
   - When neither backend is available, emits a single informational line pointing to Hosted Graphify MCP and the local CLI install command (`uv tool install graphifyy`, two `'y'`s) without writing empty artifacts or interrupting `.specify/extensions.yml` hooks.
   - When invoked directly in chat (`/speckit-graph`), offers a concise 1-question prompt to either connect Hosted Graphify MCP, authorize installing `graphifyy` and resume Priority 2 immediately (never installing silently), or skip for now.

---

## Modes & Smart Auto-Select

When invoked without an explicit mode (`/speckit-graph`), Smart Auto-Select inspects `<FEATURE_DIR>`:

| Mode | Auto-Select Trigger | Primary Output & Behavior |
| :--- | :--- | :--- |
| **`scout`** | Neither `plan.md` nor `tasks.md` exists yet | Writes `<FEATURE_DIR>/graph-context.md` (or `.specify/discussions/graph-context-latest.md` pre-specify) with snapshot/drift metadata, ranked touchpoints, a **Reuse Map**, and prior workspace memory caveats for `/speckit-plan` (never injected into technology-agnostic `spec.md`). |
| **`impact`** | `plan.md` exists, or `tasks.md` has `>= 1` open `- [ ]` task (or `0` checkboxes) | Writes `<FEATURE_DIR>/impact-report.md` covering unaddressed callers/consumers, missing linked tests, and same-phase **Parallel `[P]` Task Dependency Collisions** so `/speckit-team-implement` sequences coupled `[P]` tasks into consecutive waves. |
| **`sync`** | `tasks.md` exists with `0` open `- [ ]` tasks and `>= 1` completed `- [X]`/`- [x]` tasks | Extracts 1–5 candidate architectural decisions from `discussion.md` / `plan.md` and asks for explicit user consent before calling `remember` (noting **Memory v2** durable intake queued under **`Memory > Needs review`**) and/or refreshing local `graphify update .`. |

### Project-Level Backbone Hooks (`hooks on | off | status`)

Manage Spec Kit `v1.5.1` project hooks in `<REPO_ROOT>/.specify/extensions.yml` cleanly without requiring edits to core `SKILL.md` files (including under `-AddonOnly` / `--addon-only` setups where upstream core skills remain untouched):

- `/speckit-graph hooks on` — Idempotently enables 3 mandatory (`optional: false`, `condition: null`, `command: speckit.graph`) **backbone hooks** while preserving all unrelated hooks, top-level keys, and YAML comments, and **automatically migrating legacy `after_clarify` / `before_analyze` hook entries**:
  - `before_plan` -> `scout` (`<FEATURE_DIR>/graph-context.md`)
  - `after_tasks` -> `impact` (`<FEATURE_DIR>/impact-report.md`, `tasks.md` strictly read-only)
  - `after_converge` -> `sync` (**self-gated inside `/speckit-graph`** — because Spec Kit `v1.5.1`'s skill-level hook protocol skips hooks with non-empty `condition`, `/speckit-converge` invokes `speckit.graph` with `condition: null` and `/speckit-graph` immediately self-skips without running `impact` or `sync` whenever the convergence outcome is `tasks_appended` or `open_tasks_pending`, open `- [ ]` tasks remain, or `/speckit-autoloop` is active; `sync` runs **only** on `✅ Converged` with `0` open `- [ ]` and `>= 1` completed `[x]`/`[X]` tasks).
  - Together, these 3 backbone hooks cover **both streamlined (`specify -> plan -> tasks -> implement/autoloop -> converge`) and full (`specify -> clarify -> plan -> tasks -> analyze -> implement/autoloop -> converge`) workflows with zero duplicate runs**.
- `/speckit-graph hooks off` — Selectively removes only `speckit-graph` entries (`extension: speckit-graph` / `command: speckit.graph`) without creating files when absent or altering unrelated hooks/comments.
- `/speckit-graph hooks status` — Read-only inspection of current hook state (`on` / `off` / `partial`) and effective Spec Kit `v1.5.1` executability (`active`, `disabled`, `skipped_by_condition`, `missing`).

### Read-Only `tasks.md` Default vs `--apply` (Bridge Rule 3)

- **Default (`Read-Only`)**: `/speckit-graph impact` leaves `tasks.md` **0-byte untouched** and previews candidate remediation tasks inside `impact-report.md`.
- **Opt-In (`--apply` or explicit user confirmation)**: Strictly **appends** `## Phase <N>: Graph Impact Remediation` with new `- [ ] T<MMM>` tasks at the end of `tasks.md` after **SpecKit Plus Bridge Rule 3** deduplication against existing open `- [ ]` tasks (completed `- [X]` tasks never suppress active findings; `0` net-new findings after deduplication leaves `tasks.md` 0-byte untouched).

---

## Optional Backend Prerequisites

`/speckit-graph` works with either backend (and exits gracefully if neither is configured):

- **Option A — Hosted Graphify MCP**: Enable/sign in to the official `graphify` plugin (remote MCP `https://api.graphify.com/mcp`) and index your repository at [app.graphify.com](https://app.graphify.com).
- **Option B — Open-Source Local AST CLI (Offline, Zero LLM Tokens)**: Install once per machine — note that the PyPI package name is **`graphifyy` (two `y`s)** while the executable command is **`graphify`**:

```bash
# Recommended with uv (or: pipx install graphifyy / python -m pip install --user graphifyy)
uv tool install graphifyy
```

Add `graphify-out/` to your repository's `.gitignore` to keep Git worktrees clean before running `/speckit-team-implement`.

---

## Installation

From the SpecKit Plus repository root, pass `-WithGraphify` (PowerShell) or `--with-graphify` (Bash). Once installed, future runs of `install.ps1` / `install.sh` against that target automatically upgrade the existing `speckit-graph` installation even if `-WithGraphify` / `--with-graphify` is omitted:

```powershell
# Antigravity (installs plugin bundle to ~/.gemini/config/plugins/speckit-graph)
pwsh -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Target antigravity -WithGraphify

# Addon-only sync (preserves 9 core skills untouched) for Antigravity or Codex
pwsh -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Target antigravity -AddonOnly -WithGraphify
pwsh -NoProfile -ExecutionPolicy Bypass -File .\install.ps1 -Target codex -AddonOnly -WithGraphify
```

```bash
# macOS / Linux / Git Bash (supports antigravity, agy, codex, claude, cursor, workspace)
./install.sh --target antigravity --with-graphify
./install.sh --target codex --addon-only --with-graphify
```
