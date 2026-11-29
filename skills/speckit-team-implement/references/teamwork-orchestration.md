# Multi-Provider Teamwork Orchestration Protocol (`v1.3.1`)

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
  4. Raw file bytes of every wave-touched, committed (`<WAVE_BASE_SHA>..HEAD`), staged, untracked (`git -c core.quotepath=false ls-files --others --exclude-standard -z`), or wave-scoped file (using a literal `MISSING` sentinel for absent/deleted files so deletions are detected). In non-Git folders (`GIT|NONE`), `Get-WaveReviewSnapshot` and `wave_review_snapshot` emit BOTH a sorted `DIR|<relpath>` listing AND `FILE|<relpath>|<sha256>` for every non-excluded project file (pruning `.git/`, `__pycache__/`, `*.pyc`, `.pytest_cache/`, `.mypy_cache/`, `.ruff_cache/`, `node_modules/`, `.venv/`, `venv/`, `.specify/.team-implement-state.json`, and `.specify/.worktrees/`), so edits to existing un-scoped files or newly created unignored files fail verification immediately.
  - Any hash mismatch (including same-length in-place edits, edits to already-dirty files, deletions, or new unignored files) **fails non-mutation verification immediately**.
- **Reviewer Temp Cache & No-Bytecode Environment (Mandatory)**: Always instruct `speckit-reviewer` to disable bytecode writes and redirect test/linter caches to OS temp directories (`PYTHONDONTWRITEBYTECODE=1`, `PYTHONPYCACHEPREFIX`, `PYTEST_ADDOPTS`, `RUFF_CACHE_DIR`, `MYPY_CACHE_DIR`) so running checks never pollutes the workspace with `__pycache__/`, `*.pyc`, or `.pytest_cache/`.
```text
You are the Independent Spec Kit Reviewer & Adversarial Challenger.
NEVER trust worker self-reports, and NEVER modify any repository file, test file, tasks.md, or checklists/*.md yourself.
Verify the INTEGRATED workspace state directly:
1. Inspect the Orchestrator-provided wave diff and every modified/created file:
   - Committed Git repo (`branch` / integrated commits): inspect `git diff <WAVE_BASE_SHA> HEAD` (and any working-tree changes if present).
   - `inherit` mode (or uncommitted / unborn `HEAD`): inspect `git diff <WAVE_BASE_SHA> HEAD` (if any commits occurred), PLUS working-tree `git diff` (and `git diff --cached` if staged), PLUS all untracked files listed by `git ls-files --others --exclude-standard` (paths and full contents).
   - Non-Git folder: inspect every wave-scoped modified/created file path and contents.
   Confirm no out-of-scope edits, unresolved merge artifacts, or `tasks.md` / `checklists/*.md` mutations occurred.
2. Before running build, typecheck, linter, or test commands, set environment variables to suppress bytecode and redirect tool caches to OS temporary directories:
   - Set `PYTHONDONTWRITEBYTECODE=1` and `PYTHONPYCACHEPREFIX` to a temp path (e.g. `$env:TEMP\speckit-pycache` on Windows or `${TMPDIR:-/tmp}/speckit-pycache` on POSIX).
   - Redirect test/linter caches: `PYTEST_ADDOPTS="-o cache_dir=<temp_dir>/pytest"`, `RUFF_CACHE_DIR="<temp_dir>/ruff"`, `MYPY_CACHE_DIR="<temp_dir>/mypy"` (or `--no-cache` / `-p no:cacheprovider`).
   Then run the relevant build, typecheck, linter, and test suite commands yourself.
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

Reviewer test-env one-liners:
- **PowerShell**:
  ```powershell
  $tmpCache = Join-Path ([System.IO.Path]::GetTempPath()) "speckit-cache-$PID"
  $env:PYTHONDONTWRITEBYTECODE = "1"; $env:PYTHONPYCACHEPREFIX = "$tmpCache\pycache"; $env:PYTEST_ADDOPTS = "-o cache_dir=$tmpCache\pytest"; $env:RUFF_CACHE_DIR = "$tmpCache\ruff"; $env:MYPY_CACHE_DIR = "$tmpCache\mypy"
  ```
- **Bash**:
  ```bash
  TMP_CACHE="${TMPDIR:-/tmp}/speckit-cache-$$"
  export PYTHONDONTWRITEBYTECODE=1 PYTHONPYCACHEPREFIX="$TMP_CACHE/pycache" PYTEST_ADDOPTS="-o cache_dir=$TMP_CACHE/pytest" RUFF_CACHE_DIR="$TMP_CACHE/ruff" MYPY_CACHE_DIR="$TMP_CACHE/mypy"
  ```

#### Cross-OS SHA-256 Non-Mutation Snapshot Commands

**PowerShell 5.1+ (`Get-WaveReviewSnapshot`)** — hashes raw `git diff` stdout bytes via `ProcessStartInfo` (avoiding `Out-String` CRLF/null coercion), supports `-ExcludeTasks` for `verified_fingerprint`, hashes all non-excluded files in `GIT|NONE`, and uses `-LiteralPath` + `-c core.quotepath=false` + `-z` for spaces/UTF-8 paths:
```powershell
function Get-WaveReviewSnapshot {
    param(
        [string]$BaseSha,
        [string]$TasksPath,
        [string[]]$WaveFiles = @(),
        [switch]$ExcludeTasks
    )
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $repoRoot = (git rev-parse --show-toplevel 2>$null)
        $isGit = ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($repoRoot))
    } finally { $ErrorActionPreference = $prevEap }
    if ($isGit) { $repoRoot = $repoRoot.Trim() } else { $repoRoot = (Get-Location).Path }

    $rootNorm = $repoRoot.Replace('\', '/').TrimEnd('/')
    $tasksRel = ''
    if (-not [string]::IsNullOrWhiteSpace($TasksPath)) {
        $tpNorm = $TasksPath.Replace('\', '/')
        if ([System.IO.Path]::IsPathRooted($TasksPath)) {
            if ($tpNorm.StartsWith($rootNorm + '/', [System.StringComparison]::OrdinalIgnoreCase)) {
                $tasksRel = $tpNorm.Substring($rootNorm.Length + 1)
            } else {
                $tasksRel = $tpNorm
            }
        } else {
            $tasksRel = $tpNorm
            while ($tasksRel.StartsWith('./', [System.StringComparison]::Ordinal)) { $tasksRel = $tasksRel.Substring(2) }
        }
    }
    $tasksCanExclude = ($ExcludeTasks -and -not [string]::IsNullOrWhiteSpace($tasksRel) -and -not $tasksRel.StartsWith('..', [System.StringComparison]::Ordinal) -and -not [System.IO.Path]::IsPathRooted($tasksRel))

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
        $psi.RedirectStandardError = $true
        $psi.UseShellExecute = $false
        $p = [System.Diagnostics.Process]::Start($psi)
        $ms = New-Object System.IO.MemoryStream
        try {
            $p.StandardOutput.BaseStream.CopyTo($ms)
            $stderr = $p.StandardError.ReadToEnd()
            $p.WaitForExit()
            if ($p.ExitCode -ne 0) { throw "git $($GitArgs -join ' ') failed with exit code $($p.ExitCode): $stderr" }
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
    function Add-SnapshotFile([System.Collections.Generic.HashSet[string]]$Set, [string]$RelPath) {
        if ([string]::IsNullOrWhiteSpace($RelPath)) { return }
        $norm = $RelPath.Replace('\', '/')
        while ($norm.StartsWith('./', [System.StringComparison]::Ordinal)) { $norm = $norm.Substring(2) }
        if ($tasksCanExclude -and ($norm -eq $tasksRel)) { return }
        [void]$Set.Add($norm)
    }

    $lines = New-Object System.Collections.Generic.List[string]
    if (-not $ExcludeTasks) {
        $lines.Add("TASKS|$TasksPath|" + (Get-PathHash $TasksPath))
    }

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

    $fileSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
    foreach ($f in $WaveFiles) { Add-SnapshotFile $fileSet $f }

    if ($isGit) {
        $diffFilterArgs = if ($tasksCanExclude) { @('--', '.', ":(exclude)$tasksRel") } else { @() }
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
                $lines.Add("DIFF_HEAD|" + (Get-BytesSha256 (Get-GitRawBytes (@('diff', '--no-color', $BaseSha, 'HEAD') + $diffFilterArgs))))
                foreach ($f in (Get-GitNulPaths @('diff', '--name-only', '-z', $BaseSha, 'HEAD'))) { Add-SnapshotFile $fileSet $f }
            } else {
                $lines.Add("DIFF_HEAD|NONE")
            }
            foreach ($f in (Get-GitNulPaths @('diff', '--name-only', '-z', 'HEAD'))) { Add-SnapshotFile $fileSet $f }
        } else {
            $lines.Add("HEAD|UNBORN")
            $lines.Add("DIFF_HEAD|NONE")
            foreach ($f in (Get-GitNulPaths @('diff', '--cached', '--name-only', '-z'))) { Add-SnapshotFile $fileSet $f }
        }
        $lines.Add("DIFF_WT|" + (Get-BytesSha256 (Get-GitRawBytes (@('diff', '--no-color') + $diffFilterArgs))))
        $lines.Add("DIFF_IDX|" + (Get-BytesSha256 (Get-GitRawBytes (@('diff', '--cached', '--no-color') + $diffFilterArgs))))
        foreach ($f in (Get-GitNulPaths @('ls-files', '--others', '--exclude-standard', '-z'))) { Add-SnapshotFile $fileSet $f }
    } else {
        $lines.Add("GIT|NONE")
        $rootItem = (Get-Item -LiteralPath $repoRoot).FullName.TrimEnd('\', '/')
        $rootPrefix = $rootItem + [System.IO.Path]::DirectorySeparatorChar
        $excludedDirNames = @('.git', '__pycache__', '.pytest_cache', '.mypy_cache', '.ruff_cache', 'node_modules', '.venv', 'venv')
        $dirList = New-Object System.Collections.Generic.List[string]
        $stack = New-Object System.Collections.Generic.Stack[string]
        $stack.Push($rootItem)
        while ($stack.Count -gt 0) {
            $currDir = $stack.Pop()
            foreach ($subDir in (Get-ChildItem -LiteralPath $currDir -Directory -Force -ErrorAction SilentlyContinue)) {
                $relDir = $subDir.FullName.Substring($rootPrefix.Length).Replace('\', '/')
                if ($excludedDirNames -contains $subDir.Name) { continue }
                if ($relDir -eq '.specify/.worktrees' -or $relDir.StartsWith('.specify/.worktrees/', [System.StringComparison]::Ordinal)) { continue }
                $stack.Push($subDir.FullName)
            }
            foreach ($item in (Get-ChildItem -LiteralPath $currDir -File -Force -ErrorAction SilentlyContinue)) {
                $rel = $item.FullName.Substring($rootPrefix.Length).Replace('\', '/')
                if ($rel -eq '.specify/.team-implement-state.json') { continue }
                if ($item.Name -ilike '*.pyc') { continue }
                if ($tasksCanExclude -and ($rel -eq $tasksRel)) { continue }
                $dirList.Add($rel)
                [void]$fileSet.Add($rel)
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

**Bash — Linux / macOS / Git Bash (`wave_review_snapshot`)** — auto-detects `sha256sum` vs macOS `shasum -a 256`, supports `--exclude-tasks`, hashes all non-excluded files in `GIT|NONE`, and uses macOS-safe `awk` + `LC_ALL=C sort`:
```bash
wave_review_snapshot() {
  local exclude_tasks=0
  local pos_args=()
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --exclude-tasks) exclude_tasks=1; shift ;;
      --) shift; while [ "$#" -gt 0 ]; do pos_args+=("$1"); shift; done ;;
      *) pos_args+=("$1"); shift ;;
    esac
  done
  local base_sha="${pos_args[0]:-}"
  local tasks_path="${pos_args[1]:-tasks.md}"
  local wave_files=()
  if [ "${#pos_args[@]}" -gt 2 ]; then
    wave_files=("${pos_args[@]:2}")
  fi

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

  local in_git=0 root="" resolved_tasks="$tasks_path" tasks_rel=""
  if [ "$(git rev-parse --is-inside-work-tree 2>/dev/null || true)" = "true" ]; then
    in_git=1
    root="$(git rev-parse --show-toplevel)"
  else
    root="$(pwd)"
  fi

  case "$tasks_path" in
    /*|[A-Za-z]:/*|[A-Za-z]:\\*) resolved_tasks="$tasks_path" ;;
    *) resolved_tasks="$root/$tasks_path" ;;
  esac

  local root_norm="${root%/}"
  local tp_norm
  tp_norm="$(printf '%s' "$tasks_path" | sed 's|\\|/|g')"
  case "$tp_norm" in
    "$root_norm"/*) tasks_rel="${tp_norm#"$root_norm"/}" ;;
    /*|[A-Za-z]:/*) tasks_rel="$tp_norm" ;;
    *) tasks_rel="$(printf '%s' "$tp_norm" | sed 's|^\./||')" ;;
  esac

  local tasks_can_exclude=0
  if [ "$exclude_tasks" -eq 1 ] && [ -n "$tasks_rel" ]; then
    case "$tasks_rel" in
      /*|[A-Za-z]:/*|..|../*) tasks_can_exclude=0 ;;
      *) tasks_can_exclude=1 ;;
    esac
  fi

  if [ "$exclude_tasks" -eq 0 ]; then
    printf 'TASKS|%s|%s\n' "$tasks_path" "$(sha256_file "$resolved_tasks")"
  fi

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
      local diff_args=()
      if [ "$tasks_can_exclude" -eq 1 ]; then
        diff_args=(-- . ":(exclude)${tasks_rel}")
      fi
      if git rev-parse --verify HEAD >/dev/null 2>&1; then
        printf 'HEAD|%s\n' "$(git rev-parse HEAD)"
        if [ -n "$base_sha" ]; then
          if ! git rev-parse --verify --quiet "${base_sha}^{commit}" >/dev/null 2>&1; then
            echo "Invalid base_sha commit: $base_sha" >&2
            exit 1
          fi
          printf 'DIFF_HEAD|%s\n' "$(git diff --no-color "$base_sha" HEAD ${diff_args[@]+"${diff_args[@]}"} | sha256_stdin)"
        else
          printf 'DIFF_HEAD|NONE\n'
        fi
      else
        printf 'HEAD|UNBORN\n'
        printf 'DIFF_HEAD|NONE\n'
      fi
      printf 'DIFF_WT|%s\n' "$(git diff --no-color ${diff_args[@]+"${diff_args[@]}"} | sha256_stdin)"
      printf 'DIFF_IDX|%s\n' "$(git diff --cached --no-color ${diff_args[@]+"${diff_args[@]}"} | sha256_stdin)"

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
        for extra in ${wave_files[@]+"${wave_files[@]}"}; do
          if [ -n "$extra" ]; then
            printf '%s\0' "$extra"
          fi
        done
      } | tr '\0' '\n' | sed 's|\\|/|g; s|^\./||' | awk -v ex="$tasks_can_exclude" -v tr="$tasks_rel" 'NF && !(ex == 1 && tr != "" && $0 == tr) && !seen[$0]++' | LC_ALL=C sort | while IFS= read -r f; do
        printf 'FILE|%s|%s\n' "$f" "$(sha256_file "$f")"
      done
    )
  else
    printf 'GIT|NONE\n'
    local tmp_found
    tmp_found="$(
      find . \
        \( -name '.git' -o -name '__pycache__' -o -name '.pytest_cache' -o -name '.mypy_cache' -o -name '.ruff_cache' -o -name 'node_modules' -o -name '.venv' -o -name 'venv' -o -path './.specify/.worktrees' \) -prune \
        -o -type f ! -iname '*.pyc' ! -path './.specify/.team-implement-state.json' -print \
        | sed 's|^\./||' | LC_ALL=C sort
    )"
    if [ -n "$tmp_found" ]; then
      printf '%s\n' "$tmp_found" | while IFS= read -r rel; do
        [ -n "$rel" ] || continue
        if [ "$tasks_can_exclude" -eq 1 ] && [ "$rel" = "$tasks_rel" ]; then
          continue
        fi
        printf 'DIR|%s\n' "$rel"
      done
    fi
    {
      if [ -n "$tmp_found" ]; then
        printf '%s\n' "$tmp_found"
      fi
      for extra in ${wave_files[@]+"${wave_files[@]}"}; do
        if [ -n "$extra" ]; then
          printf '%s\n' "$extra" | sed 's|\\|/|g; s|^\./||'
        fi
      done
    } | awk -v ex="$tasks_can_exclude" -v tr="$tasks_rel" 'NF && !(ex == 1 && tr != "" && $0 == tr) && !seen[$0]++' | LC_ALL=C sort | while IFS= read -r f; do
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

#### Wave Verified Trace Capture & Resume Validation (R1 — PS1 & Bash)

**PowerShell 5.1+ (`Get-WaveVerifiedTrace`, `Test-WaveVerifiedTrace`, `Resolve-WaveVerifiedResume`)**:
```powershell
function Get-WaveVerifiedTrace {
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

    $rootNorm = $repoRoot.Replace('\', '/').TrimEnd('/')
    $tasksRel = ''
    if (-not [string]::IsNullOrWhiteSpace($TasksPath)) {
        $tpNorm = $TasksPath.Replace('\', '/')
        if ([System.IO.Path]::IsPathRooted($TasksPath)) {
            if ($tpNorm.StartsWith($rootNorm + '/', [System.StringComparison]::OrdinalIgnoreCase)) {
                $tasksRel = $tpNorm.Substring($rootNorm.Length + 1)
            } else { $tasksRel = $tpNorm }
        } else {
            $tasksRel = $tpNorm
            while ($tasksRel.StartsWith('./', [System.StringComparison]::Ordinal)) { $tasksRel = $tasksRel.Substring(2) }
        }
    }
    $tasksCanExclude = (-not [string]::IsNullOrWhiteSpace($tasksRel) -and -not $tasksRel.StartsWith('..', [System.StringComparison]::Ordinal) -and -not [System.IO.Path]::IsPathRooted($tasksRel))

    function Get-LocalBytesSha256([byte[]]$Bytes) {
        if ($null -eq $Bytes) { $Bytes = [byte[]]@() }
        $sha = [System.Security.Cryptography.SHA256]::Create()
        try { return ([System.BitConverter]::ToString($sha.ComputeHash($Bytes, 0, $Bytes.Length)) -replace '-', '').ToLowerInvariant() }
        finally { $sha.Dispose() }
    }
    function Get-LocalGitBytes([string[]]$GitArgs) {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'git'
        $psi.Arguments = ($GitArgs | ForEach-Object { if ($_ -match '\s|"') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join ' '
        $psi.WorkingDirectory = $repoRoot
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.UseShellExecute = $false
        $p = [System.Diagnostics.Process]::Start($psi)
        $ms = New-Object System.IO.MemoryStream
        try {
            $p.StandardOutput.BaseStream.CopyTo($ms)
            $stderr = $p.StandardError.ReadToEnd()
            $p.WaitForExit()
            if ($p.ExitCode -ne 0) { throw "git $($GitArgs -join ' ') failed with exit code $($p.ExitCode): $stderr" }
            return ,$ms.ToArray()
        } finally { $ms.Dispose(); $p.Dispose() }
    }
    function Get-LocalGitNulPaths([string[]]$GitArgs) {
        $raw = Get-LocalGitBytes (@('-c', 'core.quotepath=false') + $GitArgs)
        if ($raw.Length -eq 0) { return @() }
        return ([System.Text.Encoding]::UTF8.GetString($raw) -split "`0") | Where-Object { $_ -ne '' }
    }
    function Get-LocalPathHash([string]$RelPath) {
        $full = if ([System.IO.Path]::IsPathRooted($RelPath)) { $RelPath } else { Join-Path $repoRoot $RelPath }
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            return (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
        }
        return 'MISSING'
    }

    $normWaveList = New-Object System.Collections.Generic.List[string]
    $normWaveSeen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
    foreach ($wf in $WaveFiles) {
        if ([string]::IsNullOrWhiteSpace($wf)) { continue }
        $n = $wf.Replace('\', '/')
        while ($n.StartsWith('./', [System.StringComparison]::Ordinal)) { $n = $n.Substring(2) }
        if ($tasksCanExclude -and $n -eq $tasksRel) { continue }
        if ($normWaveSeen.Add($n)) { $normWaveList.Add($n) }
    }
    [string[]]$normWaveArr = $normWaveList.ToArray()
    [Array]::Sort($normWaveArr, [System.StringComparer]::Ordinal)

    $snapExcl = Get-WaveReviewSnapshot -BaseSha $BaseSha -TasksPath $TasksPath -WaveFiles $normWaveArr -ExcludeTasks
    $fingerprint = Get-LocalBytesSha256 ([System.Text.Encoding]::UTF8.GetBytes($snapExcl))

    $fileSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
    foreach ($wf in $normWaveArr) { [void]$fileSet.Add($wf) }

    if ($isGit) {
        $prevEap2 = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            $headOut = (git -C $repoRoot rev-parse --verify --quiet HEAD 2>$null)
            $headOk = ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($headOut))
        } finally { $ErrorActionPreference = $prevEap2 }
        $headSha = if ($headOk) { $headOut.Trim() } else { 'UNBORN' }

        $diffFilterArgs = if ($tasksCanExclude) { @('--', '.', ":(exclude)$tasksRel") } else { @() }
        $diffWtSha = Get-LocalBytesSha256 (Get-LocalGitBytes (@('diff', '--no-color') + $diffFilterArgs))
        $diffIdxSha = Get-LocalBytesSha256 (Get-LocalGitBytes (@('diff', '--cached', '--no-color') + $diffFilterArgs))

        foreach ($f in (Get-LocalGitNulPaths @('diff', '--name-only', '-z'))) {
            $nf = $f.Replace('\', '/')
            if (-not ($tasksCanExclude -and $nf -eq $tasksRel)) { [void]$fileSet.Add($nf) }
        }
        foreach ($f in (Get-LocalGitNulPaths @('diff', '--cached', '--name-only', '-z'))) {
            $nf = $f.Replace('\', '/')
            if (-not ($tasksCanExclude -and $nf -eq $tasksRel)) { [void]$fileSet.Add($nf) }
        }
        foreach ($f in (Get-LocalGitNulPaths @('ls-files', '--others', '--exclude-standard', '-z'))) {
            $nf = $f.Replace('\', '/')
            if (-not ($tasksCanExclude -and $nf -eq $tasksRel)) { [void]$fileSet.Add($nf) }
        }
    } else {
        $headSha = $null
        $diffWtSha = $null
        $diffIdxSha = $null
        $snapLines = $snapExcl -split "`n"
        foreach ($sl in $snapLines) {
            if ($sl.StartsWith('FILE|', [System.StringComparison]::Ordinal)) {
                $parts = $sl.Split('|')
                if ($parts.Length -ge 2) { [void]$fileSet.Add($parts[1]) }
            }
        }
    }

    $filesMap = [ordered]@{}
    [string[]]$sortedUncommitted = @($fileSet)
    [Array]::Sort($sortedUncommitted, [System.StringComparer]::Ordinal)
    foreach ($uf in $sortedUncommitted) {
        $filesMap[$uf] = (Get-LocalPathHash $uf)
    }

    return [PSCustomObject][ordered]@{
        wave_files = @($normWaveArr)
        verified_head_sha = $headSha
        verified_fingerprint = $fingerprint
        verified_uncommitted = [PSCustomObject][ordered]@{
            diff_wt_sha = $diffWtSha
            diff_idx_sha = $diffIdxSha
            files = [PSCustomObject]$filesMap
        }
    }
}

function Test-WaveVerifiedTrace {
    param(
        [Parameter(Mandatory = $true)]$Wave,
        [Parameter(Mandatory = $true)][string]$TasksPath,
        [string]$IsolationMode = 'branch'
    )
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $repoRoot = (git rev-parse --show-toplevel 2>$null)
        $isGit = ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($repoRoot))
    } finally { $ErrorActionPreference = $prevEap }
    if ($isGit) { $repoRoot = $repoRoot.Trim() } else { $repoRoot = (Get-Location).Path }

    function Get-DowngradeTarget {
        if ($isGit -and $IsolationMode -eq 'branch') {
            $intSha = $Wave.integrated_sha
            if ([string]::IsNullOrWhiteSpace($intSha)) { return 'dispatched' }
            $pEap = $ErrorActionPreference
            $ErrorActionPreference = 'Continue'
            try {
                git -C $repoRoot merge-base --is-ancestor $intSha HEAD 2>$null | Out-Null
                $isAnc = ($LASTEXITCODE -eq 0)
            } finally { $ErrorActionPreference = $pEap }
            if (-not $isAnc) { return 'dispatched' }
        }
        return 'integrated'
    }

    if ($null -eq $Wave -or [string]::IsNullOrWhiteSpace($Wave.verified_fingerprint)) {
        return [PSCustomObject]@{ valid = $false; reason = 'MISSING_VERIFIED_TRACE'; downgrade_status = (Get-DowngradeTarget) }
    }

    $waveFiles = @()
    if ($null -ne $Wave.wave_files) { $waveFiles = @($Wave.wave_files) }

    try {
        $currentTrace = Get-WaveVerifiedTrace -BaseSha $Wave.base_sha -TasksPath $TasksPath -WaveFiles $waveFiles
    } catch {
        return [PSCustomObject]@{ valid = $false; reason = "SNAPSHOT_ERROR:$($_.Exception.Message)"; downgrade_status = (Get-DowngradeTarget) }
    }

    if ($isGit) {
        if ([string]::IsNullOrWhiteSpace($Wave.verified_head_sha) -or ($currentTrace.verified_head_sha -ne $Wave.verified_head_sha)) {
            return [PSCustomObject]@{ valid = $false; reason = "HEAD_MISMATCH:expected=$($Wave.verified_head_sha),actual=$($currentTrace.verified_head_sha)"; downgrade_status = (Get-DowngradeTarget) }
        }
    } else {
        if (-not [string]::IsNullOrWhiteSpace($Wave.verified_head_sha)) {
            return [PSCustomObject]@{ valid = $false; reason = "HEAD_MISMATCH:expected=$($Wave.verified_head_sha),actual=NONE"; downgrade_status = (Get-DowngradeTarget) }
        }
    }

    if ($null -eq $Wave.verified_uncommitted) {
        return [PSCustomObject]@{ valid = $false; reason = 'MISSING_VERIFIED_UNCOMMITTED'; downgrade_status = (Get-DowngradeTarget) }
    }

    if ($isGit) {
        if ($Wave.verified_uncommitted.diff_wt_sha -ne $currentTrace.verified_uncommitted.diff_wt_sha) {
            return [PSCustomObject]@{ valid = $false; reason = 'DIFF_WT_MISMATCH'; downgrade_status = (Get-DowngradeTarget) }
        }
        if ($Wave.verified_uncommitted.diff_idx_sha -ne $currentTrace.verified_uncommitted.diff_idx_sha) {
            return [PSCustomObject]@{ valid = $false; reason = 'DIFF_IDX_MISMATCH'; downgrade_status = (Get-DowngradeTarget) }
        }
    }

    if ($null -ne $Wave.verified_uncommitted.files) {
        foreach ($prop in $Wave.verified_uncommitted.files.PSObject.Properties) {
            $relPath = $prop.Name
            $expectedHash = $prop.Value
            $full = if ([System.IO.Path]::IsPathRooted($relPath)) { $relPath } else { Join-Path $repoRoot $relPath }
            $actualHash = if (Test-Path -LiteralPath $full -PathType Leaf) { (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant() } else { 'MISSING' }
            if ($actualHash -ne $expectedHash) {
                return [PSCustomObject]@{ valid = $false; reason = "UNCOMMITTED_FILE_MISMATCH:$relPath"; downgrade_status = (Get-DowngradeTarget) }
            }
        }
    }

    if ($currentTrace.verified_fingerprint -ne $Wave.verified_fingerprint) {
        return [PSCustomObject]@{ valid = $false; reason = 'FINGERPRINT_MISMATCH'; downgrade_status = (Get-DowngradeTarget) }
    }

    return [PSCustomObject]@{ valid = $true; reason = 'OK'; downgrade_status = $null }
}

function Resolve-WaveVerifiedResume {
    param(
        [Parameter(Mandatory = $true)][string]$StatePath,
        [Parameter(Mandatory = $true)][string]$WaveId,
        [Parameter(Mandatory = $true)][string]$TasksPath
    )
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $state = [System.IO.File]::ReadAllText($StatePath, $utf8NoBom) | ConvertFrom-Json
    $wave = @($state.waves | Where-Object { $_.wave_id -eq $WaveId }) | Select-Object -First 1
    if ($null -eq $wave) { throw "Wave '$WaveId' not found in $StatePath" }

    $isoMode = if ($state.isolation_mode) { $state.isolation_mode } else { 'branch' }
    $check = Test-WaveVerifiedTrace -Wave $wave -TasksPath $TasksPath -IsolationMode $isoMode
    if ($check.valid) {
        return [PSCustomObject]@{ valid = $true; reason = 'OK'; action = 'mark_completed'; status = $wave.status }
    }

    $wave.verified_head_sha = $null
    $wave.verified_fingerprint = $null
    $wave.verified_uncommitted = $null
    $wave.status = $check.downgrade_status
    if ($check.downgrade_status -eq 'dispatched') {
        $wave.integrated_sha = $null
    }
    $nowUtc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    $wave.updated_at = $nowUtc
    $state.updated_at = $nowUtc
    $json = ($state | ConvertTo-Json -Depth 12) -replace "`r`n", "`n"
    [System.IO.File]::WriteAllText($StatePath, $json + "`n", $utf8NoBom)
    return [PSCustomObject]@{ valid = $false; reason = $check.reason; action = 'downgraded'; status = $wave.status }
}
```

**Bash — Linux / macOS / Git Bash (`capture_verified_trace`, `resolve_verified_resume`)**:
```bash
_speckit_json_runtime() {
  if command -v python3 >/dev/null 2>&1 && python3 -c "import sys" >/dev/null 2>&1; then
    printf 'python3'
  elif command -v python >/dev/null 2>&1 && python -c "import sys" >/dev/null 2>&1; then
    printf 'python'
  elif command -v node >/dev/null 2>&1; then
    printf 'node'
  else
    echo "Error: python3, python, or node is required for JSON trace helpers." >&2
    return 1
  fi
}

capture_verified_trace() {
  local base_sha="${1:-}"
  local tasks_path="${2:-tasks.md}"
  shift 2 || true
  local wave_files=("$@")

  local in_git=0 root=""
  if [ "$(git rev-parse --is-inside-work-tree 2>/dev/null || true)" = "true" ]; then
    in_git=1
    root="$(git rev-parse --show-toplevel)"
  else
    root="$(pwd)"
  fi

  local root_norm="${root%/}"
  local tp_norm tasks_rel="" tasks_can_exclude=0
  tp_norm="$(printf '%s' "$tasks_path" | sed 's|\\|/|g')"
  case "$tp_norm" in
    "$root_norm"/*) tasks_rel="${tp_norm#"$root_norm"/}" ;;
    /*|[A-Za-z]:/*) tasks_rel="$tp_norm" ;;
    *) tasks_rel="$(printf '%s' "$tp_norm" | sed 's|^\./||')" ;;
  esac
  if [ -n "$tasks_rel" ]; then
    case "$tasks_rel" in
      /*|[A-Za-z]:/*|..|../*) tasks_can_exclude=0 ;;
      *) tasks_can_exclude=1 ;;
    esac
  fi

  local snap_excl fingerprint head_sha="" diff_wt_sha="" diff_idx_sha=""
  snap_excl="$(wave_review_snapshot --exclude-tasks "$base_sha" "$tasks_path" ${wave_files[@]+"${wave_files[@]}"})"
  if command -v sha256sum >/dev/null 2>&1; then
    fingerprint="$(printf '%s' "$snap_excl" | sha256sum | sed 's/^\\//; s/ .*//')"
  else
    fingerprint="$(printf '%s' "$snap_excl" | shasum -a 256 | awk '{print $1}')"
  fi

  if [ "$in_git" -eq 1 ]; then
    if git -C "$root" rev-parse --verify --quiet HEAD >/dev/null 2>&1; then
      head_sha="$(git -C "$root" rev-parse HEAD)"
    else
      head_sha="UNBORN"
    fi
    local diff_args=()
    if [ "$tasks_can_exclude" -eq 1 ]; then
      diff_args=(-- . ":(exclude)${tasks_rel}")
    fi
    if command -v sha256sum >/dev/null 2>&1; then
      diff_wt_sha="$(git -C "$root" diff --no-color ${diff_args[@]+"${diff_args[@]}"} | sha256sum | sed 's/^\\//; s/ .*//')"
      diff_idx_sha="$(git -C "$root" diff --cached --no-color ${diff_args[@]+"${diff_args[@]}"} | sha256sum | sed 's/^\\//; s/ .*//')"
    else
      diff_wt_sha="$(git -C "$root" diff --no-color ${diff_args[@]+"${diff_args[@]}"} | shasum -a 256 | awk '{print $1}')"
      diff_idx_sha="$(git -C "$root" diff --cached --no-color ${diff_args[@]+"${diff_args[@]}"} | shasum -a 256 | awk '{print $1}')"
    fi
  fi

  local files_blob=""
  if [ "$in_git" -eq 1 ]; then
    files_blob="$(
      cd "$root"
      {
        git -c core.quotepath=false diff --name-only -z
        git -c core.quotepath=false diff --cached --name-only -z
        git -c core.quotepath=false ls-files --others --exclude-standard -z
        for wf in ${wave_files[@]+"${wave_files[@]}"}; do
          [ -n "$wf" ] && printf '%s\0' "$wf"
        done
      } | tr '\0' '\n' | sed 's|\\|/|g; s|^\./||' | awk -v ex="$tasks_can_exclude" -v tr="$tasks_rel" 'NF && !(ex == 1 && tr != "" && $0 == tr) && !seen[$0]++' | LC_ALL=C sort
    )"
  else
    files_blob="$(
      {
        printf '%s\n' "$snap_excl" | sed -n 's/^FILE|\([^|]*\)|.*/\1/p'
        for wf in ${wave_files[@]+"${wave_files[@]}"}; do
          [ -n "$wf" ] && printf '%s\n' "$wf" | sed 's|\\|/|g; s|^\./||'
        done
      } | awk -v ex="$tasks_can_exclude" -v tr="$tasks_rel" 'NF && !(ex == 1 && tr != "" && $0 == tr) && !seen[$0]++' | LC_ALL=C sort
    )"
  fi

  local rt
  rt="$(_speckit_json_runtime)"
  if [ "$rt" = "node" ]; then
    local root_js="$root"
    command -v cygpath >/dev/null 2>&1 && root_js="$(cygpath -w "$root")"
    node - "$root_js" "$in_git" "$head_sha" "$fingerprint" "$diff_wt_sha" "$diff_idx_sha" "$tasks_can_exclude" "$tasks_rel" "$files_blob" ${wave_files[@]+"${wave_files[@]}"} <<'JS'
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
const [root, inGitStr, headSha, fp, dWt, dIdx, exStr, tasksRel, filesBlob, ...rawWaveFiles] = process.argv.slice(2);
const inGit = inGitStr === "1";
const ex = exStr === "1";
const norm = (p) => p.replace(/\\/g, "/").replace(/^(\.\/)+/, "");
const waveSet = new Set();
for (const wf of rawWaveFiles) {
  if (!wf) continue;
  const n = norm(wf);
  if (ex && n === tasksRel) continue;
  waveSet.add(n);
}
const waveFiles = Array.from(waveSet).sort();
const fileHashes = {};
for (const line of filesBlob.split(/\r?\n/)) {
  if (!line) continue;
  const full = path.isAbsolute(line) ? line : path.join(root, line);
  if (fs.existsSync(full) && fs.statSync(full).isFile()) {
    fileHashes[line] = crypto.createHash("sha256").update(fs.readFileSync(full)).digest("hex");
  } else {
    fileHashes[line] = "MISSING";
  }
}
console.log(JSON.stringify({
  wave_files: waveFiles,
  verified_head_sha: inGit ? headSha : null,
  verified_fingerprint: fp,
  verified_uncommitted: {
    diff_wt_sha: inGit ? dWt : null,
    diff_idx_sha: inGit ? dIdx : null,
    files: fileHashes
  }
}, null, 2));
JS
  else
    local root_py="$root"
    if command -v cygpath >/dev/null 2>&1 && "$rt" -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' 2>/dev/null; then
      root_py="$(cygpath -w "$root")"
    fi
    "$rt" - "$root_py" "$in_git" "$head_sha" "$fingerprint" "$diff_wt_sha" "$diff_idx_sha" "$tasks_can_exclude" "$tasks_rel" "$files_blob" ${wave_files[@]+"${wave_files[@]}"} <<'PY'
import hashlib, json, os, sys
root, in_git_s, head_sha, fp, d_wt, d_idx, ex_s, tasks_rel, files_blob, *raw_wf = sys.argv[1:]
in_git = (in_git_s == "1")
ex = (ex_s == "1")
def norm(p):
    p = p.replace("\\", "/")
    while p.startswith("./"):
        p = p[2:]
    return p
wave_files = sorted({norm(w) for w in raw_wf if w and not (ex and norm(w) == tasks_rel)})
file_hashes = {}
for line in files_blob.splitlines():
    if not line:
        continue
    full = line if os.path.isabs(line) else os.path.join(root, line)
    if os.path.isfile(full):
        with open(full, "rb") as fh:
            file_hashes[line] = hashlib.sha256(fh.read()).hexdigest()
    else:
        file_hashes[line] = "MISSING"
print(json.dumps({
    "wave_files": wave_files,
    "verified_head_sha": head_sha if in_git else None,
    "verified_fingerprint": fp,
    "verified_uncommitted": {
        "diff_wt_sha": d_wt if in_git else None,
        "diff_idx_sha": d_idx if in_git else None,
        "files": file_hashes,
    },
}, indent=2))
PY
  fi
}

verify_verified_trace() {
  local state_path="$1"
  local wave_id="$2"
  local tasks_path="$3"

  local rt state_arg="$state_path"
  rt="$(_speckit_json_runtime)"
  if [ "$rt" = "node" ]; then
    command -v cygpath >/dev/null 2>&1 && state_arg="$(cygpath -w "$state_path")"
  elif command -v cygpath >/dev/null 2>&1 && "$rt" -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' 2>/dev/null; then
    state_arg="$(cygpath -w "$state_path")"
  fi

  local meta
  if [ "$rt" = "node" ]; then
    meta="$(node - "$state_arg" "$wave_id" <<'JS'
const fs = require("fs");
const st = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
const w = (st.waves || []).find((x) => x.wave_id === process.argv[3]);
if (!w) { process.exit(2); }
const lines = [
  st.isolation_mode || "branch",
  w.base_sha || "",
  w.integrated_sha || "",
  w.verified_head_sha || "",
  w.verified_fingerprint || ""
];
for (const wf of (w.wave_files || [])) {
  if (wf) lines.push(wf);
}
console.log(lines.join("\n"));
JS
)"
  else
    meta="$("$rt" - "$state_arg" "$wave_id" <<'PY'
import json, sys
with open(sys.argv[1], "r", encoding="utf-8") as fh:
    st = json.load(fh)
w = next((x for x in st.get("waves", []) if x.get("wave_id") == sys.argv[2]), None)
if w is None:
    sys.exit(2)
lines = [
    st.get("isolation_mode") or "branch",
    w.get("base_sha") or "",
    w.get("integrated_sha") or "",
    w.get("verified_head_sha") or "",
    w.get("verified_fingerprint") or "",
] + [wf for wf in (w.get("wave_files") or []) if wf]
print("\n".join(lines))
PY
)"
  fi
  meta="$(printf '%s\n' "$meta" | tr -d '\r')"

  local iso_mode="" base_sha="" integrated_sha="" exp_head="" exp_fp=""
  local wave_files=()
  local _idx=0 _line=""
  while IFS= read -r _line; do
    _idx=$((_idx + 1))
    case "$_idx" in
      1) iso_mode="$_line" ;;
      2) base_sha="$_line" ;;
      3) integrated_sha="$_line" ;;
      4) exp_head="$_line" ;;
      5) exp_fp="$_line" ;;
      *) [ -n "$_line" ] && wave_files+=("$_line") ;;
    esac
  done <<< "$meta"

  local in_git=0 root=""
  if [ "$(git rev-parse --is-inside-work-tree 2>/dev/null || true)" = "true" ]; then
    in_git=1
    root="$(git rev-parse --show-toplevel)"
  else
    root="$(pwd)"
  fi

  local downgrade="integrated"
  if [ "$in_git" -eq 1 ] && [ "$iso_mode" = "branch" ]; then
    if [ -z "$integrated_sha" ] || ! git -C "$root" merge-base --is-ancestor "$integrated_sha" HEAD >/dev/null 2>&1; then
      downgrade="dispatched"
    fi
  fi

  local valid=1 reason="OK"
  if [ -z "$exp_fp" ]; then
    valid=0; reason="MISSING_VERIFIED_TRACE"
  else
    local cur_trace=""
    if ! cur_trace="$(capture_verified_trace "$base_sha" "$tasks_path" ${wave_files[@]+"${wave_files[@]}"} 2>/dev/null)"; then
      valid=0; reason="SNAPSHOT_ERROR"
    fi
    if [ "$valid" -eq 1 ]; then
      local root_chk="$root"
      if [ "$rt" = "node" ]; then
        command -v cygpath >/dev/null 2>&1 && root_chk="$(cygpath -w "$root")"
        local cmp_res
        cmp_res="$(node - "$state_arg" "$wave_id" "$root_chk" "$in_git" "$cur_trace" <<'JS'
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
const [sp, wid, root, inGitStr, curJson] = process.argv.slice(2);
const st = JSON.parse(fs.readFileSync(sp, "utf8"));
const w = st.waves.find((x) => x.wave_id === wid);
const cur = JSON.parse(curJson);
const inGit = inGitStr === "1";
if (inGit && (!w.verified_head_sha || cur.verified_head_sha !== w.verified_head_sha)) {
  console.log("0\tHEAD_MISMATCH"); process.exit(0);
}
if (!inGit && w.verified_head_sha) {
  console.log("0\tHEAD_MISMATCH"); process.exit(0);
}
const vu = w.verified_uncommitted;
if (!vu) { console.log("0\tMISSING_VERIFIED_UNCOMMITTED"); process.exit(0); }
if (inGit) {
  if (vu.diff_wt_sha !== cur.verified_uncommitted.diff_wt_sha) { console.log("0\tDIFF_WT_MISMATCH"); process.exit(0); }
  if (vu.diff_idx_sha !== cur.verified_uncommitted.diff_idx_sha) { console.log("0\tDIFF_IDX_MISMATCH"); process.exit(0); }
}
for (const [rel, expH] of Object.entries(vu.files || {})) {
  const full = path.isAbsolute(rel) ? rel : path.join(root, rel);
  const actH = (fs.existsSync(full) && fs.statSync(full).isFile())
    ? crypto.createHash("sha256").update(fs.readFileSync(full)).digest("hex")
    : "MISSING";
  if (actH !== expH) { console.log("0\tUNCOMMITTED_FILE_MISMATCH:" + rel); process.exit(0); }
}
if (cur.verified_fingerprint !== w.verified_fingerprint) {
  console.log("0\tFINGERPRINT_MISMATCH"); process.exit(0);
}
console.log("1\tOK");
JS
)"
        cmp_res="$(printf '%s\n' "$cmp_res" | tr -d '\r')"
        if [ -n "$cmp_res" ]; then
          valid="${cmp_res%%$'\t'*}"
          reason="${cmp_res#*$'\t'}"
        else
          valid=0
          reason="SNAPSHOT_COMPARE_ERROR"
        fi
      else
        if command -v cygpath >/dev/null 2>&1 && "$rt" -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' 2>/dev/null; then
          root_chk="$(cygpath -w "$root")"
        fi
        local cmp_res
        cmp_res="$("$rt" - "$state_arg" "$wave_id" "$root_chk" "$in_git" "$cur_trace" <<'PY'
import hashlib, json, os, sys
sp, wid, root, in_git_s, cur_json = sys.argv[1:]
with open(sp, "r", encoding="utf-8") as fh:
    st = json.load(fh)
w = next(x for x in st["waves"] if x["wave_id"] == wid)
cur = json.loads(cur_json)
in_git = (in_git_s == "1")
if in_git and (not w.get("verified_head_sha") or cur.get("verified_head_sha") != w.get("verified_head_sha")):
    print("0\tHEAD_MISMATCH"); sys.exit(0)
if not in_git and w.get("verified_head_sha"):
    print("0\tHEAD_MISMATCH"); sys.exit(0)
vu = w.get("verified_uncommitted")
if vu is None:
    print("0\tMISSING_VERIFIED_UNCOMMITTED"); sys.exit(0)
if in_git:
    if vu.get("diff_wt_sha") != cur["verified_uncommitted"]["diff_wt_sha"]:
        print("0\tDIFF_WT_MISMATCH"); sys.exit(0)
    if vu.get("diff_idx_sha") != cur["verified_uncommitted"]["diff_idx_sha"]:
        print("0\tDIFF_IDX_MISMATCH"); sys.exit(0)
for rel, exp_h in (vu.get("files") or {}).items():
    full = rel if os.path.isabs(rel) else os.path.join(root, rel)
    if os.path.isfile(full):
        with open(full, "rb") as fh:
            act_h = hashlib.sha256(fh.read()).hexdigest()
    else:
        act_h = "MISSING"
    if act_h != exp_h:
        print(f"0\tUNCOMMITTED_FILE_MISMATCH:{rel}"); sys.exit(0)
if cur.get("verified_fingerprint") != w.get("verified_fingerprint"):
    print("0\tFINGERPRINT_MISMATCH"); sys.exit(0)
print("1\tOK")
PY
)"
        cmp_res="$(printf '%s\n' "$cmp_res" | tr -d '\r')"
        if [ -n "$cmp_res" ]; then
          valid="${cmp_res%%$'\t'*}"
          reason="${cmp_res#*$'\t'}"
        else
          valid=0
          reason="SNAPSHOT_COMPARE_ERROR"
        fi
      fi
    fi
  fi

  if [ "$valid" -eq 1 ]; then
    printf '{"valid":true,"reason":"OK","downgrade_status":null}\n'
    return 0
  fi
  printf '{"valid":false,"reason":"%s","downgrade_status":"%s"}\n' "$reason" "$downgrade"
  return 1
}

resolve_verified_resume() {
  local state_path="$1"
  local wave_id="$2"
  local tasks_path="$3"

  local chk_json=""
  if chk_json="$(verify_verified_trace "$state_path" "$wave_id" "$tasks_path")"; then
    printf '%s\n' "$chk_json"
    return 0
  fi

  local rt state_arg="$state_path"
  rt="$(_speckit_json_runtime)"
  if [ "$rt" = "node" ]; then
    command -v cygpath >/dev/null 2>&1 && state_arg="$(cygpath -w "$state_path")"
  elif command -v cygpath >/dev/null 2>&1 && "$rt" -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' 2>/dev/null; then
    state_arg="$(cygpath -w "$state_path")"
  fi

  local now_utc
  now_utc="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  if [ "$rt" = "node" ]; then
    node - "$state_arg" "$wave_id" "$chk_json" "$now_utc" <<'JS'
const fs = require("fs");
const [sp, wid, chkStr, nowUtc] = process.argv.slice(2);
const chk = JSON.parse(chkStr);
const st = JSON.parse(fs.readFileSync(sp, "utf8"));
const w = st.waves.find((x) => x.wave_id === wid);
w.verified_head_sha = null;
w.verified_fingerprint = null;
w.verified_uncommitted = null;
w.status = chk.downgrade_status;
if (chk.downgrade_status === "dispatched") w.integrated_sha = null;
w.updated_at = nowUtc;
st.updated_at = nowUtc;
fs.writeFileSync(sp, JSON.stringify(st, null, 2) + "\n", "utf8");
console.log(JSON.stringify({ valid: false, reason: chk.reason, action: "downgraded", status: w.status }));
JS
  else
    "$rt" - "$state_arg" "$wave_id" "$chk_json" "$now_utc" <<'PY'
import json, sys
sp, wid, chk_str, now_utc = sys.argv[1:]
chk = json.loads(chk_str)
with open(sp, "r", encoding="utf-8") as fh:
    st = json.load(fh)
w = next(x for x in st["waves"] if x["wave_id"] == wid)
w["verified_head_sha"] = None
w["verified_fingerprint"] = None
w["verified_uncommitted"] = None
w["status"] = chk["downgrade_status"]
if chk["downgrade_status"] == "dispatched":
    w["integrated_sha"] = None
w["updated_at"] = now_utc
st["updated_at"] = now_utc
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
    fh.write("\n")
print(json.dumps({"valid": False, "reason": chk["reason"], "action": "downgraded", "status": w["status"]}))
PY
  fi
  return 1
}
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
  0. **Anchor & State Write**: Before creating worker branches/worktrees, capture `WAVE_BASE_SHA=$(git rev-parse HEAD)` and persist the wave (`base_sha: WAVE_BASE_SHA`, `integrated_sha: null`, `status: "dispatched"`, `wave_files: [...]`, `worker_commits: {}`, `integrated_workers: []`, `verified_head_sha: null`, `verified_fingerprint: null`, `verified_uncommitted: null`) in `.specify/.team-implement-state.json`.
  1. Each isolated worker commits its completed task slice to its worker branch before returning.
  2. **Integrate FIRST (Per-Worker Checkpoints & Idempotency Guard)**: The Orchestrator integrates each worker's isolated branch one-by-one into the target working tree FIRST using `Invoke-WaveWorkerIntegration` / `integrate_wave_workers` (§ 4.4) — checking **both** `git merge-base --is-ancestor <branch> HEAD` and `git cherry -v HEAD <branch> [<base_sha>]` (skipping `- <sha>` already-applied commits and skipping `cherry-pick` completely when zero `+ <sha>` commits exist), resolving any shared barrel/router imports cleanly, **immediately persisting `integrated_workers` and `worker_commits` to `.specify/.team-implement-state.json` after EACH worker**, and finally capturing `INTEGRATED_SHA=$(git rev-parse HEAD)` with `status: "integrated"`.
  3. **Review Integrated Diff with SHA-256 Guard**: **Only AFTER integration** does `speckit-reviewer` run against the unified workspace using `git diff <WAVE_BASE_SHA> HEAD` (plus working-tree `git diff` / `git ls-files --others --exclude-standard` if any uncommitted files remain). Capture pre/post SHA-256 snapshots around `speckit-reviewer`. Keep `WAVE_BASE_SHA` pinned across up to 3 fix rounds (updating `integrated_sha` after each fix re-integration). On `[PASS]` + clean SHA-256 verification, capture the verified trace via `Get-WaveVerifiedTrace` / `capture_verified_trace` (`-ExcludeTasks` / `--exclude-tasks`) and persist `wave_files`, `verified_head_sha`, `verified_fingerprint`, and `verified_uncommitted` alongside `status: "verified"`.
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
  "version": "1.3.1",
  "feature_dir": "specs/001-example-feature",
  "tasks_file": "specs/001-example-feature/tasks.md",
  "isolation_mode": "branch",
  "updated_at": "2026-11-29T04:00:00Z",
  "waves": [
    {
      "wave_id": "wave-1",
      "task_ids": ["T001", "T002"],
      "base_sha": "a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6a1b2",
      "integrated_sha": "f6e5d4c3b2a1f6e5d4c3b2a1f6e5d4c3b2a1f6e5",
      "status": "verified",
      "worker_branches": ["speckit/wave-1-w1"],
      "worker_commits": {
        "speckit/wave-1-w1": ["c0ffee1234567890c0ffee1234567890c0ffee12"]
      },
      "integrated_workers": ["speckit/wave-1-w1"],
      "wave_files": ["src/auth.ts"],
      "verified_head_sha": "f6e5d4c3b2a1f6e5d4c3b2a1f6e5d4c3b2a1f6e5",
      "verified_fingerprint": "9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08",
      "verified_uncommitted": {
        "diff_wt_sha": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
        "diff_idx_sha": "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
        "files": {}
      },
      "fix_round": 0,
      "updated_at": "2026-11-29T04:05:00Z"
    }
  ]
}
```
Allowed per-wave `status` values: `"dispatched" | "integrated" | "verified" | "completed"`. (`base_sha` and `integrated_sha` are `null` when unborn `HEAD` or non-Git; `integrated_sha` is also `null` before integration or in uncommitted `inherit` runs. `verified_head_sha`, `verified_fingerprint`, and `verified_uncommitted` are `null` until `status` transitions to `"verified"`, and are cleared to `null` if verification is downgraded on resume.)

### 4.3 Crash-Safe Resume & Edge-Case Matrix
When `.specify/.team-implement-state.json` exists on startup:
1. **Feature Identity Check**: Normalize `feature_dir` (`\` -> `/`, strip trailing `/`) against the active `FEATURE_DIR`. Never apply incomplete waves from Feature A to Feature B (warn/confirm before resetting if incomplete waves exist for another feature; if all prior waves are `"completed"`, reset cleanly for the new feature).
2. **Wave Resume Routing**:
   - **`"completed"`**: Skip wave (verify `wave.task_ids` are marked `[X]` in `tasks.md`).
   - **`"verified"`**: **NEVER blindly mark `[X]`**. Run `Resolve-WaveVerifiedResume` / `resolve_verified_resume` (which executes `Test-WaveVerifiedTrace` / `verify_verified_trace` to recompute `verified_fingerprint` via `-ExcludeTasks` / `--exclude-tasks`, verify `HEAD == verified_head_sha`, and verify `verified_uncommitted.diff_wt_sha`, `verified_uncommitted.diff_idx_sha`, and every file hash in `verified_uncommitted.files` — critical for `inherit` mode and untracked files):
     - **On 100% match**: skip workers and `speckit-reviewer`; mark only remaining `- [ ]` items in `wave.task_ids` as `- [X]`, clean up temporary worktrees/branches (cwd outside `.specify/.worktrees/`), and transition to `"completed"`.
     - **If missing or mismatched** (due to `HEAD` change, `git reset`, or edited/deleted verified file): log exact mismatch reason, clear `verified_head_sha`, `verified_fingerprint`, and `verified_uncommitted` (`null`), and downgrade automatically:
       - To **`"dispatched"`** (and clear `integrated_sha` to `null`) if `isolation_mode == "branch"` and `integrated_sha` is missing or not an ancestor of `HEAD` (`git merge-base --is-ancestor`).
       - Otherwise to **`"integrated"`** (so `speckit-reviewer` re-audits `<base_sha>..HEAD` + working tree/untracked files before `[X]` can be marked).
   - **`"integrated"`**: **DO NOT** re-dispatch workers or recreate worker branches/worktrees (even though `tasks.md` still has `- [ ]`). Restore `WAVE_BASE_SHA = wave.base_sha`; if non-null, verify `git cat-file -e "<base_sha>^{commit}"` succeeds; jump **directly** to `speckit-reviewer` on `git diff <base_sha> HEAD` (plus working-tree `git diff`, `git diff --cached`, and `git ls-files --others --exclude-standard` if `inherit` or dirty/unborn).
   - **`"dispatched"`**: Reconcile `tasks.md` (`- [ ]`), `wave.integrated_workers`, `wave.worker_commits`, working tree, and existing worker branches via `Invoke-WaveWorkerIntegration` / `integrate_wave_workers` (§ 4.4):
     - Abort any leftover interrupted `CHERRY_PICK_HEAD` or `MERGE_HEAD`.
     - For each `<branch>` in `wave.worker_branches`, check **both** `git merge-base --is-ancestor <branch> HEAD` and `git cherry -v HEAD <branch> [<base_sha>]`.
     - Skip any worker/commit already an ancestor of `HEAD` (`is-ancestor` exits `0`) or already patch-equivalent in `HEAD` (`- <sha>` lines from `git cherry -v`). Only cherry-pick unapplied `+ <sha>` commits; if zero `+ <sha>` commits exist, **skip `cherry-pick` completely** (preventing `empty cherry-pick` errors).
     - Persist `integrated_workers` and `worker_commits` immediately after EACH worker finishes, then re-run only unfinished tasks whose worker branches have neither integrated nor unapplied commits.
3. **Post-`/speckit-converge` or Partial Manual `[X]`**: Tasks already marked `[X]` in `tasks.md` are never re-dispatched; new `- [ ]` tasks not present in any wave are grouped into new appended waves.
4. **Empty Diff Guard**: In `inherit` mode, `DIFF_HEAD` may be empty while `DIFF_WT` / untracked files hold changes. In `branch` mode, if `git diff <WAVE_BASE_SHA> HEAD`, working-tree `git diff`, and `git ls-files --others --exclude-standard` are all empty, flag an empty wave instead of returning `[PASS]`.

### 4.4 Per-Worker Integration & Idempotency Helpers (R2 — PS1 & Bash)

**PowerShell 5.1+ (`Invoke-WaveWorkerIntegration`)**:
```powershell
function Invoke-WaveWorkerIntegration {
    param(
        [Parameter(Mandatory = $true)][string]$StatePath,
        [Parameter(Mandatory = $true)][string]$WaveId
    )
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $repoRoot = (git rev-parse --show-toplevel).Trim()
    $gitDirRaw = (git -C $repoRoot rev-parse --git-dir).Trim()
    $gitDir = if ([System.IO.Path]::IsPathRooted($gitDirRaw)) { $gitDirRaw } else { Join-Path $repoRoot $gitDirRaw }

    $prevAbortEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        if (Test-Path -LiteralPath (Join-Path $gitDir 'CHERRY_PICK_HEAD')) {
            git -C $repoRoot cherry-pick --abort 2>$null | Out-Null
        }
        if (Test-Path -LiteralPath (Join-Path $gitDir 'MERGE_HEAD')) {
            git -C $repoRoot merge --abort 2>$null | Out-Null
        }
    } finally { $ErrorActionPreference = $prevAbortEap }

    $state = [System.IO.File]::ReadAllText($StatePath, $utf8NoBom) | ConvertFrom-Json
    $wave = @($state.waves | Where-Object { $_.wave_id -eq $WaveId }) | Select-Object -First 1
    if ($null -eq $wave) { throw "Wave '$WaveId' not found in $StatePath" }

    $baseSha = $wave.base_sha
    $currentHead = (git -C $repoRoot rev-parse --verify HEAD).Trim()

    $integratedList = New-Object System.Collections.Generic.List[string]
    if ($null -ne $wave.integrated_workers) {
        foreach ($iw in $wave.integrated_workers) {
            if (-not [string]::IsNullOrWhiteSpace($iw) -and -not $integratedList.Contains($iw)) {
                $integratedList.Add($iw)
            }
        }
    }
    if ($null -eq $wave.worker_commits) {
        Add-Member -InputObject $wave -MemberType NoteProperty -Name worker_commits -Value ([PSCustomObject]@{}) -Force
    }

    foreach ($branch in @($wave.worker_branches)) {
        if ([string]::IsNullOrWhiteSpace($branch)) { continue }
        if ($integratedList.Contains($branch) -and ($baseSha -and $currentHead -ne $baseSha)) {
            continue
        }

        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            git -C $repoRoot rev-parse --verify --quiet ($branch + '^{commit}') 2>$null | Out-Null
            $branchExists = ($LASTEXITCODE -eq 0)
        } finally { $ErrorActionPreference = $prevEap }
        if (-not $branchExists) { throw "Worker branch '$branch' not found during integration" }

        [string[]]$branchCommits = if ($baseSha) {
            @(git -C $repoRoot rev-list --reverse "$baseSha..$branch" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        } else {
            @(git -C $repoRoot rev-list --reverse $branch | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        }

        $prevEap2 = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            git -C $repoRoot merge-base --is-ancestor $branch HEAD 2>$null | Out-Null
            $isAncestor = ($LASTEXITCODE -eq 0)
        } finally { $ErrorActionPreference = $prevEap2 }

        if (-not $isAncestor) {
            $cherryArgs = if ($baseSha) { @('-C', $repoRoot, 'cherry', '-v', 'HEAD', $branch, $baseSha) } else { @('-C', $repoRoot, 'cherry', '-v', 'HEAD', $branch) }
            $cherryLines = @(& git @cherryArgs)
            if ($LASTEXITCODE -ne 0) { throw "git cherry failed for branch $branch" }

            $toPick = New-Object System.Collections.Generic.List[string]
            foreach ($line in $cherryLines) {
                if ($line -match '^\+\s+([0-9a-fA-F]+)\b') {
                    $toPick.Add($Matches[1])
                }
            }
            foreach ($commitSha in $toPick) {
                $prevCpEap = $ErrorActionPreference
                $ErrorActionPreference = 'Continue'
                try {
                    git -C $repoRoot cherry-pick $commitSha 2>&1 | Out-Null
                    $cpExit = $LASTEXITCODE
                } finally { $ErrorActionPreference = $prevCpEap }
                if ($cpExit -ne 0) { throw "git cherry-pick $commitSha from $branch failed; resolve conflict before resuming" }
            }
        }

        if (-not $integratedList.Contains($branch)) {
            $integratedList.Add($branch)
        }
        Add-Member -InputObject $wave -MemberType NoteProperty -Name integrated_workers -Value @($integratedList.ToArray()) -Force
        Add-Member -InputObject $wave.worker_commits -MemberType NoteProperty -Name $branch -Value @($branchCommits) -Force
        $currentHead = (git -C $repoRoot rev-parse --verify HEAD).Trim()
        $wave.integrated_sha = $currentHead
        $nowUtc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        $wave.updated_at = $nowUtc
        $state.updated_at = $nowUtc
        $json = ($state | ConvertTo-Json -Depth 12) -replace "`r`n", "`n"
        [System.IO.File]::WriteAllText($StatePath, $json + "`n", $utf8NoBom)
    }

    $wave.status = 'integrated'
    $wave.integrated_sha = (git -C $repoRoot rev-parse --verify HEAD).Trim()
    $nowFinal = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    $wave.updated_at = $nowFinal
    $state.updated_at = $nowFinal
    $jsonFinal = ($state | ConvertTo-Json -Depth 12) -replace "`r`n", "`n"
    [System.IO.File]::WriteAllText($StatePath, $jsonFinal + "`n", $utf8NoBom)
    return $wave
}
```

**Bash — Linux / macOS / Git Bash (`integrate_wave_workers`)**:
```bash
integrate_wave_workers() {
  local state_path="$1"
  local wave_id="$2"

  local repo_root git_dir
  repo_root="$(git rev-parse --show-toplevel)"
  git_dir="$(git -C "$repo_root" rev-parse --git-dir)"
  case "$git_dir" in
    /*|[A-Za-z]:/*|[A-Za-z]:\\*) ;;
    *) git_dir="$repo_root/$git_dir" ;;
  esac

  [ -f "$git_dir/CHERRY_PICK_HEAD" ] && git -C "$repo_root" cherry-pick --abort >/dev/null 2>&1 || true
  [ -f "$git_dir/MERGE_HEAD" ] && git -C "$repo_root" merge --abort >/dev/null 2>&1 || true

  local rt state_arg="$state_path"
  rt="$(_speckit_json_runtime)"
  if [ "$rt" = "node" ]; then
    command -v cygpath >/dev/null 2>&1 && state_arg="$(cygpath -w "$state_path")"
  elif command -v cygpath >/dev/null 2>&1 && "$rt" -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' 2>/dev/null; then
    state_arg="$(cygpath -w "$state_path")"
  fi

  local meta
  if [ "$rt" = "node" ]; then
    meta="$(node - "$state_arg" "$wave_id" <<'JS'
const fs = require("fs");
const st = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
const w = (st.waves || []).find((x) => x.wave_id === process.argv[3]);
if (!w) process.exit(2);
const iw = new Set(w.integrated_workers || []);
console.log(w.base_sha || "");
for (const b of (w.worker_branches || [])) {
  console.log((iw.has(b) ? "1" : "0") + "\t" + b);
}
JS
)"
  else
    meta="$("$rt" - "$state_arg" "$wave_id" <<'PY'
import json, sys
with open(sys.argv[1], "r", encoding="utf-8") as fh:
    st = json.load(fh)
w = next((x for x in st.get("waves", []) if x.get("wave_id") == sys.argv[2]), None)
if w is None:
    sys.exit(2)
iw = set(w.get("integrated_workers") or [])
print(w.get("base_sha") or "")
for b in (w.get("worker_branches") or []):
    print(("1" if b in iw else "0") + "\t" + b)
PY
)"
  fi
  meta="$(printf '%s\n' "$meta" | tr -d '\r')"

  local base_sha cur_head
  base_sha="$(printf '%s\n' "$meta" | head -n 1)"
  cur_head="$(git -C "$repo_root" rev-parse --verify HEAD)"

  while IFS=$'\t' read -r already_int branch; do
    [ -n "$branch" ] || continue
    if [ "$already_int" = "1" ] && [ -n "$base_sha" ] && [ "$cur_head" != "$base_sha" ]; then
      continue
    fi
    git -C "$repo_root" rev-parse --verify --quiet "${branch}^{commit}" >/dev/null 2>&1 || {
      echo "Worker branch '$branch' not found" >&2; return 1
    }

    local commits_nl=""
    if [ -n "$base_sha" ]; then
      commits_nl="$(git -C "$repo_root" rev-list --reverse "${base_sha}..${branch}")"
    else
      commits_nl="$(git -C "$repo_root" rev-list --reverse "${branch}")"
    fi

    if ! git -C "$repo_root" merge-base --is-ancestor "$branch" HEAD >/dev/null 2>&1; then
      local cherry_out
      if [ -n "$base_sha" ]; then
        cherry_out="$(git -C "$repo_root" cherry -v HEAD "$branch" "$base_sha")"
      else
        cherry_out="$(git -C "$repo_root" cherry -v HEAD "$branch")"
      fi
      local csha
      while IFS= read -r csha; do
        [ -n "$csha" ] || continue
        git -C "$repo_root" cherry-pick "$csha"
      done <<EOF
$(printf '%s\n' "$cherry_out" | sed -n 's/^+ \([0-9a-fA-F][0-9a-fA-F]*\) .*/\1/p')
EOF
    fi

    cur_head="$(git -C "$repo_root" rev-parse --verify HEAD)"
    local now_utc
    now_utc="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    if [ "$rt" = "node" ]; then
      node - "$state_arg" "$wave_id" "$branch" "$cur_head" "$now_utc" "$commits_nl" <<'JS'
const fs = require("fs");
const [sp, wid, branch, headSha, nowUtc, commitsStr] = process.argv.slice(2);
const st = JSON.parse(fs.readFileSync(sp, "utf8"));
const w = st.waves.find((x) => x.wave_id === wid);
w.integrated_workers = w.integrated_workers || [];
if (!w.integrated_workers.includes(branch)) w.integrated_workers.push(branch);
w.worker_commits = w.worker_commits || {};
w.worker_commits[branch] = commitsStr.split(/\r?\n/).filter(Boolean);
w.integrated_sha = headSha;
w.updated_at = nowUtc;
st.updated_at = nowUtc;
fs.writeFileSync(sp, JSON.stringify(st, null, 2) + "\n", "utf8");
JS
    else
      "$rt" - "$state_arg" "$wave_id" "$branch" "$cur_head" "$now_utc" "$commits_nl" <<'PY'
import json, sys
sp, wid, branch, head_sha, now_utc, commits_str = sys.argv[1:]
with open(sp, "r", encoding="utf-8") as fh:
    st = json.load(fh)
w = next(x for x in st["waves"] if x["wave_id"] == wid)
iw = w.setdefault("integrated_workers", [])
if branch not in iw:
    iw.append(branch)
wc = w.setdefault("worker_commits", {})
wc[branch] = [c for c in commits_str.splitlines() if c]
w["integrated_sha"] = head_sha
w["updated_at"] = now_utc
st["updated_at"] = now_utc
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
    fh.write("\n")
PY
    fi
  done <<EOF
$(printf '%s\n' "$meta" | tail -n +2)
EOF

  cur_head="$(git -C "$repo_root" rev-parse --verify HEAD)"
  local now_final
  now_final="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  if [ "$rt" = "node" ]; then
    node - "$state_arg" "$wave_id" "$cur_head" "$now_final" <<'JS'
const fs = require("fs");
const [sp, wid, headSha, nowUtc] = process.argv.slice(2);
const st = JSON.parse(fs.readFileSync(sp, "utf8"));
const w = st.waves.find((x) => x.wave_id === wid);
w.status = "integrated";
w.integrated_sha = headSha;
w.updated_at = nowUtc;
st.updated_at = nowUtc;
fs.writeFileSync(sp, JSON.stringify(st, null, 2) + "\n", "utf8");
JS
  else
    "$rt" - "$state_arg" "$wave_id" "$cur_head" "$now_final" <<'PY'
import json, sys
sp, wid, head_sha, now_utc = sys.argv[1:]
with open(sp, "r", encoding="utf-8") as fh:
    st = json.load(fh)
w = next(x for x in st["waves"] if x["wave_id"] == wid)
w["status"] = "integrated"
w["integrated_sha"] = head_sha
w["updated_at"] = now_utc
st["updated_at"] = now_utc
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
    fh.write("\n")
PY
  fi
}
```

---

## 5. Optional Antigravity High-Scale Modes

- **Programmatic High-Fan-Out (`run_workflow`)**: On Antigravity, when a single wave has **6+ uniform, disjoint `[P]` tasks**, the Orchestrator may load the built-in `run-workflow` skill and execute the wave via `parallel()` -> `reviewer`, then mark `[X]` in `tasks.md`.
- **Native Swarm Board (`--swarm` Flag Only)**: ONLY if `$ARGUMENTS` explicitly contains `--swarm` and the built-in `swarm` / `native_swarm` skill is available, run workers + `@verifier` on the Swarm Board while keeping `tasks.md` `[X]` updates strictly in `coordinator`.
