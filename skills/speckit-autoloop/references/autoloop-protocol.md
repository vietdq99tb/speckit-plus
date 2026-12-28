# Closed-Loop 3-Agent Implement ↔ Converge Protocol (`v1.6.10`)

This reference defines the state schema, cross-OS `.gitignore` preflight, workspace/task inspector with SHA-256 non-mutation hashes (`Get-AutoloopWorkspaceStatus` / `autoloop_workspace_status`), zero-token graph impact cache & stamp helpers (`Get-AutoloopGraphImpactDecision`, `Set-AutoloopImpactReportHash` / `autoloop_graph_impact_decision`, `autoloop_stamp_impact_hash`), deterministic 2-pass confirmation & circuit-breaker state machine (`Initialize-AutoloopState` + `Step-AutoloopState` / `autoloop_init_state` + `autoloop_step_state`), and multi-provider 3-Agent specialist prompts (`Controller`, `speckit-implementer`, `speckit-converge-auditor`) for `/speckit-autoloop`.

---

## 1. Loop State Schema (`.specify/.autoloop-state.json`)

```json
{
  "version": "1.6.10",
  "feature_dir": "specs/001-example-feature",
  "tasks_file": "specs/001-example-feature/tasks.md",
  "impl_mode": "single",
  "graph_enabled": false,
  "max_iterations": 5,
  "required_confirmations": 2,
  "consecutive_clean_audits": 0,
  "confirmed_code_fingerprint": null,
  "current_iteration": 1,
  "status": "running",
  "halt_reason": null,
  "updated_at": "2026-12-18T07:30:00Z",
  "history": [
    {
      "iteration": 1,
      "pass_type": "primary",
      "open_before": ["T001", "T002"],
      "completed_in_implement": ["T001", "T002"],
      "open_after_implement": [],
      "appended_in_converge": ["T003"],
      "open_after_converge": ["T003"],
      "code_fingerprint_before": "a1b2c3...",
      "code_fingerprint_after": "d4e5f6...",
      "code_changed": true,
      "converge_outcome": "tasks_appended",
      "finding_signatures": ["missing|HIGH|FR-003|missing-rate-limit-header"]
    }
  ]
}
```

- `impl_mode`: `"single"` (`speckit-implementer` following `/speckit-implement`, default) or `"team"` (`/speckit-team-implement`, enabled by `--team`).
- `graph_enabled`: `false` (default) or `true` when `--graph` is passed, `graphify-out/graph.json` (or `$GRAPHIFY_OUT/graph.json` when `GRAPHIFY_OUT` is non-empty and not `.` or `..`) exists on disk, or `.specify/extensions.yml` has `speckit-graph` (`command: speckit.graph`) enabled in Upfront Setup. Preserved across resume unless `--reset` is passed.
- `required_confirmations`: `2` by default (2 consecutive blind cold-start `speckit-converge-auditor` passes with `0` findings on the exact same `code_fingerprint` before concluding `✅ Converged`), or `1` when `--fast` is passed.
- `consecutive_clean_audits`: count of consecutive `converged` blind audits on `confirmed_code_fingerprint`. Resets to `0` on any non-`converged` pass, or resets to `1` if `code_fingerprint` changes between clean passes.
- `status`: `"running"` | `"awaiting_confirmation"` | `"converged"` | `"halted"`.
- `halt_reason`: `null` | `"implement_blocked"` | `"team_wave_blocked"` | `"audit_mutation_violation"` | `"human_decision_required"` | `"stalled_no_progress"` | `"repeated_findings_oscillation"` | `"max_iterations_reached"`.
- `finding_signatures`: sorted unique canonical 4-field strings `<gap-type>|<severity>|<source-ref>|<gap-key>` (e.g., `partial|HIGH|FR-003|missing-retry-backoff`). Narrowing a multi-part `partial` requirement produces a distinct `<gap-key>` so forward progress is never mistaken for oscillation.

---

## 2. Cross-OS `.gitignore` Preflight

Run once before creating `.specify/.autoloop-state.json` when inside a Git repository. Include `.specify/.team-implement-state.json` and `.specify/.worktrees/` whenever `--team` (`impl_mode = "team"`) is active.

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
      $entries = @('.specify/.autoloop-state.json')
      if ($ImplMode -eq 'team') {
          $entries += @('.specify/.team-implement-state.json', '.specify/.worktrees/')
      }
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
      entries=('.specify/.autoloop-state.json')
      if [ "${IMPL_MODE:-single}" = "team" ]; then
        entries+=('.specify/.team-implement-state.json' '.specify/.worktrees/')
      fi
      for entry in "${entries[@]}"; do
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

---

## 3. Cross-OS Workspace, `tasks.md` & Audit Non-Mutation Inspector

Computes:
- Open/checked task IDs and highest `T###` / `Phase N` numbers,
- `code_fingerprint`: deterministic SHA-256 of workspace code **excluding** `tasks.md`, sibling `checklists/`, `<FEATURE_DIR>/impact-report.md`, `<FEATURE_DIR>/graph-context.md`, `.specify/discussions/graph-context-latest.md`, `graphify-out/` (plus validated repo-relative `$GRAPHIFY_OUT/`), `.specify/.autoloop-state.json`, `.specify/.team-implement-state.json`, `.specify/.worktrees/`, and standard cache/dependency directories,
- `tasks_sha256`: raw SHA-256 hex of `tasks.md`,
- `checklists_sha256`: SHA-256 hex of sorted `<filename>|<sha256>` lines across sibling `checklists/*.md` (or `"NONE"` when absent/empty),
- `impact_report_sha256`: raw SHA-256 hex of `<FEATURE_DIR>/impact-report.md` (or `"MISSING"` when absent), and
- `code_tasks_sha256`: deterministic SHA-256 hex of UTF-8 `"$code_fingerprint|$tasks_sha256"` (zero-token cache key invariant to edits in `impact-report.md`).

**Phase B Audit Non-Mutation Guard**: Before and immediately after invoking `speckit-converge-auditor`, the Controller compares `(code_fingerprint, tasks_sha256, checklists_sha256, impact_report_sha256)`. Any mismatch proves the Auditor mutated workspace code, `tasks.md`, checklists, or `impact-report.md` and immediately triggers `audit_mutation_violation`.

### PowerShell (`pwsh` 7+ recommended; Windows PowerShell 5.1 compatible — `Get-AutoloopWorkspaceStatus`)

```powershell
function Get-AutoloopWorkspaceStatus {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$TasksPath,
        [string]$RepoRoot = (Get-Location).ProviderPath,
        [switch]$AsJson
    )
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $isWin = ($env:OS -eq 'Windows_NT') -or ($PSVersionTable.Platform -eq 'Win32NT')
    $pathCmp = if ($isWin) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }

    function Normalize-Rel([string]$P) {
        if ([string]::IsNullOrWhiteSpace($P)) { return '' }
        $n = $P.Replace('\', '/')
        while ($n.StartsWith('./', [System.StringComparison]::Ordinal)) { $n = $n.Substring(2) }
        return $n.TrimEnd('/')
    }
    function Get-BytesSha256([byte[]]$Data) {
        if ($null -eq $Data) { $Data = [byte[]]@() }
        $sha = [System.Security.Cryptography.SHA256]::Create()
        try {
            $hash = $sha.ComputeHash($Data, 0, $Data.Length)
            return ([System.BitConverter]::ToString($hash) -replace '-', '').ToLowerInvariant()
        } finally { $sha.Dispose() }
    }
    function Get-FileSha256OrMissing([string]$FullPath) {
        if (Test-Path -LiteralPath $FullPath -PathType Leaf) {
            return Get-BytesSha256 ([System.IO.File]::ReadAllBytes($FullPath))
        }
        return 'MISSING'
    }
    function Get-GitRawBytes([string]$GitDir, [string[]]$GitArgs) {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'git'
        $allArgs = @('-C', $GitDir) + $GitArgs
        $psi.Arguments = (($allArgs | ForEach-Object {
            if ($_ -eq '') { '""' }
            elseif ($_ -match '[\s"]') { '"' + ($_ -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' }
            else { $_ }
        }) -join ' ')
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $proc = $null
        $ms = $null
        try {
            $proc = [System.Diagnostics.Process]::Start($psi)
            $ms = New-Object System.IO.MemoryStream
            $outTask = $proc.StandardOutput.BaseStream.CopyToAsync($ms)
            $errTask = $proc.StandardError.ReadToEndAsync()
            $outTask.Wait()
            $errTxt = $errTask.GetAwaiter().GetResult()
            $proc.WaitForExit()
            return [pscustomobject]@{ ExitCode = $proc.ExitCode; Bytes = $ms.ToArray(); StdErr = $errTxt }
        } catch {
            return [pscustomobject]@{ ExitCode = 1; Bytes = [byte[]]@(); StdErr = $_.Exception.Message }
        } finally {
            if ($ms) { $ms.Dispose() }
            if ($proc) { $proc.Dispose() }
        }
    }

    $rootFull = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($RepoRoot)
    $gitCheckRes = Get-GitRawBytes $rootFull @('rev-parse', '--is-inside-work-tree')
    $isGit = ($gitCheckRes.ExitCode -eq 0 -and [System.Text.Encoding]::UTF8.GetString($gitCheckRes.Bytes).Trim() -eq 'true')
    $baseDir = $rootFull
    if ($isGit) {
        $topRes = Get-GitRawBytes $rootFull @('rev-parse', '--show-toplevel')
        $topTxt = [System.Text.Encoding]::UTF8.GetString($topRes.Bytes).Trim()
        if ($topRes.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($topTxt)) {
            $baseDir = [System.IO.Path]::GetFullPath($topTxt)
        }
    }

    $tasksFull = if ([System.IO.Path]::IsPathRooted($TasksPath)) {
        [System.IO.Path]::GetFullPath($TasksPath)
    } else {
        [System.IO.Path]::GetFullPath((Join-Path $baseDir $TasksPath))
    }
    if (-not (Test-Path -LiteralPath $tasksFull -PathType Leaf)) {
        throw "Tasks file not found: $tasksFull"
    }

    $tasksSha256 = Get-FileSha256OrMissing $tasksFull
    $tasksParent = Split-Path -Parent $tasksFull
    $impactReportFull = if ($tasksParent) { Join-Path $tasksParent 'impact-report.md' } else { Join-Path $baseDir 'impact-report.md' }
    $impactReportSha256 = Get-FileSha256OrMissing $impactReportFull
    $checklistsDir = if ($tasksParent) { Join-Path $tasksParent 'checklists' } else { Join-Path $baseDir 'checklists' }
    $checklistsSha256 = 'NONE'
    if (Test-Path -LiteralPath $checklistsDir -PathType Container) {
        [string[]]$clNames = @(Get-ChildItem -LiteralPath $checklistsDir -File -ErrorAction SilentlyContinue | Where-Object { $_.Name.EndsWith('.md', [System.StringComparison]::OrdinalIgnoreCase) } | Select-Object -ExpandProperty Name)
        if ($clNames.Length -gt 0) {
            [Array]::Sort($clNames, [System.StringComparer]::Ordinal)
            $clLines = New-Object System.Collections.Generic.List[string]
            foreach ($clName in $clNames) {
                $clLines.Add("$clName|" + (Get-FileSha256OrMissing (Join-Path $checklistsDir $clName)))
            }
            $checklistsSha256 = Get-BytesSha256 ($utf8NoBom.GetBytes(($clLines -join "`n")))
        }
    }

    $openIds = New-Object System.Collections.Generic.List[string]
    $checkedIds = New-Object System.Collections.Generic.List[string]
    $maxTaskNum = 0
    $maxPhaseNum = 0
    $rawTasks = [System.IO.File]::ReadAllText($tasksFull, $utf8NoBom)
    if ($rawTasks.Length -gt 0 -and $rawTasks[0] -eq [char]0xFEFF) { $rawTasks = $rawTasks.Substring(1) }
    $normTasks = ($rawTasks -replace "`r`n", "`n") -replace "`r", "`n"
    $taskLines = $normTasks -split "`n"
    for ($i = 0; $i -lt $taskLines.Length; $i++) {
        $line = $taskLines[$i]
        $lineNum = $i + 1
        if ($line -match '^\s*-\s*\[ \]\s*(.*)$') {
            $body = $Matches[1]
            if ($body -match '\b(T\d+)\b') { $openIds.Add($Matches[1]) } else { $openIds.Add("L$lineNum") }
        } elseif ($line -match '^\s*-\s*\[[xX]\]\s*(.*)$') {
            $body = $Matches[1]
            if ($body -match '\b(T\d+)\b') { $checkedIds.Add($Matches[1]) } else { $checkedIds.Add("L$lineNum") }
        }
        foreach ($tm in [regex]::Matches($line, '\bT(\d+)\b')) {
            $n = [int]$tm.Groups[1].Value
            if ($n -gt $maxTaskNum) { $maxTaskNum = $n }
        }
        if ($line -match '^(?i)##+\s+Phase\s+(\d+)\b') {
            $pn = [int]$Matches[1]
            if ($pn -gt $maxPhaseNum) { $maxPhaseNum = $pn }
        }
    }

    $baseNorm = $baseDir.Replace('\', '/').TrimEnd('/')
    $tasksNorm = $tasksFull.Replace('\', '/')
    $tasksRel = ''
    if ($tasksNorm.StartsWith($baseNorm + '/', $pathCmp)) {
        $tasksRel = $tasksNorm.Substring($baseNorm.Length + 1)
    }
    $checklistsRel = ''
    $impactReportRel = ''
    $graphContextRel = ''
    if ($tasksRel) {
        $tasksDirRel = if ($tasksRel.Contains('/')) { $tasksRel.Substring(0, $tasksRel.LastIndexOf('/')) } else { '' }
        $checklistsRel = if ($tasksDirRel) { "$tasksDirRel/checklists" } else { 'checklists' }
        $impactReportRel = if ($tasksDirRel) { "$tasksDirRel/impact-report.md" } else { 'impact-report.md' }
        $graphContextRel = if ($tasksDirRel) { "$tasksDirRel/graph-context.md" } else { 'graph-context.md' }
    }
    $graphOutRel = ''
    $rawGraphOut = $env:GRAPHIFY_OUT
    if (-not [string]::IsNullOrWhiteSpace($rawGraphOut)) {
        $trimGo = $rawGraphOut.Trim()
        if ($trimGo -ne '.' -and $trimGo -ne '..') {
            $goFull = if ([System.IO.Path]::IsPathRooted($trimGo)) {
                [System.IO.Path]::GetFullPath($trimGo)
            } else {
                [System.IO.Path]::GetFullPath((Join-Path $baseDir $trimGo))
            }
            $goNorm = $goFull.Replace('\', '/').TrimEnd('/')
            if ($goNorm.Length -gt $baseNorm.Length -and $goNorm.StartsWith($baseNorm + '/', $pathCmp)) {
                $graphOutRel = Normalize-Rel ($goNorm.Substring($baseNorm.Length + 1))
            }
        }
    }

    $excludedDirNames = @('.git', '__pycache__', '.pytest_cache', '.mypy_cache', '.ruff_cache', 'node_modules', '.venv', 'venv')
    function Test-IsExcludedPath([string]$Rel) {
        $r = Normalize-Rel $Rel
        if ([string]::IsNullOrWhiteSpace($r)) { return $true }
        if ($tasksRel -and $r.Equals($tasksRel, $pathCmp)) { return $true }
        if ($checklistsRel -and ($r.Equals($checklistsRel, $pathCmp) -or $r.StartsWith($checklistsRel + '/', $pathCmp))) { return $true }
        if ($impactReportRel -and $r.Equals($impactReportRel, $pathCmp)) { return $true }
        if ($graphContextRel -and $r.Equals($graphContextRel, $pathCmp)) { return $true }
        if ($r.Equals('.specify/discussions/graph-context-latest.md', $pathCmp)) { return $true }
        if ($r.Equals('graphify-out', $pathCmp) -or $r.StartsWith('graphify-out/', $pathCmp)) { return $true }
        if ($graphOutRel -and ($r.Equals($graphOutRel, $pathCmp) -or $r.StartsWith($graphOutRel + '/', $pathCmp))) { return $true }
        if ($r.Equals('.specify/.autoloop-state.json', $pathCmp) -or $r.Equals('.specify/.team-implement-state.json', $pathCmp)) { return $true }
        if ($r.Equals('.specify/.worktrees', $pathCmp) -or $r.StartsWith('.specify/.worktrees/', $pathCmp)) { return $true }
        if ($r.EndsWith('.pyc', [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
        foreach ($seg in ($r -split '/')) {
            if ($isWin) {
                if ($excludedDirNames -contains $seg) { return $true }
            } else {
                if ($excludedDirNames -ccontains $seg) { return $true }
            }
        }
        return $false
    }

    $fpLines = New-Object System.Collections.Generic.List[string]
    if ($isGit) {
        $headRes = Get-GitRawBytes $baseDir @('rev-parse', '--verify', '--quiet', 'HEAD')
        $headTxt = [System.Text.Encoding]::UTF8.GetString($headRes.Bytes).Trim()
        if ($headRes.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($headTxt)) {
            $fpLines.Add("HEAD|$headTxt")
        } else {
            $fpLines.Add("HEAD|UNBORN")
        }

        $idxMap = @{}
        $lsIdx = Get-GitRawBytes $baseDir @('-c', 'core.quotepath=false', 'ls-files', '-s', '-z')
        if ($lsIdx.ExitCode -eq 0 -and $lsIdx.Bytes.Length -gt 0) {
            foreach ($rec in ([System.Text.Encoding]::UTF8.GetString($lsIdx.Bytes) -split "`0")) {
                if ([string]::IsNullOrEmpty($rec)) { continue }
                $tabIdx = $rec.IndexOf("`t")
                if ($tabIdx -lt 0) { continue }
                $metaParts = ($rec.Substring(0, $tabIdx) -split '\s+')
                $pRel = Normalize-Rel ($rec.Substring($tabIdx + 1))
                if ($metaParts.Length -ge 3) {
                    $entryVal = "$($metaParts[2]):$($metaParts[1])"
                    if ($idxMap.ContainsKey($pRel)) { $idxMap[$pRel] = $idxMap[$pRel] + ',' + $entryVal } else { $idxMap[$pRel] = $entryVal }
                }
            }
        }

        $candSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
        foreach ($cmdArgs in @(
            @('-c', 'core.quotepath=false', 'diff', '--name-only', '-z'),
            @('-c', 'core.quotepath=false', 'diff', '--cached', '--name-only', '-z'),
            @('-c', 'core.quotepath=false', 'ls-files', '--others', '--exclude-standard', '-z')
        )) {
            $res = Get-GitRawBytes $baseDir $cmdArgs
            if ($res.ExitCode -eq 0 -and $res.Bytes.Length -gt 0) {
                foreach ($p in ([System.Text.Encoding]::UTF8.GetString($res.Bytes) -split "`0")) {
                    $n = Normalize-Rel $p
                    if (-not (Test-IsExcludedPath $n)) { [void]$candSet.Add($n) }
                }
            }
        }
        [string[]]$sortedPaths = @($candSet)
        [Array]::Sort($sortedPaths, [System.StringComparer]::Ordinal)
        foreach ($rel in $sortedPaths) {
            $wtHash = Get-FileSha256OrMissing (Join-Path $baseDir ($rel.Replace('/', [System.IO.Path]::DirectorySeparatorChar)))
            $idxVal = if ($idxMap.ContainsKey($rel)) { $idxMap[$rel] } else { 'NONE' }
            $fpLines.Add("FILE|$rel|$wtHash|$idxVal")
        }
    } else {
        $fpLines.Add("GIT|NONE")
        $rootPrefix = $baseDir.TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
        $fileSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
        $stack = New-Object System.Collections.Generic.Stack[string]
        $stack.Push($baseDir)
        while ($stack.Count -gt 0) {
            $curr = $stack.Pop()
            foreach ($sub in (Get-ChildItem -LiteralPath $curr -Directory -Force -ErrorAction SilentlyContinue)) {
                $relDir = Normalize-Rel ($sub.FullName.Substring($rootPrefix.Length))
                if ($isWin) {
                    if ($excludedDirNames -contains $sub.Name) { continue }
                } else {
                    if ($excludedDirNames -ccontains $sub.Name) { continue }
                }
                if ($relDir.Equals('.specify/.worktrees', $pathCmp) -or $relDir.StartsWith('.specify/.worktrees/', $pathCmp)) { continue }
                if ($relDir.Equals('graphify-out', $pathCmp) -or $relDir.StartsWith('graphify-out/', $pathCmp)) { continue }
                if ($graphOutRel -and ($relDir.Equals($graphOutRel, $pathCmp) -or $relDir.StartsWith($graphOutRel + '/', $pathCmp))) { continue }
                $stack.Push($sub.FullName)
            }
            foreach ($item in (Get-ChildItem -LiteralPath $curr -File -Force -ErrorAction SilentlyContinue)) {
                $rel = Normalize-Rel ($item.FullName.Substring($rootPrefix.Length))
                if (-not (Test-IsExcludedPath $rel)) { [void]$fileSet.Add($rel) }
            }
        }
        [string[]]$sortedPaths = @($fileSet)
        [Array]::Sort($sortedPaths, [System.StringComparer]::Ordinal)
        foreach ($rel in $sortedPaths) {
            $wtHash = Get-FileSha256OrMissing (Join-Path $baseDir ($rel.Replace('/', [System.IO.Path]::DirectorySeparatorChar)))
            $fpLines.Add("FILE|$rel|$wtHash")
        }
    }

    $fpHash = Get-BytesSha256 ($utf8NoBom.GetBytes(($fpLines -join "`n")))
    $codeTasksSha256 = Get-BytesSha256 ($utf8NoBom.GetBytes("$fpHash|$tasksSha256"))
    $result = [ordered]@{
        open_task_ids        = [string[]]@($openIds.ToArray())
        checked_task_ids     = [string[]]@($checkedIds.ToArray())
        open_count           = $openIds.Count
        checked_count        = $checkedIds.Count
        max_task_num         = $maxTaskNum
        max_phase_num        = $maxPhaseNum
        code_fingerprint     = $fpHash
        tasks_sha256         = $tasksSha256
        checklists_sha256    = $checklistsSha256
        impact_report_sha256 = $impactReportSha256
        code_tasks_sha256    = $codeTasksSha256
    }
    if ($AsJson) {
        $json = $result | ConvertTo-Json -Depth 10 -Compress
        return [regex]::Replace($json, '[^\x00-\x7F]', { param($m) '\u{0:x4}' -f [int][char]$m.Value })
    }
    return [pscustomobject]$result
}
```

### Bash (`autoloop_workspace_status` — Linux / macOS / Git Bash, Python 3 or Node fallback)

```bash
autoloop_workspace_status() {
  local tasks_path="${1:?Usage: autoloop_workspace_status <tasks_path> [repo_root]}"
  local repo_root="${2:-$(pwd)}"

  local rt="" rt_is_win=0
  if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys; sys.exit(0 if sys.version_info[0]>=3 else 1)' >/dev/null 2>&1; then
    rt="python3"
    if command -v cygpath >/dev/null 2>&1 && python3 -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' >/dev/null 2>&1; then
      rt_is_win=1
    fi
  elif command -v python >/dev/null 2>&1 && python -c 'import sys; sys.exit(0 if sys.version_info[0]>=3 else 1)' >/dev/null 2>&1; then
    rt="python"
    if command -v cygpath >/dev/null 2>&1 && python -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' >/dev/null 2>&1; then
      rt_is_win=1
    fi
  elif command -v node >/dev/null 2>&1; then
    rt="node"
    if command -v cygpath >/dev/null 2>&1 && node -e 'process.exit(process.platform==="win32"?0:1)' >/dev/null 2>&1; then
      rt_is_win=1
    fi
  else
    echo "Error: python3, python, or node is required for autoloop_workspace_status." >&2
    return 1
  fi

  local tasks_arg="$tasks_path" root_arg="$repo_root"
  if [ "$rt_is_win" -eq 1 ]; then
    tasks_arg="$(cygpath -w "$tasks_path")"
    root_arg="$(cygpath -w "$repo_root")"
  fi

  if [ "$rt" = "node" ]; then
    if ! node - "$tasks_arg" "$root_arg" <<'JS'
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
const cp = require("child_process");

const [tasksInput, repoInput] = process.argv.slice(2);
const isWin = process.platform === "win32";
const normRel = (p) => {
  if (!p) return "";
  let n = p.replace(/\\/g, "/");
  while (n.startsWith("./")) n = n.slice(2);
  return n.replace(/\/+$/, "");
};
const sha256Bytes = (buf) => crypto.createHash("sha256").update(buf).digest("hex");
const sha256File = (full) => {
  try {
    const st = fs.statSync(full);
    if (!st.isFile()) return "MISSING";
    return sha256Bytes(fs.readFileSync(full));
  } catch {
    return "MISSING";
  }
};
const runGit = (cwd, args) => {
  const res = cp.spawnSync("git", ["-C", cwd, ...args], { encoding: "buffer", maxBuffer: 64 * 1024 * 1024 });
  return { code: res.status === null ? 1 : res.status, buf: res.stdout || Buffer.alloc(0) };
};
const cmpOrd = (a, b) => (a < b ? -1 : a > b ? 1 : 0);

const rootFull = path.resolve(repoInput);
const gitCheck = runGit(rootFull, ["rev-parse", "--is-inside-work-tree"]);
const isGit = gitCheck.code === 0 && gitCheck.buf.toString("utf8").trim() === "true";
const baseDir = isGit ? path.resolve(runGit(rootFull, ["rev-parse", "--show-toplevel"]).buf.toString("utf8").trim()) : rootFull;
const tasksFull = path.isAbsolute(tasksInput) ? path.resolve(tasksInput) : path.resolve(baseDir, tasksInput);
if (!fs.existsSync(tasksFull) || !fs.statSync(tasksFull).isFile()) {
  console.error(`Tasks file not found: ${tasksFull}`);
  process.exit(1);
}

const tasksSha256 = sha256File(tasksFull);
const impactReportFull = path.join(path.dirname(tasksFull), "impact-report.md");
const impactReportSha256 = sha256File(impactReportFull);
const checklistsDir = path.join(path.dirname(tasksFull), "checklists");
let checklistsSha256 = "NONE";
if (fs.existsSync(checklistsDir) && fs.statSync(checklistsDir).isDirectory()) {
  const clNames = fs.readdirSync(checklistsDir, { withFileTypes: true })
    .filter((ent) => ent.isFile() && ent.name.toLowerCase().endsWith(".md"))
    .map((ent) => ent.name)
    .sort(cmpOrd);
  if (clNames.length > 0) {
    const clLines = clNames.map((name) => `${name}|${sha256File(path.join(checklistsDir, name))}`);
    checklistsSha256 = sha256Bytes(Buffer.from(clLines.join("\n"), "utf8"));
  }
}

const openIds = [];
const checkedIds = [];
let maxTaskNum = 0;
let maxPhaseNum = 0;
const lines = fs.readFileSync(tasksFull, "utf8").replace(/^\uFEFF/, "").replace(/\r\n/g, "\n").replace(/\r/g, "\n").split("\n");
for (let i = 0; i < lines.length; i++) {
  const line = lines[i];
  const lineNum = i + 1;
  let m = line.match(/^\s*-\s*\[ \]\s*(.*)$/);
  if (m) {
    const tm = m[1].match(/\b(T\d+)\b/);
    openIds.push(tm ? tm[1] : `L${lineNum}`);
  } else {
    m = line.match(/^\s*-\s*\[[xX]\]\s*(.*)$/);
    if (m) {
      const tm = m[1].match(/\b(T\d+)\b/);
      checkedIds.push(tm ? tm[1] : `L${lineNum}`);
    }
  }
  for (const tm of line.matchAll(/\bT(\d+)\b/g)) {
    const n = parseInt(tm[1], 10);
    if (n > maxTaskNum) maxTaskNum = n;
  }
  const pm = line.match(/^##+\s+Phase\s+(\d+)\b/i);
  if (pm) {
    const pn = parseInt(pm[1], 10);
    if (pn > maxPhaseNum) maxPhaseNum = pn;
  }
}

const baseNorm = baseDir.replace(/\\/g, "/").replace(/\/+$/, "");
const tasksNorm = tasksFull.replace(/\\/g, "/");
const pathEq = (a, b) => (isWin ? a.toLowerCase() === b.toLowerCase() : a === b);
const pathStarts = (a, prefix) => (isWin ? a.toLowerCase().startsWith(prefix.toLowerCase()) : a.startsWith(prefix));
let tasksRel = "";
if (pathStarts(tasksNorm, baseNorm + "/")) {
  tasksRel = tasksNorm.slice(baseNorm.length + 1);
}
let checklistsRel = "";
let impactReportRel = "";
let graphContextRel = "";
if (tasksRel) {
  const slash = tasksRel.lastIndexOf("/");
  const tasksDirRel = slash >= 0 ? tasksRel.slice(0, slash) : "";
  checklistsRel = tasksDirRel ? `${tasksDirRel}/checklists` : "checklists";
  impactReportRel = tasksDirRel ? `${tasksDirRel}/impact-report.md` : "impact-report.md";
  graphContextRel = tasksDirRel ? `${tasksDirRel}/graph-context.md` : "graph-context.md";
}
let graphOutRel = "";
const rawGraphOut = process.env.GRAPHIFY_OUT || "";
if (rawGraphOut.trim() && rawGraphOut.trim() !== "." && rawGraphOut.trim() !== "..") {
  const goFull = path.resolve(baseDir, rawGraphOut.trim());
  const goNorm = goFull.replace(/\\/g, "/").replace(/\/+$/, "");
  if (goNorm.length > baseNorm.length && pathStarts(goNorm, baseNorm + "/")) {
    graphOutRel = normRel(goNorm.slice(baseNorm.length + 1));
  }
}
const excludedDirs = new Set([".git", "__pycache__", ".pytest_cache", ".mypy_cache", ".ruff_cache", "node_modules", ".venv", "venv"]);
const isExcludedDirName = (name) => excludedDirs.has(isWin ? name.toLowerCase() : name);
const isExcluded = (rel) => {
  const r = normRel(rel);
  if (!r) return true;
  if (tasksRel && pathEq(r, tasksRel)) return true;
  if (checklistsRel && (pathEq(r, checklistsRel) || pathStarts(r, checklistsRel + "/"))) return true;
  if (impactReportRel && pathEq(r, impactReportRel)) return true;
  if (graphContextRel && pathEq(r, graphContextRel)) return true;
  if (pathEq(r, ".specify/discussions/graph-context-latest.md")) return true;
  if (pathEq(r, "graphify-out") || pathStarts(r, "graphify-out/")) return true;
  if (graphOutRel && (pathEq(r, graphOutRel) || pathStarts(r, graphOutRel + "/"))) return true;
  if (pathEq(r, ".specify/.autoloop-state.json") || pathEq(r, ".specify/.team-implement-state.json")) return true;
  if (pathEq(r, ".specify/.worktrees") || pathStarts(r, ".specify/.worktrees/")) return true;
  if (r.toLowerCase().endsWith(".pyc")) return true;
  for (const seg of r.split("/")) {
    if (isExcludedDirName(seg)) return true;
  }
  return false;
};
const fpLines = [];
if (isGit) {
  const headRes = runGit(baseDir, ["rev-parse", "--verify", "--quiet", "HEAD"]);
  const headTxt = headRes.buf.toString("utf8").trim();
  fpLines.push(headRes.code === 0 && headTxt ? `HEAD|${headTxt}` : "HEAD|UNBORN");

  const idxMap = new Map();
  const lsIdx = runGit(baseDir, ["-c", "core.quotepath=false", "ls-files", "-s", "-z"]);
  if (lsIdx.code === 0 && lsIdx.buf.length > 0) {
    for (const rec of lsIdx.buf.toString("utf8").split("\0")) {
      if (!rec) continue;
      const tab = rec.indexOf("\t");
      if (tab < 0) continue;
      const parts = rec.slice(0, tab).trim().split(/\s+/);
      const pRel = normRel(rec.slice(tab + 1));
      if (parts.length >= 3) {
        const val = `${parts[2]}:${parts[1]}`;
        idxMap.set(pRel, idxMap.has(pRel) ? `${idxMap.get(pRel)},${val}` : val);
      }
    }
  }
  const cand = new Set();
  for (const args of [
    ["-c", "core.quotepath=false", "diff", "--name-only", "-z"],
    ["-c", "core.quotepath=false", "diff", "--cached", "--name-only", "-z"],
    ["-c", "core.quotepath=false", "ls-files", "--others", "--exclude-standard", "-z"],
  ]) {
    const r = runGit(baseDir, args);
    if (r.code === 0 && r.buf.length > 0) {
      for (const p of r.buf.toString("utf8").split("\0")) {
        const n = normRel(p);
        if (!isExcluded(n)) cand.add(n);
      }
    }
  }
  for (const rel of Array.from(cand).sort(cmpOrd)) {
    const wtHash = sha256File(path.join(baseDir, ...rel.split("/")));
    const idxVal = idxMap.has(rel) ? idxMap.get(rel) : "NONE";
    fpLines.push(`FILE|${rel}|${wtHash}|${idxVal}`);
  }
} else {
  fpLines.push("GIT|NONE");
  const files = new Set();
  const walk = (dir) => {
    for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, ent.name);
      const rel = normRel(path.relative(baseDir, full));
      if (ent.isDirectory()) {
        if (isExcludedDirName(ent.name)) continue;
        if (pathEq(rel, ".specify/.worktrees") || pathStarts(rel, ".specify/.worktrees/")) continue;
        if (pathEq(rel, "graphify-out") || pathStarts(rel, "graphify-out/")) continue;
        if (graphOutRel && (pathEq(rel, graphOutRel) || pathStarts(rel, graphOutRel + "/"))) continue;
        walk(full);
      } else if (ent.isFile()) {
        if (!isExcluded(rel)) files.add(rel);
      }
    }
  };
  walk(baseDir);
  for (const rel of Array.from(files).sort(cmpOrd)) {
    const wtHash = sha256File(path.join(baseDir, ...rel.split("/")));
    fpLines.push(`FILE|${rel}|${wtHash}`);
  }
}

const fpHash = sha256Bytes(Buffer.from(fpLines.join("\n"), "utf8"));
const codeTasksSha256 = sha256Bytes(Buffer.from(`${fpHash}|${tasksSha256}`, "utf8"));
process.stdout.write(JSON.stringify({
  open_task_ids: openIds,
  checked_task_ids: checkedIds,
  open_count: openIds.length,
  checked_count: checkedIds.length,
  max_task_num: maxTaskNum,
  max_phase_num: maxPhaseNum,
  code_fingerprint: fpHash,
  tasks_sha256: tasksSha256,
  checklists_sha256: checklistsSha256,
  impact_report_sha256: impactReportSha256,
  code_tasks_sha256: codeTasksSha256,
}) + "\n");
JS
    then
      return 1
    fi
  else
    if ! "$rt" - "$tasks_arg" "$root_arg" <<'PY'
import hashlib, json, os, re, subprocess, sys

tasks_input, repo_input = sys.argv[1:3]
is_win = (sys.platform == "win32")

def norm_rel(p):
    if not p:
        return ""
    n = p.replace("\\", "/")
    while n.startswith("./"):
        n = n[2:]
    return n.rstrip("/")

def sha256_file(full):
    if not os.path.isfile(full):
        return "MISSING"
    h = hashlib.sha256()
    with open(full, "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()

def run_git(cwd, args):
    p = subprocess.run(["git", "-C", cwd] + args, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    return p.returncode, p.stdout

root_full = os.path.abspath(repo_input)
rc, out = run_git(root_full, ["rev-parse", "--is-inside-work-tree"])
is_git = (rc == 0 and out.decode("utf-8", errors="replace").strip() == "true")
if is_git:
    _, top_out = run_git(root_full, ["rev-parse", "--show-toplevel"])
    base_dir = os.path.abspath(top_out.decode("utf-8", errors="replace").strip())
else:
    base_dir = root_full

tasks_full = os.path.abspath(tasks_input) if os.path.isabs(tasks_input) else os.path.abspath(os.path.join(base_dir, tasks_input))
if not os.path.isfile(tasks_full):
    sys.stderr.write(f"Tasks file not found: {tasks_full}\n")
    sys.exit(1)

tasks_sha256 = sha256_file(tasks_full)
impact_report_full = os.path.join(os.path.dirname(tasks_full), "impact-report.md")
impact_report_sha256 = sha256_file(impact_report_full)
checklists_dir = os.path.join(os.path.dirname(tasks_full), "checklists")
checklists_sha256 = "NONE"
if os.path.isdir(checklists_dir):
    cl_names = sorted(
        f for f in os.listdir(checklists_dir)
        if f.lower().endswith(".md") and os.path.isfile(os.path.join(checklists_dir, f))
    )
    if cl_names:
        cl_lines = [f"{name}|{sha256_file(os.path.join(checklists_dir, name))}" for name in cl_names]
        checklists_sha256 = hashlib.sha256("\n".join(cl_lines).encode("utf-8")).hexdigest()

open_ids, checked_ids = [], []
max_task_num, max_phase_num = 0, 0
with open(tasks_full, "rb") as fh:
    raw_b = fh.read()
if raw_b.startswith(b"\xef\xbb\xbf"):
    raw_b = raw_b[3:]
raw = raw_b.decode("utf-8", errors="replace").replace("\r\n", "\n").replace("\r", "\n")
for idx, line in enumerate(raw.split("\n"), start=1):
    m = re.match(r"^\s*-\s*\[ \]\s*(.*)$", line)
    if m:
        tm = re.search(r"\b(T\d+)\b", m.group(1))
        open_ids.append(tm.group(1) if tm else f"L{idx}")
    else:
        m = re.match(r"^\s*-\s*\[[xX]\]\s*(.*)$", line)
        if m:
            tm = re.search(r"\b(T\d+)\b", m.group(1))
            checked_ids.append(tm.group(1) if tm else f"L{idx}")
    for tm in re.finditer(r"\bT(\d+)\b", line):
        n = int(tm.group(1))
        if n > max_task_num:
            max_task_num = n
    pm = re.match(r"^##+\s+Phase\s+(\d+)\b", line, re.I)
    if pm:
        pn = int(pm.group(1))
        if pn > max_phase_num:
            max_phase_num = pn

base_norm = base_dir.replace("\\", "/").rstrip("/")
tasks_norm = tasks_full.replace("\\", "/")

def path_eq(a, b):
    return a.lower() == b.lower() if is_win else a == b

def path_starts(a, prefix):
    return a.lower().startswith(prefix.lower()) if is_win else a.startswith(prefix)

tasks_rel = ""
if path_starts(tasks_norm, base_norm + "/"):
    tasks_rel = tasks_norm[len(base_norm) + 1:]

checklists_rel = ""
impact_report_rel = ""
graph_context_rel = ""
if tasks_rel:
    slash = tasks_rel.rfind("/")
    tasks_dir_rel = tasks_rel[:slash] if slash >= 0 else ""
    checklists_rel = f"{tasks_dir_rel}/checklists" if tasks_dir_rel else "checklists"
    impact_report_rel = f"{tasks_dir_rel}/impact-report.md" if tasks_dir_rel else "impact-report.md"
    graph_context_rel = f"{tasks_dir_rel}/graph-context.md" if tasks_dir_rel else "graph-context.md"

graph_out_rel = ""
raw_graph_out = (os.environ.get("GRAPHIFY_OUT") or "").strip()
if raw_graph_out and raw_graph_out not in (".", ".."):
    go_full = os.path.abspath(raw_graph_out) if os.path.isabs(raw_graph_out) else os.path.abspath(os.path.join(base_dir, raw_graph_out))
    go_norm = go_full.replace("\\", "/").rstrip("/")
    if len(go_norm) > len(base_norm) and path_starts(go_norm, base_norm + "/"):
        graph_out_rel = norm_rel(go_norm[len(base_norm) + 1:])

excluded_dirs = {".git", "__pycache__", ".pytest_cache", ".mypy_cache", ".ruff_cache", "node_modules", ".venv", "venv"}

def is_excluded_dir_name(name):
    return (name.lower() if is_win else name) in excluded_dirs

def is_excluded(rel):
    r = norm_rel(rel)
    if not r:
        return True
    if tasks_rel and path_eq(r, tasks_rel):
        return True
    if checklists_rel and (path_eq(r, checklists_rel) or path_starts(r, checklists_rel + "/")):
        return True
    if impact_report_rel and path_eq(r, impact_report_rel):
        return True
    if graph_context_rel and path_eq(r, graph_context_rel):
        return True
    if path_eq(r, ".specify/discussions/graph-context-latest.md"):
        return True
    if path_eq(r, "graphify-out") or path_starts(r, "graphify-out/"):
        return True
    if graph_out_rel and (path_eq(r, graph_out_rel) or path_starts(r, graph_out_rel + "/")):
        return True
    if path_eq(r, ".specify/.autoloop-state.json") or path_eq(r, ".specify/.team-implement-state.json"):
        return True
    if path_eq(r, ".specify/.worktrees") or path_starts(r, ".specify/.worktrees/"):
        return True
    if r.lower().endswith(".pyc"):
        return True
    for seg in r.split("/"):
        if is_excluded_dir_name(seg):
            return True
    return False

fp_lines = []
if is_git:
    rc_h, out_h = run_git(base_dir, ["rev-parse", "--verify", "--quiet", "HEAD"])
    head_txt = out_h.decode("utf-8", errors="replace").strip()
    fp_lines.append(f"HEAD|{head_txt}" if rc_h == 0 and head_txt else "HEAD|UNBORN")

    idx_map = {}
    rc_i, out_i = run_git(base_dir, ["-c", "core.quotepath=false", "ls-files", "-s", "-z"])
    if rc_i == 0 and out_i:
        for rec in out_i.decode("utf-8", errors="surrogateescape").split("\0"):
            if not rec or "\t" not in rec:
                continue
            meta, p_raw = rec.split("\t", 1)
            parts = meta.strip().split()
            p_rel = norm_rel(p_raw)
            if len(parts) >= 3:
                val = f"{parts[2]}:{parts[1]}"
                idx_map[p_rel] = f"{idx_map[p_rel]},{val}" if p_rel in idx_map else val

    cand = set()
    for args in (
        ["-c", "core.quotepath=false", "diff", "--name-only", "-z"],
        ["-c", "core.quotepath=false", "diff", "--cached", "--name-only", "-z"],
        ["-c", "core.quotepath=false", "ls-files", "--others", "--exclude-standard", "-z"],
    ):
        rc_c, out_c = run_git(base_dir, args)
        if rc_c == 0 and out_c:
            for p_raw in out_c.decode("utf-8", errors="surrogateescape").split("\0"):
                n = norm_rel(p_raw)
                if not is_excluded(n):
                    cand.add(n)
    for rel in sorted(cand):
        wt_hash = sha256_file(os.path.join(base_dir, *rel.split("/")))
        idx_val = idx_map.get(rel, "NONE")
        fp_lines.append(f"FILE|{rel}|{wt_hash}|{idx_val}")
else:
    fp_lines.append("GIT|NONE")
    files = set()
    for dirpath, dirnames, filenames in os.walk(base_dir):
        rel_dir = norm_rel(os.path.relpath(dirpath, base_dir))
        if rel_dir == ".":
            rel_dir = ""
        kept = []
        for d in dirnames:
            sub_rel = f"{rel_dir}/{d}" if rel_dir else d
            if is_excluded_dir_name(d):
                continue
            if path_eq(sub_rel, ".specify/.worktrees") or path_starts(sub_rel, ".specify/.worktrees/"):
                continue
            if path_eq(sub_rel, "graphify-out") or path_starts(sub_rel, "graphify-out/"):
                continue
            if graph_out_rel and (path_eq(sub_rel, graph_out_rel) or path_starts(sub_rel, graph_out_rel + "/")):
                continue
            kept.append(d)
        dirnames[:] = kept
        for f in filenames:
            rel = f"{rel_dir}/{f}" if rel_dir else f
            if not is_excluded(rel):
                files.add(rel)
    for rel in sorted(files):
        wt_hash = sha256_file(os.path.join(base_dir, *rel.split("/")))
        fp_lines.append(f"FILE|{rel}|{wt_hash}")

fp_hash = hashlib.sha256("\n".join(fp_lines).encode("utf-8")).hexdigest()
code_tasks_sha256 = hashlib.sha256(f"{fp_hash}|{tasks_sha256}".encode("utf-8")).hexdigest()
sys.stdout.write(json.dumps({
    "open_task_ids": open_ids,
    "checked_task_ids": checked_ids,
    "open_count": len(open_ids),
    "checked_count": len(checked_ids),
    "max_task_num": max_task_num,
    "max_phase_num": max_phase_num,
    "code_fingerprint": fp_hash,
    "tasks_sha256": tasks_sha256,
    "checklists_sha256": checklists_sha256,
    "impact_report_sha256": impact_report_sha256,
    "code_tasks_sha256": code_tasks_sha256,
}) + "\n")
PY
    then
      return 1
    fi
  fi
}
```

---

## 4. Cross-OS Loop State, 2-Pass Confirmation Gate & Circuit-Breaker Engine

### Decision Priority Order (Identical Across PowerShell, Python, and Node)
1. **Invariant Guard (Bridge Rule 3)**:
   - Reject `converged` when `open_after_converge` or `finding_signatures` is non-empty (`INVALID_CONVERGE_OUTCOME`).
   - Reject `tasks_appended` or `open_tasks_pending` when both `open_after_converge` and `finding_signatures` are empty (`INVALID_CONVERGE_OUTCOME`).
2. **`converged` + Cold-Start Confirmation Gate**:
   - If prior `status == "awaiting_confirmation"` AND `confirmed_code_fingerprint == code_fingerprint_after` AND prior `consecutive_clean_audits >= 1`: increment `consecutive_clean_audits += 1`; otherwise set `consecutive_clean_audits = 1` and `confirmed_code_fingerprint = code_fingerprint_after`.
   - If `consecutive_clean_audits >= required_confirmations` (default `2`, or `1` with `--fast`): set `status = "converged"`, `halt_reason = null`, return `"converged"`.
   - Else: set `status = "awaiting_confirmation"`, `halt_reason = null`, keep `current_iteration` unchanged (confirmation audit does NOT consume a `max_iterations` slot), return `"confirm_required"`.
3. **Non-`converged` (`tasks_appended` / `open_tasks_pending`)** -> reset `consecutive_clean_audits = 0`, `confirmed_code_fingerprint = null`, then evaluate:
   - **Circuit Breaker 1 (`human_decision_required`)**: when `finding_signatures` is non-empty and every signature starts with `"unrequested|"` -> `status = "halted"`, `halt_reason = "human_decision_required"`, return `"halt:human_decision_required"`.
   - **Circuit Breaker 2 (`stalled_no_progress`)**: when `open_before` is non-empty AND `completed_in_implement` is empty AND `code_fingerprint_before == code_fingerprint_after` -> `status = "halted"`, `halt_reason = "stalled_no_progress"`, return `"halt:stalled_no_progress"`. *(Because confirmation passes skip Phase A with `open_before = []`, CB2 never falsely trips when Confirmation Auditor #2 catches missed gaps.)*
   - **Circuit Breaker 3 (`repeated_findings_oscillation`)**: scan all prior history entries belonging to earlier iterations (`entry.iteration < current_iteration`). If **any** prior entry has non-empty `finding_signatures` whose canonical sorted array equals current `finding_signatures` (both non-empty) -> `status = "halted"`, `halt_reason = "repeated_findings_oscillation"`, return `"halt:repeated_findings_oscillation"`. *(Catches consecutive `A -> A`, 2-cycle `A -> B -> A`, and any multi-step cycle, including oscillation across a false primary clean audit.)*
   - **Circuit Breaker 4 (`max_iterations_reached`)**: when `current_iteration >= max_iterations` -> `status = "halted"`, `halt_reason = "max_iterations_reached"`, return `"halt:max_iterations_reached"`.
   - **Continue**: increment `current_iteration += 1`, set `status = "running"`, `halt_reason = null`, return `"continue"`.

### PowerShell (`pwsh` 7+ recommended; Windows PowerShell 5.1 compatible — `Initialize-AutoloopState`, `Step-AutoloopState`)

```powershell
function Initialize-AutoloopState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$StatePath,
        [Parameter(Mandatory = $true)][string]$FeatureDir,
        [Parameter(Mandatory = $true)][string]$TasksFile,
        [ValidateSet('single', 'team')][string]$ImplMode = 'single',
        [int]$MaxIterations = 5,
        [int]$RequiredConfirmations = 2,
        [string]$CurrentCodeFingerprint = '',
        [int]$OpenCount = -1,
        [switch]$Fast,
        [switch]$Graph,
        [switch]$Reset
    )
    if ($Fast) { $RequiredConfirmations = 1 }
    if ($MaxIterations -lt 1 -or $MaxIterations -gt 20) { throw "INVALID_MAX_ITERATIONS: MaxIterations must be an integer between 1 and 20 (got $MaxIterations)" }
    if ($RequiredConfirmations -lt 1) { throw "RequiredConfirmations must be >= 1 (got $RequiredConfirmations)" }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    function Normalize-PathRel([string]$P) {
        $n = $P.Replace('\', '/')
        while ($n.StartsWith('./', [System.StringComparison]::Ordinal)) { $n = $n.Substring(2) }
        return $n.TrimEnd('/')
    }
    $normFeature = Normalize-PathRel $FeatureDir
    $normTasks = Normalize-PathRel $TasksFile
    $nowUtc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')

    $stateFull = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($StatePath)
    $parent = Split-Path -Parent $stateFull
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        [void][System.IO.Directory]::CreateDirectory($parent)
    }

    if ((Test-Path -LiteralPath $stateFull -PathType Leaf) -and (-not $Reset)) {
        $rawEx = [System.IO.File]::ReadAllText($stateFull, $utf8NoBom)
        if ($rawEx.Length -gt 0 -and $rawEx[0] -eq [char]0xFEFF) { $rawEx = $rawEx.Substring(1) }
        $existing = $rawEx | ConvertFrom-Json
        $existingFeat = Normalize-PathRel ([string]$existing.feature_dir)
        $existingStatus = [string]$existing.status
        if ($existingFeat -cne $normFeature -and ($existingStatus -ceq 'running' -or $existingStatus -ceq 'awaiting_confirmation')) {
            throw "ACTIVE_OTHER_FEATURE: An active autoloop state exists for '$existingFeat'. Pass -Reset or complete that feature first."
        }
        if ($existingFeat -ceq $normFeature -and ($existingStatus -ceq 'running' -or $existingStatus -ceq 'awaiting_confirmation' -or $existingStatus -ceq 'halted')) {
            $hist = @($existing.history | Where-Object { $null -ne $_ })
            $curIter = [int]$existing.current_iteration
            $maxHistIter = 0
            foreach ($h in $hist) {
                $hi = [int]$h.iteration
                if ($hi -gt $maxHistIter) { $maxHistIter = $hi }
            }
            if ($existingStatus -ceq 'halted' -and ([string]$existing.halt_reason -ceq 'max_iterations_reached')) {
                if ($MaxIterations -le $maxHistIter) {
                    throw "MAX_ITERATIONS_ALREADY_REACHED: Reached max_iterations ($maxHistIter). Pass --max-iterations > $maxHistIter or --reset."
                }
                $curIter = $maxHistIter + 1
            }
            if ($curIter -lt 1) {
                $curIter = 1
            }
            $confirmedFp = [string]$existing.confirmed_code_fingerprint
            $fpChanged = (-not [string]::IsNullOrWhiteSpace($CurrentCodeFingerprint)) -and ($CurrentCodeFingerprint -cne $confirmedFp)
            $hasOpen = ($OpenCount -gt 0)
            $keepConfirm = ($existingStatus -ceq 'awaiting_confirmation') -and (-not $fpChanged) -and (-not $hasOpen)
            $resumedStatus = if ($keepConfirm) { 'awaiting_confirmation' } else { 'running' }
            $resumedClean = if ($keepConfirm -and $null -ne $existing.consecutive_clean_audits) { [int]$existing.consecutive_clean_audits } else { 0 }
            $resumedFp = if ($keepConfirm) { $existing.confirmed_code_fingerprint } else { $null }
            $resumedGraph = ([bool]$Graph) -or ($null -ne $existing.graph_enabled -and [bool]$existing.graph_enabled)
            $resumed = [ordered]@{
                version                    = '1.6.10'
                feature_dir                = $normFeature
                tasks_file                 = $normTasks
                impl_mode                  = $ImplMode
                graph_enabled              = $resumedGraph
                max_iterations             = $MaxIterations
                required_confirmations     = $RequiredConfirmations
                consecutive_clean_audits   = $resumedClean
                confirmed_code_fingerprint = $resumedFp
                current_iteration          = $curIter
                status                     = $resumedStatus
                halt_reason                = $null
                updated_at                 = $nowUtc
                history                    = [object[]]@($hist)
            }
            $jsonOut = (($resumed | ConvertTo-Json -Depth 10) -replace "`r`n", "`n") + "`n"
            [System.IO.File]::WriteAllText($stateFull, $jsonOut, $utf8NoBom)
            return [pscustomobject]$resumed
        }
    }

    $fresh = [ordered]@{
        version                    = '1.6.10'
        feature_dir                = $normFeature
        tasks_file                 = $normTasks
        impl_mode                  = $ImplMode
        graph_enabled              = [bool]$Graph
        max_iterations             = $MaxIterations
        required_confirmations     = $RequiredConfirmations
        consecutive_clean_audits   = 0
        confirmed_code_fingerprint = $null
        current_iteration          = 1
        status                     = 'running'
        halt_reason                = $null
        updated_at                 = $nowUtc
        history                    = [object[]]@()
    }
    $jsonOut = (($fresh | ConvertTo-Json -Depth 10) -replace "`r`n", "`n") + "`n"
    [System.IO.File]::WriteAllText($stateFull, $jsonOut, $utf8NoBom)
    return [pscustomobject]$fresh
}

function Step-AutoloopState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$StatePath,
        [Parameter(Mandatory = $true)][string]$ConvergeOutcome,
        [string[]]$OpenBefore = @(),
        [string[]]$OpenAfterImplement = @(),
        [string[]]$OpenAfterConverge = @(),
        [Parameter(Mandatory = $true)][string]$CodeFingerprintBefore,
        [Parameter(Mandatory = $true)][string]$CodeFingerprintAfter,
        [string[]]$FindingSignatures = @()
    )
    if (@('converged', 'tasks_appended', 'open_tasks_pending') -notcontains $ConvergeOutcome) {
        throw "INVALID_CONVERGE_OUTCOME: unsupported outcome '$ConvergeOutcome'"
    }
    $stateFull = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($StatePath)
    if (-not (Test-Path -LiteralPath $stateFull -PathType Leaf)) {
        throw "State file not found: $StatePath"
    }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $rawSt = [System.IO.File]::ReadAllText($stateFull, $utf8NoBom)
    if ($rawSt.Length -gt 0 -and $rawSt[0] -eq [char]0xFEFF) { $rawSt = $rawSt.Substring(1) }
    $st = $rawSt | ConvertFrom-Json

    $ob = @($OpenBefore | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $oai = @($OpenAfterImplement | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $oac = @($OpenAfterConverge | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

    $sigSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
    foreach ($s in @($FindingSignatures)) {
        if (-not [string]::IsNullOrWhiteSpace($s)) { [void]$sigSet.Add($s.Trim()) }
    }
    [string[]]$canonicalSigs = @($sigSet)
    [Array]::Sort($canonicalSigs, [System.StringComparer]::Ordinal)

    if ($ConvergeOutcome -ceq 'converged' -and ($canonicalSigs.Length -gt 0 -or $oac.Length -gt 0)) {
        throw "INVALID_CONVERGE_OUTCOME: cannot report converged while actionable findings or open [- [ ]] tasks remain"
    }
    if ($ConvergeOutcome -cne 'converged' -and $canonicalSigs.Length -eq 0 -and $oac.Length -eq 0) {
        throw "INVALID_CONVERGE_OUTCOME: non-converged outcome requires remaining open tasks or findings"
    }

    $oaiSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
    foreach ($x in $oai) { [void]$oaiSet.Add($x) }
    $completed = @($ob | Where-Object { -not $oaiSet.Contains($_) })
    $appended = @($oac | Where-Object { -not $oaiSet.Contains($_) })
    $codeChanged = ($CodeFingerprintBefore -cne $CodeFingerprintAfter)

    $histList = New-Object System.Collections.Generic.List[object]
    foreach ($h in @($st.history | Where-Object { $null -ne $_ })) { $histList.Add($h) }

    $curIter = [int]$st.current_iteration
    $maxIter = [int]$st.max_iterations
    $reqConf = if ($null -ne $st.required_confirmations -and [int]$st.required_confirmations -ge 1) { [int]$st.required_confirmations } else { 2 }
    $prevClean = if ($null -ne $st.consecutive_clean_audits) { [int]$st.consecutive_clean_audits } else { 0 }
    $prevConfirmedFp = [string]$st.confirmed_code_fingerprint
    $prevStatus = [string]$st.status
    $passType = if ($prevStatus -ceq 'awaiting_confirmation') { 'confirmation' } else { 'primary' }

    $entry = [ordered]@{
        iteration               = $curIter
        pass_type               = $passType
        open_before             = [string[]]@($ob)
        completed_in_implement  = [string[]]@($completed)
        open_after_implement    = [string[]]@($oai)
        appended_in_converge    = [string[]]@($appended)
        open_after_converge     = [string[]]@($oac)
        code_fingerprint_before = $CodeFingerprintBefore
        code_fingerprint_after  = $CodeFingerprintAfter
        code_changed            = $codeChanged
        converge_outcome        = $ConvergeOutcome
        finding_signatures      = [string[]]@($canonicalSigs)
    }
    $histList.Add([pscustomobject]$entry)

    $decision = 'continue'
    $newStatus = 'running'
    $haltReason = $null
    $nextIter = $curIter
    $newClean = 0
    $newConfirmedFp = $null

    if ($ConvergeOutcome -ceq 'converged') {
        if ($prevStatus -ceq 'awaiting_confirmation' -and $prevClean -ge 1 -and (-not [string]::IsNullOrWhiteSpace($prevConfirmedFp)) -and ($prevConfirmedFp -ceq $CodeFingerprintAfter)) {
            $newClean = $prevClean + 1
        } else {
            $newClean = 1
        }
        $newConfirmedFp = $CodeFingerprintAfter
        if ($newClean -ge $reqConf) {
            $decision = 'converged'
            $newStatus = 'converged'
            $haltReason = $null
        } else {
            $decision = 'confirm_required'
            $newStatus = 'awaiting_confirmation'
            $haltReason = $null
            $nextIter = $curIter
        }
    } elseif ($canonicalSigs.Length -gt 0 -and (@($canonicalSigs | Where-Object { -not $_.StartsWith('unrequested|', [System.StringComparison]::Ordinal) }).Length -eq 0)) {
        $decision = 'halt:human_decision_required'
        $newStatus = 'halted'
        $haltReason = 'human_decision_required'
    } elseif ($ob.Length -gt 0 -and $completed.Length -eq 0 -and (-not $codeChanged)) {
        $decision = 'halt:stalled_no_progress'
        $newStatus = 'halted'
        $haltReason = 'stalled_no_progress'
    } else {
        $repeated = $false
        if ($curIter -gt 1 -and $canonicalSigs.Length -gt 0) {
            $canonJoined = $canonicalSigs -join "`n"
            for ($idx = $histList.Count - 2; $idx -ge 0; $idx--) {
                $hEntry = $histList[$idx]
                if ([int]$hEntry.iteration -lt $curIter) {
                    $prevSigSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
                    foreach ($ps in @($hEntry.finding_signatures)) {
                        if (-not [string]::IsNullOrWhiteSpace($ps)) { [void]$prevSigSet.Add($ps.Trim()) }
                    }
                    if ($prevSigSet.Count -gt 0) {
                        [string[]]$prevSigs = @($prevSigSet)
                        [Array]::Sort($prevSigs, [System.StringComparer]::Ordinal)
                        if (($prevSigs -join "`n") -ceq $canonJoined) {
                            $repeated = $true
                            break
                        }
                    }
                }
            }
        }
        if ($repeated) {
            $decision = 'halt:repeated_findings_oscillation'
            $newStatus = 'halted'
            $haltReason = 'repeated_findings_oscillation'
        } elseif ($curIter -ge $maxIter) {
            $decision = 'halt:max_iterations_reached'
            $newStatus = 'halted'
            $haltReason = 'max_iterations_reached'
        } else {
            $decision = 'continue'
            $newStatus = 'running'
            $haltReason = $null
            $nextIter = $curIter + 1
        }
    }

    $nowUtc = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    $graphEnabled = if ($null -ne $st.graph_enabled) { [bool]$st.graph_enabled } else { $false }
    $updated = [ordered]@{
        version                    = '1.6.10'
        feature_dir                = [string]$st.feature_dir
        tasks_file                 = [string]$st.tasks_file
        impl_mode                  = [string]$st.impl_mode
        graph_enabled              = $graphEnabled
        max_iterations             = $maxIter
        required_confirmations     = $reqConf
        consecutive_clean_audits   = $newClean
        confirmed_code_fingerprint = $newConfirmedFp
        current_iteration          = $nextIter
        status                     = $newStatus
        halt_reason                = $haltReason
        updated_at                 = $nowUtc
        history                    = [object[]]@($histList.ToArray())
    }
    $jsonOut = (($updated | ConvertTo-Json -Depth 10) -replace "`r`n", "`n") + "`n"
    [System.IO.File]::WriteAllText($stateFull, $jsonOut, $utf8NoBom)
    return $decision
}
```

### Bash (`autoloop_init_state`, `autoloop_step_state` — Python 3 or Node fallback)

```bash
autoloop_init_state() {
  local reset_flag=0
  local fast_flag=0
  local graph_flag=0
  local code_fp=""
  local open_count="-1"
  local pos_args=()
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --reset) reset_flag=1; shift ;;
      --fast) fast_flag=1; shift ;;
      --graph) graph_flag=1; shift ;;
      --code-fingerprint)
        if [ "$#" -lt 2 ]; then
          echo "Error: --code-fingerprint requires a value." >&2
          return 1
        fi
        code_fp="$2"; shift 2 ;;
      --code-fingerprint=*)
        code_fp="${1#--code-fingerprint=}"; shift ;;
      --open-count)
        if [ "$#" -lt 2 ]; then
          echo "Error: --open-count requires a value." >&2
          return 1
        fi
        open_count="$2"; shift 2 ;;
      --open-count=*)
        open_count="${1#--open-count=}"; shift ;;
      *) pos_args+=("$1"); shift ;;
    esac
  done
  local state_path="${pos_args[0]:?Usage: autoloop_init_state <state_path> <feature_dir> <tasks_file> [impl_mode] [max_iterations] [required_confirmations] [--fast] [--graph] [--reset] [--code-fingerprint <fp>] [--open-count <n>]}"
  local feature_dir="${pos_args[1]:?Missing feature_dir}"
  local tasks_file="${pos_args[2]:?Missing tasks_file}"
  local impl_mode="${pos_args[3]:-single}"
  local max_iterations="${pos_args[4]:-5}"
  local req_confirm="${pos_args[5]:-2}"
  if [ "$fast_flag" -eq 1 ]; then
    req_confirm="1"
  fi

  local rt="" rt_is_win=0
  if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys; sys.exit(0 if sys.version_info[0]>=3 else 1)' >/dev/null 2>&1; then
    rt="python3"
    if command -v cygpath >/dev/null 2>&1 && python3 -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' >/dev/null 2>&1; then
      rt_is_win=1
    fi
  elif command -v python >/dev/null 2>&1 && python -c 'import sys; sys.exit(0 if sys.version_info[0]>=3 else 1)' >/dev/null 2>&1; then
    rt="python"
    if command -v cygpath >/dev/null 2>&1 && python -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' >/dev/null 2>&1; then
      rt_is_win=1
    fi
  elif command -v node >/dev/null 2>&1; then
    rt="node"
    if command -v cygpath >/dev/null 2>&1 && node -e 'process.exit(process.platform==="win32"?0:1)' >/dev/null 2>&1; then
      rt_is_win=1
    fi
  else
    echo "Error: python3, python, or node is required for autoloop_init_state." >&2
    return 1
  fi

  local state_arg="$state_path"
  if [ "$rt_is_win" -eq 1 ]; then
    state_arg="$(cygpath -w "$state_path")"
  fi

  if [ "$rt" = "node" ]; then
    if ! node - "$state_arg" "$feature_dir" "$tasks_file" "$impl_mode" "$max_iterations" "$req_confirm" "$reset_flag" "$graph_flag" "$code_fp" "$open_count" <<'JS'
const fs = require("fs");
const path = require("path");
const [sp, featIn, tasksIn, mode, maxStr, reqStr, resetStr, graphStr, curFp, openCntStr] = process.argv.slice(2);
if (mode !== "single" && mode !== "team") {
  console.error(`Invalid impl_mode: ${mode}`);
  process.exit(1);
}
if (!/^[0-9]+$/.test(maxStr) || parseInt(maxStr, 10) < 1 || parseInt(maxStr, 10) > 20) {
  console.error(`INVALID_MAX_ITERATIONS: MaxIterations must be an integer between 1 and 20 (got ${maxStr})`);
  process.exit(1);
}
if (!/^[0-9]+$/.test(reqStr) || parseInt(reqStr, 10) < 1) {
  console.error(`RequiredConfirmations must be >= 1 (got ${reqStr})`);
  process.exit(1);
}
if (!/^(?:-1|[0-9]+)$/.test(openCntStr)) {
  console.error(`Invalid open_count: ${openCntStr}`);
  process.exit(1);
}
const maxIter = parseInt(maxStr, 10);
const reqConf = parseInt(reqStr, 10);
const openCnt = parseInt(openCntStr, 10);
const reset = resetStr === "1";
const graphEnabled = graphStr === "1";
const normRel = (p) => {
  let n = String(p || "").replace(/\\/g, "/");
  while (n.startsWith("./")) n = n.slice(2);
  return n.replace(/\/+$/, "");
};
const normFeat = normRel(featIn);
const normTasks = normRel(tasksIn);
const nowUtc = new Date().toISOString().replace(/\.\d{3}Z$/, "Z");
fs.mkdirSync(path.dirname(path.resolve(sp)), { recursive: true });

if (fs.existsSync(sp) && !reset) {
  const ex = JSON.parse(fs.readFileSync(sp, "utf8").replace(/^\uFEFF/, ""));
  const exFeat = normRel(ex.feature_dir);
  const exStatus = String(ex.status || "");
  if (exFeat !== normFeat && (exStatus === "running" || exStatus === "awaiting_confirmation")) {
    console.error(`ACTIVE_OTHER_FEATURE: An active autoloop state exists for '${exFeat}'. Pass --reset or complete that feature first.`);
    process.exit(1);
  }
  if (exFeat === normFeat && (exStatus === "running" || exStatus === "awaiting_confirmation" || exStatus === "halted")) {
    const hist = Array.isArray(ex.history) ? ex.history : [];
    let curIter = parseInt(ex.current_iteration, 10);
    if (!Number.isFinite(curIter) || curIter < 1) curIter = 1;
    let maxHistIter = 0;
    for (const h of hist) {
      const hi = parseInt(h && h.iteration, 10) || 0;
      if (hi > maxHistIter) maxHistIter = hi;
    }
    if (exStatus === "halted" && ex.halt_reason === "max_iterations_reached") {
      if (maxIter <= maxHistIter) {
        console.error(`MAX_ITERATIONS_ALREADY_REACHED: Reached max_iterations (${maxHistIter}). Pass --max-iterations > ${maxHistIter} or --reset.`);
        process.exit(1);
      }
      curIter = maxHistIter + 1;
    }
    if (curIter < 1) curIter = 1;
    const fpChanged = Boolean(curFp) && curFp !== String(ex.confirmed_code_fingerprint || "");
    const hasOpen = openCnt > 0;
    const keepConfirm = exStatus === "awaiting_confirmation" && !fpChanged && !hasOpen;
    const resumed = {
      version: "1.6.10",
      feature_dir: normFeat,
      tasks_file: normTasks,
      impl_mode: mode,
      graph_enabled: graphEnabled || Boolean(ex.graph_enabled),
      max_iterations: maxIter,
      required_confirmations: reqConf,
      consecutive_clean_audits: keepConfirm ? (parseInt(ex.consecutive_clean_audits, 10) || 0) : 0,
      confirmed_code_fingerprint: keepConfirm ? (ex.confirmed_code_fingerprint || null) : null,
      current_iteration: curIter,
      status: keepConfirm ? "awaiting_confirmation" : "running",
      halt_reason: null,
      updated_at: nowUtc,
      history: hist,
    };
    fs.writeFileSync(sp, JSON.stringify(resumed, null, 2) + "\n", "utf8");
    process.stdout.write(JSON.stringify(resumed) + "\n");
    process.exit(0);
  }
}

const fresh = {
  version: "1.6.10",
  feature_dir: normFeat,
  tasks_file: normTasks,
  impl_mode: mode,
  graph_enabled: graphEnabled,
  max_iterations: maxIter,
  required_confirmations: reqConf,
  consecutive_clean_audits: 0,
  confirmed_code_fingerprint: null,
  current_iteration: 1,
  status: "running",
  halt_reason: null,
  updated_at: nowUtc,
  history: [],
};
fs.writeFileSync(sp, JSON.stringify(fresh, null, 2) + "\n", "utf8");
process.stdout.write(JSON.stringify(fresh) + "\n");
JS
    then
      return 1
    fi
  else
    if ! "$rt" - "$state_arg" "$feature_dir" "$tasks_file" "$impl_mode" "$max_iterations" "$req_confirm" "$reset_flag" "$graph_flag" "$code_fp" "$open_count" <<'PY'
import datetime, json, os, sys

sp, feat_in, tasks_in, mode, max_str, req_str, reset_str, graph_str, cur_fp, open_cnt_str = sys.argv[1:11]
if mode not in ("single", "team"):
    sys.stderr.write(f"Invalid impl_mode: {mode}\n")
    sys.exit(1)
if not (max_str.isascii() and max_str.isdigit()) or int(max_str) < 1 or int(max_str) > 20:
    sys.stderr.write(f"INVALID_MAX_ITERATIONS: MaxIterations must be an integer between 1 and 20 (got {max_str})\n")
    sys.exit(1)
if not (req_str.isascii() and req_str.isdigit()) or int(req_str) < 1:
    sys.stderr.write(f"RequiredConfirmations must be >= 1 (got {req_str})\n")
    sys.exit(1)
if open_cnt_str != "-1" and not (open_cnt_str.isascii() and open_cnt_str.isdigit()):
    sys.stderr.write(f"Invalid open_count: {open_cnt_str}\n")
    sys.exit(1)
max_iter = int(max_str)
req_conf = int(req_str)
open_cnt = int(open_cnt_str)
reset = (reset_str == "1")
graph_enabled = (graph_str == "1")

def norm_rel(p):
    n = str(p or "").replace("\\", "/")
    while n.startswith("./"):
        n = n[2:]
    return n.rstrip("/")

norm_feat = norm_rel(feat_in)
norm_tasks = norm_rel(tasks_in)
now_utc = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
os.makedirs(os.path.dirname(os.path.abspath(sp)), exist_ok=True)

if os.path.isfile(sp) and not reset:
    with open(sp, "r", encoding="utf-8-sig") as fh:
        ex = json.load(fh)
    ex_feat = norm_rel(ex.get("feature_dir", ""))
    ex_status = str(ex.get("status", ""))
    if ex_feat != norm_feat and ex_status in ("running", "awaiting_confirmation"):
        sys.stderr.write(f"ACTIVE_OTHER_FEATURE: An active autoloop state exists for '{ex_feat}'. Pass --reset or complete that feature first.\n")
        sys.exit(1)
    if ex_feat == norm_feat and ex_status in ("running", "awaiting_confirmation", "halted"):
        hist = ex.get("history") if isinstance(ex.get("history"), list) else []
        raw_ci = ex.get("current_iteration")
        cur_iter = int(raw_ci) if raw_ci is not None else 1
        if cur_iter < 1:
            cur_iter = 1
        max_hist_iter = max((int(h.get("iteration") or 0) for h in hist if isinstance(h, dict)), default=0)
        if ex_status == "halted" and ex.get("halt_reason") == "max_iterations_reached":
            if max_iter <= max_hist_iter:
                sys.stderr.write(f"MAX_ITERATIONS_ALREADY_REACHED: Reached max_iterations ({max_hist_iter}). Pass --max-iterations > {max_hist_iter} or --reset.\n")
                sys.exit(1)
            cur_iter = max_hist_iter + 1
        if cur_iter < 1:
            cur_iter = 1
        fp_changed = bool(cur_fp) and (cur_fp != str(ex.get("confirmed_code_fingerprint") or ""))
        has_open = open_cnt > 0
        keep_confirm = (ex_status == "awaiting_confirmation") and (not fp_changed) and (not has_open)
        resumed = {
            "version": "1.6.10",
            "feature_dir": norm_feat,
            "tasks_file": norm_tasks,
            "impl_mode": mode,
            "graph_enabled": bool(graph_enabled or ex.get("graph_enabled")),
            "max_iterations": max_iter,
            "required_confirmations": req_conf,
            "consecutive_clean_audits": int(ex.get("consecutive_clean_audits") or 0) if keep_confirm else 0,
            "confirmed_code_fingerprint": ex.get("confirmed_code_fingerprint") if keep_confirm else None,
            "current_iteration": cur_iter,
            "status": "awaiting_confirmation" if keep_confirm else "running",
            "halt_reason": None,
            "updated_at": now_utc,
            "history": hist,
        }
        with open(sp, "w", encoding="utf-8", newline="\n") as fh:
            json.dump(resumed, fh, indent=2)
            fh.write("\n")
        sys.stdout.write(json.dumps(resumed) + "\n")
        sys.exit(0)

fresh = {
    "version": "1.6.10",
    "feature_dir": norm_feat,
    "tasks_file": norm_tasks,
    "impl_mode": mode,
    "graph_enabled": graph_enabled,
    "max_iterations": max_iter,
    "required_confirmations": req_conf,
    "consecutive_clean_audits": 0,
    "confirmed_code_fingerprint": None,
    "current_iteration": 1,
    "status": "running",
    "halt_reason": None,
    "updated_at": now_utc,
    "history": [],
}
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(fresh, fh, indent=2)
    fh.write("\n")
sys.stdout.write(json.dumps(fresh) + "\n")
PY
    then
      return 1
    fi
  fi
}

autoloop_step_state() {
  local state_path="${1:?Usage: autoloop_step_state <state_path> <converge_outcome> <open_before_json> <open_after_impl_json> <open_after_conv_json> <fp_before> <fp_after> <finding_sigs_json>}"
  local outcome="${2:?Missing converge_outcome}"
  local ob_json="${3:?Missing open_before_json}"
  local oai_json="${4:?Missing open_after_impl_json}"
  local oac_json="${5:?Missing open_after_conv_json}"
  local fp_before="${6:?Missing fp_before}"
  local fp_after="${7:?Missing fp_after}"
  local sigs_json="${8:?Missing finding_sigs_json}"

  local rt="" rt_is_win=0
  if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys; sys.exit(0 if sys.version_info[0]>=3 else 1)' >/dev/null 2>&1; then
    rt="python3"
    if command -v cygpath >/dev/null 2>&1 && python3 -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' >/dev/null 2>&1; then
      rt_is_win=1
    fi
  elif command -v python >/dev/null 2>&1 && python -c 'import sys; sys.exit(0 if sys.version_info[0]>=3 else 1)' >/dev/null 2>&1; then
    rt="python"
    if command -v cygpath >/dev/null 2>&1 && python -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' >/dev/null 2>&1; then
      rt_is_win=1
    fi
  elif command -v node >/dev/null 2>&1; then
    rt="node"
    if command -v cygpath >/dev/null 2>&1 && node -e 'process.exit(process.platform==="win32"?0:1)' >/dev/null 2>&1; then
      rt_is_win=1
    fi
  else
    echo "Error: python3, python, or node is required for autoloop_step_state." >&2
    return 1
  fi

  local state_arg="$state_path"
  if [ "$rt_is_win" -eq 1 ]; then
    state_arg="$(cygpath -w "$state_path")"
  fi

  if [ "$rt" = "node" ]; then
    if ! node - "$state_arg" "$outcome" "$ob_json" "$oai_json" "$oac_json" "$fp_before" "$fp_after" "$sigs_json" <<'JS'
const fs = require("fs");
const [sp, outcome, obStr, oaiStr, oacStr, fpB, fpA, sigStr] = process.argv.slice(2);
if (!["converged", "tasks_appended", "open_tasks_pending"].includes(outcome)) {
  console.error(`INVALID_CONVERGE_OUTCOME: unsupported outcome '${outcome}'`);
  process.exit(1);
}
if (!fs.existsSync(sp)) {
  console.error(`State file not found: ${sp}`);
  process.exit(1);
}
const st = JSON.parse(fs.readFileSync(sp, "utf8").replace(/^\uFEFF/, ""));
const cleanArr = (raw) => (Array.isArray(raw) ? raw : []).map((x) => String(x || "").trim()).filter(Boolean);
const ob = cleanArr(JSON.parse(obStr));
const oai = cleanArr(JSON.parse(oaiStr));
const oac = cleanArr(JSON.parse(oacStr));
const cmpOrd = (a, b) => (a < b ? -1 : a > b ? 1 : 0);
const canonicalSigs = Array.from(new Set(cleanArr(JSON.parse(sigStr)))).sort(cmpOrd);

if (outcome === "converged" && (canonicalSigs.length > 0 || oac.length > 0)) {
  console.error("INVALID_CONVERGE_OUTCOME: cannot report converged while actionable findings or open [- [ ]] tasks remain");
  process.exit(1);
}
if (outcome !== "converged" && canonicalSigs.length === 0 && oac.length === 0) {
  console.error("INVALID_CONVERGE_OUTCOME: non-converged outcome requires remaining open tasks or findings");
  process.exit(1);
}

const oaiSet = new Set(oai);
const completed = ob.filter((x) => !oaiSet.has(x));
const appended = oac.filter((x) => !oaiSet.has(x));
const codeChanged = fpB !== fpA;
const hist = Array.isArray(st.history) ? st.history.slice() : [];
const curIter = parseInt(st.current_iteration, 10);
const maxIter = parseInt(st.max_iterations, 10);
const reqConf = (Number.isInteger(st.required_confirmations) && st.required_confirmations >= 1) ? st.required_confirmations : 2;
const prevClean = Number.isInteger(st.consecutive_clean_audits) ? st.consecutive_clean_audits : 0;
const prevConfirmedFp = st.confirmed_code_fingerprint ? String(st.confirmed_code_fingerprint) : "";
const prevStatus = String(st.status || "");
const passType = prevStatus === "awaiting_confirmation" ? "confirmation" : "primary";

hist.push({
  iteration: curIter,
  pass_type: passType,
  open_before: ob,
  completed_in_implement: completed,
  open_after_implement: oai,
  appended_in_converge: appended,
  open_after_converge: oac,
  code_fingerprint_before: fpB,
  code_fingerprint_after: fpA,
  code_changed: codeChanged,
  converge_outcome: outcome,
  finding_signatures: canonicalSigs,
});

let decision = "continue";
let newStatus = "running";
let haltReason = null;
let nextIter = curIter;
let newClean = 0;
let newConfirmedFp = null;

if (outcome === "converged") {
  if (prevStatus === "awaiting_confirmation" && prevClean >= 1 && prevConfirmedFp && prevConfirmedFp === fpA) {
    newClean = prevClean + 1;
  } else {
    newClean = 1;
  }
  newConfirmedFp = fpA;
  if (newClean >= reqConf) {
    decision = "converged";
    newStatus = "converged";
  } else {
    decision = "confirm_required";
    newStatus = "awaiting_confirmation";
    nextIter = curIter;
  }
} else if (canonicalSigs.length > 0 && canonicalSigs.every((s) => s.startsWith("unrequested|"))) {
  decision = "halt:human_decision_required";
  newStatus = "halted";
  haltReason = "human_decision_required";
} else if (ob.length > 0 && completed.length === 0 && !codeChanged) {
  decision = "halt:stalled_no_progress";
  newStatus = "halted";
  haltReason = "stalled_no_progress";
} else {
  let repeated = false;
  if (curIter > 1 && canonicalSigs.length > 0) {
    const canonJoined = canonicalSigs.join("\n");
    for (let i = hist.length - 2; i >= 0; i--) {
      const hEntry = hist[i];
      if (hEntry && (parseInt(hEntry.iteration, 10) || 0) < curIter) {
        const prevSigs = Array.from(new Set(cleanArr(hEntry.finding_signatures))).sort(cmpOrd);
        if (prevSigs.length > 0 && prevSigs.join("\n") === canonJoined) {
          repeated = true;
          break;
        }
      }
    }
  }
  if (repeated) {
    decision = "halt:repeated_findings_oscillation";
    newStatus = "halted";
    haltReason = "repeated_findings_oscillation";
  } else if (curIter >= maxIter) {
    decision = "halt:max_iterations_reached";
    newStatus = "halted";
    haltReason = "max_iterations_reached";
  } else {
    decision = "continue";
    newStatus = "running";
    nextIter = curIter + 1;
  }
}

const nowUtc = new Date().toISOString().replace(/\.\d{3}Z$/, "Z");
const updated = {
  version: "1.6.10",
  feature_dir: st.feature_dir,
  tasks_file: st.tasks_file,
  impl_mode: st.impl_mode,
  graph_enabled: Boolean(st.graph_enabled),
  max_iterations: maxIter,
  required_confirmations: reqConf,
  consecutive_clean_audits: newClean,
  confirmed_code_fingerprint: newConfirmedFp,
  current_iteration: nextIter,
  status: newStatus,
  halt_reason: haltReason,
  updated_at: nowUtc,
  history: hist,
};
fs.writeFileSync(sp, JSON.stringify(updated, null, 2) + "\n", "utf8");
process.stdout.write(decision + "\n");
JS
    then
      return 1
    fi
  else
    if ! "$rt" - "$state_arg" "$outcome" "$ob_json" "$oai_json" "$oac_json" "$fp_before" "$fp_after" "$sigs_json" <<'PY'
import datetime, json, os, sys

sp, outcome, ob_str, oai_str, oac_str, fp_b, fp_a, sig_str = sys.argv[1:9]
if outcome not in ("converged", "tasks_appended", "open_tasks_pending"):
    sys.stderr.write(f"INVALID_CONVERGE_OUTCOME: unsupported outcome '{outcome}'\n")
    sys.exit(1)
if not os.path.isfile(sp):
    sys.stderr.write(f"State file not found: {sp}\n")
    sys.exit(1)

with open(sp, "r", encoding="utf-8-sig") as fh:
    st = json.load(fh)

def clean_arr(raw):
    if not isinstance(raw, list):
        return []
    return [str(x).strip() for x in raw if str(x or "").strip()]

ob = clean_arr(json.loads(ob_str))
oai = clean_arr(json.loads(oai_str))
oac = clean_arr(json.loads(oac_str))
canonical_sigs = sorted(set(clean_arr(json.loads(sig_str))))

if outcome == "converged" and (canonical_sigs or oac):
    sys.stderr.write("INVALID_CONVERGE_OUTCOME: cannot report converged while actionable findings or open [- [ ]] tasks remain\n")
    sys.exit(1)
if outcome != "converged" and not canonical_sigs and not oac:
    sys.stderr.write("INVALID_CONVERGE_OUTCOME: non-converged outcome requires remaining open tasks or findings\n")
    sys.exit(1)

oai_set = set(oai)
completed = [x for x in ob if x not in oai_set]
appended = [x for x in oac if x not in oai_set]
code_changed = (fp_b != fp_a)
hist = list(st.get("history") or [])
cur_iter = int(st["current_iteration"])
max_iter = int(st["max_iterations"])
raw_req = st.get("required_confirmations")
req_conf = int(raw_req) if isinstance(raw_req, int) and raw_req >= 1 else 2
raw_clean = st.get("consecutive_clean_audits")
prev_clean = int(raw_clean) if isinstance(raw_clean, int) and raw_clean >= 0 else 0
prev_confirmed_fp = str(st.get("confirmed_code_fingerprint") or "")
prev_status = str(st.get("status") or "")
pass_type = "confirmation" if prev_status == "awaiting_confirmation" else "primary"

hist.append({
    "iteration": cur_iter,
    "pass_type": pass_type,
    "open_before": ob,
    "completed_in_implement": completed,
    "open_after_implement": oai,
    "appended_in_converge": appended,
    "open_after_converge": oac,
    "code_fingerprint_before": fp_b,
    "code_fingerprint_after": fp_a,
    "code_changed": code_changed,
    "converge_outcome": outcome,
    "finding_signatures": canonical_sigs,
})

decision = "continue"
new_status = "running"
halt_reason = None
next_iter = cur_iter
new_clean = 0
new_confirmed_fp = None

if outcome == "converged":
    if prev_status == "awaiting_confirmation" and prev_clean >= 1 and prev_confirmed_fp and prev_confirmed_fp == fp_a:
        new_clean = prev_clean + 1
    else:
        new_clean = 1
    new_confirmed_fp = fp_a
    if new_clean >= req_conf:
        decision = "converged"
        new_status = "converged"
    else:
        decision = "confirm_required"
        new_status = "awaiting_confirmation"
        next_iter = cur_iter
elif canonical_sigs and all(s.startswith("unrequested|") for s in canonical_sigs):
    decision = "halt:human_decision_required"
    new_status = "halted"
    halt_reason = "human_decision_required"
elif ob and not completed and not code_changed:
    decision = "halt:stalled_no_progress"
    new_status = "halted"
    halt_reason = "stalled_no_progress"
else:
    repeated = False
    if cur_iter > 1 and canonical_sigs:
        for idx in range(len(hist) - 2, -1, -1):
            h_entry = hist[idx]
            if isinstance(h_entry, dict) and int(h_entry.get("iteration") or 0) < cur_iter:
                prev_sigs = sorted(set(clean_arr(h_entry.get("finding_signatures"))))
                if prev_sigs and prev_sigs == canonical_sigs:
                    repeated = True
                    break
    if repeated:
        decision = "halt:repeated_findings_oscillation"
        new_status = "halted"
        halt_reason = "repeated_findings_oscillation"
    elif cur_iter >= max_iter:
        decision = "halt:max_iterations_reached"
        new_status = "halted"
        halt_reason = "max_iterations_reached"
    else:
        decision = "continue"
        new_status = "running"
        next_iter = cur_iter + 1

now_utc = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
updated = {
    "version": "1.6.10",
    "feature_dir": st["feature_dir"],
    "tasks_file": st["tasks_file"],
    "impl_mode": st["impl_mode"],
    "graph_enabled": bool(st.get("graph_enabled")),
    "max_iterations": max_iter,
    "required_confirmations": req_conf,
    "consecutive_clean_audits": new_clean,
    "confirmed_code_fingerprint": new_confirmed_fp,
    "current_iteration": next_iter,
    "status": new_status,
    "halt_reason": halt_reason,
    "updated_at": now_utc,
    "history": hist,
}
with open(sp, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(updated, fh, indent=2)
    fh.write("\n")
sys.stdout.write(decision + "\n")
PY
    then
      return 1
    fi
  fi
}
```

---

### 4.1 Zero-Token Graph Impact Cache & Stamp Helpers (`--graph` / Auto-Detect)

Used strictly **before Phase A** (never inside Phase B `speckit-converge-auditor` or Phase A `speckit-reviewer` snapshot windows) when `graph_enabled == true`:
- **Team-Implement Crash/Resume Isolation**: When `impl_mode == "team"` and `.specify/.team-implement-state.json` exists for the active `FEATURE_DIR` with any uncompleted/resumable wave (`status` in `"dispatched"`, `"integrated"`, `"verified"`), **defer/skip** overwriting `<FEATURE_DIR>/impact-report.md` until resuming waves reach `"completed"` so `Resolve-WaveVerifiedResume` (`Get-WaveReviewSnapshot -ExcludeTasks`) is never invalidated.
- **Loop `2+` Gating**: On Iteration `1`, run `impact` when `open_count > 0` and `code_tasks_sha256` misses or `impact-report.md` is absent; on Iterations `2+`, re-run `impact` **only** when `impl_mode == "team"` AND `open_parallel_count >= 2` AND hash mismatches.

#### PowerShell (`pwsh` 7+ recommended; Windows PowerShell 5.1 compatible — `Get-AutoloopGraphImpactDecision`, `Set-AutoloopImpactReportHash`)

```powershell
function Get-AutoloopGraphImpactDecision {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$TasksPath,
        [string]$RepoRoot = (Get-Location).ProviderPath,
        [ValidateSet('single', 'team')][string]$ImplMode = 'single',
        [int]$CurrentIteration = 1,
        [ValidateSet('running', 'awaiting_confirmation')][string]$Status = 'running',
        [switch]$AsJson
    )
    if ($CurrentIteration -lt 1) { throw "CurrentIteration must be >= 1 (got $CurrentIteration)" }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)

    $ws = Get-AutoloopWorkspaceStatus -TasksPath $TasksPath -RepoRoot $RepoRoot
    $rootFull = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($RepoRoot)
    function Invoke-ImpGitUtf8([string]$GitDir, [string[]]$GitArgs) {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'git'
        $allArgs = @('-C', $GitDir) + $GitArgs
        $psi.Arguments = (($allArgs | ForEach-Object {
            if ($_ -eq '') { '""' }
            elseif ($_ -match '[\s"]') { '"' + ($_ -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' }
            else { $_ }
        }) -join ' ')
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $proc = $null; $ms = $null
        try {
            $proc = [System.Diagnostics.Process]::Start($psi)
            $ms = New-Object System.IO.MemoryStream
            $outTask = $proc.StandardOutput.BaseStream.CopyToAsync($ms)
            $errTask = $proc.StandardError.ReadToEndAsync()
            $outTask.Wait(); [void]$errTask.GetAwaiter().GetResult(); $proc.WaitForExit()
            return [pscustomobject]@{ ExitCode = $proc.ExitCode; Text = [System.Text.Encoding]::UTF8.GetString($ms.ToArray()).Trim() }
        } catch {
            return [pscustomobject]@{ ExitCode = 1; Text = '' }
        } finally {
            if ($ms) { $ms.Dispose() }
            if ($proc) { $proc.Dispose() }
        }
    }
    $gcRes = Invoke-ImpGitUtf8 $rootFull @('rev-parse', '--is-inside-work-tree')
    $isGit = ($gcRes.ExitCode -eq 0 -and $gcRes.Text -eq 'true')
    $baseDir = $rootFull
    if ($isGit) {
        $topRes = Invoke-ImpGitUtf8 $rootFull @('rev-parse', '--show-toplevel')
        if ($topRes.ExitCode -eq 0 -and -not [string]::IsNullOrWhiteSpace($topRes.Text)) {
            $baseDir = [System.IO.Path]::GetFullPath($topRes.Text)
        }
    }

    $tasksFull = if ([System.IO.Path]::IsPathRooted($TasksPath)) {
        [System.IO.Path]::GetFullPath($TasksPath)
    } else {
        [System.IO.Path]::GetFullPath((Join-Path $baseDir $TasksPath))
    }
    $tasksParent = Split-Path -Parent $tasksFull
    $impactReportFull = if ($tasksParent) { Join-Path $tasksParent 'impact-report.md' } else { Join-Path $baseDir 'impact-report.md' }
    $impactReportNorm = $impactReportFull.Replace('\', '/')

    $rawTaskBytes = [System.IO.File]::ReadAllBytes($tasksFull)
    $rawTasks = if ($rawTaskBytes.Length -ge 3 -and $rawTaskBytes[0] -eq 0xEF -and $rawTaskBytes[1] -eq 0xBB -and $rawTaskBytes[2] -eq 0xBF) {
        $utf8NoBom.GetString($rawTaskBytes, 3, $rawTaskBytes.Length - 3)
    } else {
        $utf8NoBom.GetString($rawTaskBytes)
    }
    $normTasks = ($rawTasks -replace "`r`n", "`n") -replace "`r", "`n"
    $openParallelCount = 0
    foreach ($line in ($normTasks -split "`n")) {
        if ($line -cmatch '^\s*-\s*\[\s*\]\s+(?:.*\s)?\[P\](?:\s|$)') {
            $openParallelCount++
        }
    }

    function Get-AutoloopMdCodeMask([System.Collections.Generic.List[string]]$MdLines) {
        $codeMask = New-Object bool[] $MdLines.Count
        $listStack = New-Object System.Collections.Generic.List[int]
        $inFence = $false; $fenceChar = ''; $fenceLen = 0; $fenceStartIdx = -1; $fenceCloseMaxIndent = 3
        for ($i = 0; $i -lt $MdLines.Count; $i++) {
            $ln = $MdLines[$i]
            $leadCols = 0
            $firstNonWs = 0
            while ($firstNonWs -lt $ln.Length -and ($ln[$firstNonWs] -eq ' ' -or $ln[$firstNonWs] -eq "`t")) {
                if ($ln[$firstNonWs] -eq ' ') { $leadCols++ } else { $leadCols += (4 - ($leadCols % 4)) }
                $firstNonWs++
            }
            $rest = $ln.Substring($firstNonWs)
            if (-not $inFence) {
                $isBlank = [string]::IsNullOrWhiteSpace($ln)
                if (-not $isBlank) {
                    while ($listStack.Count -gt 0 -and $leadCols -lt $listStack[$listStack.Count - 1]) {
                        $listStack.RemoveAt($listStack.Count - 1)
                    }
                    $baseIndent = if ($listStack.Count -gt 0) { $listStack[$listStack.Count - 1] } else { 0 }
                    if ($leadCols -le ($baseIndent + 3)) {
                        $lm = [regex]::Match($rest, '^([-+*]|[0-9]{1,9}[.)])(?:([ \t]+)|$)')
                        if ($lm.Success) {
                            $marker = $lm.Groups[1].Value
                            $wsAfter = $lm.Groups[2].Value
                            $afterWs = $rest.Substring($marker.Length + $wsAfter.Length)
                            $col = $leadCols + $marker.Length
                            for ($wi = 0; $wi -lt $wsAfter.Length; $wi++) {
                                if ($wsAfter[$wi] -eq ' ') { $col++ } else { $col += (4 - ($col % 4)) }
                            }
                            $wsCols = $col - ($leadCols + $marker.Length)
                            $contentIndent = if ([string]::IsNullOrEmpty($wsAfter) -or [string]::IsNullOrWhiteSpace($afterWs) -or ($wsCols -gt 4)) { $leadCols + $marker.Length + 1 } else { $col }
                            $listStack.Add($contentIndent)
                            $baseIndent = $contentIndent
                        }
                    }
                } else {
                    $baseIndent = if ($listStack.Count -gt 0) { $listStack[$listStack.Count - 1] } else { 0 }
                }
                $allowedFenceIndent = $baseIndent + 3
                if ((-not $isBlank) -and ($leadCols -le $allowedFenceIndent)) {
                    $fm = [regex]::Match($rest, '^(`{3,})[^`]*$')
                    if (-not $fm.Success) { $fm = [regex]::Match($rest, '^(~{3,})') }
                    if ($fm.Success) {
                        $tok = $fm.Groups[1].Value
                        $inFence = $true
                        $fenceChar = $tok.Substring(0, 1)
                        $fenceLen = $tok.Length
                        $fenceStartIdx = $i
                        $fenceCloseMaxIndent = $allowedFenceIndent
                        $codeMask[$i] = $true
                        continue
                    }
                }
                if ((-not $isBlank) -and ($leadCols -ge ($baseIndent + 4))) {
                    $codeMask[$i] = $true
                    continue
                }
            } else {
                $codeMask[$i] = $true
                if ($leadCols -le $fenceCloseMaxIndent) {
                    $cm = [regex]::Match($rest, '^(`{3,}|~{3,})[ \t]*$')
                    if ($cm.Success) {
                        $closeTok = $cm.Groups[1].Value
                        if ($closeTok.Substring(0, 1) -ceq $fenceChar -and $closeTok.Length -ge $fenceLen) {
                            $inFence = $false; $fenceChar = ''; $fenceLen = 0; $fenceStartIdx = -1; $fenceCloseMaxIndent = 3
                        }
                    }
                }
            }
        }
        return [pscustomobject]@{
            CodeMask         = $codeMask
            UnclosedFenceIdx = if ($inFence) { $fenceStartIdx } else { -1 }
        }
    }

    $impactExists = Test-Path -LiteralPath $impactReportFull -PathType Leaf
    $recordedHash = $null
    if ($impactExists) {
        $rawImpBytes = [System.IO.File]::ReadAllBytes($impactReportFull)
        $rawImp = if ($rawImpBytes.Length -ge 3 -and $rawImpBytes[0] -eq 0xEF -and $rawImpBytes[1] -eq 0xBB -and $rawImpBytes[2] -eq 0xBF) {
            $utf8NoBom.GetString($rawImpBytes, 3, $rawImpBytes.Length - 3)
        } else {
            $utf8NoBom.GetString($rawImpBytes)
        }
        $normImp = ($rawImp -replace "`r`n", "`n") -replace "`r", "`n"
        if ($normImp.EndsWith("`n", [System.StringComparison]::Ordinal)) {
            $normImp = $normImp.Substring(0, $normImp.Length - 1)
        }
        $impLines = New-Object System.Collections.Generic.List[string]
        if ($normImp.Length -gt 0) {
            foreach ($ln in ($normImp -split "`n")) { $impLines.Add($ln) }
        }
        $codeMask = (Get-AutoloopMdCodeMask $impLines).CodeMask
        $tokenRe = New-Object System.Text.RegularExpressions.Regex(
            '((`+)(?:(?!\2)[\s\S])*?\2)|(<!--\s*speckit-graph-impact-sha256:\s*([0-9a-fA-F]{64})\s*-->)|(<!--[\s\S]*?(?:-->|\z))',
            [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
        )
        $legacyHashes = New-Object System.Collections.Generic.List[string]
        $maskedSegments = New-Object System.Collections.Generic.List[string]
        $idx = 0
        while ($idx -lt $impLines.Count) {
            if ($codeMask[$idx]) { $idx++; continue }
            $s = $idx
            while ($idx -lt $impLines.Count -and (-not $codeMask[$idx])) { $idx++ }
            $e = $idx - 1
            $segArr = New-Object string[] ($e - $s + 1)
            for ($j = $s; $j -le $e; $j++) { $segArr[$j - $s] = $impLines[$j] }
            $segText = $segArr -join "`n"
            $sb = New-Object System.Text.StringBuilder
            $pos = 0
            foreach ($m in $tokenRe.Matches($segText)) {
                if ($m.Index -gt $pos) { [void]$sb.Append($segText, $pos, $m.Index - $pos) }
                if ($m.Groups[3].Success) {
                    $legacyHashes.Add($m.Groups[4].Value.ToLowerInvariant())
                }
                $nlCount = 0
                $mv = $m.Value
                for ($ci = 0; $ci -lt $mv.Length; $ci++) { if ($mv[$ci] -eq "`n") { $nlCount++ } }
                [void]$sb.Append([char]1)
                if ($nlCount -gt 0) {
                    [void]$sb.Append([char]10, $nlCount)
                    [void]$sb.Append([char]1)
                }
                $pos = $m.Index + $m.Length
            }
            if ($pos -lt $segText.Length) { [void]$sb.Append($segText, $pos, $segText.Length - $pos) }
            $maskedSegments.Add($sb.ToString())
        }
        $maskedImp = ($maskedSegments.ToArray() -join "`n")
        $hm = [regex]::Match($maskedImp, '(?im)^[ \t]*-\s*\*\*Code \+ Tasks SHA-256\*\*:\s*([0-9a-f]{64})\b')
        if ($hm.Success) {
            $recordedHash = $hm.Groups[1].Value.ToLowerInvariant()
        } elseif ($legacyHashes.Count -gt 0) {
            $recordedHash = $legacyHashes[0]
        }
    }

    $currentHash = [string]$ws.code_tasks_sha256
    $openCount = [int]$ws.open_count
    $shouldRun = $false
    $action = 'skip_loop2_gate'

    if ($Status -ceq 'awaiting_confirmation') {
        $shouldRun = $false
        $action = 'skip_confirmation'
    } elseif ($CurrentIteration -eq 1) {
        if ($openCount -eq 0) {
            $shouldRun = $false
            $action = 'skip_no_open_tasks'
        } elseif ($impactExists -and ($null -ne $recordedHash) -and ($recordedHash -ceq $currentHash)) {
            $shouldRun = $false
            $action = 'reuse'
        } else {
            $shouldRun = $true
            $action = 'run_impact'
        }
    } else {
        if (($ImplMode -cne 'team') -or ($openParallelCount -lt 2)) {
            $shouldRun = $false
            $action = 'skip_loop2_gate'
        } elseif ($impactExists -and ($null -ne $recordedHash) -and ($recordedHash -ceq $currentHash)) {
            $shouldRun = $false
            $action = 'reuse'
        } else {
            $shouldRun = $true
            $action = 'run_impact'
        }
    }

    $result = [ordered]@{
        should_run          = $shouldRun
        action              = $action
        current_hash        = $currentHash
        recorded_hash       = $recordedHash
        open_count          = $openCount
        open_parallel_count = $openParallelCount
        impact_report_path  = $impactReportNorm
    }
    if ($AsJson) {
        $json = $result | ConvertTo-Json -Depth 5 -Compress
        return [regex]::Replace($json, '[^\x00-\x7F]', { param($m) '\u{0:x4}' -f [int][char]$m.Value })
    }
    return [pscustomobject]$result
}

function Set-AutoloopImpactReportHash {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ImpactReportPath,
        [Parameter(Mandatory = $true)][string]$CodeTasksSha256,
        [switch]$AsJson
    )
    if ($CodeTasksSha256 -notmatch '^[0-9a-fA-F]{64}$') {
        throw "INVALID_SHA256: CodeTasksSha256 must be a 64-character hex string (got '$CodeTasksSha256')"
    }
    $hex = $CodeTasksSha256.ToLowerInvariant()
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    $impFull = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ImpactReportPath)
    $impNorm = $impFull.Replace('\', '/')

    if (-not (Test-Path -LiteralPath $impFull -PathType Leaf)) {
        $miss = [ordered]@{
            stamped            = $false
            impact_report_path = $impNorm
            code_tasks_sha256  = $hex
        }
        if ($AsJson) {
            $json = $miss | ConvertTo-Json -Depth 5 -Compress
            return [regex]::Replace($json, '[^\x00-\x7F]', { param($m) '\u{0:x4}' -f [int][char]$m.Value })
        }
        return [pscustomobject]$miss
    }

    $rawBytes = [System.IO.File]::ReadAllBytes($impFull)
    $raw = if ($rawBytes.Length -ge 3 -and $rawBytes[0] -eq 0xEF -and $rawBytes[1] -eq 0xBB -and $rawBytes[2] -eq 0xBF) {
        $utf8NoBom.GetString($rawBytes, 3, $rawBytes.Length - 3)
    } else {
        $utf8NoBom.GetString($rawBytes)
    }
    $norm = ($raw -replace "`r`n", "`n") -replace "`r", "`n"
    if ($norm.EndsWith("`n", [System.StringComparison]::Ordinal)) {
        $norm = $norm.Substring(0, $norm.Length - 1)
    }
    $lines = New-Object System.Collections.Generic.List[string]
    if ($norm.Length -gt 0) {
        foreach ($ln in ($norm -split "`n")) { $lines.Add($ln) }
    }

    function Get-AutoloopMdCodeMask([System.Collections.Generic.List[string]]$MdLines) {
        $codeMask = New-Object bool[] $MdLines.Count
        $listStack = New-Object System.Collections.Generic.List[int]
        $inFence = $false; $fenceChar = ''; $fenceLen = 0; $fenceStartIdx = -1; $fenceCloseMaxIndent = 3
        for ($i = 0; $i -lt $MdLines.Count; $i++) {
            $ln = $MdLines[$i]
            $leadCols = 0
            $firstNonWs = 0
            while ($firstNonWs -lt $ln.Length -and ($ln[$firstNonWs] -eq ' ' -or $ln[$firstNonWs] -eq "`t")) {
                if ($ln[$firstNonWs] -eq ' ') { $leadCols++ } else { $leadCols += (4 - ($leadCols % 4)) }
                $firstNonWs++
            }
            $rest = $ln.Substring($firstNonWs)
            if (-not $inFence) {
                $isBlank = [string]::IsNullOrWhiteSpace($ln)
                if (-not $isBlank) {
                    while ($listStack.Count -gt 0 -and $leadCols -lt $listStack[$listStack.Count - 1]) {
                        $listStack.RemoveAt($listStack.Count - 1)
                    }
                    $baseIndent = if ($listStack.Count -gt 0) { $listStack[$listStack.Count - 1] } else { 0 }
                    if ($leadCols -le ($baseIndent + 3)) {
                        $lm = [regex]::Match($rest, '^([-+*]|[0-9]{1,9}[.)])(?:([ \t]+)|$)')
                        if ($lm.Success) {
                            $marker = $lm.Groups[1].Value
                            $wsAfter = $lm.Groups[2].Value
                            $afterWs = $rest.Substring($marker.Length + $wsAfter.Length)
                            $col = $leadCols + $marker.Length
                            for ($wi = 0; $wi -lt $wsAfter.Length; $wi++) {
                                if ($wsAfter[$wi] -eq ' ') { $col++ } else { $col += (4 - ($col % 4)) }
                            }
                            $wsCols = $col - ($leadCols + $marker.Length)
                            $contentIndent = if ([string]::IsNullOrEmpty($wsAfter) -or [string]::IsNullOrWhiteSpace($afterWs) -or ($wsCols -gt 4)) { $leadCols + $marker.Length + 1 } else { $col }
                            $listStack.Add($contentIndent)
                            $baseIndent = $contentIndent
                        }
                    }
                } else {
                    $baseIndent = if ($listStack.Count -gt 0) { $listStack[$listStack.Count - 1] } else { 0 }
                }
                $allowedFenceIndent = $baseIndent + 3
                if ((-not $isBlank) -and ($leadCols -le $allowedFenceIndent)) {
                    $fm = [regex]::Match($rest, '^(`{3,})[^`]*$')
                    if (-not $fm.Success) { $fm = [regex]::Match($rest, '^(~{3,})') }
                    if ($fm.Success) {
                        $tok = $fm.Groups[1].Value
                        $inFence = $true
                        $fenceChar = $tok.Substring(0, 1)
                        $fenceLen = $tok.Length
                        $fenceStartIdx = $i
                        $fenceCloseMaxIndent = $allowedFenceIndent
                        $codeMask[$i] = $true
                        continue
                    }
                }
                if ((-not $isBlank) -and ($leadCols -ge ($baseIndent + 4))) {
                    $codeMask[$i] = $true
                    continue
                }
            } else {
                $codeMask[$i] = $true
                if ($leadCols -le $fenceCloseMaxIndent) {
                    $cm = [regex]::Match($rest, '^(`{3,}|~{3,})[ \t]*$')
                    if ($cm.Success) {
                        $closeTok = $cm.Groups[1].Value
                        if ($closeTok.Substring(0, 1) -ceq $fenceChar -and $closeTok.Length -ge $fenceLen) {
                            $inFence = $false; $fenceChar = ''; $fenceLen = 0; $fenceStartIdx = -1; $fenceCloseMaxIndent = 3
                        }
                    }
                }
            }
        }
        return [pscustomobject]@{
            CodeMask         = $codeMask
            UnclosedFenceIdx = if ($inFence) { $fenceStartIdx } else { -1 }
        }
    }

    $tokenRe = New-Object System.Text.RegularExpressions.Regex(
        '((`+)(?:(?!\2)[\s\S])*?\2)|(<!--\s*speckit-graph-impact-sha256:\s*([0-9a-fA-F]{64})\s*-->)|(<!--[\s\S]*?(?:-->|\z))',
        [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
    )
    $sentinel = ([char]0) + 'SPECKIT_STAMP_DEL' + ([char]0)
    $sentinelStripRe = New-Object System.Text.RegularExpressions.Regex('[ \t]*\x00SPECKIT_STAMP_DEL\x00')

    $rawCodeMask = (Get-AutoloopMdCodeMask $lines).CodeMask
    $cleanedLines = New-Object System.Collections.Generic.List[string]
    $idx = 0
    while ($idx -lt $lines.Count) {
        if ($rawCodeMask[$idx]) {
            $cleanedLines.Add($lines[$idx])
            $idx++
            continue
        }
        $s = $idx
        while ($idx -lt $lines.Count -and (-not $rawCodeMask[$idx])) { $idx++ }
        $e = $idx - 1
        $segArr = New-Object string[] ($e - $s + 1)
        for ($j = $s; $j -le $e; $j++) { $segArr[$j - $s] = $lines[$j] }
        $segText = $segArr -join "`n"
        $sb = New-Object System.Text.StringBuilder
        $pos = 0
        $hasLegacy = $false
        foreach ($m in $tokenRe.Matches($segText)) {
            if ($m.Groups[3].Success) {
                $hasLegacy = $true
                if ($m.Index -gt $pos) { [void]$sb.Append($segText, $pos, $m.Index - $pos) }
                [void]$sb.Append($sentinel)
                $pos = $m.Index + $m.Length
            }
        }
        if (-not $hasLegacy) {
            for ($j = $s; $j -le $e; $j++) { $cleanedLines.Add($lines[$j]) }
        } else {
            if ($pos -lt $segText.Length) { [void]$sb.Append($segText, $pos, $segText.Length - $pos) }
            foreach ($rl in ($sb.ToString() -split "`n")) {
                if ($rl.IndexOf($sentinel, [System.StringComparison]::Ordinal) -ge 0) {
                    $stripped = $sentinelStripRe.Replace($rl, '')
                    if (-not [string]::IsNullOrWhiteSpace($stripped)) {
                        $cleanedLines.Add($stripped)
                    }
                } else {
                    $cleanedLines.Add($rl)
                }
            }
        }
    }
    $lines = $cleanedLines

    $codeInfo = Get-AutoloopMdCodeMask $lines
    $codeMask = $codeInfo.CodeMask
    $unclosedFenceIdx = $codeInfo.UnclosedFenceIdx
    $activeMask = New-Object bool[] $lines.Count
    if ($lines.Count -gt 0) {
        [System.Array]::Copy($codeMask, $activeMask, $lines.Count)
    }
    $unclosedCommentIdx = -1
    $idx = 0
    while ($idx -lt $lines.Count) {
        if ($codeMask[$idx]) { $idx++; continue }
        $s = $idx
        while ($idx -lt $lines.Count -and (-not $codeMask[$idx])) { $idx++ }
        $e = $idx - 1
        $segArr = New-Object string[] ($e - $s + 1)
        for ($j = $s; $j -le $e; $j++) { $segArr[$j - $s] = $lines[$j] }
        $segText = $segArr -join "`n"
        foreach ($m in $tokenRe.Matches($segText)) {
            $beforeMatch = $segText.Substring(0, $m.Index)
            $l0 = $s
            for ($ci = 0; $ci -lt $beforeMatch.Length; $ci++) { if ($beforeMatch[$ci] -eq "`n") { $l0++ } }
            $mv = $m.Value
            $k = 0
            for ($ci = 0; $ci -lt $mv.Length; $ci++) { if ($mv[$ci] -eq "`n") { $k++ } }
            if ($m.Groups[1].Success) {
                if ($k -ge 1) {
                    for ($li = $l0 + 1; $li -le ($l0 + $k) -and $li -lt $lines.Count; $li++) {
                        $activeMask[$li] = $true
                    }
                }
            } elseif ($m.Groups[5].Success) {
                for ($li = $l0 + 1; $li -le ($l0 + $k) -and $li -lt $lines.Count; $li++) {
                    $activeMask[$li] = $true
                }
                $lastNl = $beforeMatch.LastIndexOf("`n", [System.StringComparison]::Ordinal)
                $c0 = if ($lastNl -lt 0) { $m.Index } else { $m.Index - $lastNl - 1 }
                if ([string]::IsNullOrWhiteSpace($lines[$l0].Substring(0, $c0))) {
                    $activeMask[$l0] = $true
                }
                if ((-not $mv.EndsWith('-->', [System.StringComparison]::Ordinal)) -and ($unclosedCommentIdx -lt 0)) {
                    $unclosedCommentIdx = $l0
                }
            }
        }
    }

    $hashLine = "- **Code + Tasks SHA-256**: $hex"
    $existingIdxs = New-Object System.Collections.Generic.List[int]
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ((-not $activeMask[$i]) -and $lines[$i] -match '(?i)^[ \t]*-\s*\*\*Code \+ Tasks SHA-256\*\*:') {
            $existingIdxs.Add($i)
        }
    }
    if ($existingIdxs.Count -gt 0) {
        $leadWs = ([regex]::Match($lines[$existingIdxs[0]], '^[ \t]*')).Value
        $lines[$existingIdxs[0]] = $leadWs + $hashLine
        for ($k = $existingIdxs.Count - 1; $k -ge 1; $k--) {
            $lines.RemoveAt($existingIdxs[$k])
        }
    } else {
        $targetIdx = -1
        for ($i = 0; $i -lt $lines.Count; $i++) {
            if ((-not $activeMask[$i]) -and $lines[$i] -match '(?i)^[ \t]*-\s*\*\*Target Files\*\*:') { $targetIdx = $i; break }
        }
        if ($targetIdx -ge 0) {
            $tLeadWs = ([regex]::Match($lines[$targetIdx], '^[ \t]*')).Value
            $lines.Insert($targetIdx + 1, $tLeadWs + $hashLine)
        } else {
            $snapIdx = -1
            for ($i = 0; $i -lt $lines.Count; $i++) {
                if ((-not $activeMask[$i]) -and $lines[$i] -match '(?i)^##\s+Snapshot & Scope Metadata\s*$') { $snapIdx = $i; break }
            }
            if ($snapIdx -ge 0) {
                if (($snapIdx + 1 -lt $lines.Count) -and [string]::IsNullOrWhiteSpace($lines[$snapIdx + 1])) {
                    $lines.Insert($snapIdx + 2, $hashLine)
                } elseif ($snapIdx + 1 -lt $lines.Count) {
                    $lines.Insert($snapIdx + 1, $hashLine)
                } else {
                    $lines.Add('')
                    $lines.Add($hashLine)
                }
            } else {
                $hIdx = -1
                for ($i = 0; $i -lt $lines.Count; $i++) {
                    if ((-not $activeMask[$i]) -and $lines[$i] -match '^#\s+') { $hIdx = $i; break }
                }
                if ($hIdx -ge 0) {
                    $ins = New-Object System.Collections.Generic.List[string]
                    if (($hIdx + 1 -lt $lines.Count) -and [string]::IsNullOrWhiteSpace($lines[$hIdx + 1])) {
                        $ins.Add('## Snapshot & Scope Metadata')
                        $ins.Add('')
                        $ins.Add($hashLine)
                        if (($hIdx + 2 -lt $lines.Count) -and (-not [string]::IsNullOrWhiteSpace($lines[$hIdx + 2]))) {
                            $ins.Add('')
                        }
                        $lines.InsertRange($hIdx + 2, [string[]]$ins.ToArray())
                    } else {
                        $ins.Add('')
                        $ins.Add('## Snapshot & Scope Metadata')
                        $ins.Add('')
                        $ins.Add($hashLine)
                        if (($hIdx + 1 -lt $lines.Count) -and (-not [string]::IsNullOrWhiteSpace($lines[$hIdx + 1]))) {
                            $ins.Add('')
                        }
                        $lines.InsertRange($hIdx + 1, [string[]]$ins.ToArray())
                    }
                } else {
                    $earliestUnclosedIdx = if ($unclosedFenceIdx -ge 0 -and $unclosedCommentIdx -ge 0) {
                        [Math]::Min($unclosedFenceIdx, $unclosedCommentIdx)
                    } elseif ($unclosedFenceIdx -ge 0) {
                        $unclosedFenceIdx
                    } else {
                        $unclosedCommentIdx
                    }
                    if ($earliestUnclosedIdx -ge 0) {
                        $ins = New-Object System.Collections.Generic.List[string]
                        if (($earliestUnclosedIdx -gt 0) -and (-not [string]::IsNullOrWhiteSpace($lines[$earliestUnclosedIdx - 1]))) {
                            $ins.Add('')
                        }
                        $ins.Add('## Snapshot & Scope Metadata')
                        $ins.Add('')
                        $ins.Add($hashLine)
                        $ins.Add('')
                        $lines.InsertRange($earliestUnclosedIdx, [string[]]$ins.ToArray())
                    } else {
                        if (($lines.Count -gt 0) -and (-not [string]::IsNullOrWhiteSpace($lines[$lines.Count - 1]))) {
                            $lines.Add('')
                        }
                        $lines.Add('## Snapshot & Scope Metadata')
                        $lines.Add('')
                        $lines.Add($hashLine)
                    }
                }
            }
        }
    }

    $outText = ($lines.ToArray() -join "`n") + "`n"
    [System.IO.File]::WriteAllText($impFull, $outText, $utf8NoBom)
    $ok = [ordered]@{
        stamped            = $true
        impact_report_path = $impNorm
        code_tasks_sha256  = $hex
    }
    if ($AsJson) {
        $json = $ok | ConvertTo-Json -Depth 5 -Compress
        return [regex]::Replace($json, '[^\x00-\x7F]', { param($m) '\u{0:x4}' -f [int][char]$m.Value })
    }
    return [pscustomobject]$ok
}
```

#### Bash (`autoloop_graph_impact_decision`, `autoloop_stamp_impact_hash` — Python 3 or Node fallback)

```bash
autoloop_graph_impact_decision() {
  local tasks_path="${1:?Usage: autoloop_graph_impact_decision <tasks_path> [repo_root] [impl_mode] [current_iteration] [status]}"
  local repo_root="${2:-$(pwd)}"
  local impl_mode="${3:-single}"
  local current_iteration="${4:-1}"
  local status="${5:-running}"

  if [ "$impl_mode" != "single" ] && [ "$impl_mode" != "team" ]; then
    echo "Invalid impl_mode: $impl_mode" >&2
    return 1
  fi
  case "$current_iteration" in
    ''|*[!0-9]*) echo "CurrentIteration must be >= 1 (got $current_iteration)" >&2; return 1 ;;
  esac
  if [ "$current_iteration" -lt 1 ]; then
    echo "CurrentIteration must be >= 1 (got $current_iteration)" >&2
    return 1
  fi

  local ws_json
  ws_json="$(autoloop_workspace_status "$tasks_path" "$repo_root")" || return 1

  local rt="" rt_is_win=0
  if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys; sys.exit(0 if sys.version_info[0]>=3 else 1)' >/dev/null 2>&1; then
    rt="python3"
    if command -v cygpath >/dev/null 2>&1 && python3 -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' >/dev/null 2>&1; then
      rt_is_win=1
    fi
  elif command -v python >/dev/null 2>&1 && python -c 'import sys; sys.exit(0 if sys.version_info[0]>=3 else 1)' >/dev/null 2>&1; then
    rt="python"
    if command -v cygpath >/dev/null 2>&1 && python -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' >/dev/null 2>&1; then
      rt_is_win=1
    fi
  elif command -v node >/dev/null 2>&1; then
    rt="node"
    if command -v cygpath >/dev/null 2>&1 && node -e 'process.exit(process.platform==="win32"?0:1)' >/dev/null 2>&1; then
      rt_is_win=1
    fi
  else
    echo "Error: python3, python, or node is required for autoloop_graph_impact_decision." >&2
    return 1
  fi

  local tasks_arg="$tasks_path" root_arg="$repo_root"
  if [ "$rt_is_win" -eq 1 ]; then
    tasks_arg="$(cygpath -w "$tasks_path")"
    root_arg="$(cygpath -w "$repo_root")"
  fi

  if [ "$rt" = "node" ]; then
    if ! node - "$ws_json" "$tasks_arg" "$root_arg" "$impl_mode" "$current_iteration" "$status" <<'JS'
const fs = require("fs");
const path = require("path");
const cp = require("child_process");

const [wsRaw, tasksIn, rootIn, implMode, iterStr, status] = process.argv.slice(2);
const ws = JSON.parse(wsRaw);
const curIter = parseInt(iterStr, 10);
const runGit = (cwd, args) => {
  const res = cp.spawnSync("git", ["-C", cwd, ...args], { encoding: "buffer", maxBuffer: 16 * 1024 * 1024 });
  return { code: res.status === null ? 1 : res.status, buf: res.stdout || Buffer.alloc(0) };
};
const rootFull = path.resolve(rootIn);
const gitCheck = runGit(rootFull, ["rev-parse", "--is-inside-work-tree"]);
const isGit = gitCheck.code === 0 && gitCheck.buf.toString("utf8").trim() === "true";
const baseDir = isGit ? path.resolve(runGit(rootFull, ["rev-parse", "--show-toplevel"]).buf.toString("utf8").trim()) : rootFull;
const tasksFull = path.isAbsolute(tasksIn) ? path.resolve(tasksIn) : path.resolve(baseDir, tasksIn);
const impactReportFull = path.join(path.dirname(tasksFull), "impact-report.md");
const impactReportNorm = impactReportFull.replace(/\\/g, "/");

const rawTasks = fs.readFileSync(tasksFull, "utf8").replace(/^\uFEFF/, "").replace(/\r\n/g, "\n").replace(/\r/g, "\n");
let openParallelCount = 0;
for (const line of rawTasks.split("\n")) {
  if (/^\s*-\s*\[\s*\]\s+(?:.*\s)?\[P\](?:\s|$)/.test(line)) {
    openParallelCount++;
  }
}

const getCodeMask = (mdLines) => {
  const codeMask = new Array(mdLines.length).fill(false);
  const listStack = [];
  let inFence = false, fenceChar = "", fenceLen = 0, fenceStartIdx = -1, fenceCloseMaxIndent = 3;
  for (let i = 0; i < mdLines.length; i++) {
    const ln = mdLines[i];
    let leadCols = 0, firstNonWs = 0;
    while (firstNonWs < ln.length && (ln[firstNonWs] === " " || ln[firstNonWs] === "\t")) {
      leadCols += ln[firstNonWs] === " " ? 1 : (4 - (leadCols % 4));
      firstNonWs++;
    }
    const rest = ln.slice(firstNonWs);
    if (!inFence) {
      const isBlank = ln.trim() === "";
      let baseIndent = 0;
      if (!isBlank) {
        while (listStack.length > 0 && leadCols < listStack[listStack.length - 1]) {
          listStack.pop();
        }
        baseIndent = listStack.length > 0 ? listStack[listStack.length - 1] : 0;
        if (leadCols <= baseIndent + 3) {
          const lm = rest.match(/^([-+*]|[0-9]{1,9}[.)])(?:([ \t]+)|$)/);
          if (lm) {
            const marker = lm[1];
            const wsAfter = lm[2] || "";
            const afterWs = rest.slice(marker.length + wsAfter.length);
            let col = leadCols + marker.length;
            for (let wi = 0; wi < wsAfter.length; wi++) {
              col += wsAfter[wi] === " " ? 1 : (4 - (col % 4));
            }
            const wsCols = col - (leadCols + marker.length);
            const contentIndent = (wsAfter === "" || afterWs.trim() === "" || wsCols > 4) ? (leadCols + marker.length + 1) : col;
            listStack.push(contentIndent);
            baseIndent = contentIndent;
          }
        }
      } else {
        baseIndent = listStack.length > 0 ? listStack[listStack.length - 1] : 0;
      }
      const allowedFenceIndent = baseIndent + 3;
      if (!isBlank && leadCols <= allowedFenceIndent) {
        const fm = rest.match(/^(`{3,})[^`]*$/) || rest.match(/^(~{3,})/);
        if (fm) {
          inFence = true;
          fenceChar = fm[1][0];
          fenceLen = fm[1].length;
          fenceStartIdx = i;
          fenceCloseMaxIndent = allowedFenceIndent;
          codeMask[i] = true;
          continue;
        }
      }
      if (!isBlank && leadCols >= baseIndent + 4) {
        codeMask[i] = true;
        continue;
      }
    } else {
      codeMask[i] = true;
      if (leadCols <= fenceCloseMaxIndent) {
        const cm = rest.match(/^(`{3,}|~{3,})[ \t]*$/);
        if (cm && cm[1][0] === fenceChar && cm[1].length >= fenceLen) {
          inFence = false; fenceChar = ""; fenceLen = 0; fenceStartIdx = -1; fenceCloseMaxIndent = 3;
        }
      }
    }
  }
  return { codeMask, unclosedFenceIdx: inFence ? fenceStartIdx : -1 };
};

const countNl = (s) => {
  let c = 0;
  for (let j = 0; j < s.length; j++) if (s.charCodeAt(j) === 10) c++;
  return c;
};

const impactExists = fs.existsSync(impactReportFull) && fs.statSync(impactReportFull).isFile();
let recordedHash = null;
if (impactExists) {
  let normImp = fs.readFileSync(impactReportFull, "utf8").replace(/^\uFEFF/, "").replace(/\r\n/g, "\n").replace(/\r/g, "\n");
  if (normImp.endsWith("\n")) normImp = normImp.slice(0, -1);
  const impLines = normImp.length > 0 ? normImp.split("\n") : [];
  const { codeMask } = getCodeMask(impLines);
  const tokenRe = /((`+)(?:(?!\2)[\s\S])*?\2)|(<!--\s*speckit-graph-impact-sha256:\s*([0-9a-fA-F]{64})\s*-->)|(<!--[\s\S]*?(?:-->|$))/gi;
  const legacyHashes = [];
  const maskedSegments = [];
  let idx = 0;
  while (idx < impLines.length) {
    if (codeMask[idx]) { idx++; continue; }
    const s = idx;
    while (idx < impLines.length && !codeMask[idx]) idx++;
    const e = idx - 1;
    const segText = impLines.slice(s, e + 1).join("\n");
    tokenRe.lastIndex = 0;
    const maskedSeg = segText.replace(tokenRe, (m, g1, g2, g3, g4) => {
      if (g3 !== undefined) legacyHashes.push(g4.toLowerCase());
      const nl = countNl(m);
      return nl > 0 ? ("\x01" + "\n".repeat(nl) + "\x01") : "\x01";
    });
    maskedSegments.push(maskedSeg);
  }
  const maskedImp = maskedSegments.join("\n");
  const m = maskedImp.match(/^[ \t]*-\s*\*\*Code \+ Tasks SHA-256\*\*:\s*([0-9a-f]{64})\b/im);
  if (m) {
    recordedHash = m[1].toLowerCase();
  } else if (legacyHashes.length > 0) {
    recordedHash = legacyHashes[0];
  }
}

const currentHash = String(ws.code_tasks_sha256);
const openCount = Number(ws.open_count) || 0;
let shouldRun = false;
let action = "skip_loop2_gate";

if (status === "awaiting_confirmation") {
  shouldRun = false;
  action = "skip_confirmation";
} else if (curIter === 1) {
  if (openCount === 0) {
    shouldRun = false;
    action = "skip_no_open_tasks";
  } else if (impactExists && recordedHash !== null && recordedHash === currentHash) {
    shouldRun = false;
    action = "reuse";
  } else {
    shouldRun = true;
    action = "run_impact";
  }
} else {
  if (implMode !== "team" || openParallelCount < 2) {
    shouldRun = false;
    action = "skip_loop2_gate";
  } else if (impactExists && recordedHash !== null && recordedHash === currentHash) {
    shouldRun = false;
    action = "reuse";
  } else {
    shouldRun = true;
    action = "run_impact";
  }
}

process.stdout.write(JSON.stringify({
  should_run: shouldRun,
  action,
  current_hash: currentHash,
  recorded_hash: recordedHash,
  open_count: openCount,
  open_parallel_count: openParallelCount,
  impact_report_path: impactReportNorm,
}) + "\n");
JS
    then
      return 1
    fi
  else
    if ! "$rt" - "$ws_json" "$tasks_arg" "$root_arg" "$impl_mode" "$current_iteration" "$status" <<'PY'
import json, os, re, subprocess, sys

ws_raw, tasks_in, root_in, impl_mode, iter_str, status = sys.argv[1:7]
ws = json.loads(ws_raw)
cur_iter = int(iter_str)

def run_git(cwd, args):
    p = subprocess.run(["git", "-C", cwd] + args, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    return p.returncode, p.stdout

root_full = os.path.abspath(root_in)
rc, out = run_git(root_full, ["rev-parse", "--is-inside-work-tree"])
is_git = (rc == 0 and out.decode("utf-8", errors="replace").strip() == "true")
if is_git:
    _, top_out = run_git(root_full, ["rev-parse", "--show-toplevel"])
    base_dir = os.path.abspath(top_out.decode("utf-8", errors="replace").strip())
else:
    base_dir = root_full

tasks_full = os.path.abspath(tasks_in) if os.path.isabs(tasks_in) else os.path.abspath(os.path.join(base_dir, tasks_in))
impact_report_full = os.path.join(os.path.dirname(tasks_full), "impact-report.md")
impact_report_norm = impact_report_full.replace("\\", "/")

with open(tasks_full, "rb") as fh:
    raw_tasks_bytes = fh.read()
if raw_tasks_bytes.startswith(b"\xef\xbb\xbf"):
    raw_tasks_bytes = raw_tasks_bytes[3:]
raw_tasks = raw_tasks_bytes.decode("utf-8", errors="replace").replace("\r\n", "\n").replace("\r", "\n")
open_parallel_count = 0
for line in raw_tasks.split("\n"):
    if re.match(r"^\s*-\s*\[\s*\]\s+(?:.*\s)?\[P\](?:\s|$)", line):
        open_parallel_count += 1

def get_code_mask(md_lines):
    code_mask = [False] * len(md_lines)
    list_stack = []
    in_fence, fence_char, fence_len, fence_start_idx, fence_close_max_indent = False, "", 0, -1, 3
    for i, ln in enumerate(md_lines):
        lead_cols, first_non_ws = 0, 0
        while first_non_ws < len(ln) and ln[first_non_ws] in (" ", "\t"):
            lead_cols += 1 if ln[first_non_ws] == " " else (4 - (lead_cols % 4))
            first_non_ws += 1
        rest = ln[first_non_ws:]
        if not in_fence:
            is_blank = (ln.strip() == "")
            if not is_blank:
                while list_stack and lead_cols < list_stack[-1]:
                    list_stack.pop()
                base_indent = list_stack[-1] if list_stack else 0
                if lead_cols <= base_indent + 3:
                    lm = re.match(r"^([-+*]|[0-9]{1,9}[.)])(?:([ \t]+)|$)", rest)
                    if lm:
                        marker = lm.group(1)
                        ws_after = lm.group(2) or ""
                        after_ws = rest[len(marker) + len(ws_after):]
                        col = lead_cols + len(marker)
                        for ch in ws_after:
                            col += 1 if ch == " " else (4 - (col % 4))
                        ws_cols = col - (lead_cols + len(marker))
                        content_indent = (lead_cols + len(marker) + 1) if (ws_after == "" or after_ws.strip() == "" or ws_cols > 4) else col
                        list_stack.append(content_indent)
                        base_indent = content_indent
            else:
                base_indent = list_stack[-1] if list_stack else 0
            allowed_fence_indent = base_indent + 3
            if not is_blank and lead_cols <= allowed_fence_indent:
                fm = re.match(r"^(`{3,})[^`]*$", rest) or re.match(r"^(~{3,})", rest)
                if fm:
                    in_fence = True
                    fence_char = fm.group(1)[0]
                    fence_len = len(fm.group(1))
                    fence_start_idx = i
                    fence_close_max_indent = allowed_fence_indent
                    code_mask[i] = True
                    continue
            if not is_blank and lead_cols >= base_indent + 4:
                code_mask[i] = True
                continue
        else:
            code_mask[i] = True
            if lead_cols <= fence_close_max_indent:
                cm = re.match(r"^(`{3,}|~{3,})[ \t]*$", rest)
                if cm and cm.group(1)[0] == fence_char and len(cm.group(1)) >= fence_len:
                    in_fence, fence_char, fence_len, fence_start_idx, fence_close_max_indent = False, "", 0, -1, 3
    return code_mask, (fence_start_idx if in_fence else -1)

impact_exists = os.path.isfile(impact_report_full)
recorded_hash = None
if impact_exists:
    with open(impact_report_full, "rb") as fh:
        raw_imp_bytes = fh.read()
    if raw_imp_bytes.startswith(b"\xef\xbb\xbf"):
        raw_imp_bytes = raw_imp_bytes[3:]
    norm_imp = raw_imp_bytes.decode("utf-8", errors="replace").replace("\r\n", "\n").replace("\r", "\n")
    if norm_imp.endswith("\n"):
        norm_imp = norm_imp[:-1]
    imp_lines = norm_imp.split("\n") if norm_imp else []
    code_mask, _ = get_code_mask(imp_lines)
    token_re = re.compile(
        r"((`+)(?:(?!\2)[\s\S])*?\2)|(<!--\s*speckit-graph-impact-sha256:\s*([0-9a-fA-F]{64})\s*-->)|(<!--[\s\S]*?(?:-->|\Z))",
        re.I,
    )
    legacy_hashes = []
    masked_segments = []
    idx = 0
    while idx < len(imp_lines):
        if code_mask[idx]:
            idx += 1
            continue
        s = idx
        while idx < len(imp_lines) and not code_mask[idx]:
            idx += 1
        e = idx - 1
        seg_text = "\n".join(imp_lines[s:e + 1])
        def _mask_tok(m):
            if m.group(3) is not None:
                legacy_hashes.append(m.group(4).lower())
            nl = m.group(0).count("\n")
            return ("\x01" + ("\n" * nl) + "\x01") if nl > 0 else "\x01"
        masked_segments.append(token_re.sub(_mask_tok, seg_text))
    masked_imp = "\n".join(masked_segments)
    m = re.search(r"^[ \t]*-\s*\*\*Code \+ Tasks SHA-256\*\*:\s*([0-9a-f]{64})\b", masked_imp, re.I | re.M)
    if m:
        recorded_hash = m.group(1).lower()
    elif legacy_hashes:
        recorded_hash = legacy_hashes[0]

current_hash = str(ws["code_tasks_sha256"])
open_count = int(ws["open_count"])
should_run = False
action = "skip_loop2_gate"

if status == "awaiting_confirmation":
    should_run = False
    action = "skip_confirmation"
elif cur_iter == 1:
    if open_count == 0:
        should_run = False
        action = "skip_no_open_tasks"
    elif impact_exists and recorded_hash is not None and recorded_hash == current_hash:
        should_run = False
        action = "reuse"
    else:
        should_run = True
        action = "run_impact"
else:
    if impl_mode != "team" or open_parallel_count < 2:
        should_run = False
        action = "skip_loop2_gate"
    elif impact_exists and recorded_hash is not None and recorded_hash == current_hash:
        should_run = False
        action = "reuse"
    else:
        should_run = True
        action = "run_impact"

sys.stdout.write(json.dumps({
    "should_run": should_run,
    "action": action,
    "current_hash": current_hash,
    "recorded_hash": recorded_hash,
    "open_count": open_count,
    "open_parallel_count": open_parallel_count,
    "impact_report_path": impact_report_norm,
}) + "\n")
PY
    then
      return 1
    fi
  fi
}

autoloop_stamp_impact_hash() {
  local impact_report_path="${1:?Usage: autoloop_stamp_impact_hash <impact_report_path> <code_tasks_sha256>}"
  local code_tasks_sha256="${2:?Missing code_tasks_sha256}"

  local rt="" rt_is_win=0
  if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys; sys.exit(0 if sys.version_info[0]>=3 else 1)' >/dev/null 2>&1; then
    rt="python3"
    if command -v cygpath >/dev/null 2>&1 && python3 -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' >/dev/null 2>&1; then
      rt_is_win=1
    fi
  elif command -v python >/dev/null 2>&1 && python -c 'import sys; sys.exit(0 if sys.version_info[0]>=3 else 1)' >/dev/null 2>&1; then
    rt="python"
    if command -v cygpath >/dev/null 2>&1 && python -c 'import sys; sys.exit(0 if sys.platform=="win32" else 1)' >/dev/null 2>&1; then
      rt_is_win=1
    fi
  elif command -v node >/dev/null 2>&1; then
    rt="node"
    if command -v cygpath >/dev/null 2>&1 && node -e 'process.exit(process.platform==="win32"?0:1)' >/dev/null 2>&1; then
      rt_is_win=1
    fi
  else
    echo "Error: python3, python, or node is required for autoloop_stamp_impact_hash." >&2
    return 1
  fi

  local imp_arg="$impact_report_path"
  if [ "$rt_is_win" -eq 1 ]; then
    imp_arg="$(cygpath -w "$impact_report_path")"
  fi

  if [ "$rt" = "node" ]; then
    if ! node - "$imp_arg" "$code_tasks_sha256" <<'JS'
const fs = require("fs");
const path = require("path");
const [impIn, shaIn] = process.argv.slice(2);
if (!/^[0-9a-fA-F]{64}$/.test(shaIn)) {
  console.error(`INVALID_SHA256: CodeTasksSha256 must be a 64-character hex string (got '${shaIn}')`);
  process.exit(1);
}
const hex = shaIn.toLowerCase();
const impFull = path.resolve(impIn);
const impNorm = impFull.replace(/\\/g, "/");
if (!fs.existsSync(impFull) || !fs.statSync(impFull).isFile()) {
  process.stdout.write(JSON.stringify({ stamped: false, impact_report_path: impNorm, code_tasks_sha256: hex }) + "\n");
  process.exit(0);
}
let norm = fs.readFileSync(impFull, "utf8").replace(/^\uFEFF/, "").replace(/\r\n/g, "\n").replace(/\r/g, "\n");
if (norm.endsWith("\n")) norm = norm.slice(0, -1);
const rawLines = norm.length > 0 ? norm.split("\n") : [];
const getCodeMask = (mdLines) => {
  const codeMask = new Array(mdLines.length).fill(false);
  const listStack = [];
  let inFence = false, fenceChar = "", fenceLen = 0, fenceStartIdx = -1, fenceCloseMaxIndent = 3;
  for (let i = 0; i < mdLines.length; i++) {
    const ln = mdLines[i];
    let leadCols = 0, firstNonWs = 0;
    while (firstNonWs < ln.length && (ln[firstNonWs] === " " || ln[firstNonWs] === "\t")) {
      leadCols += ln[firstNonWs] === " " ? 1 : (4 - (leadCols % 4));
      firstNonWs++;
    }
    const rest = ln.slice(firstNonWs);
    if (!inFence) {
      const isBlank = ln.trim() === "";
      let baseIndent = 0;
      if (!isBlank) {
        while (listStack.length > 0 && leadCols < listStack[listStack.length - 1]) {
          listStack.pop();
        }
        baseIndent = listStack.length > 0 ? listStack[listStack.length - 1] : 0;
        if (leadCols <= baseIndent + 3) {
          const lm = rest.match(/^([-+*]|[0-9]{1,9}[.)])(?:([ \t]+)|$)/);
          if (lm) {
            const marker = lm[1];
            const wsAfter = lm[2] || "";
            const afterWs = rest.slice(marker.length + wsAfter.length);
            let col = leadCols + marker.length;
            for (let wi = 0; wi < wsAfter.length; wi++) {
              col += wsAfter[wi] === " " ? 1 : (4 - (col % 4));
            }
            const wsCols = col - (leadCols + marker.length);
            const contentIndent = (wsAfter === "" || afterWs.trim() === "" || wsCols > 4) ? (leadCols + marker.length + 1) : col;
            listStack.push(contentIndent);
            baseIndent = contentIndent;
          }
        }
      } else {
        baseIndent = listStack.length > 0 ? listStack[listStack.length - 1] : 0;
      }
      const allowedFenceIndent = baseIndent + 3;
      if (!isBlank && leadCols <= allowedFenceIndent) {
        const fm = rest.match(/^(`{3,})[^`]*$/) || rest.match(/^(~{3,})/);
        if (fm) {
          inFence = true;
          fenceChar = fm[1][0];
          fenceLen = fm[1].length;
          fenceStartIdx = i;
          fenceCloseMaxIndent = allowedFenceIndent;
          codeMask[i] = true;
          continue;
        }
      }
      if (!isBlank && leadCols >= baseIndent + 4) {
        codeMask[i] = true;
        continue;
      }
    } else {
      codeMask[i] = true;
      if (leadCols <= fenceCloseMaxIndent) {
        const cm = rest.match(/^(`{3,}|~{3,})[ \t]*$/);
        if (cm && cm[1][0] === fenceChar && cm[1].length >= fenceLen) {
          inFence = false; fenceChar = ""; fenceLen = 0; fenceStartIdx = -1; fenceCloseMaxIndent = 3;
        }
      }
    }
  }
  return { codeMask, unclosedFenceIdx: inFence ? fenceStartIdx : -1 };
};
const countNl = (s) => {
  let c = 0;
  for (let j = 0; j < s.length; j++) if (s.charCodeAt(j) === 10) c++;
  return c;
};
const tokenRe = /((`+)(?:(?!\2)[\s\S])*?\2)|(<!--\s*speckit-graph-impact-sha256:\s*([0-9a-fA-F]{64})\s*-->)|(<!--[\s\S]*?(?:-->|$))/gi;
const sentinel = "\x00SPECKIT_STAMP_DEL\x00";
const sentinelStripRe = /[ \t]*\x00SPECKIT_STAMP_DEL\x00/g;

const { codeMask: rawCodeMask } = getCodeMask(rawLines);
const lines = [];
let idx = 0;
while (idx < rawLines.length) {
  if (rawCodeMask[idx]) {
    lines.push(rawLines[idx]);
    idx++;
    continue;
  }
  const s = idx;
  while (idx < rawLines.length && !rawCodeMask[idx]) idx++;
  const e = idx - 1;
  const segLines = rawLines.slice(s, e + 1);
  const segText = segLines.join("\n");
  let hasLegacy = false;
  tokenRe.lastIndex = 0;
  const replaced = segText.replace(tokenRe, (m, g1, g2, g3) => {
    if (g3 !== undefined) {
      hasLegacy = true;
      return sentinel;
    }
    return m;
  });
  if (!hasLegacy) {
    for (const sl of segLines) lines.push(sl);
  } else {
    for (const rl of replaced.split("\n")) {
      if (rl.includes(sentinel)) {
        const stripped = rl.replace(sentinelStripRe, "");
        if (stripped.trim() !== "") lines.push(stripped);
      } else {
        lines.push(rl);
      }
    }
  }
}

const { codeMask, unclosedFenceIdx } = getCodeMask(lines);
const activeMask = codeMask.slice();
let unclosedCommentIdx = -1;
idx = 0;
while (idx < lines.length) {
  if (codeMask[idx]) { idx++; continue; }
  const s = idx;
  while (idx < lines.length && !codeMask[idx]) idx++;
  const e = idx - 1;
  const segText = lines.slice(s, e + 1).join("\n");
  tokenRe.lastIndex = 0;
  let m;
  while ((m = tokenRe.exec(segText)) !== null) {
    const beforeMatch = segText.slice(0, m.index);
    const l0 = s + countNl(beforeMatch);
    const k = countNl(m[0]);
    if (m[1] !== undefined) {
      if (k >= 1) {
        for (let li = l0 + 1; li <= l0 + k && li < lines.length; li++) activeMask[li] = true;
      }
    } else if (m[5] !== undefined) {
      for (let li = l0 + 1; li <= l0 + k && li < lines.length; li++) activeMask[li] = true;
      const lastNl = beforeMatch.lastIndexOf("\n");
      const c0 = lastNl < 0 ? m.index : m.index - lastNl - 1;
      if (lines[l0].slice(0, c0).trim() === "") activeMask[l0] = true;
      if (!m[0].endsWith("-->") && unclosedCommentIdx < 0) unclosedCommentIdx = l0;
    }
  }
}
const hashLine = `- **Code + Tasks SHA-256**: ${hex}`;

const existingIdxs = [];
for (let i = 0; i < lines.length; i++) {
  if (!activeMask[i] && /^[ \t]*-\s*\*\*Code \+ Tasks SHA-256\*\*:/i.test(lines[i])) existingIdxs.push(i);
}
if (existingIdxs.length > 0) {
  const leadWs = (lines[existingIdxs[0]].match(/^[ \t]*/) || [""])[0];
  lines[existingIdxs[0]] = leadWs + hashLine;
  for (let k = existingIdxs.length - 1; k >= 1; k--) lines.splice(existingIdxs[k], 1);
} else {
  const targetIdx = lines.findIndex((ln, i) => !activeMask[i] && /^[ \t]*-\s*\*\*Target Files\*\*:/i.test(ln));
  if (targetIdx >= 0) {
    const tLeadWs = (lines[targetIdx].match(/^[ \t]*/) || [""])[0];
    lines.splice(targetIdx + 1, 0, tLeadWs + hashLine);
  } else {
    const snapIdx = lines.findIndex((ln, i) => !activeMask[i] && /^##\s+Snapshot & Scope Metadata\s*$/i.test(ln));
    if (snapIdx >= 0) {
      if (snapIdx + 1 < lines.length && lines[snapIdx + 1].trim() === "") {
        lines.splice(snapIdx + 2, 0, hashLine);
      } else if (snapIdx + 1 < lines.length) {
        lines.splice(snapIdx + 1, 0, hashLine);
      } else {
        lines.push("", hashLine);
      }
    } else {
      const hIdx = lines.findIndex((ln, i) => !activeMask[i] && /^#\s+/.test(ln));
      if (hIdx >= 0) {
        const ins = [];
        if (hIdx + 1 < lines.length && lines[hIdx + 1].trim() === "") {
          ins.push("## Snapshot & Scope Metadata", "", hashLine);
          if (hIdx + 2 < lines.length && lines[hIdx + 2].trim() !== "") ins.push("");
          lines.splice(hIdx + 2, 0, ...ins);
        } else {
          ins.push("", "## Snapshot & Scope Metadata", "", hashLine);
          if (hIdx + 1 < lines.length && lines[hIdx + 1].trim() !== "") ins.push("");
          lines.splice(hIdx + 1, 0, ...ins);
        }
      } else {
        const earliestUnclosedIdx = (unclosedFenceIdx >= 0 && unclosedCommentIdx >= 0)
          ? Math.min(unclosedFenceIdx, unclosedCommentIdx)
          : (unclosedFenceIdx >= 0 ? unclosedFenceIdx : unclosedCommentIdx);
        if (earliestUnclosedIdx >= 0) {
          const ins = [];
          if (earliestUnclosedIdx > 0 && lines[earliestUnclosedIdx - 1].trim() !== "") ins.push("");
          ins.push("## Snapshot & Scope Metadata", "", hashLine, "");
          lines.splice(earliestUnclosedIdx, 0, ...ins);
        } else {
          if (lines.length > 0 && lines[lines.length - 1].trim() !== "") lines.push("");
          lines.push("## Snapshot & Scope Metadata", "", hashLine);
        }
      }
    }
  }
}
fs.writeFileSync(impFull, lines.join("\n") + "\n", "utf8");
process.stdout.write(JSON.stringify({ stamped: true, impact_report_path: impNorm, code_tasks_sha256: hex }) + "\n");
JS
    then
      return 1
    fi
  else
    if ! "$rt" - "$imp_arg" "$code_tasks_sha256" <<'PY'
import json, os, re, sys

imp_in, sha_in = sys.argv[1:3]
if not re.match(r"^[0-9a-fA-F]{64}$", sha_in):
    sys.stderr.write(f"INVALID_SHA256: CodeTasksSha256 must be a 64-character hex string (got '{sha_in}')\n")
    sys.exit(1)
hex_val = sha_in.lower()
imp_full = os.path.abspath(imp_in)
imp_norm = imp_full.replace("\\", "/")
if not os.path.isfile(imp_full):
    sys.stdout.write(json.dumps({"stamped": False, "impact_report_path": imp_norm, "code_tasks_sha256": hex_val}) + "\n")
    sys.exit(0)

with open(imp_full, "rb") as fh:
    raw_bytes = fh.read()
if raw_bytes.startswith(b"\xef\xbb\xbf"):
    raw_bytes = raw_bytes[3:]
norm = raw_bytes.decode("utf-8", errors="replace").replace("\r\n", "\n").replace("\r", "\n")
if norm.endswith("\n"):
    norm = norm[:-1]
raw_lines = norm.split("\n") if norm else []

def get_code_mask(md_lines):
    code_mask = [False] * len(md_lines)
    list_stack = []
    in_fence, fence_char, fence_len, fence_start_idx, fence_close_max_indent = False, "", 0, -1, 3
    for i, ln in enumerate(md_lines):
        lead_cols, first_non_ws = 0, 0
        while first_non_ws < len(ln) and ln[first_non_ws] in (" ", "\t"):
            lead_cols += 1 if ln[first_non_ws] == " " else (4 - (lead_cols % 4))
            first_non_ws += 1
        rest = ln[first_non_ws:]
        if not in_fence:
            is_blank = (ln.strip() == "")
            if not is_blank:
                while list_stack and lead_cols < list_stack[-1]:
                    list_stack.pop()
                base_indent = list_stack[-1] if list_stack else 0
                if lead_cols <= base_indent + 3:
                    lm = re.match(r"^([-+*]|[0-9]{1,9}[.)])(?:([ \t]+)|$)", rest)
                    if lm:
                        marker = lm.group(1)
                        ws_after = lm.group(2) or ""
                        after_ws = rest[len(marker) + len(ws_after):]
                        col = lead_cols + len(marker)
                        for ch in ws_after:
                            col += 1 if ch == " " else (4 - (col % 4))
                        ws_cols = col - (lead_cols + len(marker))
                        content_indent = (lead_cols + len(marker) + 1) if (ws_after == "" or after_ws.strip() == "" or ws_cols > 4) else col
                        list_stack.append(content_indent)
                        base_indent = content_indent
            else:
                base_indent = list_stack[-1] if list_stack else 0
            allowed_fence_indent = base_indent + 3
            if not is_blank and lead_cols <= allowed_fence_indent:
                fm = re.match(r"^(`{3,})[^`]*$", rest) or re.match(r"^(~{3,})", rest)
                if fm:
                    in_fence = True
                    fence_char = fm.group(1)[0]
                    fence_len = len(fm.group(1))
                    fence_start_idx = i
                    fence_close_max_indent = allowed_fence_indent
                    code_mask[i] = True
                    continue
            if not is_blank and lead_cols >= base_indent + 4:
                code_mask[i] = True
                continue
        else:
            code_mask[i] = True
            if lead_cols <= fence_close_max_indent:
                cm = re.match(r"^(`{3,}|~{3,})[ \t]*$", rest)
                if cm and cm.group(1)[0] == fence_char and len(cm.group(1)) >= fence_len:
                    in_fence, fence_char, fence_len, fence_start_idx, fence_close_max_indent = False, "", 0, -1, 3
    return code_mask, (fence_start_idx if in_fence else -1)

token_re = re.compile(
    r"((`+)(?:(?!\2)[\s\S])*?\2)|(<!--\s*speckit-graph-impact-sha256:\s*([0-9a-fA-F]{64})\s*-->)|(<!--[\s\S]*?(?:-->|\Z))",
    re.I,
)
sentinel = "\x00SPECKIT_STAMP_DEL\x00"
sentinel_strip_re = re.compile(r"[ \t]*\x00SPECKIT_STAMP_DEL\x00")

raw_code_mask, _ = get_code_mask(raw_lines)
lines = []
idx = 0
while idx < len(raw_lines):
    if raw_code_mask[idx]:
        lines.append(raw_lines[idx])
        idx += 1
        continue
    s = idx
    while idx < len(raw_lines) and not raw_code_mask[idx]:
        idx += 1
    e = idx - 1
    seg_lines = raw_lines[s:e + 1]
    seg_text = "\n".join(seg_lines)
    has_legacy = [False]
    def _strip_legacy(m):
        if m.group(3) is not None:
            has_legacy[0] = True
            return sentinel
        return m.group(0)
    replaced = token_re.sub(_strip_legacy, seg_text)
    if not has_legacy[0]:
        lines.extend(seg_lines)
    else:
        for rl in replaced.split("\n"):
            if sentinel in rl:
                stripped = sentinel_strip_re.sub("", rl)
                if stripped.strip() != "":
                    lines.append(stripped)
            else:
                lines.append(rl)

code_mask, unclosed_fence_idx = get_code_mask(lines)
active_mask = list(code_mask)
unclosed_comment_idx = -1
idx = 0
while idx < len(lines):
    if code_mask[idx]:
        idx += 1
        continue
    s = idx
    while idx < len(lines) and not code_mask[idx]:
        idx += 1
    e = idx - 1
    seg_text = "\n".join(lines[s:e + 1])
    for m in token_re.finditer(seg_text):
        before_match = seg_text[:m.start()]
        l0 = s + before_match.count("\n")
        k = m.group(0).count("\n")
        if m.group(1) is not None:
            if k >= 1:
                for li in range(l0 + 1, min(l0 + k + 1, len(lines))):
                    active_mask[li] = True
        elif m.group(5) is not None:
            for li in range(l0 + 1, min(l0 + k + 1, len(lines))):
                active_mask[li] = True
            last_nl = before_match.rfind("\n")
            c0 = m.start() if last_nl < 0 else (m.start() - last_nl - 1)
            if lines[l0][:c0].strip() == "":
                active_mask[l0] = True
            if not m.group(0).endswith("-->") and unclosed_comment_idx < 0:
                unclosed_comment_idx = l0

hash_line = f"- **Code + Tasks SHA-256**: {hex_val}"

existing_idxs = [i for i, ln in enumerate(lines) if not active_mask[i] and re.match(r"^[ \t]*-\s*\*\*Code \+ Tasks SHA-256\*\*:", ln, re.I)]
if existing_idxs:
    lead_ws = re.match(r"^[ \t]*", lines[existing_idxs[0]]).group(0)
    lines[existing_idxs[0]] = lead_ws + hash_line
    for k in reversed(existing_idxs[1:]):
        del lines[k]
else:
    target_idx = next((i for i, ln in enumerate(lines) if not active_mask[i] and re.match(r"^[ \t]*-\s*\*\*Target Files\*\*:", ln, re.I)), -1)
    if target_idx >= 0:
        t_lead_ws = re.match(r"^[ \t]*", lines[target_idx]).group(0)
        lines.insert(target_idx + 1, t_lead_ws + hash_line)
    else:
        snap_idx = next((i for i, ln in enumerate(lines) if not active_mask[i] and re.match(r"^##\s+Snapshot & Scope Metadata\s*$", ln, re.I)), -1)
        if snap_idx >= 0:
            if snap_idx + 1 < len(lines) and lines[snap_idx + 1].strip() == "":
                lines.insert(snap_idx + 2, hash_line)
            elif snap_idx + 1 < len(lines):
                lines.insert(snap_idx + 1, hash_line)
            else:
                lines.extend(["", hash_line])
        else:
            h_idx = next((i for i, ln in enumerate(lines) if not active_mask[i] and re.match(r"^#\s+", ln)), -1)
            if h_idx >= 0:
                ins = []
                if h_idx + 1 < len(lines) and lines[h_idx + 1].strip() == "":
                    ins.extend(["## Snapshot & Scope Metadata", "", hash_line])
                    if h_idx + 2 < len(lines) and lines[h_idx + 2].strip() != "":
                        ins.append("")
                    lines[h_idx + 2:h_idx + 2] = ins
                else:
                    ins.extend(["", "## Snapshot & Scope Metadata", "", hash_line])
                    if h_idx + 1 < len(lines) and lines[h_idx + 1].strip() != "":
                        ins.append("")
                    lines[h_idx + 1:h_idx + 1] = ins
            else:
                earliest_unclosed_idx = (
                    min(unclosed_fence_idx, unclosed_comment_idx)
                    if (unclosed_fence_idx >= 0 and unclosed_comment_idx >= 0)
                    else (unclosed_fence_idx if unclosed_fence_idx >= 0 else unclosed_comment_idx)
                )
                if earliest_unclosed_idx >= 0:
                    ins = []
                    if earliest_unclosed_idx > 0 and lines[earliest_unclosed_idx - 1].strip() != "":
                        ins.append("")
                    ins.extend(["## Snapshot & Scope Metadata", "", hash_line, ""])
                    lines[earliest_unclosed_idx:earliest_unclosed_idx] = ins
                else:
                    if lines and lines[-1].strip() != "":
                        lines.append("")
                    lines.extend(["## Snapshot & Scope Metadata", "", hash_line])

with open(imp_full, "w", encoding="utf-8", newline="\n") as fh:
    fh.write("\n".join(lines) + "\n")
sys.stdout.write(json.dumps({"stamped": True, "impact_report_path": imp_norm, "code_tasks_sha256": hex_val}) + "\n")
PY
    then
      return 1
    fi
  fi
}
```

---

## 5. Multi-Provider 3-Agent Orchestration & Specialist Prompts

`/speckit-autoloop` eliminates author confirmation bias and context-window fatigue by strictly separating **Loop Control**, **Implementation**, and **Cold-Start Blind Auditing** across 3 distinct agent roles:

| AI Platform | Role 1 — Pure Loop Controller | Role 2 — Fresh Implementer (`speckit-implementer`) | Role 3 — Fresh Blind Auditor (`speckit-converge-auditor`) |
| :--- | :--- | :--- | :--- |
| **Google Antigravity (`agy`)** | Main agent (NEVER edits app code directly; owns `.specify/.autoloop-state.json`, build/test gate, SHA-256 non-mutation guard, and append-only `tasks.md` Convergence writes) | `define_subagent(Name="speckit-implementer", EnableWriteTools=true)` + **fresh `invoke_subagent`** per iteration (`Workspace: "inherit"`), or `/speckit-team-implement` for `--team` | `define_subagent(Name="speckit-converge-auditor", EnableWriteTools=false)` + **brand-new `invoke_subagent`** every audit & confirmation pass (NEVER reuse via `send_message`) |
| **Claude Code** | Main agent | Fresh `Task(subagent_type="general-purpose")` per iteration (or `/speckit-team-implement` for `--team`) | Brand-new read-only `Task(subagent_type="Explore")` (or read-only `general-purpose` with zero write calls + Controller SHA-256 guard) per audit & confirmation pass |
| **Codex CLI / Cursor / Copilot** | Main agent | Fresh subagent/background task per iteration (or `/speckit-team-implement` for `--team`); on runtimes with zero subagent support, execute Phase A cleanly and re-read all files from disk for Phase B | Brand-new fresh-context read-only subagent per audit & confirmation pass; on runtimes without subagents, perform a cold-start full disk re-read using Prompt B's Evidence Matrix |

### Prompt Template A — `speckit-implementer` (Phase A Single-Agent Executor)

```text
You are a fresh Spec Kit Implementation Agent executing Iteration <k> of /speckit-autoloop.
Your ONLY job is to execute all currently unchecked `- [ ]` tasks in TASKS following /speckit-implement rules.

ARTIFACTS (absolute paths):
- REPO_ROOT: <REPO_ROOT>
- SPEC: <SPEC>
- PLAN: <PLAN>
- TASKS: <TASKS>
- DATA_MODEL: <DATA_MODEL or "none">
- CONTRACTS: <CONTRACTS_DIR or "none">
- GRAPH_CONTEXT: <GRAPH_CONTEXT or "none">
- IMPACT_REPORT: <IMPACT_REPORT or "none">
- CONSTITUTION: <CONSTITUTION or "none">

STRICT RULES:
1. Read TASKS, PLAN, SPEC, and all available optional design docs (data-model.md for canonical Entity.field constraints including type-encoded constraints, contracts/, research.md, discussion.md, quickstart.md, optional graph-context.md Reuse Map / touchpoints, optional impact-report.md callers / linked tests, constitution.md).
2. Execute ONLY unchecked `- [ ]` tasks in phase & dependency order with TDD discipline (write/update tests before or alongside implementation).
3. NEVER modify spec.md, plan.md, data-model.md, contracts/, or checklists/*.md.
4. NEVER auto-delete pre-existing user code solely to satisfy an `unrequested` convergence task unless the Controller explicitly passed user authorization; leave such tasks unchecked and report them.
5. Run the project's build, lint, typecheck, and test suite locally before marking any task `- [X]`.
6. Mark ONLY genuinely completed and verified tasks as `- [X]` in TASKS. Do NOT run /speckit-converge and do NOT declare convergence.
7. Return a concise report: Completed Task IDs, Still-Open/Blocked Task IDs (with exact error output if blocked), Files Created/Modified, and Test Commands + Exit Codes.
```

### Prompt Template B — `speckit-converge-auditor` (Phase B Blind Cold-Start Auditor)

**CRITICAL CONTROLLER ISOLATION RULES**:
- NEVER pass Phase A's implementer report, summary, commit messages, `git diff`, or prior iteration history into Prompt B.
- NEVER tell the auditor whether this is a primary audit or a confirmation pass, and NEVER mention that a prior auditor found 0 gaps.
- Pass ONLY the cold-start artifact paths below plus objective Controller build/lint/test failure logs (if the Controller's build/test gate failed; omit or write `PASS` if all checks passed).

```text
You are an independent, adversarial Spec Kit Convergence Auditor performing a COLD-START audit identical to a standalone /speckit-converge run.
You have ZERO knowledge of prior implementation sessions. Treat the live codebase on disk as untrusted.

ARTIFACTS (absolute paths):
- REPO_ROOT: <REPO_ROOT>
- SPEC: <SPEC>
- PLAN: <PLAN>
- TASKS: <TASKS>
- DATA_MODEL: <DATA_MODEL or "none">
- CONTRACTS: <CONTRACTS_DIR or "none">
- CONSTITUTION: <CONSTITUTION or "none">
- CONTROLLER_VERIFICATION_GATE: <"PASS (<commands>)" or verbatim failing build/lint/typecheck/test output>

STRICT OPERATING RULES:
1. READ-ONLY: NEVER create, modify, or delete any file (including tasks.md, checklists/*.md, graph-context.md, impact-report.md, graphify-out/, or source code), and NEVER invoke /speckit-graph or the graphify CLI.
2. NO GIT HISTORY / NO DIFF SHORTCUTS: Assess the present state of code on disk relative to the artifacts — do not rely on `[X]` checkboxes (completion claims are NOT evidence).
3. BUILD THE FULL INTENT INVENTORY:
   - Every Functional Requirement (`FR-###`) in SPEC
   - Every buildable Success Criterion (`SC-###`) in SPEC (exclude post-launch business KPIs)
   - Every User Story Acceptance Scenario (`US#/AC#`) AND every `Edge Case` in SPEC
   - Every architecture/stack decision, technical constraint, and named touch-point in PLAN
   - Every canonical constrained `Entity.field` (including type-encoded constraints) in DATA_MODEL (if present)
   - Every API/interface/schema requirement in CONTRACTS (if present)
   - Every `MUST`/`SHOULD` principle in CONSTITUTION (if present and not an unfilled template)
   - Every existing task `T###` in TASKS regardless of `[X]` checkbox state (assess resulting behavior for corrective chains)
4. BUILD THE FULL CODE-SCOPE MAP: Inspect ALL files named in PLAN and TASKS PLUS keyword search across REPO_ROOT for concepts in SPEC/DATA_MODEL/CONTRACTS. Also check for `unrequested` extra code outside stated intent.
5. MANDATORY ITEM-BY-ITEM TRACEABILITY EVIDENCE MATRIX (Default-to-Finding):
   - For EVERY item in your Intent Inventory, inspect actual code/tests on disk and cite exact `file:line` evidence.
   - If an item lacks concrete `file:line` code evidence, only partially satisfies edge cases/constraints, contradicts stated intent/constitution, or fails CONTROLLER_VERIFICATION_GATE, you MUST emit a structured Finding.
   - Never assume an item is satisfied without reading the implementing file lines on disk.
6. OUTPUT FORMAT (Required):
   - Section 1 — `## Traceability Evidence Matrix` (`| Source | Status (OK/GAP) | File:Line Evidence | Notes |`)
   - Section 2 — `## Convergence Findings` (`| ID | Gap Type | Severity | Source | Gap Key | Evidence | Remaining Work |`)
     - `Gap Type`: `missing` | `partial` | `contradicts` | `unrequested`
     - `Severity`: `CRITICAL` (Constitution MUST violation or blocks P1 baseline) | `HIGH` | `MEDIUM` | `LOW`
     - `Gap Key`: concise kebab-case slug describing the specific defect within `Source` (e.g., `missing-empty-email-validation`), used to form `<gap-type>|<severity>|<source-ref>|<gap-key>`
   - Section 3 — `## Audit Verdict`: strictly `ZERO_GAPS` (ONLY if every inventory item has verified `file:line` proof, `CONTROLLER_VERIFICATION_GATE` passed, and 0 findings exist) OR `GAPS_FOUND (<count>)`.
```
