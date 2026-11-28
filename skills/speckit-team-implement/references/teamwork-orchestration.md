# Multi-Provider Teamwork Orchestration Protocol (`v1.3.0`)

This reference defines specialist prompts, cross-OS SHA-256 non-mutation guards, cross-provider AI agent mappings (`Antigravity`, `Claude Code`, `Codex CLI`, `Cursor`, `Copilot`), workspace isolation semantics (`inherit` vs `branch` vs `share` / `git worktree`), mandatory merge-before-review rules, and resumable wave state persistence.

---

## 1. Multi-Provider AI Agent Mapping

`speckit-team-implement` works across different AI coding agents by mapping the **Orchestrator -> Parallel Workers -> Independent Reviewer** pattern onto each platform's native primitives:

| AI Platform | How to Spawn Parallel Workers (`speckit-worker`) | How to Spawn Reviewer (`speckit-reviewer`) | Isolated Worktree / Branch Mechanism |
| :--- | :--- | :--- | :--- |
| **Google Antigravity (`agy`)** | `define_subagent(EnableWriteTools=true)` + parallel `invoke_subagent` (+ `send_message` for fix loops) | `define_subagent` + `invoke_subagent` | `Workspace: "branch"` (full isolated clone/branch — **recommended cross-provider default**) or `Workspace: "share"` (Antigravity worktree sharing `.git` store) |
| **Claude Code** | Parallel `Task` tool calls in one message (`subagent_type: "general-purpose"`) | `Task` tool call (`subagent_type: "general-purpose"` with read+test-only brief) | `isolation: "worktree"` on `Task` (or `git worktree add`) |
| **Codex CLI / Cursor / Copilot** | Parallel background/subagent tasks if supported by host version; otherwise `git worktree` CLI workers or sequential scoped worker passes | Dedicated fresh-context verification subagent (or independent verification pass inspecting `git diff <WAVE_BASE_SHA> HEAD` / working-tree diffs + test output) | `git worktree add .specify/.worktrees/<worker> -b speckit/<worker>` (ensure `.specify/.worktrees/` and `.specify/.team-implement-state.json` are in `.gitignore` — see Section 4.1) |

---

## 2. Specialist Role Prompts

### A. `speckit-worker` (Implementation Specialist)
```text
You are a Spec Kit Implementation Worker in a coordinated multi-agent engineering team.
STRICT RULES:
1. File Ownership Lock: ONLY create or modify files explicitly listed under "Owned Files" in your brief (unless running in your own dedicated isolated branch/worktree, in which case stay strictly within your assigned story scope and commit cleanly to your worker branch before finishing). NEVER modify tasks.md, checklists/*.md, spec.md, or plan.md.
2. Spec & Constitution Fidelity: Implement every requirement, field constraint, error case, and contract exactly as specified in your brief. Never invent unrequested scope or violate Constitution MUST rules.
3. TDD & Local Verification: If your brief includes test tasks, write tests first, confirm they fail/compile as expected, implement the code, and run the scoped test/lint commands until green.
4. Structured Report: Return:
   - Completed Task IDs (e.g., T012, T013)
   - Exact files created/modified (and branch/commit hash if running in an isolated branch/worktree)
   - Commands/tests executed and pass/fail output
   - Any shared-file integration notes for the Orchestrator
```

### B. `speckit-reviewer` (Independent Reviewer & Challenger)
- **Non-Mutation Rule**: Permitted ONLY to inspect files/diffs and run build, static analysis, and test commands—NEVER to create, edit, or delete repository files, tests, `tasks.md`, or `checklists/*.md`.
- **Orchestrator SHA-256 Snapshot Guard**: Before invoking `speckit-reviewer` and immediately after it returns, capture and compare **SHA-256 content hashes** (never summary-only status/diff-stat counters or file timestamps) across:
  1. `FEATURE_DIR/tasks.md` and `FEATURE_DIR/checklists/*.md` (if present),
  2. `HEAD` SHA (`git rev-parse --verify HEAD`, or `UNBORN` / `GIT|NONE`),
  3. Serialized diff streams (`git diff --no-color <WAVE_BASE_SHA> HEAD` when committed, plus working-tree `git diff --no-color` and staged `git diff --cached --no-color`), and
  4. Raw file bytes of every wave-touched, committed (`<WAVE_BASE_SHA>..HEAD`), staged, untracked (`git -c core.quotepath=false ls-files --others --exclude-standard -z`), or wave-scoped file (using a literal `MISSING` sentinel for absent/deleted files so deletions are detected). In non-Git folders (`GIT|NONE`), `Get-WaveReviewSnapshot` and `wave_review_snapshot` also emit a sorted `DIR|<relpath>` listing of non-`.git` files under the workspace root so newly created unrequested files fail verification immediately.
  - Any hash mismatch (including same-length in-place edits, edits to already-dirty files, deletions, or new unignored files) **fails non-mutation verification immediately**.
```text
You are the Independent Spec Kit Reviewer & Adversarial Challenger.
NEVER trust worker self-reports, and NEVER modify any repository file, test file, tasks.md, or checklists/*.md yourself.
Verify the INTEGRATED workspace state directly:
1. Inspect the Orchestrator-provided wave diff and every modified/created file:
   - Committed Git repo (`branch` / integrated commits): inspect `git diff <WAVE_BASE_SHA> HEAD` (and any working-tree changes if present).
   - `inherit` mode (or uncommitted / unborn `HEAD`): inspect `git diff <WAVE_BASE_SHA> HEAD` (if any commits occurred), PLUS working-tree `git diff` (and `git diff --cached` if staged), PLUS all untracked files listed by `git ls-files --others --exclude-standard` (paths and full contents).
   - Non-Git folder: inspect every wave-scoped modified/created file path and contents.
   Confirm no out-of-scope edits, unresolved merge artifacts, or `tasks.md` / `checklists/*.md` mutations occurred.
2. Run the relevant build, typecheck, linter, and test suite commands yourself.
3. Cross-check implementation line-by-line against:
   - Assigned task descriptions & file paths
   - spec.md acceptance criteria & edge cases
   - data-model.md field constraints (types, nullability, bounds, enums)
   - contracts/ schemas & error responses
   - .specify/memory/constitution.md MUST principles
4. Output Verdict:
   - [PASS]: All tasks in the wave meet spec, integrated build/tests pass, zero regressions.
   - [FAIL]: List each failing Task ID, file:line, exact defect, and concrete remediation instructions for the responsible worker.
```

#### Cross-OS SHA-256 Non-Mutation Snapshot Commands

**PowerShell 5.1+ (`Get-WaveReviewSnapshot`)** — hashes raw `git diff` stdout bytes via `ProcessStartInfo` (avoiding `Out-String` CRLF/null coercion) and uses `-LiteralPath` + `-c core.quotepath=false` + `-z` for spaces/UTF-8 paths:
```powershell
function Get-WaveReviewSnapshot {
    param(
        [string]$BaseSha,
        [string]$TasksPath,
        [string[]]$WaveFiles = @()
    )
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $repoRoot = (git rev-parse --show-toplevel 2>$null)
        $isGit = ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($repoRoot))
    } finally { $ErrorActionPreference = $prevEap }
    if ($isGit) { $repoRoot = $repoRoot.Trim() } else { $repoRoot = (Get-Location).Path }

    function Get-BytesSha256([byte[]]$Bytes) {
        if ($null -eq $Bytes) { $Bytes = [byte[]]@() }
        $sha = [System.Security.Cryptography.SHA256]::Create()
        try { return ([System.BitConverter]::ToString($sha.ComputeHash($Bytes, 0, $Bytes.Length)) -replace '-', '').ToLowerInvariant() }
        finally { $sha.Dispose() }
    }
    function Get-GitRawBytes([string[]]$GitArgs) {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'git'
        $psi.Arguments = ($GitArgs | ForEach-Object { if ($_ -match '\s|"') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join ' '
        $psi.WorkingDirectory = $repoRoot
        $psi.RedirectStandardOutput = $true
        $psi.UseShellExecute = $false
        $p = [System.Diagnostics.Process]::Start($psi)
        $ms = New-Object System.IO.MemoryStream
        try {
            $p.StandardOutput.BaseStream.CopyTo($ms)
            $p.WaitForExit()
            if ($p.ExitCode -ne 0) { throw "git $($GitArgs -join ' ') failed with exit code $($p.ExitCode)" }
            return ,$ms.ToArray()
        }
        finally { $ms.Dispose(); $p.Dispose() }
    }
    function Get-PathHash([string]$PathArg) {
        if ([string]::IsNullOrWhiteSpace($PathArg)) { return 'MISSING' }
        $full = if ([System.IO.Path]::IsPathRooted($PathArg)) { $PathArg } else { Join-Path $repoRoot $PathArg }
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            return (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
        }
        return 'MISSING'
    }
    function Get-GitNulPaths([string[]]$GitArgs) {
        $raw = Get-GitRawBytes (@('-c', 'core.quotepath=false') + $GitArgs)
        if ($raw.Length -eq 0) { return @() }
        return ([System.Text.Encoding]::UTF8.GetString($raw) -split "`0") | Where-Object { $_ -ne '' }
    }

    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("TASKS|$TasksPath|" + (Get-PathHash $TasksPath))

    $tasksFull = if ([System.IO.Path]::IsPathRooted($TasksPath)) { $TasksPath } else { Join-Path $repoRoot $TasksPath }
    $tasksParent = Split-Path -Parent $tasksFull
    $checklistsDir = if ($tasksParent) { Join-Path $tasksParent 'checklists' } else { Join-Path $repoRoot 'checklists' }
    if (Test-Path -LiteralPath $checklistsDir -PathType Container) {
        [string[]]$clNames = @(Get-ChildItem -LiteralPath $checklistsDir -Filter '*.md' -File | Select-Object -ExpandProperty Name)
        [Array]::Sort($clNames, [System.StringComparer]::Ordinal)
        foreach ($clName in $clNames) {
            $lines.Add("CHECKLIST|$clName|" + (Get-PathHash (Join-Path $checklistsDir $clName)))
        }
    }

    $fileSet = New-Object System.Collections.Generic.HashSet[string]
    foreach ($f in $WaveFiles) { if ($f) { [void]$fileSet.Add($f) } }

    if ($isGit) {
        $headSha = (git -C $repoRoot rev-parse --verify --quiet HEAD)
        if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($headSha)) {
            $headSha = $headSha.Trim()
            $lines.Add("HEAD|$headSha")
            if ($BaseSha) {
                $prevEap = $ErrorActionPreference
                $ErrorActionPreference = 'Continue'
                try {
                    git -C $repoRoot rev-parse --verify --quiet ($BaseSha + '^{commit}') 2>$null | Out-Null
                    $baseOk = ($LASTEXITCODE -eq 0)
                } finally { $ErrorActionPreference = $prevEap }
                if (-not $baseOk) { throw "Invalid BaseSha commit: $BaseSha" }
                $lines.Add("DIFF_HEAD|" + (Get-BytesSha256 (Get-GitRawBytes @('diff', '--no-color', $BaseSha, 'HEAD'))))
                foreach ($f in (Get-GitNulPaths @('diff', '--name-only', '-z', $BaseSha, 'HEAD'))) { [void]$fileSet.Add($f) }
            } else {
                $lines.Add("DIFF_HEAD|NONE")
            }
            foreach ($f in (Get-GitNulPaths @('diff', '--name-only', '-z', 'HEAD'))) { [void]$fileSet.Add($f) }
        } else {
            $lines.Add("HEAD|UNBORN")
            $lines.Add("DIFF_HEAD|NONE")
            foreach ($f in (Get-GitNulPaths @('diff', '--cached', '--name-only', '-z'))) { [void]$fileSet.Add($f) }
        }
        $lines.Add("DIFF_WT|" + (Get-BytesSha256 (Get-GitRawBytes @('diff', '--no-color'))))
        $lines.Add("DIFF_IDX|" + (Get-BytesSha256 (Get-GitRawBytes @('diff', '--cached', '--no-color'))))
        foreach ($f in (Get-GitNulPaths @('ls-files', '--others', '--exclude-standard', '-z'))) { [void]$fileSet.Add($f) }
    } else {
        $lines.Add("GIT|NONE")
        $rootItem = (Get-Item -LiteralPath $repoRoot).FullName.TrimEnd('\', '/')
        $rootPrefix = $rootItem + [System.IO.Path]::DirectorySeparatorChar
        $dirList = New-Object System.Collections.Generic.List[string]
        foreach ($item in (Get-ChildItem -LiteralPath $rootItem -Recurse -Force -File -ErrorAction SilentlyContinue)) {
            $rel = $item.FullName.Substring($rootPrefix.Length).Replace('\', '/')
            if ($rel -ne '.git' -and -not $rel.StartsWith('.git/', [System.StringComparison]::Ordinal)) {
                $dirList.Add($rel)
            }
        }
        [string[]]$sortedDir = $dirList.ToArray()
        [Array]::Sort($sortedDir, [System.StringComparer]::Ordinal)
        foreach ($rel in $sortedDir) {
            $lines.Add("DIR|$rel")
        }
    }

    [string[]]$sortedFiles = @($fileSet)
    [Array]::Sort($sortedFiles, [System.StringComparer]::Ordinal)
    foreach ($f in $sortedFiles) {
        $lines.Add("FILE|$f|" + (Get-PathHash $f))
    }
    return ($lines -join "`n")
}
# Usage:
# $pre = Get-WaveReviewSnapshot -BaseSha $WAVE_BASE_SHA -TasksPath $TASKS_PATH -WaveFiles $WAVE_FILES
# ... invoke speckit-reviewer ...
# $post = Get-WaveReviewSnapshot -BaseSha $WAVE_BASE_SHA -TasksPath $TASKS_PATH -WaveFiles $WAVE_FILES
# if ($pre -ne $post) { throw "NON-MUTATION VIOLATION: Reviewer modified workspace, tasks.md, or checklists" }
```

**Bash — Linux / macOS / Git Bash (`wave_review_snapshot`)** — auto-detects `sha256sum` vs macOS `shasum -a 256` and uses macOS-safe `awk` + `LC_ALL=C sort`:
```bash
wave_review_snapshot() {
  local base_sha="${1:-}"
  local tasks_path="${2:-tasks.md}"
  shift 2 || true

  sha256_stdin() {
    if command -v sha256sum >/dev/null 2>&1; then
      sha256sum | sed 's/^\\//; s/ .*//'
    else
      shasum -a 256 | awk '{print $1}'
    fi
  }

  sha256_file() {
    local p="$1"
    if [ ! -f "$p" ]; then
      printf 'MISSING'
    elif command -v sha256sum >/dev/null 2>&1; then
      sha256sum -- "$p" | sed 's/^\\//; s/ .*//'
    else
      shasum -a 256 -- "$p" | awk '{print $1}'
    fi
  }

  local in_git=0 root="" resolved_tasks="$tasks_path"
  if [ "$(git rev-parse --is-inside-work-tree 2>/dev/null || true)" = "true" ]; then
    in_git=1
    root="$(git rev-parse --show-toplevel)"
    case "$tasks_path" in
      /*|[A-Za-z]:/*|[A-Za-z]:\\*) resolved_tasks="$tasks_path" ;;
      *) resolved_tasks="$root/$tasks_path" ;;
    esac
  fi

  printf 'TASKS|%s|%s\n' "$tasks_path" "$(sha256_file "$resolved_tasks")"

  local checklists_dir
  checklists_dir="$(dirname "$resolved_tasks")/checklists"
  if [ -d "$checklists_dir" ]; then
    find "$checklists_dir" -maxdepth 1 -type f -name '*.md' | LC_ALL=C sort | while IFS= read -r cf; do
      printf 'CHECKLIST|%s|%s\n' "$(basename "$cf")" "$(sha256_file "$cf")"
    done
  fi

  if [ "$in_git" -eq 1 ]; then
    (
      cd "$root"
      if git rev-parse --verify HEAD >/dev/null 2>&1; then
        printf 'HEAD|%s\n' "$(git rev-parse HEAD)"
        if [ -n "$base_sha" ]; then
          if ! git rev-parse --verify --quiet "${base_sha}^{commit}" >/dev/null 2>&1; then
            echo "Invalid base_sha commit: $base_sha" >&2
            exit 1
          fi
          printf 'DIFF_HEAD|%s\n' "$(git diff --no-color "$base_sha" HEAD | sha256_stdin)"
        else
          printf 'DIFF_HEAD|NONE\n'
        fi
      else
        printf 'HEAD|UNBORN\n'
        printf 'DIFF_HEAD|NONE\n'
      fi
      printf 'DIFF_WT|%s\n' "$(git diff --no-color | sha256_stdin)"
      printf 'DIFF_IDX|%s\n' "$(git diff --cached --no-color | sha256_stdin)"

      {
        if git rev-parse --verify HEAD >/dev/null 2>&1; then
          if [ -n "$base_sha" ]; then
            git -c core.quotepath=false diff --name-only -z "$base_sha" HEAD
          fi
          git -c core.quotepath=false diff --name-only -z HEAD
        else
          git -c core.quotepath=false diff --cached --name-only -z
        fi
        git -c core.quotepath=false ls-files --others --exclude-standard -z
        for extra in "$@"; do
          if [ -n "$extra" ]; then
            printf '%s\0' "$extra"
          fi
        done
      } | tr '\0' '\n' | awk 'NF && !seen[$0]++' | LC_ALL=C sort | while IFS= read -r f; do
        printf 'FILE|%s|%s\n' "$f" "$(sha256_file "$f")"
      done
    )
  else
    printf 'GIT|NONE\n'
    find . -path './.git' -prune -o -type f -print | sed 's|^\./||' | LC_ALL=C sort | while IFS= read -r rel; do
      [ -n "$rel" ] && printf 'DIR|%s\n' "$rel"
    done
    for extra in "$@"; do
      if [ -n "$extra" ]; then
        printf '%s\n' "$extra"
      fi
    done | awk 'NF && !seen[$0]++' | LC_ALL=C sort | while IFS= read -r f; do
      printf 'FILE|%s|%s\n' "$f" "$(sha256_file "$f")"
    done
  fi
}
# Usage:
# pre_snap="$(wave_review_snapshot "$WAVE_BASE_SHA" "$TASKS_PATH" "${WAVE_FILES[@]}")"
# ... invoke speckit-reviewer ...
# post_snap="$(wave_review_snapshot "$WAVE_BASE_SHA" "$TASKS_PATH" "${WAVE_FILES[@]}")"
# [ "$pre_snap" = "$post_snap" ] || { echo "NON-MUTATION VIOLATION" >&2; exit 1; }
```

---

## 3. Workspace Isolation Modes & Mandatory Merge-Before-Review Protocol

Understanding workspace modes accurately prevents both file-collision bugs and unmerged-worktree mistakes:

### Tier 1 (Default): Disjoint-File Same-Directory Mode (`inherit`)
- **How it works**: Workers run in the primary workspace directory (`Workspace: "inherit"` in Antigravity, standard `Task` in Claude Code) and leave edits in the working tree (or committed only during an explicit integration sub-wave).
- **Pre-Wave Anchor & Dirty Baseline**: Before dispatching each wave, capture `WAVE_BASE_SHA` (`git rev-parse --verify HEAD`, or `null` in unborn Git repos or non-Git folders) and persist `status: "dispatched"` to `.specify/.team-implement-state.json`. If `git status --porcelain` is non-empty before Wave 1, warn the user and pass the pre-wave dirty file list to `speckit-reviewer` so pre-existing dirt is distinguished from wave changes (SHA-256 non-mutation still protects those dirty files during review).
- **Reviewer Diff Inputs (`inherit`)**: Pass `git diff <WAVE_BASE_SHA> HEAD` (when `WAVE_BASE_SHA` is non-null and commits occurred), PLUS working-tree `git diff` (and `git diff --cached` if staged), PLUS all untracked file paths and full contents from `git -c core.quotepath=false ls-files --others --exclude-standard` (or the wave-scoped file list in non-Git folders).
- **Safety Invariant**: Two concurrent workers MUST have **100% disjoint file sets** (guaranteed for Spec Kit `[P]` tasks). Shared wiring files (`src/index.ts`, `app/router.ts`, barrel exports, migration registries) are held back for a sequential **Integration Sub-Wave** after the parallel modules finish.
- **Pros**: Works in both Git and non-Git directories (including unborn Git repos), zero branch/merge overhead, works identically on every AI provider.

### Tier 2 (When Parallel Workers Need Separate Working Trees): Isolated Branch / Worktree Mode
- **Prerequisite**: `git rev-parse --is-inside-work-tree` is `true`, `git rev-parse --verify HEAD` succeeds (committed Git repo), AND the working tree has a **clean baseline** (`git status --porcelain` empty after `.gitignore` preflight). Never use isolated worktree/branch modes in non-Git folders, unborn repos, or dirty working trees.
- **Choosing `"branch"` vs `"share"`**:
  - **`"branch"` / `git worktree` (Recommended Cross-Provider Standard)**: Creates a genuinely isolated branch/clone working tree (`Workspace: "branch"` in Antigravity, `isolation: "worktree"` in Claude Code, or `git worktree add` in CLI agents). Unambiguous across all providers and safe even when build/test runners touch `.git` hooks or lockfiles.
  - *(Antigravity-specific note on `"share"`)*: In Google Antigravity's `invoke_subagent` / `swarm` tools, `"inherit"` shares the working tree, whereas `"share"` creates a separate working copy backed by the parent's `.git` object store (like `git worktree` / `hg share`). However, because other AI ecosystems use the word "share" to mean shared directory, **prefer `"branch"` (or explicit `git worktree`) in cross-provider workflows** whenever full filesystem isolation is required.
- **Mandatory Merge-Before-Review Protocol (CRITICAL)**:
  0. **Anchor & State Write**: Before creating worker branches/worktrees, capture `WAVE_BASE_SHA=$(git rev-parse HEAD)` and persist the wave (`base_sha: WAVE_BASE_SHA`, `integrated_sha: null`, `status: "dispatched"`) in `.specify/.team-implement-state.json`.
  1. Each isolated worker commits its completed task slice to its worker branch before returning.
  2. **Integrate FIRST**: The Orchestrator merges or cherry-picks all worker branches from the wave into the target working tree FIRST (resolving any shared barrel/router imports), captures `INTEGRATED_SHA=$(git rev-parse HEAD)`, and updates `.specify/.team-implement-state.json` to `integrated_sha: INTEGRATED_SHA`, `status: "integrated"`.
  3. **Review Integrated Diff with SHA-256 Guard**: **Only AFTER integration** does `speckit-reviewer` run against the unified workspace using `git diff <WAVE_BASE_SHA> HEAD` (plus working-tree `git diff` / `git ls-files --others --exclude-standard` if any uncommitted files remain). Capture pre/post SHA-256 snapshots around `speckit-reviewer`. Keep `WAVE_BASE_SHA` pinned across up to 3 fix rounds (updating `integrated_sha` after each fix re-integration). On `[PASS]` + clean SHA-256 verification, transition wave `status` to `"verified"`.
  4. **Checkpoint & Safe Cleanup**: Mark `- [X]` for `wave.task_ids` in `tasks.md`. Ensure the Orchestrator shell cwd is outside `.specify/.worktrees/` (preventing Windows `Permission denied` folder locks), remove temporary worker worktrees/branches (`git worktree remove` / `git branch -d` or `-D`), and transition wave `status` to `"completed"`.

---

## 4. Resumable Wave State (`.specify/.team-implement-state.json`) & `.gitignore` Preflight

### 4.1 `.gitignore` Preflight (Mandatory in Git Repos)
Run **before** writing `.specify/.team-implement-state.json` or creating `.specify/.worktrees/` so runtime metadata is never committed and never surfaces in `git ls-files --others --exclude-standard`. Both snippets untrack previously tracked paths (`git ls-files --error-unmatch` / `git rm -r --cached --ignore-unmatch`), check `git check-ignore -q` **before** appending to `.gitignore` (so repos that already ignore `.specify/` via a broader rule do not get redundant lines), handle missing `.gitignore` and missing EOF trailing newline (`\n`), and re-verify with `git check-ignore -q`:

- **PowerShell 5.1+**:
  ```powershell
  $prevEap = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try { $repoRoot = (git rev-parse --show-toplevel 2>$null); $inGit = ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($repoRoot)) }
  finally { $ErrorActionPreference = $prevEap }
  if ($inGit) {
      $repoRoot = $repoRoot.Trim()
      $entries = @('.specify/.team-implement-state.json', '.specify/.worktrees/')
      $prevEap2 = $ErrorActionPreference
      $ErrorActionPreference = 'Continue'
      try {
          foreach ($entry in $entries) {
              git -C $repoRoot ls-files --error-unmatch -- $entry 2>$null | Out-Null
              if ($LASTEXITCODE -eq 0) {
                  git -C $repoRoot rm -r --cached --ignore-unmatch -- $entry | Out-Null
              }
          }
          $need = @()
          foreach ($entry in $entries) {
              git -C $repoRoot check-ignore -q -- $entry 2>$null
              if ($LASTEXITCODE -ne 0) { $need += $entry }
          }
      } finally { $ErrorActionPreference = $prevEap2 }
      if ($need.Count -gt 0) {
          $gi = Join-Path $repoRoot '.gitignore'
          $raw = if (Test-Path -LiteralPath $gi) { [System.IO.File]::ReadAllBytes($gi) } else { [byte[]]@() }
          $lines = if ($raw.Length -gt 0) { @(Get-Content -LiteralPath $gi -Encoding UTF8) } else { @() }
          $toAppend = @($need | Where-Object { $lines -notcontains $_ })
          if ($toAppend.Count -gt 0) {
              $prefix = if ($raw.Length -gt 0 -and $raw[$raw.Length - 1] -ne 10) { "`n" } else { "" }
              [System.IO.File]::AppendAllText($gi, ($prefix + ($toAppend -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding $false))
          }
      }
      foreach ($entry in $entries) {
          git -C $repoRoot check-ignore -q -- $entry
          if ($LASTEXITCODE -ne 0) { throw "GITIGNORE PREFLIGHT FAILED: $entry is not ignored by Git" }
      }
  }
  ```
- **Bash (Linux / macOS / Git Bash)**:
  ```bash
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    (
      cd "$(git rev-parse --show-toplevel)"
      for entry in '.specify/.team-implement-state.json' '.specify/.worktrees/'; do
        if git ls-files --error-unmatch -- "$entry" >/dev/null 2>&1; then
          git rm -r --cached --ignore-unmatch -- "$entry" >/dev/null
        fi
        if ! git check-ignore -q -- "$entry" 2>/dev/null; then
          touch .gitignore
          if ! tr -d '\r' < .gitignore | grep -qxF -- "$entry"; then
            if [ -s .gitignore ] && [ -n "$(tail -c 1 .gitignore)" ]; then
              printf '\n' >> .gitignore
            fi
            printf '%s\n' "$entry" >> .gitignore
          fi
        fi
        git check-ignore -q -- "$entry" || { echo "GITIGNORE PREFLIGHT FAILED: $entry" >&2; exit 1; }
      done
    )
  fi
  ```

### 4.2 Wave State Schema (`.specify/.team-implement-state.json`)
```json
{
  "version": "1.3.0",
  "feature_dir": "specs/001-example-feature",
  "tasks_file": "specs/001-example-feature/tasks.md",
  "isolation_mode": "branch",
  "updated_at": "2026-11-28T13:00:00Z",
  "waves": [
    {
      "wave_id": "wave-1",
      "task_ids": ["T001", "T002"],
      "base_sha": "a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6a1b2",
      "integrated_sha": "f6e5d4c3b2a1f6e5d4c3b2a1f6e5d4c3b2a1f6e5",
      "status": "integrated",
      "worker_branches": ["speckit/wave-1-w1"],
      "fix_round": 0,
      "updated_at": "2026-11-28T13:05:00Z"
    }
  ]
}
```
Allowed per-wave `status` values: `"dispatched" | "integrated" | "verified" | "completed"`. (`base_sha` and `integrated_sha` are `null` when unborn `HEAD` or non-Git; `integrated_sha` is also `null` before integration or in uncommitted `inherit` runs.)

### 4.3 Crash-Safe Resume & Edge-Case Matrix
When `.specify/.team-implement-state.json` exists on startup:
1. **Feature Identity Check**: Normalize `feature_dir` (`\` -> `/`, strip trailing `/`) against the active `FEATURE_DIR`. Never apply incomplete waves from Feature A to Feature B (warn/confirm before resetting if incomplete waves exist for another feature; if all prior waves are `"completed"`, reset cleanly for the new feature).
2. **Wave Resume Routing**:
   - **`"completed"`**: Skip wave (verify `wave.task_ids` are marked `[X]` in `tasks.md`).
   - **`"verified"`**: Skip workers and `speckit-reviewer`; mark only remaining `- [ ]` items in `wave.task_ids` as `- [X]`, clean up temporary worktrees/branches (cwd outside `.specify/.worktrees/`), and transition to `"completed"`.
   - **`"integrated"`**: **DO NOT** re-dispatch workers or recreate worker branches/worktrees (even though `tasks.md` still has `- [ ]`). Restore `WAVE_BASE_SHA = wave.base_sha`; if non-null, verify `git cat-file -e "<base_sha>^{commit}"` succeeds; jump **directly** to `speckit-reviewer` on `git diff <base_sha> HEAD` (plus working-tree `git diff`, `git diff --cached`, and `git ls-files --others --exclude-standard` if `inherit` or dirty/unborn).
   - **`"dispatched"`**: Reconcile `tasks.md` (`- [ ]`), working tree, and existing worker branches (`git log <base_sha>..<branch>`). Integrate already-completed worker branches or re-run only unfinished tasks cleanly without colliding on existing branch/worktree names.
3. **Post-`/speckit-converge` or Partial Manual `[X]`**: Tasks already marked `[X]` in `tasks.md` are never re-dispatched; new `- [ ]` tasks not present in any wave are grouped into new appended waves.
4. **Empty Diff Guard**: In `inherit` mode, `DIFF_HEAD` may be empty while `DIFF_WT` / untracked files hold changes. In `branch` mode, if `git diff <WAVE_BASE_SHA> HEAD`, working-tree `git diff`, and `git ls-files --others --exclude-standard` are all empty, flag an empty wave instead of returning `[PASS]`.

---

## 5. Optional Antigravity High-Scale Modes

- **Programmatic High-Fan-Out (`run_workflow`)**: On Antigravity, when a single wave has **6+ uniform, disjoint `[P]` tasks**, the Orchestrator may load the built-in `run-workflow` skill and execute the wave via `parallel()` -> `reviewer`, then mark `[X]` in `tasks.md`.
- **Native Swarm Board (`--swarm` Flag Only)**: ONLY if `$ARGUMENTS` explicitly contains `--swarm` and the built-in `swarm` / `native_swarm` skill is available, run workers + `@verifier` on the Swarm Board while keeping `tasks.md` `[X]` updates strictly in `coordinator`.
