# Multi-Provider Teamwork Orchestration Protocol (`v1.6.10`)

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
2. Spec & Constitution Fidelity: Implement every requirement, canonical data-model.md Entity.field constraint cited in tasks.md (including constraints encoded in field types), error case, and contract exactly as specified in your brief. Never invent unrequested scope or violate Constitution MUST rules.
3. TDD & Local Verification: If your brief includes test tasks, write tests first, confirm they fail/compile as expected, implement the code, and run the scoped test/lint commands until green.
4. Structured Report: Return:
   - Completed Task IDs (e.g., T012, T013)
   - Exact files created/modified (and branch/commit hash if running in an isolated branch/worktree)
   - Commands/tests executed and pass/fail output
   - Any shared-file integration notes for the Orchestrator
```

### B. `speckit-reviewer` (Independent Reviewer & Challenger)
- **Non-Mutation Rule**: Permitted ONLY to inspect files/diffs and run build, static analysis, and test commands—NEVER to create, edit, or delete repository files, tests, `tasks.md`, or `checklists/*.md`, and NEVER to invoke `/speckit-graph` or the `graphify` CLI or write/modify `graph-context.md`, `impact-report.md`, or `graphify-out/` during SHA-256 guarded reviews.
- **Orchestrator SHA-256 Snapshot Guard**: Before invoking `speckit-reviewer` and immediately after it returns, capture and compare **SHA-256 content hashes** (never summary-only status/diff-stat counters or file timestamps) across:
  1. `FEATURE_DIR/tasks.md` and `FEATURE_DIR/checklists/*.md` (if present),
  2. `HEAD` SHA (`git rev-parse --verify HEAD`, or `UNBORN` / `GIT|NONE`),
  3. Serialized diff streams (`git diff --no-color <WAVE_BASE_SHA> HEAD` when committed, plus working-tree `git diff --no-color` and staged `git diff --cached --no-color`), and
  4. Raw file bytes of every wave-touched, committed (`<WAVE_BASE_SHA>..HEAD`), staged, untracked (`git -c core.quotepath=false ls-files --others --exclude-standard -z`), or wave-scoped file (using a literal `MISSING` sentinel for absent/deleted files so deletions are detected). In non-Git folders (`GIT|NONE`), `Get-WaveReviewSnapshot` and `wave_review_snapshot` emit BOTH a sorted `DIR|<relpath>` listing AND `FILE|<relpath>|<sha256>` for every non-excluded project file (pruning `.git/`, `__pycache__/`, `*.pyc`, `.pytest_cache/`, `.mypy_cache/`, `.ruff_cache/`, `node_modules/`, `.venv/`, `venv/`, `graphify-out/`, canonicalized repo-relative `$GRAPHIFY_OUT/`, `.specify/.team-implement-state.json`, `.specify/.autoloop-state.json`, and `.specify/.worktrees/`), so edits to existing un-scoped files or newly created unignored files fail verification immediately.
  - Any hash mismatch (including same-length in-place edits, edits to already-dirty files, deletions, or new unignored files) **fails non-mutation verification immediately**.
- **Reviewer Temp Cache & No-Bytecode Environment (Mandatory)**: Always instruct `speckit-reviewer` to disable bytecode writes and redirect test/linter caches to OS temp directories (`PYTHONDONTWRITEBYTECODE=1`, `PYTHONPYCACHEPREFIX`, `PYTEST_ADDOPTS`, `RUFF_CACHE_DIR`, `MYPY_CACHE_DIR`) so running checks never pollutes the workspace with `__pycache__/`, `*.pyc`, or `.pytest_cache/`.
```text
You are the Independent Spec Kit Reviewer & Adversarial Challenger.
NEVER trust worker self-reports, NEVER modify any repository file, test file, tasks.md, checklists/*.md, graph-context.md, impact-report.md, or graphify-out/ yourself, and NEVER invoke /speckit-graph or the graphify CLI.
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
   - data-model.md canonical Entity.field constraints cited in tasks.md (types, type-encoded bounds, nullability, lengths, enums, validation rules)
   - contracts/ schemas & error responses
   - optional graph-context.md / impact-report.md callers & linked-test notes (if present on disk; read-only, never regenerate)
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

**PowerShell (`pwsh` 7+ recommended; Windows PowerShell 5.1 compatible — `Get-WaveReviewSnapshot`)** — hashes raw `git diff` stdout bytes via `ProcessStartInfo` (avoiding `Out-String` CRLF/null coercion), supports `-ExcludeTasks` for `verified_fingerprint`, hashes all non-excluded files in `GIT|NONE`, and uses `-LiteralPath` + `-c core.quotepath=false` + `-z` for spaces/UTF-8 paths:
```powershell
function Get-WaveReviewSnapshot {
    param(
        [string]$BaseSha,
        [string]$TasksPath,
        [string[]]$WaveFiles = @(),
        [switch]$ExcludeTasks
    )
    $isWin = ($env:OS -eq 'Windows_NT') -or ($PSVersionTable.Platform -eq 'Win32NT')
    $pathCmp = if ($isWin) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }

    function Invoke-GitProcRaw {
        param([string]$WorkDir, [string[]]$GitArgs)
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'git'
        $psi.Arguments = ($GitArgs | ForEach-Object {
            if ($_ -eq '') { '""' }
            elseif ($_ -match '[\s"]') { '"' + ($_ -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' }
            else { $_ }
        }) -join ' '
        $psi.WorkingDirectory = $WorkDir
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $p = $null
        $ms = $null
        try {
            $p = [System.Diagnostics.Process]::Start($psi)
            $ms = New-Object System.IO.MemoryStream
            $stdoutTask = $p.StandardOutput.BaseStream.CopyToAsync($ms)
            $stderrTask = $p.StandardError.ReadToEndAsync()
            $stdoutTask.Wait()
            $stderr = $stderrTask.GetAwaiter().GetResult()
            $p.WaitForExit()
            return [PSCustomObject]@{ ExitCode = $p.ExitCode; Bytes = $ms.ToArray(); Stderr = $stderr }
        } catch {
            return [PSCustomObject]@{ ExitCode = 1; Bytes = [byte[]]@(); Stderr = $_.Exception.Message }
        } finally {
            if ($ms) { $ms.Dispose() }
            if ($p) { $p.Dispose() }
        }
    }

    $cwdPath = (Get-Location).ProviderPath
    $topRes = Invoke-GitProcRaw -WorkDir $cwdPath -GitArgs @('rev-parse', '--show-toplevel')
    $topTxt = [System.Text.Encoding]::UTF8.GetString($topRes.Bytes).Trim()
    $isGit = ($topRes.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($topTxt))
    if ($isGit) { $repoRoot = [System.IO.Path]::GetFullPath($topTxt) } else { $repoRoot = $cwdPath }

    $rootNorm = $repoRoot.Replace('\', '/').TrimEnd('/')
    $tasksRel = ''
    if (-not [string]::IsNullOrWhiteSpace($TasksPath)) {
        $tpNorm = $TasksPath.Replace('\', '/')
        if ([System.IO.Path]::IsPathRooted($TasksPath)) {
            if ($tpNorm.StartsWith($rootNorm + '/', $pathCmp)) {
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
        $res = Invoke-GitProcRaw -WorkDir $repoRoot -GitArgs $GitArgs
        if ($res.ExitCode -ne 0) { throw "git $($GitArgs -join ' ') failed with exit code $($res.ExitCode): $($res.Stderr)" }
        return ,$res.Bytes
    }
    function Get-PathHash([string]$PathArg) {
        if ([string]::IsNullOrWhiteSpace($PathArg)) { return 'MISSING' }
        $full = if ([System.IO.Path]::IsPathRooted($PathArg)) { $PathArg } else { Join-Path $repoRoot $PathArg }
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            return Get-BytesSha256 ([System.IO.File]::ReadAllBytes($full))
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
        if ($tasksCanExclude -and $norm.Equals($tasksRel, $pathCmp)) { return }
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
        $headRes = Invoke-GitProcRaw -WorkDir $repoRoot -GitArgs @('rev-parse', '--verify', '--quiet', 'HEAD')
        $headSha = [System.Text.Encoding]::UTF8.GetString($headRes.Bytes).Trim()
        if ($headRes.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($headSha)) {
            $lines.Add("HEAD|$headSha")
            if ($BaseSha) {
                $baseRes = Invoke-GitProcRaw -WorkDir $repoRoot -GitArgs @('rev-parse', '--verify', '--quiet', ($BaseSha + '^{commit}'))
                if ($baseRes.ExitCode -ne 0) { throw "Invalid BaseSha commit: $BaseSha" }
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
        $rootItemNorm = $rootItem.Replace('\', '/').TrimEnd('/')
        $rootPrefix = $rootItem + [System.IO.Path]::DirectorySeparatorChar
        $graphOutRel = ''
        $rawGraphOut = $env:GRAPHIFY_OUT
        if (-not [string]::IsNullOrWhiteSpace($rawGraphOut)) {
            $trimGo = $rawGraphOut.Trim()
            if ($trimGo -ne '.' -and $trimGo -ne '..') {
                $goFull = if ([System.IO.Path]::IsPathRooted($trimGo)) {
                    [System.IO.Path]::GetFullPath($trimGo)
                } else {
                    [System.IO.Path]::GetFullPath((Join-Path $rootItem $trimGo))
                }
                $goNorm = $goFull.Replace('\', '/').TrimEnd('/')
                if ($goNorm.Length -gt $rootItemNorm.Length -and $goNorm.StartsWith($rootItemNorm + '/', $pathCmp)) {
                    $graphOutRel = $goNorm.Substring($rootItemNorm.Length + 1).TrimEnd('/')
                    while ($graphOutRel.StartsWith('./', [System.StringComparison]::Ordinal)) { $graphOutRel = $graphOutRel.Substring(2) }
                }
            }
        }
        $excludedDirNames = @('.git', '__pycache__', '.pytest_cache', '.mypy_cache', '.ruff_cache', 'node_modules', '.venv', 'venv')
        $dirList = New-Object System.Collections.Generic.List[string]
        $stack = New-Object System.Collections.Generic.Stack[string]
        $stack.Push($rootItem)
        while ($stack.Count -gt 0) {
            $currDir = $stack.Pop()
            foreach ($subDir in (Get-ChildItem -LiteralPath $currDir -Directory -Force -ErrorAction SilentlyContinue)) {
                $relDir = $subDir.FullName.Substring($rootPrefix.Length).Replace('\', '/')
                if ($isWin) {
                    if ($excludedDirNames -contains $subDir.Name) { continue }
                } else {
                    if ($excludedDirNames -ccontains $subDir.Name) { continue }
                }
                if ($relDir.Equals('.specify/.worktrees', $pathCmp) -or $relDir.StartsWith('.specify/.worktrees/', $pathCmp)) { continue }
                if ($relDir.Equals('graphify-out', $pathCmp) -or $relDir.StartsWith('graphify-out/', $pathCmp)) { continue }
                if ($graphOutRel -and ($relDir.Equals($graphOutRel, $pathCmp) -or $relDir.StartsWith($graphOutRel + '/', $pathCmp))) { continue }
                $stack.Push($subDir.FullName)
            }
            foreach ($item in (Get-ChildItem -LiteralPath $currDir -File -Force -ErrorAction SilentlyContinue)) {
                $rel = $item.FullName.Substring($rootPrefix.Length).Replace('\', '/')
                if ($rel.Equals('.specify/.team-implement-state.json', $pathCmp) -or $rel.Equals('.specify/.autoloop-state.json', $pathCmp)) { continue }
                if ($item.Name -ilike '*.pyc') { continue }
                if ($tasksCanExclude -and $rel.Equals($tasksRel, $pathCmp)) { continue }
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

  local is_msys=0
  if command -v cygpath >/dev/null 2>&1; then
    is_msys=1
  fi
  _norm_mpath() {
    local p="$1" out=""
    if out="$(cygpath -m "$p" 2>/dev/null)" && [ -n "$out" ]; then
      printf '%s' "$out"
    else
      local d b dm=""
      d="$(dirname "$p")"
      b="$(basename "$p")"
      if dm="$(cygpath -m "$d" 2>/dev/null)" && [ -n "$dm" ]; then
        printf '%s/%s' "${dm%/}" "$b"
      else
        printf '%s' "$p"
      fi
    fi
  }

  local root_norm tp_norm
  tp_norm="$(printf '%s' "$tasks_path" | sed 's|\\|/|g')"
  if [ "$is_msys" -eq 1 ]; then
    root_norm="$(_norm_mpath "$root")"
    root_norm="${root_norm%/}"
    case "$tp_norm" in
      /*|[A-Za-z]:/*)
        local tp_cmp root_low tp_low
        tp_cmp="$(_norm_mpath "$tp_norm")"
        tp_cmp="${tp_cmp%/}"
        root_low="$(printf '%s' "$root_norm" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
        tp_low="$(printf '%s' "$tp_cmp" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
        case "$tp_low" in
          "$root_low"/*) tasks_rel="${tp_cmp:${#root_norm}+1}" ;;
          *) tasks_rel="$tp_cmp" ;;
        esac
        ;;
      *)
        tasks_rel="$tp_norm"
        while [ "${tasks_rel#./}" != "$tasks_rel" ]; do
          tasks_rel="${tasks_rel#./}"
        done
        ;;
    esac
  else
    root_norm="${root%/}"
    case "$tp_norm" in
      "$root_norm"/*) tasks_rel="${tp_norm#"$root_norm"/}" ;;
      /*|[A-Za-z]:/*) tasks_rel="$tp_norm" ;;
      *)
        tasks_rel="$tp_norm"
        while [ "${tasks_rel#./}" != "$tasks_rel" ]; do
          tasks_rel="${tasks_rel#./}"
        done
        ;;
    esac
  fi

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
      } | tr '\0' '\n' | sed 's|\\|/|g; s|^\./||' | awk -v ex="$tasks_can_exclude" -v tr="$tasks_rel" -v ci="$is_msys" 'BEGIN{tl=tolower(tr)} NF && !(ex == 1 && tr != "" && (ci == 1 ? tolower($0) == tl : $0 == tr)) && !seen[$0]++' | LC_ALL=C sort | while IFS= read -r f; do
        printf 'FILE|%s|%s\n' "$f" "$(sha256_file "$f")"
      done
    )
  else
    printf 'GIT|NONE\n'
    local graph_out_rel="" raw_go="${GRAPHIFY_OUT:-}"
    if [ -n "$raw_go" ]; then
      raw_go="$(printf '%s' "$raw_go" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//; s|\\|/|g')"
      if [ -n "$raw_go" ] && [ "$raw_go" != "." ] && [ "$raw_go" != ".." ]; then
        local go_abs=""
        if go_abs="$(cd "$root" && cd "$raw_go" 2>/dev/null && pwd)"; then
          if [ "$is_msys" -eq 1 ]; then
            local go_cmp go_low root_low_g
            go_cmp="$(_norm_mpath "$go_abs")"
            go_cmp="${go_cmp%/}"
            root_low_g="$(printf '%s' "$root_norm" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
            go_low="$(printf '%s' "$go_cmp" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
            case "$go_low" in
              "$root_low_g"/*) graph_out_rel="${go_cmp:${#root_norm}+1}" ;;
            esac
          else
            go_abs="${go_abs%/}"
            case "$go_abs" in
              "$root_norm"/*) graph_out_rel="${go_abs#"$root_norm"/}" ;;
            esac
          fi
        fi
      fi
    fi
    local find_name_opt="-name"
    local find_path_opt="-path"
    if [ "$is_msys" -eq 1 ]; then
      find_name_opt="-iname"
      find_path_opt="-ipath"
    fi
    local tmp_found
    tmp_found="$(
      cd "$root" && find . \
        \( "$find_name_opt" '.git' -o "$find_name_opt" '__pycache__' -o "$find_name_opt" '.pytest_cache' -o "$find_name_opt" '.mypy_cache' -o "$find_name_opt" '.ruff_cache' -o "$find_name_opt" 'node_modules' -o "$find_name_opt" '.venv' -o "$find_name_opt" 'venv' -o "$find_path_opt" './.specify/.worktrees' -o "$find_path_opt" './graphify-out' \) -prune \
        -o -type f ! -iname '*.pyc' ! "$find_path_opt" './.specify/.team-implement-state.json' ! "$find_path_opt" './.specify/.autoloop-state.json' -print \
        | sed 's|^\./||' \
        | awk -v go="$graph_out_rel" -v ci="$is_msys" 'BEGIN{gl=tolower(go); gp=gl "/"} NF { if (go != "") { x=(ci==1?tolower($0):$0); g=(ci==1?gl:go); p=(ci==1?gp:go "/"); if (x==g || substr(x,1,length(p))==p) next } print }' \
        | LC_ALL=C sort
    )"
    if [ -n "$tmp_found" ]; then
      printf '%s\n' "$tmp_found" | awk -v ex="$tasks_can_exclude" -v tr="$tasks_rel" -v ci="$is_msys" 'BEGIN{tl=tolower(tr)} NF && !(ex == 1 && tr != "" && (ci == 1 ? tolower($0) == tl : $0 == tr)) { print "DIR|" $0 }'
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
    } | awk -v ex="$tasks_can_exclude" -v tr="$tasks_rel" -v ci="$is_msys" 'BEGIN{tl=tolower(tr)} NF && !(ex == 1 && tr != "" && (ci == 1 ? tolower($0) == tl : $0 == tr)) && !seen[$0]++' | LC_ALL=C sort | while IFS= read -r f; do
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

**PowerShell (`pwsh` 7+ recommended; Windows PowerShell 5.1 compatible — `Get-WaveVerifiedTrace`, `Test-WaveVerifiedTrace`, `Resolve-WaveVerifiedResume`)**:
```powershell
function Get-WaveVerifiedTrace {
    param(
        [string]$BaseSha,
        [string]$TasksPath,
        [string[]]$WaveFiles = @(),
        [switch]$ExcludeTasks
    )
    $isWin = ($env:OS -eq 'Windows_NT') -or ($PSVersionTable.Platform -eq 'Win32NT')
    $pathCmp = if ($isWin) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }

    function Invoke-LocalGitRaw {
        param([string]$WorkDir, [string[]]$GitArgs)
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'git'
        $psi.Arguments = ($GitArgs | ForEach-Object {
            if ($_ -eq '') { '""' }
            elseif ($_ -match '[\s"]') { '"' + ($_ -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' }
            else { $_ }
        }) -join ' '
        $psi.WorkingDirectory = $WorkDir
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $p = $null
        $ms = $null
        try {
            $p = [System.Diagnostics.Process]::Start($psi)
            $ms = New-Object System.IO.MemoryStream
            $stdoutTask = $p.StandardOutput.BaseStream.CopyToAsync($ms)
            $stderrTask = $p.StandardError.ReadToEndAsync()
            $stdoutTask.Wait()
            $stderr = $stderrTask.GetAwaiter().GetResult()
            $p.WaitForExit()
            return [PSCustomObject]@{ ExitCode = $p.ExitCode; Bytes = $ms.ToArray(); Stderr = $stderr }
        } catch {
            return [PSCustomObject]@{ ExitCode = 1; Bytes = [byte[]]@(); Stderr = $_.Exception.Message }
        } finally {
            if ($ms) { $ms.Dispose() }
            if ($p) { $p.Dispose() }
        }
    }

    $cwdPath = (Get-Location).ProviderPath
    $topRes = Invoke-LocalGitRaw -WorkDir $cwdPath -GitArgs @('rev-parse', '--show-toplevel')
    $topTxt = [System.Text.Encoding]::UTF8.GetString($topRes.Bytes).Trim()
    $isGit = ($topRes.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($topTxt))
    if ($isGit) { $repoRoot = [System.IO.Path]::GetFullPath($topTxt) } else { $repoRoot = $cwdPath }

    $rootNorm = $repoRoot.Replace('\', '/').TrimEnd('/')
    $tasksRel = ''
    if (-not [string]::IsNullOrWhiteSpace($TasksPath)) {
        $tpNorm = $TasksPath.Replace('\', '/')
        if ([System.IO.Path]::IsPathRooted($TasksPath)) {
            if ($tpNorm.StartsWith($rootNorm + '/', $pathCmp)) {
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
        $res = Invoke-LocalGitRaw -WorkDir $repoRoot -GitArgs $GitArgs
        if ($res.ExitCode -ne 0) { throw "git $($GitArgs -join ' ') failed with exit code $($res.ExitCode): $($res.Stderr)" }
        return ,$res.Bytes
    }
    function Get-LocalGitNulPaths([string[]]$GitArgs) {
        $raw = Get-LocalGitBytes (@('-c', 'core.quotepath=false') + $GitArgs)
        if ($raw.Length -eq 0) { return @() }
        return ([System.Text.Encoding]::UTF8.GetString($raw) -split "`0") | Where-Object { $_ -ne '' }
    }
    function Get-LocalPathHash([string]$RelPath) {
        $full = if ([System.IO.Path]::IsPathRooted($RelPath)) { $RelPath } else { Join-Path $repoRoot $RelPath }
        if (Test-Path -LiteralPath $full -PathType Leaf) {
            return Get-LocalBytesSha256 ([System.IO.File]::ReadAllBytes($full))
        }
        return 'MISSING'
    }

    $normWaveList = New-Object System.Collections.Generic.List[string]
    $normWaveSeen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
    foreach ($wf in $WaveFiles) {
        if ([string]::IsNullOrWhiteSpace($wf)) { continue }
        $n = $wf.Replace('\', '/')
        while ($n.StartsWith('./', [System.StringComparison]::Ordinal)) { $n = $n.Substring(2) }
        if ($tasksCanExclude -and $n.Equals($tasksRel, $pathCmp)) { continue }
        if ($normWaveSeen.Add($n)) { $normWaveList.Add($n) }
    }
    [string[]]$normWaveArr = $normWaveList.ToArray()
    [Array]::Sort($normWaveArr, [System.StringComparer]::Ordinal)

    $snapExcl = Get-WaveReviewSnapshot -BaseSha $BaseSha -TasksPath $TasksPath -WaveFiles $normWaveArr -ExcludeTasks
    $fingerprint = Get-LocalBytesSha256 ([System.Text.Encoding]::UTF8.GetBytes($snapExcl))

    $fileSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
    foreach ($wf in $normWaveArr) { [void]$fileSet.Add($wf) }

    if ($isGit) {
        $headRes = Invoke-LocalGitRaw -WorkDir $repoRoot -GitArgs @('rev-parse', '--verify', '--quiet', 'HEAD')
        $headOut = [System.Text.Encoding]::UTF8.GetString($headRes.Bytes).Trim()
        $headSha = if ($headRes.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($headOut)) { $headOut } else { 'UNBORN' }

        $diffFilterArgs = if ($tasksCanExclude) { @('--', '.', ":(exclude)$tasksRel") } else { @() }
        $diffWtSha = Get-LocalBytesSha256 (Get-LocalGitBytes (@('diff', '--no-color') + $diffFilterArgs))
        $diffIdxSha = Get-LocalBytesSha256 (Get-LocalGitBytes (@('diff', '--cached', '--no-color') + $diffFilterArgs))

        foreach ($f in (Get-LocalGitNulPaths @('diff', '--name-only', '-z'))) {
            $nf = $f.Replace('\', '/')
            if (-not ($tasksCanExclude -and $nf.Equals($tasksRel, $pathCmp))) { [void]$fileSet.Add($nf) }
        }
        foreach ($f in (Get-LocalGitNulPaths @('diff', '--cached', '--name-only', '-z'))) {
            $nf = $f.Replace('\', '/')
            if (-not ($tasksCanExclude -and $nf.Equals($tasksRel, $pathCmp))) { [void]$fileSet.Add($nf) }
        }
        foreach ($f in (Get-LocalGitNulPaths @('ls-files', '--others', '--exclude-standard', '-z'))) {
            $nf = $f.Replace('\', '/')
            if (-not ($tasksCanExclude -and $nf.Equals($tasksRel, $pathCmp))) { [void]$fileSet.Add($nf) }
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
    function Invoke-TestGitRaw {
        param([string]$WorkDir, [string[]]$GitArgs)
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'git'
        $psi.Arguments = ($GitArgs | ForEach-Object {
            if ($_ -eq '') { '""' }
            elseif ($_ -match '[\s"]') { '"' + ($_ -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' }
            else { $_ }
        }) -join ' '
        $psi.WorkingDirectory = $WorkDir
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $p = $null
        $ms = $null
        try {
            $p = [System.Diagnostics.Process]::Start($psi)
            $ms = New-Object System.IO.MemoryStream
            $stdoutTask = $p.StandardOutput.BaseStream.CopyToAsync($ms)
            $stderrTask = $p.StandardError.ReadToEndAsync()
            $stdoutTask.Wait()
            $stderr = $stderrTask.GetAwaiter().GetResult()
            $p.WaitForExit()
            return [PSCustomObject]@{ ExitCode = $p.ExitCode; Bytes = $ms.ToArray(); Stderr = $stderr }
        } catch {
            return [PSCustomObject]@{ ExitCode = 1; Bytes = [byte[]]@(); Stderr = $_.Exception.Message }
        } finally {
            if ($ms) { $ms.Dispose() }
            if ($p) { $p.Dispose() }
        }
    }

    $cwdPath = (Get-Location).ProviderPath
    $topRes = Invoke-TestGitRaw -WorkDir $cwdPath -GitArgs @('rev-parse', '--show-toplevel')
    $topTxt = [System.Text.Encoding]::UTF8.GetString($topRes.Bytes).Trim()
    $isGit = ($topRes.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($topTxt))
    if ($isGit) { $repoRoot = [System.IO.Path]::GetFullPath($topTxt) } else { $repoRoot = $cwdPath }

    function Get-DowngradeTarget {
        if ($isGit -and $IsolationMode -eq 'branch') {
            $intSha = $Wave.integrated_sha
            if ([string]::IsNullOrWhiteSpace($intSha)) { return 'dispatched' }
            $ancRes = Invoke-TestGitRaw -WorkDir $repoRoot -GitArgs @('merge-base', '--is-ancestor', $intSha, 'HEAD')
            if ($ancRes.ExitCode -ne 0) { return 'dispatched' }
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

    function Get-VerifyFileSha256([string]$FilePath) {
        if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) { return 'MISSING' }
        $bytes = [System.IO.File]::ReadAllBytes($FilePath)
        $sha = [System.Security.Cryptography.SHA256]::Create()
        try { return ([System.BitConverter]::ToString($sha.ComputeHash($bytes, 0, $bytes.Length)) -replace '-', '').ToLowerInvariant() }
        finally { $sha.Dispose() }
    }

    if ($null -ne $Wave.verified_uncommitted.files) {
        foreach ($prop in $Wave.verified_uncommitted.files.PSObject.Properties) {
            $relPath = $prop.Name
            $expectedHash = $prop.Value
            $full = if ([System.IO.Path]::IsPathRooted($relPath)) { $relPath } else { Join-Path $repoRoot $relPath }
            $actualHash = Get-VerifyFileSha256 $full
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
    function Set-WaveJsonProp {
        param($Obj, [string]$Name, $Value)
        Add-Member -InputObject $Obj -MemberType NoteProperty -Name $Name -Value $Value -Force
    }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $stateFull = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($StatePath)
    if (-not (Test-Path -LiteralPath $stateFull -PathType Leaf)) { throw "State file not found: $StatePath" }
    $state = ([System.IO.File]::ReadAllText($stateFull, $utf8NoBom)).TrimStart([char]0xFEFF) | ConvertFrom-Json
    $wave = @($state.waves | Where-Object { $_.wave_id -eq $WaveId }) | Select-Object -First 1
    if ($null -eq $wave) { throw "Wave '$WaveId' not found in $StatePath" }

    $isoMode = if ($state.isolation_mode) { $state.isolation_mode } else { 'branch' }
    $check = Test-WaveVerifiedTrace -Wave $wave -TasksPath $TasksPath -IsolationMode $isoMode
    if ($check.valid) {
        return [PSCustomObject]@{ valid = $true; reason = 'OK'; action = 'mark_completed'; status = $wave.status }
    }

    function Invoke-ResProcessBytes {
        param(
            [string]$WorkDir,
            [string]$FileName,
            [string[]]$ArgList,
            [byte[]]$StdinBytes = $null
        )
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $FileName
        $psi.Arguments = ($ArgList | ForEach-Object {
            if ($_ -eq '') { '""' }
            elseif ($_ -match '[\s"]') { '"' + ($_ -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' }
            else { $_ }
        }) -join ' '
        $psi.WorkingDirectory = $WorkDir
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.RedirectStandardInput = ($null -ne $StdinBytes)
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $p = $null
        $ms = $null
        try {
            $p = [System.Diagnostics.Process]::Start($psi)
            $ms = New-Object System.IO.MemoryStream
            $stdoutTask = $p.StandardOutput.BaseStream.CopyToAsync($ms)
            $stderrTask = $p.StandardError.ReadToEndAsync()
            if ($null -ne $StdinBytes) {
                if ($StdinBytes.Length -gt 0) {
                    $p.StandardInput.BaseStream.Write($StdinBytes, 0, $StdinBytes.Length)
                }
                $p.StandardInput.BaseStream.Close()
            }
            $stdoutTask.Wait()
            $stderrText = $stderrTask.GetAwaiter().GetResult()
            $p.WaitForExit()
            return [PSCustomObject]@{
                ExitCode = $p.ExitCode
                StdoutBytes = $ms.ToArray()
                Stderr = $stderrText
            }
        } catch {
            return [PSCustomObject]@{
                ExitCode = 1
                StdoutBytes = [byte[]]@()
                Stderr = $_.Exception.Message
            }
        } finally {
            if ($ms) { $ms.Dispose() }
            if ($p) { $p.Dispose() }
        }
    }

    function Get-ResVerbatimPatchId {
        param([string]$WorkDir, [string]$CommitSha)
        $dt = Invoke-ResProcessBytes -WorkDir $WorkDir -FileName 'git' -ArgList @('-c', 'diff.noprefix=false', '-c', 'diff.mnemonicPrefix=false', '-c', 'core.quotepath=false', 'diff-tree', '--root', '-p', '--no-renames', '--no-ext-diff', '--no-color', '--binary', $CommitSha)
        if ($dt.ExitCode -ne 0) { return [PSCustomObject]@{ Ok = $false; PatchId = '' } }
        if ($dt.StdoutBytes.Length -eq 0) { return [PSCustomObject]@{ Ok = $true; PatchId = '' } }
        $pi = Invoke-ResProcessBytes -WorkDir $WorkDir -FileName 'git' -ArgList @('patch-id', '--verbatim') -StdinBytes $dt.StdoutBytes
        if ($pi.ExitCode -ne 0) { return [PSCustomObject]@{ Ok = $false; PatchId = '' } }
        $txt = [System.Text.Encoding]::UTF8.GetString($pi.StdoutBytes).Trim()
        if ([string]::IsNullOrWhiteSpace($txt)) { return [PSCustomObject]@{ Ok = $true; PatchId = '' } }
        $firstLine = ($txt -split "`r?`n")[0].Trim()
        $tok = ($firstLine -split '\s+')[0]
        return [PSCustomObject]@{ Ok = $true; PatchId = $tok }
    }

    function Get-ResHeadVerbatimPatchIds {
        param([string]$WorkDir, [string]$Branch)
        $set = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        $rl = Invoke-ResProcessBytes -WorkDir $WorkDir -FileName 'git' -ArgList @('rev-list', '--no-merges', "$Branch..HEAD")
        if ($rl.ExitCode -ne 0) { return [PSCustomObject]@{ Ok = $false; Set = $set } }
        if ($rl.StdoutBytes.Length -eq 0) { return [PSCustomObject]@{ Ok = $true; Set = $set } }
        $dt = Invoke-ResProcessBytes -WorkDir $WorkDir -FileName 'git' -ArgList @('-c', 'diff.noprefix=false', '-c', 'diff.mnemonicPrefix=false', '-c', 'core.quotepath=false', 'diff-tree', '--stdin', '--root', '-p', '--no-renames', '--no-ext-diff', '--no-color', '--binary') -StdinBytes $rl.StdoutBytes
        if ($dt.ExitCode -ne 0) { return [PSCustomObject]@{ Ok = $false; Set = $set } }
        if ($dt.StdoutBytes.Length -eq 0) { return [PSCustomObject]@{ Ok = $true; Set = $set } }
        $pi = Invoke-ResProcessBytes -WorkDir $WorkDir -FileName 'git' -ArgList @('patch-id', '--verbatim') -StdinBytes $dt.StdoutBytes
        if ($pi.ExitCode -ne 0) { return [PSCustomObject]@{ Ok = $false; Set = $set } }
        $txt = [System.Text.Encoding]::UTF8.GetString($pi.StdoutBytes)
        foreach ($line in ($txt -split "`r?`n")) {
            $t = $line.Trim()
            if (-not [string]::IsNullOrWhiteSpace($t)) {
                $patchId = ($t -split '\s+')[0]
                if (-not [string]::IsNullOrWhiteSpace($patchId)) { [void]$set.Add($patchId) }
            }
        }
        return [PSCustomObject]@{ Ok = $true; Set = $set }
    }

    Set-WaveJsonProp -Obj $wave -Name 'verified_head_sha' -Value $null
    Set-WaveJsonProp -Obj $wave -Name 'verified_fingerprint' -Value $null
    Set-WaveJsonProp -Obj $wave -Name 'verified_uncommitted' -Value $null
    Set-WaveJsonProp -Obj $wave -Name 'status' -Value $check.downgrade_status
    if ($check.downgrade_status -eq 'dispatched') {
        Set-WaveJsonProp -Obj $wave -Name 'integrated_sha' -Value $null
        $keptWorkers = New-Object System.Collections.Generic.List[string]
        $keptCommits = [ordered]@{}

        $recTopRes = Invoke-ResProcessBytes -WorkDir (Get-Location).ProviderPath -FileName 'git' -ArgList @('rev-parse', '--show-toplevel')
        $recRootTxt = [System.Text.Encoding]::UTF8.GetString($recTopRes.StdoutBytes).Trim()
        $recIsGit = ($recTopRes.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($recRootTxt))
        $recHeadOk = $false
        if ($recIsGit) {
            $recRoot = [System.IO.Path]::GetFullPath($recRootTxt)
            $recHeadRes = Invoke-ResProcessBytes -WorkDir $recRoot -FileName 'git' -ArgList @('rev-parse', '--verify', '--quiet', 'HEAD')
            $recHead = [System.Text.Encoding]::UTF8.GetString($recHeadRes.StdoutBytes).Trim()
            $recHeadOk = ($recHeadRes.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($recHead))
        }

        if ($recIsGit -and $recHeadOk) {
            $prevIntSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
            if ($null -ne $wave.integrated_workers) {
                foreach ($iw in $wave.integrated_workers) {
                    if (-not [string]::IsNullOrWhiteSpace($iw)) { [void]$prevIntSet.Add($iw) }
                }
            }
            $baseSha = $wave.base_sha
            $baseOk = $true
            if (-not [string]::IsNullOrWhiteSpace($baseSha)) {
                $prevBaseEap = $ErrorActionPreference
                $ErrorActionPreference = 'Continue'
                try {
                    git -C $recRoot rev-parse --verify --quiet ($baseSha + '^{commit}') 2>$null | Out-Null
                    $baseOk = ($LASTEXITCODE -eq 0)
                } finally { $ErrorActionPreference = $prevBaseEap }
            }
            if ($baseOk) {
                $seenBranch = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
                foreach ($branch in @($wave.worker_branches)) {
                    if ([string]::IsNullOrWhiteSpace($branch) -or -not $seenBranch.Add($branch)) { continue }
                    if (-not $prevIntSet.Contains($branch)) { continue }

                    $prevBrEap = $ErrorActionPreference
                    $ErrorActionPreference = 'Continue'
                    try {
                        git -C $recRoot rev-parse --verify --quiet ($branch + '^{commit}') 2>$null | Out-Null
                        $brExists = ($LASTEXITCODE -eq 0)
                        if ($brExists) {
                            [string[]]$brCommits = if ($baseSha) {
                                @(git -C $recRoot rev-list --reverse "$baseSha..$branch" 2>$null | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                            } else {
                                @(git -C $recRoot rev-list --reverse $branch 2>$null | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                            }
                            $rlOk = ($LASTEXITCODE -eq 0)
                        } else {
                            $brCommits = @()
                            $rlOk = $false
                        }
                    } finally { $ErrorActionPreference = $prevBrEap }
                    if (-not $brExists -or -not $rlOk) { continue }

                    $allApplied = $false
                    $prevAncEap = $ErrorActionPreference
                    $ErrorActionPreference = 'Continue'
                    try {
                        git -C $recRoot merge-base --is-ancestor $branch HEAD 2>$null | Out-Null
                        $isAnc = ($LASTEXITCODE -eq 0)
                    } finally { $ErrorActionPreference = $prevAncEap }

                    if ($isAnc) {
                        $allApplied = $true
                    } else {
                        $prevChEap = $ErrorActionPreference
                        $ErrorActionPreference = 'Continue'
                        try {
                            $chArgs = if ($baseSha) { @('-C', $recRoot, 'cherry', '-v', 'HEAD', $branch, $baseSha) } else { @('-C', $recRoot, 'cherry', '-v', 'HEAD', $branch) }
                            $chLines = @(& git @chArgs 2>$null)
                            $chOk = ($LASTEXITCODE -eq 0)
                        } finally { $ErrorActionPreference = $prevChEap }

                        if ($chOk) {
                            $hasPlus = $false
                            $minusList = New-Object System.Collections.Generic.List[string]
                            foreach ($cl in $chLines) {
                                if ($cl -match '^\+\s+([0-9a-fA-F]+)\b') {
                                    $pv = Get-ResVerbatimPatchId -WorkDir $recRoot -CommitSha $Matches[1]
                                    if (-not $pv.Ok -or -not [string]::IsNullOrWhiteSpace($pv.PatchId)) {
                                        $hasPlus = $true
                                        break
                                    }
                                } elseif ($cl -match '^-\s+([0-9a-fA-F]+)\b') {
                                    $minusList.Add($Matches[1])
                                }
                            }
                            if (-not $hasPlus) {
                                if ($minusList.Count -eq 0) {
                                    $allApplied = $true
                                } else {
                                    $headV = Get-ResHeadVerbatimPatchIds -WorkDir $recRoot -Branch $branch
                                    if ($headV.Ok) {
                                        $allApplied = $true
                                        foreach ($msha in $minusList) {
                                            $mv = Get-ResVerbatimPatchId -WorkDir $recRoot -CommitSha $msha
                                            if (-not $mv.Ok) { $allApplied = $false; break }
                                            if (-not [string]::IsNullOrWhiteSpace($mv.PatchId) -and -not $headV.Set.Contains($mv.PatchId)) {
                                                $allApplied = $false
                                                break
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if ($allApplied) {
                        $keptWorkers.Add($branch)
                        $keptCommits[$branch] = @($brCommits)
                    }
                }
            }
        }
        Set-WaveJsonProp -Obj $wave -Name 'integrated_workers' -Value @($keptWorkers.ToArray())
        Set-WaveJsonProp -Obj $wave -Name 'worker_commits' -Value ([PSCustomObject]$keptCommits)
    }
    $nowUtc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    Set-WaveJsonProp -Obj $wave -Name 'updated_at' -Value $nowUtc
    Set-WaveJsonProp -Obj $state -Name 'updated_at' -Value $nowUtc
    $json = ($state | ConvertTo-Json -Depth 12) -replace "`r`n", "`n"
    [System.IO.File]::WriteAllText($stateFull, $json + "`n", $utf8NoBom)
    return [PSCustomObject]@{ valid = $false; reason = $check.reason; action = 'downgraded'; status = $wave.status }
}
```

**Bash — Linux / macOS / Git Bash (`capture_verified_trace`, `resolve_verified_resume`)**:
```bash
_speckit_json_runtime() {
  if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys; sys.exit(0 if sys.version_info[0]>=3 else 1)' >/dev/null 2>&1; then
    printf 'python3'
  elif command -v python >/dev/null 2>&1 && python -c 'import sys; sys.exit(0 if sys.version_info[0]>=3 else 1)' >/dev/null 2>&1; then
    printf 'python'
  elif command -v node >/dev/null 2>&1; then
    printf 'node'
  else
    echo "Error: python3, python, or node is required for JSON trace helpers." >&2
    return 1
  fi
}

capture_verified_trace() {
  local pos_args=()
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --exclude-tasks) shift ;;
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

  local in_git=0 root=""
  if [ "$(git rev-parse --is-inside-work-tree 2>/dev/null || true)" = "true" ]; then
    in_git=1
    if ! root="$(git rev-parse --show-toplevel)"; then
      echo "Error: git rev-parse --show-toplevel failed." >&2
      return 1
    fi
  else
    root="$(pwd)"
  fi

  local is_msys=0
  if command -v cygpath >/dev/null 2>&1; then
    is_msys=1
  fi
  _norm_mpath() {
    local p="$1" out=""
    if out="$(cygpath -m "$p" 2>/dev/null)" && [ -n "$out" ]; then
      printf '%s' "$out"
    else
      local d b dm=""
      d="$(dirname "$p")"
      b="$(basename "$p")"
      if dm="$(cygpath -m "$d" 2>/dev/null)" && [ -n "$dm" ]; then
        printf '%s/%s' "${dm%/}" "$b"
      else
        printf '%s' "$p"
      fi
    fi
  }

  local root_norm tp_norm tasks_rel="" tasks_can_exclude=0
  tp_norm="$(printf '%s' "$tasks_path" | sed 's|\\|/|g')"
  if [ "$is_msys" -eq 1 ]; then
    root_norm="$(_norm_mpath "$root")"
    root_norm="${root_norm%/}"
    case "$tp_norm" in
      /*|[A-Za-z]:/*)
        local tp_cmp root_low tp_low
        tp_cmp="$(_norm_mpath "$tp_norm")"
        tp_cmp="${tp_cmp%/}"
        root_low="$(printf '%s' "$root_norm" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
        tp_low="$(printf '%s' "$tp_cmp" | LC_ALL=C tr '[:upper:]' '[:lower:]')"
        case "$tp_low" in
          "$root_low"/*) tasks_rel="${tp_cmp:${#root_norm}+1}" ;;
          *) tasks_rel="$tp_cmp" ;;
        esac
        ;;
      *)
        tasks_rel="$tp_norm"
        while [ "${tasks_rel#./}" != "$tasks_rel" ]; do
          tasks_rel="${tasks_rel#./}"
        done
        ;;
    esac
  else
    root_norm="${root%/}"
    case "$tp_norm" in
      "$root_norm"/*) tasks_rel="${tp_norm#"$root_norm"/}" ;;
      /*|[A-Za-z]:/*) tasks_rel="$tp_norm" ;;
      *)
        tasks_rel="$tp_norm"
        while [ "${tasks_rel#./}" != "$tasks_rel" ]; do
          tasks_rel="${tasks_rel#./}"
        done
        ;;
    esac
  fi
  if [ -n "$tasks_rel" ]; then
    case "$tasks_rel" in
      /*|[A-Za-z]:/*|..|../*) tasks_can_exclude=0 ;;
      *) tasks_can_exclude=1 ;;
    esac
  fi

  local snap_excl fingerprint head_sha="" diff_wt_sha="" diff_idx_sha=""
  if ! snap_excl="$(wave_review_snapshot --exclude-tasks "$base_sha" "$tasks_path" ${wave_files[@]+"${wave_files[@]}"})"; then
    echo "Error: wave_review_snapshot failed." >&2
    return 1
  fi
  if command -v sha256sum >/dev/null 2>&1; then
    fingerprint="$(printf '%s' "$snap_excl" | sha256sum | sed 's/^\\//; s/ .*//')"
  else
    fingerprint="$(printf '%s' "$snap_excl" | shasum -a 256 | awk '{print $1}')"
  fi

  if [ "$in_git" -eq 1 ]; then
    if git -C "$root" rev-parse --verify --quiet HEAD >/dev/null 2>&1; then
      if ! head_sha="$(git -C "$root" rev-parse HEAD)"; then
        echo "Error: git rev-parse HEAD failed." >&2
        return 1
      fi
    else
      head_sha="UNBORN"
    fi
    local diff_args=()
    if [ "$tasks_can_exclude" -eq 1 ]; then
      diff_args=(-- . ":(exclude)${tasks_rel}")
    fi
    local tmp_diff
    if ! tmp_diff="$(mktemp)"; then
      echo "Error: mktemp failed." >&2
      return 1
    fi
    if ! git -C "$root" diff --no-color ${diff_args[@]+"${diff_args[@]}"} > "$tmp_diff"; then
      rm -f "$tmp_diff"
      echo "Error: git diff failed." >&2
      return 1
    fi
    if command -v sha256sum >/dev/null 2>&1; then
      diff_wt_sha="$(sha256sum < "$tmp_diff" | sed 's/^\\//; s/ .*//')"
    else
      diff_wt_sha="$(shasum -a 256 < "$tmp_diff" | awk '{print $1}')"
    fi
    if ! git -C "$root" diff --cached --no-color ${diff_args[@]+"${diff_args[@]}"} > "$tmp_diff"; then
      rm -f "$tmp_diff"
      echo "Error: git diff --cached failed." >&2
      return 1
    fi
    if command -v sha256sum >/dev/null 2>&1; then
      diff_idx_sha="$(sha256sum < "$tmp_diff" | sed 's/^\\//; s/ .*//')"
    else
      diff_idx_sha="$(shasum -a 256 < "$tmp_diff" | awk '{print $1}')"
    fi
    rm -f "$tmp_diff"
  fi

  local files_blob=""
  if [ "$in_git" -eq 1 ]; then
    if ! files_blob="$(
      cd "$root" || exit 1
      {
        git -c core.quotepath=false diff --name-only -z || exit 1
        git -c core.quotepath=false diff --cached --name-only -z || exit 1
        git -c core.quotepath=false ls-files --others --exclude-standard -z || exit 1
        for wf in ${wave_files[@]+"${wave_files[@]}"}; do
          [ -n "$wf" ] && printf '%s\0' "$wf"
        done
      } | tr '\0' '\n' | sed 's|\\|/|g; s|^\./||' | awk -v ex="$tasks_can_exclude" -v tr="$tasks_rel" -v ci="$is_msys" 'BEGIN{tl=tolower(tr)} NF && !(ex == 1 && tr != "" && (ci == 1 ? tolower($0) == tl : $0 == tr)) && !seen[$0]++' | LC_ALL=C sort
    )"; then
      echo "Error: failed to enumerate files in git repo." >&2
      return 1
    fi
  else
    files_blob="$(
      {
        printf '%s\n' "$snap_excl" | sed -n 's/^FILE|\([^|]*\)|.*/\1/p'
        for wf in ${wave_files[@]+"${wave_files[@]}"}; do
          [ -n "$wf" ] && printf '%s\n' "$wf" | sed 's|\\|/|g; s|^\./||'
        done
      } | awk -v ex="$tasks_can_exclude" -v tr="$tasks_rel" -v ci="$is_msys" 'BEGIN{tl=tolower(tr)} NF && !(ex == 1 && tr != "" && (ci == 1 ? tolower($0) == tl : $0 == tr)) && !seen[$0]++' | LC_ALL=C sort
    )"
  fi

  local rt
  if ! rt="$(_speckit_json_runtime)"; then
    return 1
  fi
  if [ "$rt" = "node" ]; then
    local root_js="$root"
    command -v cygpath >/dev/null 2>&1 && root_js="$(cygpath -w "$root")"
    if ! node - "$root_js" "$in_git" "$head_sha" "$fingerprint" "$diff_wt_sha" "$diff_idx_sha" "$tasks_can_exclude" "$tasks_rel" "$files_blob" ${wave_files[@]+"${wave_files[@]}"} <<'JS'
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
const [root, inGitStr, headSha, fp, dWt, dIdx, exStr, tasksRel, filesBlob, ...rawWaveFiles] = process.argv.slice(2);
const inGit = inGitStr === "1";
const ex = exStr === "1";
const isWin = process.platform === "win32";
const norm = (p) => p.replace(/\\/g, "/").replace(/^(\.\/)+/, "");
const eqPath = (a, b) => (isWin ? a.toLowerCase() === b.toLowerCase() : a === b);
const waveSet = new Set();
for (const wf of rawWaveFiles) {
  if (!wf) continue;
  const n = norm(wf);
  if (ex && eqPath(n, tasksRel)) continue;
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
    then
      echo "Error: node failed in capture_verified_trace." >&2
      return 1
    fi
  else
    local root_py="$root"
    if command -v cygpath >/dev/null 2>&1 && "$rt" -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' 2>/dev/null; then
      root_py="$(cygpath -w "$root")"
    fi
    if ! "$rt" - "$root_py" "$in_git" "$head_sha" "$fingerprint" "$diff_wt_sha" "$diff_idx_sha" "$tasks_can_exclude" "$tasks_rel" "$files_blob" ${wave_files[@]+"${wave_files[@]}"} <<'PY'
import hashlib, json, os, sys
root, in_git_s, head_sha, fp, d_wt, d_idx, ex_s, tasks_rel, files_blob, *raw_wf = sys.argv[1:]
in_git = (in_git_s == "1")
ex = (ex_s == "1")
is_win = (sys.platform == "win32")
def norm(p):
    p = p.replace("\\", "/")
    while p.startswith("./"):
        p = p[2:]
    return p
def eq_path(a, b):
    return a.lower() == b.lower() if is_win else a == b
wave_files = sorted({norm(w) for w in raw_wf if w and not (ex and eq_path(norm(w), tasks_rel))})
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
    then
      echo "Error: python failed in capture_verified_trace." >&2
      return 1
    fi
  fi
}

verify_verified_trace() {
  local state_path="$1"
  local wave_id="$2"
  local tasks_path="$3"

  if [ -z "$state_path" ] || [ ! -f "$state_path" ]; then
    echo "Error: State file not found: $state_path" >&2
    return 2
  fi
  if [ -z "$wave_id" ]; then
    echo "Error: wave_id is required." >&2
    return 2
  fi

  local rt state_arg="$state_path"
  if ! rt="$(_speckit_json_runtime)"; then
    return 2
  fi
  if [ "$rt" = "node" ]; then
    command -v cygpath >/dev/null 2>&1 && state_arg="$(cygpath -w "$state_path")"
  elif command -v cygpath >/dev/null 2>&1 && "$rt" -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' 2>/dev/null; then
    state_arg="$(cygpath -w "$state_path")"
  fi

  local meta=""
  if [ "$rt" = "node" ]; then
    if ! meta="$(node - "$state_arg" "$wave_id" <<'JS'
const fs = require("fs");
const st = JSON.parse(fs.readFileSync(process.argv[2], "utf8").replace(/^\uFEFF/, ""));
const w = (st.waves || []).find((x) => x.wave_id === process.argv[3]);
if (!w) { console.error("Wave not found: " + process.argv[3]); process.exit(2); }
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
    then
      return 2
    fi
  else
    if ! meta="$("$rt" - "$state_arg" "$wave_id" <<'PY'
import json, sys
with open(sys.argv[1], "r", encoding="utf-8-sig") as fh:
    st = json.load(fh)
w = next((x for x in st.get("waves", []) if x.get("wave_id") == sys.argv[2]), None)
if w is None:
    print(f"Wave not found: {sys.argv[2]}", file=sys.stderr)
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
    then
      return 2
    fi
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
  done <<EOF
$meta
EOF

  local in_git=0 root=""
  if [ "$(git rev-parse --is-inside-work-tree 2>/dev/null || true)" = "true" ]; then
    in_git=1
    if ! root="$(git rev-parse --show-toplevel)"; then
      echo "Error: git rev-parse --show-toplevel failed." >&2
      return 2
    fi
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
        local cmp_res=""
        if ! cmp_res="$(node - "$state_arg" "$wave_id" "$root_chk" "$in_git" "$cur_trace" <<'JS'
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
const [sp, wid, root, inGitStr, curJson] = process.argv.slice(2);
const st = JSON.parse(fs.readFileSync(sp, "utf8").replace(/^\uFEFF/, ""));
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
        then
          return 2
        fi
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
        local cmp_res=""
        if ! cmp_res="$("$rt" - "$state_arg" "$wave_id" "$root_chk" "$in_git" "$cur_trace" <<'PY'
import hashlib, json, os, sys
sp, wid, root, in_git_s, cur_json = sys.argv[1:]
with open(sp, "r", encoding="utf-8-sig") as fh:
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
        then
          return 2
        fi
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

  local chk_json="" rc=0
  chk_json="$(verify_verified_trace "$state_path" "$wave_id" "$tasks_path")" || rc=$?
  if [ "$rc" -eq 0 ]; then
    printf '%s\n' "$chk_json"
    return 0
  fi
  if [ "$rc" -ne 1 ] || [ -z "$chk_json" ]; then
    return 1
  fi

  local rt state_arg="$state_path"
  if ! rt="$(_speckit_json_runtime)"; then
    return 1
  fi
  if [ "$rt" = "node" ]; then
    command -v cygpath >/dev/null 2>&1 && state_arg="$(cygpath -w "$state_path")"
  elif command -v cygpath >/dev/null 2>&1 && "$rt" -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' 2>/dev/null; then
    state_arg="$(cygpath -w "$state_path")"
  fi

  local rec_meta=""
  if [ "$rt" = "node" ]; then
    if ! rec_meta="$(node - "$state_arg" "$wave_id" "$chk_json" <<'JS'
const fs = require("fs");
const [sp, wid, chkStr] = process.argv.slice(2);
const chk = JSON.parse(chkStr);
const st = JSON.parse(fs.readFileSync(sp, "utf8").replace(/^\uFEFF/, ""));
const w = (st.waves || []).find((x) => x.wave_id === wid);
if (!w) process.exit(2);
console.log(chk.downgrade_status || "integrated");
console.log(w.base_sha || "");
const iw = new Set(w.integrated_workers || []);
for (const b of (w.worker_branches || [])) {
  if (b && iw.has(b)) console.log(b);
}
JS
)"
    then
      echo "Error: failed to read wave metadata in resolve_verified_resume." >&2
      return 1
    fi
  else
    if ! rec_meta="$("$rt" - "$state_arg" "$wave_id" "$chk_json" <<'PY'
import json, sys
sp, wid, chk_str = sys.argv[1:]
chk = json.loads(chk_str)
with open(sp, "r", encoding="utf-8-sig") as fh:
    st = json.load(fh)
w = next((x for x in st.get("waves", []) if x.get("wave_id") == wid), None)
if w is None:
    sys.exit(2)
print(chk.get("downgrade_status") or "integrated")
print(w.get("base_sha") or "")
iw = set(w.get("integrated_workers") or [])
for b in (w.get("worker_branches") or []):
    if b and b in iw:
        print(b)
PY
)"
    then
      echo "Error: failed to read wave metadata in resolve_verified_resume." >&2
      return 1
    fi
  fi
  rec_meta="$(printf '%s\n' "$rec_meta" | tr -d '\r')"

  local downgrade_status="" base_sha=""
  local idx=0 line=""
  local cand_branches=()
  while IFS= read -r line; do
    idx=$((idx + 1))
    if [ "$idx" -eq 1 ]; then
      downgrade_status="$line"
    elif [ "$idx" -eq 2 ]; then
      base_sha="$line"
    elif [ -n "$line" ]; then
      cand_branches+=("$line")
    fi
  done <<EOF
$rec_meta
EOF

  local is_dispatched=0 reconciled_records=""
  if [ "$downgrade_status" = "dispatched" ]; then
    is_dispatched=1
    if [ "$(git rev-parse --is-inside-work-tree 2>/dev/null || true)" = "true" ]; then
      local rec_root=""
      if rec_root="$(git rev-parse --show-toplevel 2>/dev/null)" && git -C "$rec_root" rev-parse --verify --quiet HEAD >/dev/null 2>&1; then
        local base_ok=1
        if [ -n "$base_sha" ]; then
          if ! git -C "$rec_root" rev-parse --verify --quiet "${base_sha}^{commit}" >/dev/null 2>&1; then
            base_ok=0
          fi
        fi
        if [ "$base_ok" -eq 1 ]; then
          local seen_branches=$'\n'
          local branch=""
          for branch in ${cand_branches[@]+"${cand_branches[@]}"}; do
            case "$seen_branches" in
              *$'\n'"$branch"$'\n'*) continue ;;
            esac
            seen_branches="${seen_branches}${branch}"$'\n'
            if ! git -C "$rec_root" rev-parse --verify --quiet "${branch}^{commit}" >/dev/null 2>&1; then
              continue
            fi
            local br_commits=""
            if [ -n "$base_sha" ]; then
              if ! br_commits="$(git -C "$rec_root" rev-list --reverse "${base_sha}..${branch}" 2>/dev/null)"; then
                continue
              fi
            else
              if ! br_commits="$(git -C "$rec_root" rev-list --reverse "${branch}" 2>/dev/null)"; then
                continue
              fi
            fi

            local all_applied=0
            if git -C "$rec_root" merge-base --is-ancestor "$branch" HEAD >/dev/null 2>&1; then
              all_applied=1
            else
              local ch_out="" ch_ok=0
              if [ -n "$base_sha" ]; then
                if ch_out="$(git -C "$rec_root" cherry -v HEAD "$branch" "$base_sha" 2>/dev/null)"; then ch_ok=1; fi
              else
                if ch_out="$(git -C "$rec_root" cherry -v HEAD "$branch" 2>/dev/null)"; then ch_ok=1; fi
              fi
              if [ "$ch_ok" -eq 1 ]; then
                local has_plus=0 minus_shas="" ch_line=""
                while IFS= read -r ch_line; do
                  case "$ch_line" in
                    "+ "*)
                      local psha="${ch_line#+ }"
                      psha="${psha%% *}"
                      if [ -n "$psha" ]; then
                        local tmp_p_chk="" p_pi="" p_pid=""
                        if ! tmp_p_chk="$(mktemp)"; then
                          has_plus=1
                          break
                        fi
                        if ! git -C "$rec_root" -c diff.noprefix=false -c diff.mnemonicPrefix=false -c core.quotepath=false diff-tree --root -p --no-renames --no-ext-diff --no-color --binary "$psha" > "$tmp_p_chk" 2>/dev/null; then
                          rm -f "$tmp_p_chk"
                          has_plus=1
                          break
                        fi
                        if ! p_pi="$(git patch-id --verbatim < "$tmp_p_chk" 2>/dev/null)"; then
                          rm -f "$tmp_p_chk"
                          has_plus=1
                          break
                        fi
                        rm -f "$tmp_p_chk"
                        p_pid="${p_pi%% *}"
                        if [ -n "$p_pid" ]; then
                          has_plus=1
                          break
                        fi
                      fi
                      ;;
                    "- "*)
                      local msha="${ch_line#- }"
                      msha="${msha%% *}"
                      [ -n "$msha" ] && minus_shas="${minus_shas}${msha}"$'\n'
                      ;;
                  esac
                done <<EOF
$ch_out
EOF
                if [ "$has_plus" -eq 0 ]; then
                  if [ -z "$minus_shas" ]; then
                    all_applied=1
                  else
                    local head_pids=$'\n' head_ok=1 rev_list_out="" tmp_p=""
                    if ! rev_list_out="$(git -C "$rec_root" rev-list --no-merges "${branch}..HEAD" 2>/dev/null)"; then
                      head_ok=0
                    elif [ -n "$rev_list_out" ]; then
                      if ! tmp_p="$(mktemp)"; then
                        head_ok=0
                      else
                        if ! printf '%s\n' "$rev_list_out" | git -C "$rec_root" -c diff.noprefix=false -c diff.mnemonicPrefix=false -c core.quotepath=false diff-tree --stdin --root -p --no-renames --no-ext-diff --no-color --binary > "$tmp_p" 2>/dev/null; then
                          head_ok=0
                        else
                          local pi_out="" pi_line=""
                          if ! pi_out="$(git patch-id --verbatim < "$tmp_p" 2>/dev/null)"; then
                            head_ok=0
                          else
                            while IFS= read -r pi_line; do
                              local pid="${pi_line%% *}"
                              [ -n "$pid" ] && head_pids="${head_pids}${pid}"$'\n'
                            done <<EOF
$pi_out
EOF
                          fi
                        fi
                        rm -f "$tmp_p"
                      fi
                    fi

                    if [ "$head_ok" -eq 1 ]; then
                      all_applied=1
                      local msha=""
                      while IFS= read -r msha; do
                        [ -n "$msha" ] || continue
                        local tmp_m="" m_pi="" m_pid=""
                        if ! tmp_m="$(mktemp)"; then
                          all_applied=0; break
                        fi
                        if ! git -C "$rec_root" -c diff.noprefix=false -c diff.mnemonicPrefix=false -c core.quotepath=false diff-tree --root -p --no-renames --no-ext-diff --no-color --binary "$msha" > "$tmp_m" 2>/dev/null; then
                          rm -f "$tmp_m"; all_applied=0; break
                        fi
                        if ! m_pi="$(git patch-id --verbatim < "$tmp_m" 2>/dev/null)"; then
                          rm -f "$tmp_m"; all_applied=0; break
                        fi
                        rm -f "$tmp_m"
                        m_pid="${m_pi%% *}"
                        if [ -n "$m_pid" ]; then
                          case "$head_pids" in
                            *$'\n'"$m_pid"$'\n'*) ;;
                            *) all_applied=0; break ;;
                          esac
                        fi
                      done <<EOF
$minus_shas
EOF
                    fi
                  fi
                fi
              fi
            fi

            if [ "$all_applied" -eq 1 ]; then
              local csv="" c=""
              while IFS= read -r c; do
                [ -n "$c" ] || continue
                if [ -z "$csv" ]; then csv="$c"; else csv="${csv},${c}"; fi
              done <<EOF
$br_commits
EOF
              reconciled_records="${reconciled_records}${branch}"$'\t'"${csv}"$'\n'
            fi
          done
        fi
      fi
    fi
  fi

  local now_utc
  now_utc="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  if [ "$rt" = "node" ]; then
    if ! node - "$state_arg" "$wave_id" "$chk_json" "$now_utc" "$is_dispatched" "$reconciled_records" <<'JS'
const fs = require("fs");
const [sp, wid, chkStr, nowUtc, isDispStr, recStr] = process.argv.slice(2);
const chk = JSON.parse(chkStr);
const st = JSON.parse(fs.readFileSync(sp, "utf8").replace(/^\uFEFF/, ""));
const w = st.waves.find((x) => x.wave_id === wid);
w.verified_head_sha = null;
w.verified_fingerprint = null;
w.verified_uncommitted = null;
w.status = chk.downgrade_status;
if (isDispStr === "1") {
  w.integrated_sha = null;
  w.integrated_workers = [];
  w.worker_commits = {};
  for (const line of recStr.split(/\r?\n/)) {
    if (!line) continue;
    const tab = line.indexOf("\t");
    if (tab <= 0) continue;
    const br = line.slice(0, tab);
    const csv = line.slice(tab + 1);
    w.integrated_workers.push(br);
    w.worker_commits[br] = csv ? csv.split(",").filter(Boolean) : [];
  }
}
w.updated_at = nowUtc;
st.updated_at = nowUtc;
fs.writeFileSync(sp, JSON.stringify(st, null, 2) + "\n", "utf8");
console.log(JSON.stringify({ valid: false, reason: chk.reason, action: "downgraded", status: w.status }));
JS
    then
      echo "Error: node failed updating state in resolve_verified_resume." >&2
      return 1
    fi
  else
    if ! "$rt" - "$state_arg" "$wave_id" "$chk_json" "$now_utc" "$is_dispatched" "$reconciled_records" <<'PY'
import json, sys
sp, wid, chk_str, now_utc, is_disp_s, rec_str = sys.argv[1:]
chk = json.loads(chk_str)
with open(sp, "r", encoding="utf-8-sig") as fh:
    st = json.load(fh)
w = next(x for x in st["waves"] if x["wave_id"] == wid)
w["verified_head_sha"] = None
w["verified_fingerprint"] = None
w["verified_uncommitted"] = None
w["status"] = chk["downgrade_status"]
if is_disp_s == "1":
    w["integrated_sha"] = None
    w["integrated_workers"] = []
    w["worker_commits"] = {}
    for line in rec_str.splitlines():
        if not line or "\t" not in line:
            continue
        br, csv = line.split("\t", 1)
        if not br:
            continue
        w["integrated_workers"].append(br)
        w["worker_commits"][br] = [c for c in csv.split(",") if c]
w["updated_at"] = now_utc
st["updated_at"] = now_utc
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
    fh.write("\n")
print(json.dumps({"valid": False, "reason": chk["reason"], "action": "downgraded", "status": w["status"]}))
PY
    then
      echo "Error: python failed updating state in resolve_verified_resume." >&2
      return 1
    fi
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
- **Optional `impact-report.md` `[P]` Dependency Collision Wave Sequencing**: When `FEATURE_DIR/impact-report.md` exists on disk (tool-neutral and strictly optional), inspect its `Parallel [P] Task Dependency Collisions` table before dispatching Waves `2..K`. If two open `- [ ]` `[P]` tasks in the same phase share a direct code-graph dependency edge (`same_file`, `calls`, `imports`, `inherits`, `implements`, or mutual `reverse_call`), do **not** run them concurrently in separate workers of the same wave even if their file paths are disjoint: either place the provider/callee task in Wave `w` and the consumer/caller task in Wave `w + 1`, or assign both coupled tasks to a single sequential `speckit-worker` brief. When `FEATURE_DIR/graph-context.md` exists, pass relevant `Reuse Map` touchpoints in worker briefs so parallel workers reuse existing utilities instead of duplicating helpers.
- **Pros**: Works in both Git and non-Git directories (including unborn Git repos), zero branch/merge overhead, works identically on every AI provider.

### Tier 2 (When Parallel Workers Need Separate Working Trees): Isolated Branch / Worktree Mode
- **Prerequisite**: `git rev-parse --is-inside-work-tree` is `true`, `git rev-parse --verify HEAD` succeeds (committed Git repo), AND the working tree has a **clean baseline** (`git status --porcelain` empty after `.gitignore` preflight; if optional local `graphify-out/` exists and is unignored, warn the user to add `graphify-out/` to `.gitignore` first). Never use isolated worktree/branch modes in non-Git folders, unborn repos, or dirty working trees.
- **Choosing `"branch"` vs `"share"`**:
  - **`"branch"` / `git worktree` (Recommended Cross-Provider Standard)**: Creates a genuinely isolated branch/clone working tree (`Workspace: "branch"` in Antigravity, `isolation: "worktree"` in Claude Code, or `git worktree add` in CLI agents). Unambiguous across all providers and safe even when build/test runners touch `.git` hooks or lockfiles.
  - *(Antigravity-specific note on `"share"`)*: In Google Antigravity's `invoke_subagent` / `swarm` tools, `"inherit"` shares the working tree, whereas `"share"` creates a separate working copy backed by the parent's `.git` object store (like `git worktree` / `hg share`). However, because other AI ecosystems use the word "share" to mean shared directory, **prefer `"branch"` (or explicit `git worktree`) in cross-provider workflows** whenever full filesystem isolation is required.
- **Mandatory Merge-Before-Review Protocol (CRITICAL)**:
  0. **Anchor & State Write**: Before creating worker branches/worktrees, capture `WAVE_BASE_SHA=$(git rev-parse HEAD)` and persist the wave (`base_sha: WAVE_BASE_SHA`, `integrated_sha: null`, `status: "dispatched"`, `wave_files: [...]`, `worker_commits: {}`, `integrated_workers: []`, `verified_head_sha: null`, `verified_fingerprint: null`, `verified_uncommitted: null`) in `.specify/.team-implement-state.json`.
  1. Each isolated worker commits its completed task slice to its worker branch before returning.
  2. **Integrate FIRST (Per-Worker Checkpoints & Idempotency Guard)**: The Orchestrator integrates each worker's isolated branch one-by-one into the target working tree FIRST using `Invoke-WaveWorkerIntegration` / `integrate_wave_workers` (§ 4.4) — checking **both** `git merge-base --is-ancestor <branch> HEAD` and `git cherry -v HEAD <branch> [<base_sha>]` against current `HEAD` for every branch in `wave.worker_branches` (verifying `- <sha>` commits via verbatim whitespace-preserving `git patch-id --verbatim` before skipping, skipping `cherry-pick` completely when zero unapplied commits exist, and halting with failing SHA + conflicted files on error without setting `integrated`), **immediately persisting `integrated_workers` and `worker_commits` to `.specify/.team-implement-state.json` after EACH worker succeeds**, and finally capturing `INTEGRATED_SHA=$(git rev-parse HEAD)` with `status: "integrated"`.
  3. **Review Integrated Diff with SHA-256 Guard**: **Only AFTER integration** does `speckit-reviewer` run against the unified workspace using `git diff <WAVE_BASE_SHA> HEAD` (plus working-tree `git diff` / `git ls-files --others --exclude-standard` if any uncommitted files remain). Capture pre/post SHA-256 snapshots around `speckit-reviewer`. Keep `WAVE_BASE_SHA` pinned across up to 3 fix rounds (updating `integrated_sha` after each fix re-integration). On `[PASS]` + clean SHA-256 verification, capture the verified trace via `Get-WaveVerifiedTrace` / `capture_verified_trace` (`-ExcludeTasks` / `--exclude-tasks`) and persist `wave_files`, `verified_head_sha`, `verified_fingerprint`, and `verified_uncommitted` alongside `status: "verified"`.
  4. **Checkpoint & Safe Cleanup**: Mark `- [X]` for `wave.task_ids` in `tasks.md`. Ensure the Orchestrator shell cwd is outside `.specify/.worktrees/` (preventing Windows `Permission denied` folder locks), remove temporary worker worktrees/branches (`git worktree remove` / `git branch -d` or `-D`), and transition wave `status` to `"completed"`.

---

## 4. Resumable Wave State (`.specify/.team-implement-state.json`) & `.gitignore` Preflight

### 4.1 `.gitignore` Preflight (Mandatory in Git Repos)
Run **before** writing `.specify/.team-implement-state.json` or creating `.specify/.worktrees/` so runtime metadata is never committed and never surfaces in `git ls-files --others --exclude-standard`. Both snippets untrack previously tracked paths (`git ls-files --error-unmatch` / `git rm -r --cached --ignore-unmatch`), check `git check-ignore -q` **before** appending to `.gitignore` (so repos that already ignore `.specify/` via a broader rule do not get redundant lines), handle missing `.gitignore` and missing EOF trailing newline (`\n`), and re-verify with `git check-ignore -q`:

- **PowerShell (`pwsh` 7+ recommended; Windows PowerShell 5.1 compatible)**:
  ```powershell
  $psiTop = New-Object System.Diagnostics.ProcessStartInfo
  $psiTop.FileName = 'git'
  $psiTop.Arguments = 'rev-parse --show-toplevel'
  $psiTop.WorkingDirectory = (Get-Location).ProviderPath
  $psiTop.RedirectStandardOutput = $true
  $psiTop.RedirectStandardError = $true
  $psiTop.UseShellExecute = $false
  $psiTop.CreateNoWindow = $true
  $inGit = $false
  $repoRoot = ''
  $pTop = $null; $msTop = $null
  try {
      $pTop = [System.Diagnostics.Process]::Start($psiTop)
      $msTop = New-Object System.IO.MemoryStream
      $outTop = $pTop.StandardOutput.BaseStream.CopyToAsync($msTop)
      $errTop = $pTop.StandardError.ReadToEndAsync()
      $outTop.Wait(); [void]$errTop.GetAwaiter().GetResult(); $pTop.WaitForExit()
      $topStr = [System.Text.Encoding]::UTF8.GetString($msTop.ToArray()).Trim()
      if ($pTop.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($topStr)) {
          $repoRoot = [System.IO.Path]::GetFullPath($topStr)
          $inGit = $true
      }
  } catch { $inGit = $false }
  finally { if ($msTop) { $msTop.Dispose() }; if ($pTop) { $pTop.Dispose() } }
  if ($inGit) {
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
          bom="$(printf '\357\273\277')"
          if ! LC_ALL=C sed "1s/^${bom}//" .gitignore | tr -d '\r' | grep -qxF -- "$entry"; then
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
  "version": "1.6.10",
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
       - To **`"dispatched"`** (clearing `integrated_sha` to `null` and reconciling `integrated_workers` / `worker_commits` against current `HEAD`) if `isolation_mode == "branch"` and `integrated_sha` is missing or not an ancestor of `HEAD` (`git merge-base --is-ancestor`).
       - Otherwise to **`"integrated"`** (so `speckit-reviewer` re-audits `<base_sha>..HEAD` + working tree/untracked files before `[X]` can be marked).
   - **`"integrated"`**: **DO NOT** re-dispatch workers or recreate worker branches/worktrees (even though `tasks.md` still has `- [ ]`). Restore `WAVE_BASE_SHA = wave.base_sha`; if non-null, verify `git cat-file -e "<base_sha>^{commit}"` succeeds; jump **directly** to `speckit-reviewer` on `git diff <base_sha> HEAD` (plus working-tree `git diff`, `git diff --cached`, and `git ls-files --others --exclude-standard` if `inherit` or dirty/unborn).
   - **`"dispatched"`**: Reconcile `tasks.md` (`- [ ]`), `wave.integrated_workers`, `wave.worker_commits`, working tree, and existing worker branches via `Invoke-WaveWorkerIntegration` / `integrate_wave_workers` (§ 4.4):
     - Validate `StatePath` and `WaveId` first; if an interrupted `CHERRY_PICK_HEAD` or `MERGE_HEAD` exists, verify its commit SHA(s) belong to `wave.worker_branches` AND unresolved conflicts remain (`git ls-files -u` and `git diff --name-only --diff-filter=U`) before running `--abort` (refusing to abort external user operations or staged conflict resolutions).
     - Always inspect every `<branch>` in `wave.worker_branches` against current `HEAD` using **both** `git merge-base --is-ancestor <branch> HEAD` and `git cherry -v HEAD <branch> [<base_sha>]`.
     - For `- <sha>` commits reported by `git cherry -v`, verify verbatim whitespace-preserving `git patch-id --verbatim` against `HEAD` (or empty diff) before skipping; cherry-pick any `+ <sha>` or verbatim-mismatched commits, halting immediately with failing SHA + conflicted files on error without marking `"integrated"`.
     - Persist `integrated_workers` and `worker_commits` immediately after EACH worker finishes, then re-run only unfinished tasks whose worker branches have neither integrated nor unapplied commits.
3. **Post-`/speckit-converge` or Partial Manual `[X]`**: Tasks already marked `[X]` in `tasks.md` are never re-dispatched; new `- [ ]` tasks not present in any wave are grouped into new appended waves.
4. **Empty Diff Guard**: In `inherit` mode, `DIFF_HEAD` may be empty while `DIFF_WT` / untracked files hold changes. In `branch` mode, if `git diff <WAVE_BASE_SHA> HEAD`, working-tree `git diff`, and `git ls-files --others --exclude-standard` are all empty, flag an empty wave instead of returning `[PASS]`.

### 4.4 Per-Worker Integration & Idempotency Helpers (R1–R4 — PS1 & Bash)

**PowerShell (`pwsh` 7+ recommended; Windows PowerShell 5.1 compatible — `Invoke-WaveWorkerIntegration`)**:
```powershell
function Invoke-WaveWorkerIntegration {
    param(
        [Parameter(Mandatory = $true)][string]$StatePath,
        [Parameter(Mandatory = $true)][string]$WaveId
    )
    function Set-WaveJsonProp {
        param($Obj, [string]$Name, $Value)
        Add-Member -InputObject $Obj -MemberType NoteProperty -Name $Name -Value $Value -Force
    }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    if ([string]::IsNullOrWhiteSpace($StatePath)) {
        throw "State file not found: $StatePath"
    }
    $stateFull = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($StatePath)
    if (-not (Test-Path -LiteralPath $stateFull -PathType Leaf)) {
        throw "State file not found: $StatePath"
    }
    if ([string]::IsNullOrWhiteSpace($WaveId)) {
        throw "WaveId is required"
    }
    $state = ([System.IO.File]::ReadAllText($stateFull, $utf8NoBom)).TrimStart([char]0xFEFF) | ConvertFrom-Json
    $wave = @($state.waves | Where-Object { $_.wave_id -eq $WaveId }) | Select-Object -First 1
    if ($null -eq $wave) { throw "Wave '$WaveId' not found in $StatePath" }

    function Invoke-IntProcessBytes {
        param(
            [string]$FileName,
            [string[]]$ArgList,
            [byte[]]$StdinBytes = $null,
            [string]$WorkDir = $repoRoot
        )
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $FileName
        $psi.Arguments = ($ArgList | ForEach-Object {
            if ($_ -eq '') { '""' }
            elseif ($_ -match '[\s"]') { '"' + ($_ -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' }
            else { $_ }
        }) -join ' '
        $psi.WorkingDirectory = $WorkDir
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.RedirectStandardInput = ($null -ne $StdinBytes)
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $p = $null
        $ms = $null
        try {
            $p = [System.Diagnostics.Process]::Start($psi)
            $ms = New-Object System.IO.MemoryStream
            $stdoutTask = $p.StandardOutput.BaseStream.CopyToAsync($ms)
            $stderrTask = $p.StandardError.ReadToEndAsync()
            if ($null -ne $StdinBytes) {
                if ($StdinBytes.Length -gt 0) {
                    $p.StandardInput.BaseStream.Write($StdinBytes, 0, $StdinBytes.Length)
                }
                $p.StandardInput.BaseStream.Close()
            }
            $stdoutTask.Wait()
            $stderrText = $stderrTask.GetAwaiter().GetResult()
            $p.WaitForExit()
            return [PSCustomObject]@{
                ExitCode = $p.ExitCode
                StdoutBytes = $ms.ToArray()
                Stderr = $stderrText
            }
        } catch {
            return [PSCustomObject]@{
                ExitCode = 1
                StdoutBytes = [byte[]]@()
                Stderr = $_.Exception.Message
            }
        } finally {
            if ($ms) { $ms.Dispose() }
            if ($p) { $p.Dispose() }
        }
    }

    $topRes = Invoke-IntProcessBytes -FileName 'git' -ArgList @('rev-parse', '--show-toplevel') -WorkDir (Get-Location).ProviderPath
    $repoRootTxt = [System.Text.Encoding]::UTF8.GetString($topRes.StdoutBytes).Trim()
    $rootOk = ($topRes.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($repoRootTxt))
    $dirOk = $false
    $gitDirRaw = ''
    if ($rootOk) {
        $repoRoot = [System.IO.Path]::GetFullPath($repoRootTxt)
        $gdRes = Invoke-IntProcessBytes -FileName 'git' -ArgList @('rev-parse', '--git-dir') -WorkDir $repoRoot
        $gitDirRaw = [System.Text.Encoding]::UTF8.GetString($gdRes.StdoutBytes).Trim()
        $dirOk = ($gdRes.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($gitDirRaw))
    }
    if (-not $rootOk -or -not $dirOk) { throw "Unable to resolve Git repository root or .git directory" }

    $gitDir = if ([System.IO.Path]::IsPathRooted($gitDirRaw)) { $gitDirRaw } else { Join-Path $repoRoot $gitDirRaw }

    $baseSha = $wave.base_sha

    $pendingHeads = @()
    foreach ($hn in @('CHERRY_PICK_HEAD', 'MERGE_HEAD')) {
        $hp = Join-Path $gitDir $hn
        if (Test-Path -LiteralPath $hp -PathType Leaf) {
            $pendingHeads += [PSCustomObject]@{ Name = $hn; Path = $hp }
        }
    }
    if ($pendingHeads.Count -gt 0) {
        $waveCommitSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($wb in @($wave.worker_branches)) {
            if ([string]::IsNullOrWhiteSpace($wb)) { continue }
            $prevWbEap = $ErrorActionPreference
            $ErrorActionPreference = 'Continue'
            try {
                git -C $repoRoot rev-parse --verify --quiet ($wb + '^{commit}') 2>$null | Out-Null
                $wbExists = ($LASTEXITCODE -eq 0)
                if ($wbExists) {
                    $wbCommits = if ($baseSha) {
                        @(git -C $repoRoot rev-list "$baseSha..$wb" 2>$null)
                    } else {
                        @(git -C $repoRoot rev-list $wb 2>$null)
                    }
                    $wbRlOk = ($LASTEXITCODE -eq 0)
                } else {
                    $wbCommits = @()
                    $wbRlOk = $true
                }
            } finally { $ErrorActionPreference = $prevWbEap }
            if (-not $wbRlOk) {
                throw "In-progress Git operation detected, and failed to inspect commits for wave branch '$wb'; refusing to --abort."
            }
            foreach ($wc in $wbCommits) {
                if (-not [string]::IsNullOrWhiteSpace($wc)) { [void]$waveCommitSet.Add($wc.Trim()) }
            }
        }

        foreach ($ph in $pendingHeads) {
            $headLines = @([System.IO.File]::ReadAllLines($ph.Path, $utf8NoBom) | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
            if ($headLines.Count -eq 0) {
                throw "In-progress $($ph.Name) is empty; refusing to --abort user Git operation."
            }
            foreach ($rawSha in $headLines) {
                $prevShaEap = $ErrorActionPreference
                $ErrorActionPreference = 'Continue'
                try {
                    $resolvedSha = (git -C $repoRoot rev-parse --verify --quiet ($rawSha + '^{commit}') 2>$null)
                    $shaOk = ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($resolvedSha))
                } finally { $ErrorActionPreference = $prevShaEap }
                if (-not $shaOk) {
                    throw "In-progress $($ph.Name) references invalid commit '$rawSha'; refusing to --abort."
                }
                $resolvedSha = $resolvedSha.Trim()
                if (-not $waveCommitSet.Contains($resolvedSha)) {
                    throw "In-progress $($ph.Name) ($resolvedSha) does not belong to wave '$WaveId' worker branches; refusing to --abort external Git operation."
                }
            }
        }

        $prevConfEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            $lsUnmerged = @(git -C $repoRoot ls-files -u 2>$null | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $lsOk = ($LASTEXITCODE -eq 0)
            $diffUnmerged = @(git -C $repoRoot -c core.quotepath=false diff --name-only --diff-filter=U 2>$null | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $diffOk = ($LASTEXITCODE -eq 0)
        } finally { $ErrorActionPreference = $prevConfEap }
        if (-not $lsOk -or -not $diffOk) {
            throw "Failed to inspect unresolved conflicts during in-progress Git operation; refusing to --abort."
        }
        if ($lsUnmerged.Count -eq 0 -or $diffUnmerged.Count -eq 0) {
            throw "In-progress Git operation for wave '$WaveId' has no remaining unresolved conflicts (already resolved/staged); refusing to --abort automatically."
        }

        $prevAbortEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            foreach ($ph in $pendingHeads) {
                if ($ph.Name -eq 'CHERRY_PICK_HEAD') {
                    git -C $repoRoot cherry-pick --abort 2>&1 | Out-Null
                    if ($LASTEXITCODE -ne 0) { throw "git cherry-pick --abort failed with exit code $LASTEXITCODE" }
                } elseif ($ph.Name -eq 'MERGE_HEAD') {
                    git -C $repoRoot merge --abort 2>&1 | Out-Null
                    if ($LASTEXITCODE -ne 0) { throw "git merge --abort failed with exit code $LASTEXITCODE" }
                }
            }
        } finally { $ErrorActionPreference = $prevAbortEap }
    }

    function Get-IntHeadVerbatimPatchIds {
        param([string]$Branch)
        $set = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        $rl = Invoke-IntProcessBytes -FileName 'git' -ArgList @('rev-list', '--no-merges', "$Branch..HEAD")
        if ($rl.ExitCode -ne 0) { throw "git rev-list --no-merges $Branch..HEAD failed: $($rl.Stderr)" }
        if ($rl.StdoutBytes.Length -eq 0) { return $set }
        $dt = Invoke-IntProcessBytes -FileName 'git' -ArgList @('-c', 'diff.noprefix=false', '-c', 'diff.mnemonicPrefix=false', '-c', 'core.quotepath=false', 'diff-tree', '--stdin', '--root', '-p', '--no-renames', '--no-ext-diff', '--no-color', '--binary') -StdinBytes $rl.StdoutBytes
        if ($dt.ExitCode -ne 0) { throw "git diff-tree --stdin failed: $($dt.Stderr)" }
        if ($dt.StdoutBytes.Length -eq 0) { return $set }
        $pi = Invoke-IntProcessBytes -FileName 'git' -ArgList @('patch-id', '--verbatim') -StdinBytes $dt.StdoutBytes
        if ($pi.ExitCode -ne 0) { throw "git patch-id --verbatim failed for HEAD history: $($pi.Stderr)" }
        $txt = [System.Text.Encoding]::UTF8.GetString($pi.StdoutBytes)
        foreach ($line in ($txt -split "`r?`n")) {
            $t = $line.Trim()
            if (-not [string]::IsNullOrWhiteSpace($t)) {
                $patchId = ($t -split '\s+')[0]
                if (-not [string]::IsNullOrWhiteSpace($patchId)) { [void]$set.Add($patchId) }
            }
        }
        return $set
    }

    function Get-IntCommitVerbatimPatchId {
        param([string]$CommitSha)
        $dt = Invoke-IntProcessBytes -FileName 'git' -ArgList @('-c', 'diff.noprefix=false', '-c', 'diff.mnemonicPrefix=false', '-c', 'core.quotepath=false', 'diff-tree', '--root', '-p', '--no-renames', '--no-ext-diff', '--no-color', '--binary', $CommitSha)
        if ($dt.ExitCode -ne 0) { throw "git diff-tree failed for $CommitSha`: $($dt.Stderr)" }
        if ($dt.StdoutBytes.Length -eq 0) { return '' }
        $pi = Invoke-IntProcessBytes -FileName 'git' -ArgList @('patch-id', '--verbatim') -StdinBytes $dt.StdoutBytes
        if ($pi.ExitCode -ne 0) { throw "git patch-id --verbatim failed for $CommitSha`: $($pi.Stderr)" }
        $txt = [System.Text.Encoding]::UTF8.GetString($pi.StdoutBytes).Trim()
        if ([string]::IsNullOrWhiteSpace($txt)) { return '' }
        $firstLine = ($txt -split "`r?`n")[0].Trim()
        return ($firstLine -split '\s+')[0]
    }

    $prevHeadEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $currentHead = (git -C $repoRoot rev-parse --verify HEAD 2>$null)
        $headOk = ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($currentHead))
    } finally { $ErrorActionPreference = $prevHeadEap }
    if (-not $headOk) { throw "Failed to resolve HEAD in $repoRoot" }
    $currentHead = $currentHead.Trim()

    $integratedList = New-Object System.Collections.Generic.List[string]
    if ($null -ne $wave.integrated_workers) {
        foreach ($iw in $wave.integrated_workers) {
            if (-not [string]::IsNullOrWhiteSpace($iw) -and -not $integratedList.Contains($iw)) {
                $integratedList.Add($iw)
            }
        }
    }
    if ($null -eq $wave.worker_commits) {
        Set-WaveJsonProp -Obj $wave -Name 'worker_commits' -Value ([PSCustomObject]@{})
    }

    $activeBranches = New-Object System.Collections.Generic.List[string]
    foreach ($branch in @($wave.worker_branches)) {
        if ([string]::IsNullOrWhiteSpace($branch)) { continue }
        if (-not $activeBranches.Contains($branch)) { $activeBranches.Add($branch) }

        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            git -C $repoRoot rev-parse --verify --quiet ($branch + '^{commit}') 2>$null | Out-Null
            $branchExists = ($LASTEXITCODE -eq 0)
        } finally { $ErrorActionPreference = $prevEap }
        if (-not $branchExists) { throw "Worker branch '$branch' not found during integration" }

        $prevRlEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            [string[]]$branchCommits = if ($baseSha) {
                @(git -C $repoRoot rev-list --reverse "$baseSha..$branch" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            } else {
                @(git -C $repoRoot rev-list --reverse $branch | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            }
            $rlOk = ($LASTEXITCODE -eq 0)
        } finally { $ErrorActionPreference = $prevRlEap }
        if (-not $rlOk) { throw "git rev-list failed for branch $branch" }

        $prevEap2 = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            git -C $repoRoot merge-base --is-ancestor $branch HEAD 2>$null | Out-Null
            $isAncestor = ($LASTEXITCODE -eq 0)
        } finally { $ErrorActionPreference = $prevEap2 }

        if (-not $isAncestor) {
            $cherryArgs = if ($baseSha) { @('-C', $repoRoot, 'cherry', '-v', 'HEAD', $branch, $baseSha) } else { @('-C', $repoRoot, 'cherry', '-v', 'HEAD', $branch) }
            $prevChEap = $ErrorActionPreference
            $ErrorActionPreference = 'Continue'
            try {
                $cherryLines = @(& git @cherryArgs)
                $chExit = $LASTEXITCODE
            } finally { $ErrorActionPreference = $prevChEap }
            if ($chExit -ne 0) { throw "git cherry failed for branch $branch" }

            $cherryEntries = New-Object System.Collections.Generic.List[object]
            $hasMinus = $false
            foreach ($line in $cherryLines) {
                if ($line -match '^([+-])\s+([0-9a-fA-F]+)\b') {
                    $sign = $Matches[1]
                    $sha = $Matches[2]
                    if ($sign -eq '-') { $hasMinus = $true }
                    $cherryEntries.Add([PSCustomObject]@{ Sign = $sign; Sha = $sha })
                }
            }

            $headVerbatimIds = $null
            if ($hasMinus) {
                $headVerbatimIds = Get-IntHeadVerbatimPatchIds -Branch $branch
            }

            $toPick = New-Object System.Collections.Generic.List[string]
            foreach ($entry in $cherryEntries) {
                $wPid = Get-IntCommitVerbatimPatchId -CommitSha $entry.Sha
                if ([string]::IsNullOrWhiteSpace($wPid)) {
                    continue
                }
                if ($entry.Sign -eq '+' -or -not $headVerbatimIds.Contains($wPid)) {
                    $toPick.Add($entry.Sha)
                }
            }

            foreach ($commitSha in $toPick) {
                $prevCpEap = $ErrorActionPreference
                $ErrorActionPreference = 'Continue'
                try {
                    $cpOut = @(git -C $repoRoot cherry-pick $commitSha 2>&1)
                    $cpExit = $LASTEXITCODE
                } finally { $ErrorActionPreference = $prevCpEap }
                if ($cpExit -ne 0) {
                    $confFiles = @()
                    $cfRes = Invoke-IntProcessBytes -FileName 'git' -ArgList @('-c', 'core.quotepath=false', 'diff', '--name-only', '-z', '--diff-filter=U')
                    if ($cfRes.ExitCode -eq 0 -and $cfRes.StdoutBytes.Length -gt 0) {
                        $confFiles = @(([System.Text.Encoding]::UTF8.GetString($cfRes.StdoutBytes) -split "`0") | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
                    }
                    $confText = if ($confFiles.Count -gt 0) { ($confFiles -join ', ') } else { '(none reported by --diff-filter=U)' }
                    throw "git cherry-pick $commitSha from $branch failed; conflicted files: $confText"
                }
            }
        }

        if (-not $integratedList.Contains($branch)) {
            $integratedList.Add($branch)
        }
        Set-WaveJsonProp -Obj $wave -Name 'integrated_workers' -Value @($integratedList.ToArray())
        Set-WaveJsonProp -Obj $wave.worker_commits -Name $branch -Value @($branchCommits)
        $prevH2Eap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            $currentHead = (git -C $repoRoot rev-parse --verify HEAD 2>$null).Trim()
            $h2Ok = ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($currentHead))
        } finally { $ErrorActionPreference = $prevH2Eap }
        if (-not $h2Ok) { throw "Failed to resolve HEAD after integrating $branch" }
        Set-WaveJsonProp -Obj $wave -Name 'integrated_sha' -Value $currentHead
        $nowUtc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        Set-WaveJsonProp -Obj $wave -Name 'updated_at' -Value $nowUtc
        Set-WaveJsonProp -Obj $state -Name 'updated_at' -Value $nowUtc
        $json = ($state | ConvertTo-Json -Depth 12) -replace "`r`n", "`n"
        [System.IO.File]::WriteAllText($stateFull, $json + "`n", $utf8NoBom)
    }

    $reconciledCommits = [ordered]@{}
    foreach ($ab in $activeBranches) {
        if ($null -ne $wave.worker_commits.PSObject.Properties[$ab]) {
            $reconciledCommits[$ab] = @($wave.worker_commits.$ab)
        }
    }
    Set-WaveJsonProp -Obj $wave -Name 'integrated_workers' -Value @($activeBranches.ToArray())
    Set-WaveJsonProp -Obj $wave -Name 'worker_commits' -Value ([PSCustomObject]$reconciledCommits)

    Set-WaveJsonProp -Obj $wave -Name 'status' -Value 'integrated'
    $prevH3Eap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $finalHead = (git -C $repoRoot rev-parse --verify HEAD 2>$null).Trim()
        $h3Ok = ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($finalHead))
    } finally { $ErrorActionPreference = $prevH3Eap }
    if (-not $h3Ok) { throw "Failed to resolve final HEAD" }
    Set-WaveJsonProp -Obj $wave -Name 'integrated_sha' -Value $finalHead
    $nowFinal = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    Set-WaveJsonProp -Obj $wave -Name 'updated_at' -Value $nowFinal
    Set-WaveJsonProp -Obj $state -Name 'updated_at' -Value $nowFinal
    $jsonFinal = ($state | ConvertTo-Json -Depth 12) -replace "`r`n", "`n"
    [System.IO.File]::WriteAllText($stateFull, $jsonFinal + "`n", $utf8NoBom)
    return $wave
}
```

**Bash — Linux / macOS / Git Bash (`integrate_wave_workers`)**:
```bash
_speckit_int_json_runtime() {
  if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys; sys.exit(0 if sys.version_info[0]>=3 else 1)' >/dev/null 2>&1; then
    printf 'python3'
  elif command -v python >/dev/null 2>&1 && python -c 'import sys; sys.exit(0 if sys.version_info[0]>=3 else 1)' >/dev/null 2>&1; then
    printf 'python'
  elif command -v node >/dev/null 2>&1; then
    printf 'node'
  else
    echo "Error: python3, python, or node is required for integrate_wave_workers." >&2
    return 1
  fi
}

integrate_wave_workers() {
  local state_path="${1:-}"
  local wave_id="${2:-}"

  if [ -z "$state_path" ] || [ ! -f "$state_path" ]; then
    echo "Error: State file not found: $state_path" >&2
    return 1
  fi
  if [ -z "$wave_id" ]; then
    echo "Error: wave_id is required." >&2
    return 1
  fi

  local rt state_arg="$state_path"
  if ! rt="$(_speckit_int_json_runtime)"; then
    return 1
  fi
  if [ "$rt" = "node" ]; then
    command -v cygpath >/dev/null 2>&1 && state_arg="$(cygpath -w "$state_path")"
  elif command -v cygpath >/dev/null 2>&1 && "$rt" -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' 2>/dev/null; then
    state_arg="$(cygpath -w "$state_path")"
  fi

  local meta=""
  if [ "$rt" = "node" ]; then
    if ! meta="$(node - "$state_arg" "$wave_id" <<'JS'
const fs = require("fs");
let st;
try {
  st = JSON.parse(fs.readFileSync(process.argv[2], "utf8").replace(/^\uFEFF/, ""));
} catch (err) {
  console.error("Invalid JSON in state file: " + err.message);
  process.exit(2);
}
const w = (st.waves || []).find((x) => x.wave_id === process.argv[3]);
if (!w) {
  console.error("Wave '" + process.argv[3] + "' not found in " + process.argv[2]);
  process.exit(2);
}
console.log(w.base_sha || "");
for (const b of (w.worker_branches || [])) {
  if (b) console.log(b);
}
JS
)"
    then
      return 1
    fi
  else
    if ! meta="$("$rt" - "$state_arg" "$wave_id" <<'PY'
import json, sys
try:
    with open(sys.argv[1], "r", encoding="utf-8-sig") as fh:
        st = json.load(fh)
except Exception as exc:
    print(f"Invalid JSON in state file: {exc}", file=sys.stderr)
    sys.exit(2)
w = next((x for x in st.get("waves", []) if x.get("wave_id") == sys.argv[2]), None)
if w is None:
    print(f"Wave '{sys.argv[2]}' not found in {sys.argv[1]}", file=sys.stderr)
    sys.exit(2)
print(w.get("base_sha") or "")
for b in (w.get("worker_branches") or []):
    if b:
        print(b)
PY
)"
    then
      return 1
    fi
  fi
  meta="$(printf '%s\n' "$meta" | tr -d '\r')"

  local base_sha=""
  local worker_branches=()
  local _idx=0 _line=""
  while IFS= read -r _line; do
    _idx=$((_idx + 1))
    if [ "$_idx" -eq 1 ]; then
      base_sha="$_line"
    elif [ -n "$_line" ]; then
      worker_branches+=("$_line")
    fi
  done <<EOF
$meta
EOF

  local repo_root="" git_dir=""
  if ! repo_root="$(git rev-parse --show-toplevel)"; then
    echo "Error: Not inside a Git repository." >&2
    return 1
  fi
  if ! git_dir="$(git -C "$repo_root" rev-parse --git-dir)"; then
    echo "Error: Failed to resolve .git directory." >&2
    return 1
  fi
  case "$git_dir" in
    /*|[A-Za-z]:/*|[A-Za-z]:\\*) ;;
    *) git_dir="$repo_root/$git_dir" ;;
  esac

  local has_cp=0 has_mg=0
  [ -f "$git_dir/CHERRY_PICK_HEAD" ] && has_cp=1
  [ -f "$git_dir/MERGE_HEAD" ] && has_mg=1

  if [ "$has_cp" -eq 1 ] || [ "$has_mg" -eq 1 ]; then
    local wave_commits=$'\n' wb=""
    for wb in ${worker_branches[@]+"${worker_branches[@]}"}; do
      if git -C "$repo_root" rev-parse --verify --quiet "${wb}^{commit}" >/dev/null 2>&1; then
        local wb_list=""
        if [ -n "$base_sha" ]; then
          if ! wb_list="$(git -C "$repo_root" rev-list "${base_sha}..${wb}")"; then
            echo "Error: In-progress Git op detected and git rev-list failed for ${base_sha}..${wb}; refusing to --abort." >&2
            return 1
          fi
        else
          if ! wb_list="$(git -C "$repo_root" rev-list "${wb}")"; then
            echo "Error: In-progress Git op detected and git rev-list failed for ${wb}; refusing to --abort." >&2
            return 1
          fi
        fi
        local wc=""
        while IFS= read -r wc; do
          [ -n "$wc" ] && wave_commits="${wave_commits}${wc}"$'\n'
        done <<EOF
$wb_list
EOF
      fi
    done

    local head_name="" head_file=""
    for head_name in CHERRY_PICK_HEAD MERGE_HEAD; do
      head_file="$git_dir/$head_name"
      [ -f "$head_file" ] || continue
      local head_content=""
      head_content="$(tr -d '\r' < "$head_file")"
      local sha_count=0 raw_sha="" resolved_sha=""
      while IFS= read -r raw_sha; do
        [ -n "$raw_sha" ] || continue
        sha_count=$((sha_count + 1))
        if ! resolved_sha="$(git -C "$repo_root" rev-parse --verify --quiet "${raw_sha}^{commit}")"; then
          echo "Error: In-progress $head_name references invalid commit '$raw_sha'; refusing to --abort." >&2
          return 1
        fi
        case "$wave_commits" in
          *$'\n'"$resolved_sha"$'\n'*) ;;
          *)
            echo "Error: In-progress $head_name ($resolved_sha) does not belong to wave '$wave_id' worker branches; refusing to --abort external Git operation." >&2
            return 1
            ;;
        esac
      done <<EOF
$head_content
EOF
      if [ "$sha_count" -eq 0 ]; then
        echo "Error: In-progress $head_name is empty; refusing to --abort." >&2
        return 1
      fi
    done

    local ls_u="" diff_u=""
    if ! ls_u="$(git -C "$repo_root" ls-files -u)"; then
      echo "Error: git ls-files -u failed; refusing to --abort." >&2
      return 1
    fi
    if ! diff_u="$(git -C "$repo_root" -c core.quotepath=false diff --name-only --diff-filter=U)"; then
      echo "Error: git diff --diff-filter=U failed; refusing to --abort." >&2
      return 1
    fi
    if [ -z "$ls_u" ] || [ -z "$diff_u" ]; then
      echo "Error: In-progress Git operation for wave '$wave_id' has no remaining unresolved conflicts (already resolved/staged); refusing to --abort automatically." >&2
      return 1
    fi

    if [ "$has_cp" -eq 1 ]; then
      if ! git -C "$repo_root" cherry-pick --abort >/dev/null 2>&1; then
        echo "Error: git cherry-pick --abort failed." >&2
        return 1
      fi
    fi
    if [ "$has_mg" -eq 1 ]; then
      if ! git -C "$repo_root" merge --abort >/dev/null 2>&1; then
        echo "Error: git merge --abort failed." >&2
        return 1
      fi
    fi
  fi

  local cur_head=""
  if ! cur_head="$(git -C "$repo_root" rev-parse --verify HEAD)"; then
    echo "Error: Failed to resolve HEAD." >&2
    return 1
  fi

  local branch="" seen_branches=$'\n' active_branches_nl=""
  for branch in ${worker_branches[@]+"${worker_branches[@]}"}; do
    case "$seen_branches" in
      *$'\n'"$branch"$'\n'*) continue ;;
    esac
    seen_branches="${seen_branches}${branch}"$'\n'
    active_branches_nl="${active_branches_nl}${branch}"$'\n'

    if ! git -C "$repo_root" rev-parse --verify --quiet "${branch}^{commit}" >/dev/null 2>&1; then
      echo "Error: Worker branch '$branch' not found" >&2
      return 1
    fi

    local commits_nl=""
    if [ -n "$base_sha" ]; then
      if ! commits_nl="$(git -C "$repo_root" rev-list --reverse "${base_sha}..${branch}")"; then
        echo "Error: git rev-list failed for ${base_sha}..${branch}" >&2
        return 1
      fi
    else
      if ! commits_nl="$(git -C "$repo_root" rev-list --reverse "${branch}")"; then
        echo "Error: git rev-list failed for ${branch}" >&2
        return 1
      fi
    fi

    if ! git -C "$repo_root" merge-base --is-ancestor "$branch" HEAD >/dev/null 2>&1; then
      local cherry_out=""
      if [ -n "$base_sha" ]; then
        if ! cherry_out="$(git -C "$repo_root" cherry -v HEAD "$branch" "$base_sha")"; then
          echo "Error: git cherry failed for branch '$branch'." >&2
          return 1
        fi
      else
        if ! cherry_out="$(git -C "$repo_root" cherry -v HEAD "$branch")"; then
          echo "Error: git cherry failed for branch '$branch'." >&2
          return 1
        fi
      fi

      local has_minus=0 entries_nl="" ch_line=""
      while IFS= read -r ch_line; do
        case "$ch_line" in
          "+ "*)
            local sha="${ch_line#+ }"
            sha="${sha%% *}"
            [ -n "$sha" ] && entries_nl="${entries_nl}+ ${sha}"$'\n'
            ;;
          "- "*)
            local sha="${ch_line#- }"
            sha="${sha%% *}"
            if [ -n "$sha" ]; then
              has_minus=1
              entries_nl="${entries_nl}- ${sha}"$'\n'
            fi
            ;;
        esac
      done <<EOF
$cherry_out
EOF

      local head_pids=$'\n'
      if [ "$has_minus" -eq 1 ]; then
        local rev_list_out=""
        if ! rev_list_out="$(git -C "$repo_root" rev-list --no-merges "${branch}..HEAD")"; then
          echo "Error: git rev-list --no-merges ${branch}..HEAD failed." >&2
          return 1
        fi
        if [ -n "$rev_list_out" ]; then
          local tmp_p=""
          if ! tmp_p="$(mktemp)"; then
            echo "Error: mktemp failed." >&2
            return 1
          fi
          if ! printf '%s\n' "$rev_list_out" | git -C "$repo_root" -c diff.noprefix=false -c diff.mnemonicPrefix=false -c core.quotepath=false diff-tree --stdin --root -p --no-renames --no-ext-diff --no-color --binary > "$tmp_p"; then
            rm -f "$tmp_p"
            echo "Error: git diff-tree --stdin failed for HEAD history." >&2
            return 1
          fi
          local pi_out=""
          if ! pi_out="$(git patch-id --verbatim < "$tmp_p")"; then
            rm -f "$tmp_p"
            echo "Error: git patch-id --verbatim failed for HEAD history." >&2
            return 1
          fi
          rm -f "$tmp_p"
          local pi_line=""
          while IFS= read -r pi_line; do
            local pid="${pi_line%% *}"
            [ -n "$pid" ] && head_pids="${head_pids}${pid}"$'\n'
          done <<EOF
$pi_out
EOF
        fi
      fi

      local to_pick_nl="" e_line=""
      while IFS= read -r e_line; do
        [ -n "$e_line" ] || continue
        local sign="${e_line%% *}"
        local esha="${e_line#* }"
        local tmp_m="" m_pi="" m_pid=""
        if ! tmp_m="$(mktemp)"; then
          echo "Error: mktemp failed." >&2
          return 1
        fi
        if ! git -C "$repo_root" -c diff.noprefix=false -c diff.mnemonicPrefix=false -c core.quotepath=false diff-tree --root -p --no-renames --no-ext-diff --no-color --binary "$esha" > "$tmp_m"; then
          rm -f "$tmp_m"
          echo "Error: git diff-tree failed for commit $esha." >&2
          return 1
        fi
        if ! m_pi="$(git patch-id --verbatim < "$tmp_m")"; then
          rm -f "$tmp_m"
          echo "Error: git patch-id --verbatim failed for commit $esha." >&2
          return 1
        fi
        rm -f "$tmp_m"
        m_pid="${m_pi%% *}"
        if [ -z "$m_pid" ]; then
          continue
        fi
        if [ "$sign" = "+" ]; then
          to_pick_nl="${to_pick_nl}${esha}"$'\n'
        else
          case "$head_pids" in
            *$'\n'"$m_pid"$'\n'*) ;;
            *) to_pick_nl="${to_pick_nl}${esha}"$'\n' ;;
          esac
        fi
      done <<EOF
$entries_nl
EOF

      local csha=""
      while IFS= read -r csha; do
        [ -n "$csha" ] || continue
        if ! git -C "$repo_root" cherry-pick "$csha" >/dev/null 2>&1; then
          local conflict_files=""
          conflict_files="$(git -C "$repo_root" -c core.quotepath=false diff --name-only --diff-filter=U 2>/dev/null || true)"
          echo "Error: git cherry-pick $csha from branch '$branch' failed." >&2
          if [ -n "$conflict_files" ]; then
            echo "Conflicted files:" >&2
            printf '%s\n' "$conflict_files" >&2
          fi
          return 1
        fi
      done <<EOF
$to_pick_nl
EOF
    fi

    if ! cur_head="$(git -C "$repo_root" rev-parse --verify HEAD)"; then
      echo "Error: Failed to resolve HEAD after integrating $branch." >&2
      return 1
    fi
    local now_utc=""
    now_utc="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    if [ "$rt" = "node" ]; then
      if ! node - "$state_arg" "$wave_id" "$branch" "$cur_head" "$now_utc" "$commits_nl" <<'JS'
const fs = require("fs");
const [sp, wid, branch, headSha, nowUtc, commitsStr] = process.argv.slice(2);
const st = JSON.parse(fs.readFileSync(sp, "utf8").replace(/^\uFEFF/, ""));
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
      then
        echo "Error: Failed to update state file after integrating '$branch'." >&2
        return 1
      fi
    else
      if ! "$rt" - "$state_arg" "$wave_id" "$branch" "$cur_head" "$now_utc" "$commits_nl" <<'PY'
import json, sys
sp, wid, branch, head_sha, now_utc, commits_str = sys.argv[1:]
with open(sp, "r", encoding="utf-8-sig") as fh:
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
      then
        echo "Error: Failed to update state file after integrating '$branch'." >&2
        return 1
      fi
    fi
  done

  if ! cur_head="$(git -C "$repo_root" rev-parse --verify HEAD)"; then
    echo "Error: Failed to resolve final HEAD." >&2
    return 1
  fi
  local now_final=""
  now_final="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  if [ "$rt" = "node" ]; then
    if ! node - "$state_arg" "$wave_id" "$cur_head" "$now_final" "$active_branches_nl" <<'JS'
const fs = require("fs");
const [sp, wid, headSha, nowUtc, activeStr] = process.argv.slice(2);
const st = JSON.parse(fs.readFileSync(sp, "utf8").replace(/^\uFEFF/, ""));
const w = st.waves.find((x) => x.wave_id === wid);
const active = activeStr.split(/\r?\n/).filter(Boolean);
const oldWc = w.worker_commits || {};
const newWc = {};
for (const b of active) {
  if (Object.prototype.hasOwnProperty.call(oldWc, b)) newWc[b] = oldWc[b];
}
w.integrated_workers = active;
w.worker_commits = newWc;
w.status = "integrated";
w.integrated_sha = headSha;
w.updated_at = nowUtc;
st.updated_at = nowUtc;
fs.writeFileSync(sp, JSON.stringify(st, null, 2) + "\n", "utf8");
JS
    then
      echo "Error: Failed to write final integrated state." >&2
      return 1
    fi
  else
    if ! "$rt" - "$state_arg" "$wave_id" "$cur_head" "$now_final" "$active_branches_nl" <<'PY'
import json, sys
sp, wid, head_sha, now_utc, active_str = sys.argv[1:]
with open(sp, "r", encoding="utf-8-sig") as fh:
    st = json.load(fh)
w = next(x for x in st["waves"] if x["wave_id"] == wid)
active = [b for b in active_str.splitlines() if b]
old_wc = w.get("worker_commits") or {}
w["integrated_workers"] = active
w["worker_commits"] = {b: old_wc[b] for b in active if b in old_wc}
w["status"] = "integrated"
w["integrated_sha"] = head_sha
w["updated_at"] = now_utc
st["updated_at"] = now_utc
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(st, fh, indent=2)
    fh.write("\n")
PY
    then
      echo "Error: Failed to write final integrated state." >&2
      return 1
    fi
  fi
}
```

---

## 5. Optional Antigravity High-Scale Modes

- **Programmatic High-Fan-Out (`run_workflow`)**: On Antigravity, when a single wave has **6+ uniform, disjoint `[P]` tasks**, the Orchestrator may load the built-in `run-workflow` skill and execute the wave via `parallel()` -> `reviewer`, then mark `[X]` in `tasks.md`.
- **Native Swarm Board (`--swarm` Flag Only)**: ONLY if `$ARGUMENTS` explicitly contains `--swarm` and the built-in `swarm` / `native_swarm` skill is available, run workers + `@verifier` on the Swarm Board while keeping `tasks.md` `[X]` updates strictly in `coordinator`.
