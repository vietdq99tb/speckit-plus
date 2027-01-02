[CmdletBinding()]
param(
    [switch]$SkipBash,
    [string]$AgyPath = ''
)

$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -eq 5 -and -not (Get-Command Get-FileHash -ErrorAction SilentlyContinue)) {
    Import-Module (Join-Path $PSHOME 'Modules\Microsoft.PowerShell.Utility\Microsoft.PowerShell.Utility.psd1') -ErrorAction SilentlyContinue
}
$RepoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$Utf8WithBom = New-Object System.Text.UTF8Encoding($true)
$IsWinHost = ($env:OS -eq 'Windows_NT') -or ($PSVersionTable.Platform -eq 'Win32NT')
$OrchPath = Join-Path $RepoRoot 'skills\speckit-team-implement\references\teamwork-orchestration.md'
$AutoProtoPath = Join-Path $RepoRoot 'skills\speckit-autoloop\references\autoloop-protocol.md'
$GraphProtoPath = Join-Path $RepoRoot 'addons\speckit-graph\skills\speckit-graph\references\graph-protocol.md'
$QaProtoPath = Join-Path $RepoRoot 'skills\speckit-qa\references\qa-protocol.md'

function Resolve-GitBashPath {
    if ($IsWinHost) {
        $candidates = @()
        if (-not [string]::IsNullOrWhiteSpace($env:ProgramFiles)) {
            $candidates += (Join-Path $env:ProgramFiles 'Git\bin\bash.exe')
        }
        $pf86 = [System.Environment]::GetEnvironmentVariable('ProgramFiles(x86)')
        if (-not [string]::IsNullOrWhiteSpace($pf86)) {
            $candidates += (Join-Path $pf86 'Git\bin\bash.exe')
        }
        foreach ($cand in $candidates) {
            if (Test-Path -LiteralPath $cand -PathType Leaf) { return $cand }
        }
        $cmds = @(Get-Command bash -All -ErrorAction SilentlyContinue | Where-Object {
            $_.CommandType -eq 'Application' -and
            $_.Source -notmatch '(?i)[\\/]System32[\\/]bash\.exe$' -and
            $_.Source -notmatch '(?i)[\\/]WindowsApps[\\/]bash\.exe$'
        })
        if ($cmds.Count -gt 0) { return $cmds[0].Source }
        return ''
    }
    $bashCmd = Get-Command bash -ErrorAction SilentlyContinue
    if ($null -ne $bashCmd) { return $bashCmd.Source }
    return ''
}

function ConvertTo-BashPath {
    param([Parameter(Mandatory = $true)][string]$HostPath, [Parameter(Mandatory = $true)][string]$BashExe)
    if (-not $IsWinHost) { return $HostPath }
    $esc = $HostPath -replace "'", "'\''"
    $out = (& $BashExe -lc "cygpath -u '$esc'").Trim()
    return $out
}

function Resolve-AgyCliPath {
    param([string]$ExplicitPath = '')
    if (-not [string]::IsNullOrWhiteSpace($ExplicitPath)) {
        if (-not (Test-Path -LiteralPath $ExplicitPath -PathType Leaf)) {
            throw "ASSERTION FAILED: Explicit -AgyPath not found: $ExplicitPath"
        }
        return $ExplicitPath
    }
    $cmd = Get-Command agy -ErrorAction SilentlyContinue
    if ($null -ne $cmd -and -not [string]::IsNullOrWhiteSpace($cmd.Source)) {
        return $cmd.Source
    }
    if ($IsWinHost -and -not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
        $cand = Join-Path $env:LOCALAPPDATA 'agy\bin\agy.EXE'
        if (Test-Path -LiteralPath $cand -PathType Leaf) { return $cand }
    }
    return ''
}

function Get-TrackedRepoFiles {
    param([Parameter(Mandatory = $true)][string]$RootDir)
    $list = New-Object System.Collections.Generic.List[string]
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
    $usedGit = $false
    $gitCmd = Get-Command git -ErrorAction SilentlyContinue
    if ($null -ne $gitCmd) {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $gitCmd.Source
        $psi.Arguments = "-C `"$RootDir`" ls-files --cached --others --exclude-standard -z"
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $p = $null
        $ms = $null
        try {
            $p = [System.Diagnostics.Process]::Start($psi)
            $ms = New-Object System.IO.MemoryStream
            $tOut = $p.StandardOutput.BaseStream.CopyToAsync($ms)
            $tErr = $p.StandardError.ReadToEndAsync()
            $tOut.Wait()
            [void]$tErr.GetAwaiter().GetResult()
            $p.WaitForExit()
            if ($p.ExitCode -eq 0) {
                $raw = [System.Text.Encoding]::UTF8.GetString($ms.ToArray())
                foreach ($rel in ($raw -split "`0")) {
                    if ([string]::IsNullOrEmpty($rel)) { continue }
                    $full = Join-Path $RootDir ($rel.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
                    if ((Test-Path -LiteralPath $full -PathType Leaf) -and $seen.Add($full)) {
                        $list.Add($full)
                    }
                }
                $usedGit = ($list.Count -gt 0)
            }
        } catch {
            $usedGit = $false
        } finally {
            if ($ms) { $ms.Dispose() }
            if ($p) { $p.Dispose() }
        }
    }
    if (-not $usedGit) {
        foreach ($f in (Get-ChildItem -LiteralPath $RootDir -Recurse -File | Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' })) {
            if ($seen.Add($f.FullName)) { $list.Add($f.FullName) }
        }
    }
    $gitAttrs = Join-Path $RootDir '.gitattributes'
    if ((Test-Path -LiteralPath $gitAttrs -PathType Leaf) -and $seen.Add($gitAttrs)) {
        $list.Add($gitAttrs)
    }
    $sortedRepoFiles = $list.ToArray()
    [System.Array]::Sort($sortedRepoFiles, [System.StringComparer]::OrdinalIgnoreCase)
    return @($sortedRepoFiles)
}

function Assert-FileUtf8NoBomLf {
    param([Parameter(Mandatory = $true)][string]$LiteralPath, [string]$Context = '')
    $bytes = [System.IO.File]::ReadAllBytes($LiteralPath)
    $hasBom = $false
    for ($bi = 0; $bi -le ($bytes.Length - 3); $bi++) {
        if ($bytes[$bi] -eq 0xEF -and $bytes[$bi + 1] -eq 0xBB -and $bytes[$bi + 2] -eq 0xBF) {
            $hasBom = $true
            break
        }
    }
    Assert-True (-not $hasBom) "$Context UTF-8 BOM found in: $LiteralPath"
    $hasCr = ([Array]::IndexOf($bytes, [byte]13) -ge 0)
    Assert-True (-not $hasCr) "$Context CR/CRLF byte found in: $LiteralPath"
    $strictUtf8 = New-Object System.Text.UTF8Encoding($false, $true)
    try {
        [void]$strictUtf8.GetString($bytes)
    } catch {
        Assert-True $false "$Context Invalid UTF-8 byte sequence in: $LiteralPath ($($_.Exception.Message))"
    }
}

function Assert-DirTextFilesUtf8NoBomLf {
    param([Parameter(Mandatory = $true)][string]$LiteralPath, [string]$Context = '')
    $textExts = @('.md', '.mdc', '.ps1', '.psm1', '.sh', '.bash', '.py', '.js', '.mjs', '.cjs', '.json', '.yml', '.yaml', '.svg', '.txt')
    foreach ($f in (Get-ChildItem -LiteralPath $LiteralPath -Recurse -File -Force)) {
        if ($textExts -contains $f.Extension.ToLowerInvariant()) {
            Assert-FileUtf8NoBomLf -LiteralPath $f.FullName -Context $Context
        }
    }
}

$gitBash = Resolve-GitBashPath
$useBash = (-not $SkipBash) -and (-not [string]::IsNullOrWhiteSpace($gitBash))
if ($SkipBash) {
    Write-Host "[INFO] -SkipBash specified: skipping Bash parity checks and tests/verify_bash.sh."
} elseif (-not $useBash) {
    Write-Host "[WARN] Git Bash / bash not found on host; skipping Bash parity checks and tests/verify_bash.sh."
}

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw "ASSERTION FAILED: $Message" }
}

function Assert-Equal {
    param($Actual, $Expected, [string]$Message)
    if ($Actual -cne $Expected) {
        throw "ASSERTION FAILED: $Message`n  Expected: [$Expected]`n  Actual:   [$Actual]"
    }
}

function Get-FileSha256Lower {
    param([Parameter(Mandatory = $true)][string]$LiteralPath)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [System.IO.File]::ReadAllBytes($LiteralPath)
        return ([System.BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Invoke-GitQuiet {
    param([string[]]$GitArgs)
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & git @GitArgs 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "git $($GitArgs -join ' ') failed ($LASTEXITCODE)" }
    } finally { $ErrorActionPreference = $prev }
}

Write-Host "=== Loading PowerShell helpers from teamwork-orchestration.md ==="
$orchText = [System.IO.File]::ReadAllText($OrchPath, $Utf8NoBom)
$psBlocks = [regex]::Matches($orchText, '(?s)```powershell\r?\n(.*?)```') | ForEach-Object { $_.Groups[1].Value }
$wantedPs = @($psBlocks | Where-Object {
    $_ -match 'function Get-WaveReviewSnapshot' -or
    $_ -match 'function Get-WaveVerifiedTrace' -or
    $_ -match 'function Invoke-WaveWorkerIntegration'
})
Assert-True ($wantedPs.Count -ge 3) "Expected at least 3 PowerShell helper code blocks in teamwork-orchestration.md (found $($wantedPs.Count))"
foreach ($blk in $wantedPs) {
    . ([scriptblock]::Create($blk))
}

Write-Host "=== Loading PowerShell autoloop helpers from autoloop-protocol.md ==="
$autoProtoText = [System.IO.File]::ReadAllText($AutoProtoPath, $Utf8NoBom)
$autoPsBlocks = [regex]::Matches($autoProtoText, '(?s)```powershell\r?\n(.*?)```') | ForEach-Object { $_.Groups[1].Value }
$wantedAutoPs = @($autoPsBlocks | Where-Object {
    $_ -match 'function Get-AutoloopWorkspaceStatus' -or
    $_ -match 'function Initialize-AutoloopState' -or
    $_ -match 'function Step-AutoloopState' -or
    $_ -match 'function Get-AutoloopGraphImpactDecision' -or
    $_ -match 'function Set-AutoloopImpactReportHash'
})
Assert-True ($wantedAutoPs.Count -ge 2) "Expected at least 2 PowerShell helper blocks in autoloop-protocol.md (found $($wantedAutoPs.Count))"
foreach ($blk in $wantedAutoPs) {
    . ([scriptblock]::Create($blk))
}
foreach ($autoFn in @('Get-AutoloopWorkspaceStatus', 'Initialize-AutoloopState', 'Step-AutoloopState', 'Get-AutoloopGraphImpactDecision', 'Set-AutoloopImpactReportHash')) {
    Assert-True ($null -ne (Get-Command $autoFn -ErrorAction SilentlyContinue)) "Expected function $autoFn to be loaded from autoloop-protocol.md"
}

Write-Host "=== Loading PowerShell graph helpers from graph-protocol.md ==="
Assert-True (Test-Path -LiteralPath $GraphProtoPath -PathType Leaf) "graph-protocol.md must exist at $GraphProtoPath"
$graphProtoText = [System.IO.File]::ReadAllText($GraphProtoPath, $Utf8NoBom)
$graphPsBlocks = [regex]::Matches($graphProtoText, '(?ms)^```powershell\r?\n(.*?)^```[ \t]*\r?$') | ForEach-Object { $_.Groups[1].Value }
$wantedGraphPs = @($graphPsBlocks | Where-Object { $_ -match 'function Resolve-SpecKitGraphMode' -or $_ -match 'function Invoke-SpecKitGraphHooks' })
Assert-True ($wantedGraphPs.Count -ge 1) "Expected PowerShell graph helper block in graph-protocol.md (found $($wantedGraphPs.Count))"
foreach ($blk in $wantedGraphPs) {
    . ([scriptblock]::Create($blk))
}
foreach ($fnName in @('Resolve-SpecKitGraphPath', 'Get-SpecKitGraphGitDrift', 'Resolve-SpecKitGraphMode', 'Get-SpecKitGraphCodeTasksSha256', 'Invoke-SpecKitGraphLocalScout', 'Invoke-SpecKitGraphLocalImpact', 'Update-SpecKitGraphTasks', 'Invoke-SpecKitGraphHooks')) {
    Assert-True ($null -ne (Get-Command $fnName -ErrorAction SilentlyContinue)) "Expected function $fnName to be loaded from graph-protocol.md"
}

$TempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("speckit-plus-test-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $TempRoot | Out-Null

try {
    # Gate 2(1): Section C.1 must be strictly 7-bit ASCII and dot-source cleanly from a UTF-8 no-BOM .ps1 file on both PS 5.1 & pwsh 7.7+
    $graphPsJoined = (($wantedGraphPs -join "`n") -replace "`r`n", "`n")
    Assert-True ($graphPsJoined -notmatch '[^\x00-\x7F]') "Gate 2(1): graph-protocol.md Section C.1 must contain only 7-bit ASCII characters"
    $graphDotPs1 = Join-Path $TempRoot 'graph_c1_dot.ps1'
    [System.IO.File]::WriteAllText($graphDotPs1, $graphPsJoined + "`n", $Utf8NoBom)
    . $graphDotPs1
    Assert-True ($null -ne (Get-Command 'Get-SpecKitGraphExtractedPaths' -ErrorAction SilentlyContinue)) "Gate 2(1): dot-sourcing UTF-8 no-BOM .ps1 loaded Get-SpecKitGraphExtractedPaths cleanly"
    # ------------------------------------------------------------------
    # R1: verified trace capture & resume validation (branch + inherit)
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] R1: verified trace & resume validation ==="
    $r1Dir = Join-Path $TempRoot 'r1_repo'
    New-Item -ItemType Directory -Force -Path (Join-Path $r1Dir 'specs\001') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $r1Dir 'src') | Out-Null

    Push-Location $r1Dir
    try {
        Invoke-GitQuiet @('init', '-b', 'main')
        Invoke-GitQuiet @('config', 'user.email', 'test@example.com')
        Invoke-GitQuiet @('config', 'user.name', 'Test')
        Invoke-GitQuiet @('config', 'core.autocrlf', 'false')
        [System.IO.File]::WriteAllText((Join-Path $r1Dir '.gitignore'), ".specify/.team-implement-state.json`n.specify/.worktrees/`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r1Dir 'src\app.py'), "def v(): return 1`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r1Dir 'specs\001\tasks.md'), "# Tasks`n- [ ] T001`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', '.')
        Invoke-GitQuiet @('commit', '-m', 'base')
        $baseSha = (git rev-parse HEAD).Trim()

        Invoke-GitQuiet @('checkout', '-b', 'speckit/wave-1-w1')
        [System.IO.File]::WriteAllText((Join-Path $r1Dir 'src\app.py'), "def v(): return 2`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/app.py')
        Invoke-GitQuiet @('commit', '-m', 'w1')
        Invoke-GitQuiet @('checkout', 'main')
        Invoke-GitQuiet @('cherry-pick', 'speckit/wave-1-w1')
        $intSha = (git rev-parse HEAD).Trim()

        $trace = Get-WaveVerifiedTrace -BaseSha $baseSha -TasksPath 'specs/001/tasks.md' -WaveFiles @('src/app.py')
        $traceExclFlag = Get-WaveVerifiedTrace -BaseSha $baseSha -TasksPath 'specs/001/tasks.md' -WaveFiles @('src/app.py') -ExcludeTasks
        Assert-Equal $traceExclFlag.verified_fingerprint $trace.verified_fingerprint "AUD-003: Get-WaveVerifiedTrace accepts -ExcludeTasks switch and matches default excluded fingerprint"
        New-Item -ItemType Directory -Force -Path (Join-Path $r1Dir '.specify') | Out-Null
        $statePath = Join-Path $r1Dir '.specify\.team-implement-state.json'

        $writeState = {
            param($stObj)
            $json = ($stObj | ConvertTo-Json -Depth 12) -replace "`r`n", "`n"
            [System.IO.File]::WriteAllText($statePath, $json + "`n", $Utf8NoBom)
        }

        $stateObj = [ordered]@{
            version = '1.3.2'
            feature_dir = 'specs/001'
            tasks_file = 'specs/001/tasks.md'
            isolation_mode = 'branch'
            updated_at = '2026-11-29T04:00:00Z'
            waves = @(
                [ordered]@{
                    wave_id = 'wave-1'
                    task_ids = @('T001')
                    base_sha = $baseSha
                    integrated_sha = $intSha
                    status = 'verified'
                    worker_branches = @('speckit/wave-1-w1')
                    worker_commits = [ordered]@{}
                    integrated_workers = @('speckit/wave-1-w1')
                    wave_files = @($trace.wave_files)
                    verified_head_sha = $trace.verified_head_sha
                    verified_fingerprint = $trace.verified_fingerprint
                    verified_uncommitted = $trace.verified_uncommitted
                    fix_round = 0
                    updated_at = '2026-11-29T04:00:00Z'
                }
            )
        }
        & $writeState $stateObj

        # (a) Exact match -> valid
        $res1 = Resolve-WaveVerifiedResume -StatePath $statePath -WaveId 'wave-1' -TasksPath 'specs/001/tasks.md'
        Assert-True $res1.valid "R1(branch): exact trace match should validate"
        Assert-Equal $res1.action 'mark_completed' "R1(branch): valid match allows mark_completed"

        # (b) Editing tasks.md -> MUST still validate (verified_fingerprint excludes tasks.md)
        [System.IO.File]::WriteAllText((Join-Path $r1Dir 'specs\001\tasks.md'), "# Tasks`n- [X] T000`n- [ ] T001`n", $Utf8NoBom)
        $resTasksEdit = Resolve-WaveVerifiedResume -StatePath $statePath -WaveId 'wave-1' -TasksPath 'specs/001/tasks.md'
        Assert-True $resTasksEdit.valid "R1(branch): editing tasks.md must NOT invalidate verified_fingerprint"

        # (c) Editing verified source file in WT -> must downgrade to integrated
        [System.IO.File]::WriteAllText((Join-Path $r1Dir 'src\app.py'), "def v(): return 999`n", $Utf8NoBom)
        $resFileEdit = Resolve-WaveVerifiedResume -StatePath $statePath -WaveId 'wave-1' -TasksPath 'specs/001/tasks.md'
        Assert-True (-not $resFileEdit.valid) "R1(branch): editing verified source file must fail validation"
        Assert-Equal $resFileEdit.status 'integrated' "R1(branch): editing source file with integrated_sha still ancestor downgrades to integrated"
        $stAfterEdit = [System.IO.File]::ReadAllText($statePath, $Utf8NoBom) | ConvertFrom-Json
        Assert-True ($null -eq $stAfterEdit.waves[0].verified_fingerprint) "R1: verified_fingerprint cleared on downgrade"
        Assert-True ($null -eq $stAfterEdit.waves[0].verified_head_sha) "R1: verified_head_sha cleared on downgrade"

        # (d) Restore file, re-capture trace, advance HEAD -> must downgrade to integrated
        [System.IO.File]::WriteAllText((Join-Path $r1Dir 'src\app.py'), "def v(): return 2`n", $Utf8NoBom)
        $trace2 = Get-WaveVerifiedTrace -BaseSha $baseSha -TasksPath 'specs/001/tasks.md' -WaveFiles @('src/app.py')
        $stateObj.waves[0].status = 'verified'
        $stateObj.waves[0].verified_head_sha = $trace2.verified_head_sha
        $stateObj.waves[0].verified_fingerprint = $trace2.verified_fingerprint
        $stateObj.waves[0].verified_uncommitted = $trace2.verified_uncommitted
        & $writeState $stateObj
        [System.IO.File]::WriteAllText((Join-Path $r1Dir 'src\app.py'), "def v(): return 3`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/app.py')
        Invoke-GitQuiet @('commit', '-m', 'extra commit')
        $resHeadChg = Resolve-WaveVerifiedResume -StatePath $statePath -WaveId 'wave-1' -TasksPath 'specs/001/tasks.md'
        Assert-True (-not $resHeadChg.valid) "R1(branch): HEAD change must fail validation"
        Assert-Equal $resHeadChg.status 'integrated' "R1(branch): HEAD advanced past integrated_sha downgrades to integrated"

        # (e) Re-capture trace, git reset --hard base_sha -> must downgrade to dispatched & clear integrated_sha
        $curHead = (git rev-parse HEAD).Trim()
        $trace3 = Get-WaveVerifiedTrace -BaseSha $baseSha -TasksPath 'specs/001/tasks.md' -WaveFiles @('src/app.py')
        $stateObj.waves[0].status = 'verified'
        $stateObj.waves[0].integrated_sha = $curHead
        $stateObj.waves[0].verified_head_sha = $trace3.verified_head_sha
        $stateObj.waves[0].verified_fingerprint = $trace3.verified_fingerprint
        $stateObj.waves[0].verified_uncommitted = $trace3.verified_uncommitted
        & $writeState $stateObj
        Invoke-GitQuiet @('reset', '--hard', $baseSha)
        $resReset = Resolve-WaveVerifiedResume -StatePath $statePath -WaveId 'wave-1' -TasksPath 'specs/001/tasks.md'
        Assert-True (-not $resReset.valid) "R1(branch): git reset must fail validation"
        Assert-Equal $resReset.status 'dispatched' "R1(branch): git reset invalidating integrated_sha downgrades to dispatched"
        $stAfterReset = [System.IO.File]::ReadAllText($statePath, $Utf8NoBom) | ConvertFrom-Json
        Assert-True ($null -eq $stAfterReset.waves[0].integrated_sha) "R1(branch): integrated_sha cleared on downgrade to dispatched"
        Assert-Equal (@($stAfterReset.waves[0].integrated_workers).Count) 0 "R2(branch): integrated_workers cleared when reset drops worker commits"

        # (f) inherit mode: tracked WT edit + untracked file deletion
        [System.IO.File]::WriteAllText((Join-Path $r1Dir 'src\app.py'), "def v(): return 10`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r1Dir 'src\untracked.py'), "x = 1`n", $Utf8NoBom)
        $traceInh = Get-WaveVerifiedTrace -BaseSha $baseSha -TasksPath 'specs/001/tasks.md' -WaveFiles @('src/app.py', 'src/untracked.py')
        $stateInh = [ordered]@{
            version = '1.3.2'
            feature_dir = 'specs/001'
            tasks_file = 'specs/001/tasks.md'
            isolation_mode = 'inherit'
            updated_at = '2026-11-29T04:00:00Z'
            waves = @(
                [ordered]@{
                    wave_id = 'wave-1'
                    task_ids = @('T001')
                    base_sha = $baseSha
                    integrated_sha = $null
                    status = 'verified'
                    worker_branches = @()
                    worker_commits = [ordered]@{}
                    integrated_workers = @()
                    wave_files = @($traceInh.wave_files)
                    verified_head_sha = $traceInh.verified_head_sha
                    verified_fingerprint = $traceInh.verified_fingerprint
                    verified_uncommitted = $traceInh.verified_uncommitted
                    fix_round = 0
                    updated_at = '2026-11-29T04:00:00Z'
                }
            )
        }
        & $writeState $stateInh
        $resInhOk = Resolve-WaveVerifiedResume -StatePath $statePath -WaveId 'wave-1' -TasksPath 'specs/001/tasks.md'
        Assert-True $resInhOk.valid "R1(inherit): matching uncommitted + untracked trace validates"

        Remove-Item -LiteralPath (Join-Path $r1Dir 'src\untracked.py') -Force
        $resInhDel = Resolve-WaveVerifiedResume -StatePath $statePath -WaveId 'wave-1' -TasksPath 'specs/001/tasks.md'
        Assert-True (-not $resInhDel.valid) "R1(inherit): deleting verified untracked file must fail validation"
        Assert-Equal $resInhDel.status 'integrated' "R1(inherit): deleted untracked file downgrades to integrated"

        # (g) AUD-002 + AUD-015: Resolve-WaveVerifiedResume with omitted updated_at & verified_* properties AND UTF-8 BOM state JSON
        $minStateObj = [ordered]@{
            version        = '1.6.7'
            feature_dir    = 'specs/001'
            tasks_file     = 'specs/001/tasks.md'
            isolation_mode = 'inherit'
            waves          = @(
                [ordered]@{
                    wave_id         = 'wave-1'
                    task_ids        = @('T001')
                    base_sha        = $baseSha
                    status          = 'verified'
                    worker_branches = @()
                    worker_commits  = [ordered]@{}
                    integrated_workers = @()
                    wave_files      = @('src/app.py')
                    fix_round       = 0
                }
            )
        }
        $minJson = (($minStateObj | ConvertTo-Json -Depth 12) -replace "`r`n", "`n") + "`n"
        [System.IO.File]::WriteAllText($statePath, $minJson, $Utf8WithBom)
        $resMinBom = Resolve-WaveVerifiedResume -StatePath $statePath -WaveId 'wave-1' -TasksPath 'specs/001/tasks.md'
        Assert-True (-not $resMinBom.valid) "AUD-002/015: omitted verified_* + updated_at + UTF-8 BOM downgrades cleanly without throwing"
        Assert-Equal $resMinBom.status 'integrated' "AUD-002/015: omitted verified_* downgrades to integrated"
        $minAfterBytes = [System.IO.File]::ReadAllBytes($statePath)
        Assert-True (-not ($minAfterBytes.Length -ge 3 -and $minAfterBytes[0] -eq 0xEF -and $minAfterBytes[1] -eq 0xBB -and $minAfterBytes[2] -eq 0xBF)) "AUD-015: Resolve-WaveVerifiedResume rewrites BOM-free UTF-8"
        $minAfterObj = $Utf8NoBom.GetString($minAfterBytes) | ConvertFrom-Json
        Assert-True (-not [string]::IsNullOrWhiteSpace($minAfterObj.updated_at) -and -not [string]::IsNullOrWhiteSpace($minAfterObj.waves[0].updated_at)) "AUD-002: Resolve-WaveVerifiedResume adds missing updated_at via Add-Member"
    } finally { Pop-Location }

    # ------------------------------------------------------------------
    # AUD-024 PS1 Parity: GIT|NONE 0/1 wave_files + spaces, Unborn Git trace, .gitignore BOM preflight
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] AUD-024 Parity: GIT|NONE 0/1 wave_files, Unborn Git trace, .gitignore BOM preflight ==="
    $r1NgDir = Join-Path $TempRoot 'r1_nongit_ps1'
    New-Item -ItemType Directory -Force -Path (Join-Path $r1NgDir 'specs\001') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $r1NgDir 'src') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $r1NgDir '.specify') | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $r1NgDir 'src\other.py'), "print('other_v1')`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $r1NgDir 'specs\001\tasks.md'), "# Tasks`n- [ ] T001`n", $Utf8NoBom)
    Push-Location -LiteralPath $r1NgDir
    try {
        $ngStatePath = Join-Path $r1NgDir '.specify\.team-implement-state.json'
        # 0 wave_files
        $trNg0 = Get-WaveVerifiedTrace -TasksPath 'specs/001/tasks.md' -ExcludeTasks
        Assert-Equal @($trNg0.wave_files).Count 0 "AUD-024(GIT|NONE): 0 wave_files captured"
        Assert-True ($null -eq $trNg0.verified_head_sha) "AUD-024(GIT|NONE): verified_head_sha is null"
        $ngSt0 = [ordered]@{
            version = '1.6.7'; feature_dir = 'specs/001'; tasks_file = 'specs/001/tasks.md'; isolation_mode = 'inherit'; updated_at = '2026-12-25T00:00:00Z'
            waves = @([ordered]@{
                wave_id = 'wave-1'; task_ids = @('T001'); base_sha = $null; integrated_sha = $null; status = 'verified'
                worker_branches = @(); worker_commits = [ordered]@{}; integrated_workers = @()
                wave_files = @($trNg0.wave_files); verified_head_sha = $trNg0.verified_head_sha
                verified_fingerprint = $trNg0.verified_fingerprint; verified_uncommitted = $trNg0.verified_uncommitted
                fix_round = 0; updated_at = '2026-12-25T00:00:00Z'
            })
        }
        [System.IO.File]::WriteAllText($ngStatePath, (($ngSt0 | ConvertTo-Json -Depth 12) -replace "`r`n", "`n") + "`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r1NgDir 'specs\001\tasks.md'), "# Tasks`n- [X] T000`n- [ ] T001`n", $Utf8NoBom)
        Assert-True (Resolve-WaveVerifiedResume -StatePath $ngStatePath -WaveId 'wave-1' -TasksPath 'specs/001/tasks.md').valid "AUD-024(GIT|NONE 0-wf): tasks.md edit preserves valid resume"
        [System.IO.File]::WriteAllText((Join-Path $r1NgDir 'src\other.py'), "print('other_v2')`n", $Utf8NoBom)
        $resNg0Fail = Resolve-WaveVerifiedResume -StatePath $ngStatePath -WaveId 'wave-1' -TasksPath 'specs/001/tasks.md'
        Assert-True ((-not $resNg0Fail.valid) -and $resNg0Fail.status -eq 'integrated') "AUD-024(GIT|NONE 0-wf): editing src/other.py downgrades to integrated"

        # 1 wave_file with spaces in path
        [System.IO.File]::WriteAllText((Join-Path $r1NgDir 'src\my file.py'), "print('spaced_v1')`n", $Utf8NoBom)
        $trNg1 = Get-WaveVerifiedTrace -TasksPath 'specs/001/tasks.md' -WaveFiles @('src/my file.py') -ExcludeTasks
        Assert-Equal (@($trNg1.wave_files) -join ',') 'src/my file.py' "AUD-024(GIT|NONE 1-wf): preserves spaced wave_file"
        $ngSt0.waves[0].status = 'verified'
        $ngSt0.waves[0].wave_files = @($trNg1.wave_files)
        $ngSt0.waves[0].verified_head_sha = $trNg1.verified_head_sha
        $ngSt0.waves[0].verified_fingerprint = $trNg1.verified_fingerprint
        $ngSt0.waves[0].verified_uncommitted = $trNg1.verified_uncommitted
        [System.IO.File]::WriteAllText($ngStatePath, (($ngSt0 | ConvertTo-Json -Depth 12) -replace "`r`n", "`n") + "`n", $Utf8NoBom)
        Assert-True (Resolve-WaveVerifiedResume -StatePath $ngStatePath -WaveId 'wave-1' -TasksPath 'specs/001/tasks.md').valid "AUD-024(GIT|NONE 1-wf): spaced file trace validates"
        Remove-Item -LiteralPath (Join-Path $r1NgDir 'src\my file.py') -Force
        $resNg1Fail = Resolve-WaveVerifiedResume -StatePath $ngStatePath -WaveId 'wave-1' -TasksPath 'specs/001/tasks.md'
        Assert-True ((-not $resNg1Fail.valid) -and $resNg1Fail.status -eq 'integrated') "AUD-024(GIT|NONE 1-wf): deleting spaced file downgrades to integrated"
    } finally { Pop-Location }

    # Unborn Git repo trace & resume
    $r1UnbornDir = Join-Path $TempRoot 'r1_unborn_ps1'
    New-Item -ItemType Directory -Force -Path (Join-Path $r1UnbornDir 'specs\001') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $r1UnbornDir 'src') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $r1UnbornDir '.specify') | Out-Null
    Push-Location -LiteralPath $r1UnbornDir
    try {
        Invoke-GitQuiet @('init', '-b', 'main')
        [System.IO.File]::WriteAllText((Join-Path $r1UnbornDir '.gitignore'), ".specify/.team-implement-state.json`n.specify/.worktrees/`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r1UnbornDir 'src\unborn.py'), "x = 1`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r1UnbornDir 'specs\001\tasks.md'), "# Tasks`n- [ ] T001`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/unborn.py')
        $trUb = Get-WaveVerifiedTrace -TasksPath 'specs/001/tasks.md' -WaveFiles @('src/unborn.py') -ExcludeTasks
        Assert-Equal $trUb.verified_head_sha 'UNBORN' "AUD-024(Unborn): verified_head_sha is UNBORN"
        $ubStatePath = Join-Path $r1UnbornDir '.specify\.team-implement-state.json'
        $ubSt = [ordered]@{
            version = '1.6.7'; feature_dir = 'specs/001'; tasks_file = 'specs/001/tasks.md'; isolation_mode = 'inherit'; updated_at = '2026-12-25T00:00:00Z'
            waves = @([ordered]@{
                wave_id = 'wave-1'; task_ids = @('T001'); base_sha = $null; integrated_sha = $null; status = 'verified'
                worker_branches = @(); worker_commits = [ordered]@{}; integrated_workers = @()
                wave_files = @($trUb.wave_files); verified_head_sha = $trUb.verified_head_sha
                verified_fingerprint = $trUb.verified_fingerprint; verified_uncommitted = $trUb.verified_uncommitted
                fix_round = 0; updated_at = '2026-12-25T00:00:00Z'
            })
        }
        [System.IO.File]::WriteAllText($ubStatePath, (($ubSt | ConvertTo-Json -Depth 12) -replace "`r`n", "`n") + "`n", $Utf8NoBom)
        Assert-True (Resolve-WaveVerifiedResume -StatePath $ubStatePath -WaveId 'wave-1' -TasksPath 'specs/001/tasks.md').valid "AUD-024(Unborn): unborn Git trace validates"
        [System.IO.File]::WriteAllText((Join-Path $r1UnbornDir 'src\unborn.py'), "x = 2`n", $Utf8NoBom)
        $resUbFail = Resolve-WaveVerifiedResume -StatePath $ubStatePath -WaveId 'wave-1' -TasksPath 'specs/001/tasks.md'
        Assert-True ((-not $resUbFail.valid) -and $resUbFail.status -eq 'integrated') "AUD-024(Unborn): editing unborn file downgrades to integrated"
    } finally { Pop-Location }

    # .gitignore UTF-8 BOM preflight check (PS1 real block from autoloop-protocol.md)
    $giBomPsDir = Join-Path $TempRoot 'gi_bom_ps1'
    New-Item -ItemType Directory -Force -Path $giBomPsDir | Out-Null
    Push-Location -LiteralPath $giBomPsDir
    try {
        Invoke-GitQuiet @('init', '-b', 'main')
        Invoke-GitQuiet @('config', 'user.email', 'test@example.com')
        Invoke-GitQuiet @('config', 'user.name', 'Test')
        [System.IO.File]::WriteAllText((Join-Path $giBomPsDir '.gitignore'), "*.log", $Utf8WithBom)
        $giPreflightMatch = [regex]::Match($autoProtoText, '(?ms)^- \*\*PowerShell.*?\*\*:\r?\n[ \t]*```powershell\r?\n(.*?)^[ \t]*```[ \t]*\r?$')
        Assert-True $giPreflightMatch.Success "AUD-024(.gitignore BOM): extracted PS1 .gitignore preflight block from autoloop-protocol.md"
        $giBlockCode = ($giPreflightMatch.Groups[1].Value -replace '(?m)^  ', '')
        $ImplMode = 'team'
        & ([scriptblock]::Create($giBlockCode))
        & git check-ignore -q -- '.specify/.autoloop-state.json'
        Assert-True ($LASTEXITCODE -eq 0) "AUD-024(.gitignore BOM): .specify/.autoloop-state.json ignored after BOM preflight"
        & git check-ignore -q -- '.specify/.team-implement-state.json'
        Assert-True ($LASTEXITCODE -eq 0) "AUD-024(.gitignore BOM): .specify/.team-implement-state.json ignored after BOM preflight"
        & git check-ignore -q -- '.specify/.worktrees/'
        Assert-True ($LASTEXITCODE -eq 0) "AUD-024(.gitignore BOM): .specify/.worktrees/ ignored after BOM preflight"
    } finally { Pop-Location }

    # AUD-031: Real git worktree + binary file commit worker integration
    Write-Host "=== [PS1] AUD-031: git worktree + binary commit worker integration ==="
    $wtRepoDir = Join-Path $TempRoot 'wt_binary_repo'
    New-Item -ItemType Directory -Force -Path (Join-Path $wtRepoDir 'assets') | Out-Null
    Push-Location -LiteralPath $wtRepoDir
    try {
        Invoke-GitQuiet @('init', '-b', 'main')
        Invoke-GitQuiet @('config', 'user.email', 'test@example.com')
        Invoke-GitQuiet @('config', 'user.name', 'Test')
        Invoke-GitQuiet @('config', 'core.autocrlf', 'false')
        [System.IO.File]::WriteAllText((Join-Path $wtRepoDir '.gitignore'), ".specify/.team-implement-state.json`n.specify/.worktrees/`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $wtRepoDir 'README.txt'), "base`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', '.')
        Invoke-GitQuiet @('commit', '-m', 'base')
        $wtBaseSha = (git rev-parse HEAD).Trim()

        $wtWorkDir = Join-Path $wtRepoDir '.specify\.worktrees\w1'
        Invoke-GitQuiet @('worktree', 'add', '-b', 'speckit/wave-1-wt', $wtWorkDir, $wtBaseSha)
        $binBytes = [byte[]]@(0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x01, 0x02, 0xFE, 0xFF, 0x42)
        [System.IO.Directory]::CreateDirectory((Join-Path $wtWorkDir 'assets')) | Out-Null
        [System.IO.File]::WriteAllBytes((Join-Path $wtWorkDir 'assets\sample.bin'), $binBytes)
        Push-Location -LiteralPath $wtWorkDir
        try {
            Invoke-GitQuiet @('add', 'assets/sample.bin')
            Invoke-GitQuiet @('commit', '-m', 'add binary asset from worktree')
        } finally { Pop-Location }

        $wtStatePath = Join-Path $wtRepoDir '.specify\.team-implement-state.json'
        $wtStateObj = [ordered]@{
            version = '1.6.7'; feature_dir = 'specs/001'; tasks_file = 'specs/001/tasks.md'; isolation_mode = 'branch'; updated_at = '2026-12-25T00:00:00Z'
            waves = @([ordered]@{
                wave_id = 'wave-1'; task_ids = @('T001'); base_sha = $wtBaseSha; integrated_sha = $null; status = 'dispatched'
                worker_branches = @('speckit/wave-1-wt'); worker_commits = [ordered]@{}; integrated_workers = @()
                fix_round = 0; updated_at = '2026-12-25T00:00:00Z'
            })
        }
        [System.IO.File]::WriteAllText($wtStatePath, (($wtStateObj | ConvertTo-Json -Depth 12) -replace "`r`n", "`n") + "`n", $Utf8NoBom)

        $wtInt1 = Invoke-WaveWorkerIntegration -StatePath $wtStatePath -WaveId 'wave-1'
        Assert-Equal $wtInt1.status 'integrated' "AUD-031(worktree+bin): wave integrates binary commit from git worktree"
        $gotBin = [System.IO.File]::ReadAllBytes((Join-Path $wtRepoDir 'assets\sample.bin'))
        Assert-Equal ([System.BitConverter]::ToString($gotBin)) ([System.BitConverter]::ToString($binBytes)) "AUD-031(worktree+bin): binary bytes match verbatim after cherry-pick"
        $wtInt2 = Invoke-WaveWorkerIntegration -StatePath $wtStatePath -WaveId 'wave-1'
        Assert-Equal $wtInt2.status 'integrated' "AUD-031(worktree+bin): idempotent re-integration handles verbatim binary patch-id cleanly"
        Invoke-GitQuiet @('worktree', 'remove', '--force', $wtWorkDir)
    } finally { Pop-Location }

    # ------------------------------------------------------------------
    # R2: per-worker integration & empty cherry-pick prevention
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] R2: per-worker integration & empty cherry-pick guard ==="
    $r2Dir = Join-Path $TempRoot 'r2_repo'
    New-Item -ItemType Directory -Force -Path (Join-Path $r2Dir 'src') | Out-Null
    Push-Location $r2Dir
    try {
        Invoke-GitQuiet @('init', '-b', 'main')
        Invoke-GitQuiet @('config', 'user.email', 'test@example.com')
        Invoke-GitQuiet @('config', 'user.name', 'Test')
        Invoke-GitQuiet @('config', 'core.autocrlf', 'false')
        [System.IO.File]::WriteAllText((Join-Path $r2Dir '.gitignore'), ".specify/.team-implement-state.json`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r2Dir 'src\a.txt'), "base`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r2Dir 'src\b.txt'), "base`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r2Dir 'src\c.txt'), "base`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', '.')
        Invoke-GitQuiet @('commit', '-m', 'base')
        $base2 = (git rev-parse HEAD).Trim()

        Invoke-GitQuiet @('checkout', '-b', 'speckit/wave-1-w1')
        [System.IO.File]::WriteAllText((Join-Path $r2Dir 'src\a.txt'), "w1`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/a.txt')
        Invoke-GitQuiet @('commit', '-m', 'w1 work')

        Invoke-GitQuiet @('checkout', '-b', 'speckit/wave-1-w2', $base2)
        [System.IO.File]::WriteAllText((Join-Path $r2Dir 'src\b.txt'), "w2`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/b.txt')
        Invoke-GitQuiet @('commit', '-m', 'w2 work')

        Invoke-GitQuiet @('checkout', '-b', 'speckit/wave-1-w3', $base2)
        [System.IO.File]::WriteAllText((Join-Path $r2Dir 'src\c.txt'), "w3`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/c.txt')
        Invoke-GitQuiet @('commit', '-m', 'w3 work')

        Invoke-GitQuiet @('checkout', 'main')
        # Crash simulation: w1 already cherry-picked, w2 already merged, state still "dispatched"
        Invoke-GitQuiet @('cherry-pick', 'speckit/wave-1-w1')
        Invoke-GitQuiet @('merge', '--no-ff', '-m', 'merge w2', 'speckit/wave-1-w2')

        New-Item -ItemType Directory -Force -Path (Join-Path $r2Dir '.specify') | Out-Null
        $state2Path = Join-Path $r2Dir '.specify\.team-implement-state.json'
        $state2 = [ordered]@{
            version = '1.3.2'
            feature_dir = 'specs/001'
            tasks_file = 'specs/001/tasks.md'
            isolation_mode = 'branch'
            updated_at = '2026-11-29T04:00:00Z'
            waves = @(
                [ordered]@{
                    wave_id = 'wave-1'
                    task_ids = @('T001', 'T002', 'T003')
                    base_sha = $base2
                    integrated_sha = $null
                    status = 'dispatched'
                    worker_branches = @('speckit/wave-1-w1', 'speckit/wave-1-w2', 'speckit/wave-1-w3')
                    worker_commits = [ordered]@{}
                    integrated_workers = @()
                    fix_round = 0
                    updated_at = '2026-11-29T04:00:00Z'
                }
            )
        }
        [System.IO.File]::WriteAllText($state2Path, (($state2 | ConvertTo-Json -Depth 12) -replace "`r`n", "`n") + "`n", $Utf8NoBom)

        $resWave = Invoke-WaveWorkerIntegration -StatePath $state2Path -WaveId 'wave-1'
        Assert-Equal $resWave.status 'integrated' "R2: wave transitions to integrated"
        Assert-Equal $resWave.integrated_workers.Count 3 "R2: all 3 workers recorded in integrated_workers"
        Assert-True ((@($resWave.worker_commits.'speckit/wave-1-w1')).Count -eq 1) "R2: w1 commit SHA recorded"
        Assert-True ((@($resWave.worker_commits.'speckit/wave-1-w2')).Count -eq 1) "R2: w2 commit SHA recorded"
        Assert-True ((@($resWave.worker_commits.'speckit/wave-1-w3')).Count -eq 1) "R2: w3 commit SHA recorded"
        Assert-Equal ([System.IO.File]::ReadAllText((Join-Path $r2Dir 'src\c.txt'), $Utf8NoBom).Trim()) 'w3' "R2: unapplied worker w3 integrated cleanly"
    } finally { Pop-Location }

    # ------------------------------------------------------------------
    # v1.3.2 R1-R4: Guarded abort, full re-check, conflict state, verbatim patch
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] v1.3.2 R1: Guarded abort & state-first validation ==="
    $v132R1Dir = Join-Path $TempRoot 'v132_r1_repo'
    New-Item -ItemType Directory -Force -Path (Join-Path $v132R1Dir 'src') | Out-Null
    Push-Location $v132R1Dir
    try {
        Invoke-GitQuiet @('init', '-b', 'main')
        Invoke-GitQuiet @('config', 'user.email', 'test@example.com')
        Invoke-GitQuiet @('config', 'user.name', 'Test')
        Invoke-GitQuiet @('config', 'core.autocrlf', 'false')
        [System.IO.File]::WriteAllText((Join-Path $v132R1Dir '.gitignore'), ".specify/.team-implement-state.json`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $v132R1Dir 'src\shared.txt'), "base`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $v132R1Dir 'src\clean.txt'), "base`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', '.')
        Invoke-GitQuiet @('commit', '-m', 'base')
        $r1Base = (git rev-parse HEAD).Trim()

        Invoke-GitQuiet @('checkout', '-b', 'speckit/wave-1-w1', $r1Base)
        [System.IO.File]::WriteAllText((Join-Path $v132R1Dir 'src\shared.txt'), "w1`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/shared.txt')
        Invoke-GitQuiet @('commit', '-m', 'w1 change')

        Invoke-GitQuiet @('checkout', '-b', 'speckit/wave-1-w2', $r1Base)
        [System.IO.File]::WriteAllText((Join-Path $v132R1Dir 'src\clean.txt'), "w2`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/clean.txt')
        Invoke-GitQuiet @('commit', '-m', 'w2 clean')

        Invoke-GitQuiet @('checkout', '-b', 'user/external', $r1Base)
        [System.IO.File]::WriteAllText((Join-Path $v132R1Dir 'src\shared.txt'), "external`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/shared.txt')
        Invoke-GitQuiet @('commit', '-m', 'external change')

        Invoke-GitQuiet @('checkout', 'main')
        [System.IO.File]::WriteAllText((Join-Path $v132R1Dir 'src\shared.txt'), "main_edit`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/shared.txt')
        Invoke-GitQuiet @('commit', '-m', 'main edit')

        New-Item -ItemType Directory -Force -Path (Join-Path $v132R1Dir '.specify') | Out-Null
        $r1StatePath = Join-Path $v132R1Dir '.specify\.team-implement-state.json'
        $r1State = [ordered]@{
            version = '1.3.2'
            feature_dir = 'specs/001'
            tasks_file = 'specs/001/tasks.md'
            isolation_mode = 'branch'
            updated_at = '2026-11-29T07:00:00Z'
            waves = @(
                [ordered]@{
                    wave_id = 'wave-1'
                    task_ids = @('T001', 'T002')
                    base_sha = $r1Base
                    integrated_sha = $null
                    status = 'dispatched'
                    worker_branches = @('speckit/wave-1-w1', 'speckit/wave-1-w2')
                    worker_commits = [ordered]@{}
                    integrated_workers = @()
                    fix_round = 0
                    updated_at = '2026-11-29T07:00:00Z'
                }
            )
        }
        [System.IO.File]::WriteAllText($r1StatePath, (($r1State | ConvertTo-Json -Depth 12) -replace "`r`n", "`n") + "`n", $Utf8NoBom)

        # (a) External MERGE_HEAD + missing wave_id -> fails without aborting MERGE_HEAD
        $prevEapT = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try { & git merge user/external 2>&1 | Out-Null } finally { $ErrorActionPreference = $prevEapT }
        Assert-True (Test-Path -LiteralPath (Join-Path $v132R1Dir '.git\MERGE_HEAD')) "Setup: external MERGE_HEAD present"

        $threwMissing = $false
        try { Invoke-WaveWorkerIntegration -StatePath $r1StatePath -WaveId 'missing-wave' | Out-Null } catch { $threwMissing = $true }
        Assert-True $threwMissing "v1.3.2 R1: missing wave_id must throw"
        Assert-True (Test-Path -LiteralPath (Join-Path $v132R1Dir '.git\MERGE_HEAD')) "v1.3.2 R1: missing wave_id must NOT abort external MERGE_HEAD"

        $threwExtMerge = $false
        try { Invoke-WaveWorkerIntegration -StatePath $r1StatePath -WaveId 'wave-1' | Out-Null } catch { $threwExtMerge = $true }
        Assert-True $threwExtMerge "v1.3.2 R1: external MERGE_HEAD must throw"
        Assert-True (Test-Path -LiteralPath (Join-Path $v132R1Dir '.git\MERGE_HEAD')) "v1.3.2 R1: external MERGE_HEAD must NOT be aborted"
        Invoke-GitQuiet @('merge', '--abort')

        # (b) External CHERRY_PICK_HEAD -> must NOT abort
        $prevEapT = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try { & git cherry-pick user/external 2>&1 | Out-Null } finally { $ErrorActionPreference = $prevEapT }
        Assert-True (Test-Path -LiteralPath (Join-Path $v132R1Dir '.git\CHERRY_PICK_HEAD')) "Setup: external CHERRY_PICK_HEAD present"
        $threwExtCp = $false
        try { Invoke-WaveWorkerIntegration -StatePath $r1StatePath -WaveId 'wave-1' | Out-Null } catch { $threwExtCp = $true }
        Assert-True $threwExtCp "v1.3.2 R1: external CHERRY_PICK_HEAD must throw"
        Assert-True (Test-Path -LiteralPath (Join-Path $v132R1Dir '.git\CHERRY_PICK_HEAD')) "v1.3.2 R1: external CHERRY_PICK_HEAD must NOT be aborted"
        Invoke-GitQuiet @('cherry-pick', '--abort')

        # (c) Wave CHERRY_PICK_HEAD with resolved & staged conflicts -> must NOT abort
        $prevEapT = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try { & git cherry-pick speckit/wave-1-w1 2>&1 | Out-Null } finally { $ErrorActionPreference = $prevEapT }
        Assert-True (Test-Path -LiteralPath (Join-Path $v132R1Dir '.git\CHERRY_PICK_HEAD')) "Setup: wave CHERRY_PICK_HEAD present"
        [System.IO.File]::WriteAllText((Join-Path $v132R1Dir 'src\shared.txt'), "user_resolved`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/shared.txt')
        $threwStaged = $false
        try { Invoke-WaveWorkerIntegration -StatePath $r1StatePath -WaveId 'wave-1' | Out-Null } catch { $threwStaged = $true }
        Assert-True $threwStaged "v1.3.2 R1: staged wave CHERRY_PICK_HEAD must throw without aborting"
        Assert-True (Test-Path -LiteralPath (Join-Path $v132R1Dir '.git\CHERRY_PICK_HEAD')) "v1.3.2 R1: staged wave CHERRY_PICK_HEAD must NOT be aborted"
        Assert-Equal ([System.IO.File]::ReadAllText((Join-Path $v132R1Dir 'src\shared.txt'), $Utf8NoBom).Trim()) 'user_resolved' "v1.3.2 R1: staged resolution preserved"
        Invoke-GitQuiet @('cherry-pick', '--abort')

        # (d) Wave CHERRY_PICK_HEAD with unresolved conflict -> aborts cleanly when wave branches are clean
        # Reset main back to r1Base so w1 can integrate cleanly after aborting an unresolved w1 conflict against a temp commit
        $prevEapT = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try { & git cherry-pick speckit/wave-1-w1 2>&1 | Out-Null } finally { $ErrorActionPreference = $prevEapT }
        Assert-True (Test-Path -LiteralPath (Join-Path $v132R1Dir '.git\CHERRY_PICK_HEAD')) "Setup: unresolved wave CHERRY_PICK_HEAD present"
        # Update wave-1 to only clean branch w2 after abort? No, keep w1 so after aborting w1, w1 conflicts again; OR test abort + clean w2 by fixing w1 to non-conflicting? Better: verify abort removes CHERRY_PICK_HEAD before picking!
        # Let's test unresolved wave-1 CHERRY_PICK_HEAD where main moves back? Can't move HEAD while CHERRY_PICK_HEAD exists without aborting.
        # Instead, make w1 have 2 commits: c1 touches clean2 (no conflict) and c2 touches shared.txt (conflicted). Actually even simpler: we check that CHERRY_PICK_HEAD from w1 is aborted when unresolved, AND if w1 is fixed or only w2 is in a new wave? Wait: if w1 is still in worker_branches it would re-pick w1 and conflict again! Let's test unresolved wave-1 abort on a clean-after-abort setup: branch w1 has commit c1 on file2, main modified file2 then reverted it, while CHERRY_PICK_HEAD is unresolved c1 from an earlier state -> abort clears CHERRY_PICK_HEAD and re-runs! Wait: easiest: cherry-pick w1 commit while main has conflicting commit, then test with a second repo where CHERRY_PICK_HEAD is w1 commit (say w1 commit cherry-picked while dirty/conflicting commit on main? No, abort resets to main). Wait: if w1 has 2 commits or main has cherry-pick of w1 commit against an earlier HEAD, OR wave has [w2, w1] where w1 was picked onto a conflicting HEAD and aborted... wait: if main STILL has main_edit, w1 will fail again on cherry-pick (with a NEW CHERRY_PICK_HEAD) AFTER aborting the old CHERRY_PICK_HEAD! Even better: create w3 touching clean2.txt, cherry-pick w1 onto main (conflicts), update wave worker_branches to @('speckit/wave-1-w1', 'speckit/wave-1-w2')? No, if w1 conflicts again, CHERRY_PICK_HEAD is re-created by w1. How can an unresolved wave CHERRY_PICK_HEAD succeed after abort? If main conflicted with w1's FIRST commit while w1 wasn't ancestor? No, main doesn't change on abort. Wait: what if `git cherry-pick --no-commit`? No, CHERRY_PICK_HEAD exists during `cherry-pick` conflict. What if `w1` had a conflict when `main` had `main_edit`, and we want to verify `Invoke-WaveWorkerIntegration` aborted the OLD `CHERRY_PICK_HEAD`? If `w1` has `w1_c1` (which conflicts with `main`), aborting `CHERRY_PICK_HEAD` (of `w1_c1`) then re-running `cherry-pick` for `w1_c1` will throw `git cherry-pick <w1_c1> from speckit/wave-1-w1 failed; conflicted files: src/shared.txt` (R3!) instead of throwing `refusing to --abort`! AND if `w1` had `w1_c1` (conflict) and we put `w2` first in `worker_branches = @('speckit/wave-1-w2', 'speckit/wave-1-w1')`, then `w2` (`src/clean.txt`) gets applied cleanly AFTER aborting `w1`'s `CHERRY_PICK_HEAD`! That proves `--abort` actually ran before `w2` was integrated!
        $r1State.waves[0].worker_branches = @('speckit/wave-1-w2', 'speckit/wave-1-w1')
        [System.IO.File]::WriteAllText($r1StatePath, (($r1State | ConvertTo-Json -Depth 12) -replace "`r`n", "`n") + "`n", $Utf8NoBom)
        $r1ConflictErr = ''
        try {
            Invoke-WaveWorkerIntegration -StatePath $r1StatePath -WaveId 'wave-1' | Out-Null
        } catch {
            $r1ConflictErr = $_.Exception.Message
        }
        $w1Sha = (git rev-parse speckit/wave-1-w1).Trim()
        Assert-True ($r1ConflictErr -match [regex]::Escape($w1Sha) -and $r1ConflictErr -match 'src/shared\.txt') "v1.3.2 R1+R3: unresolved wave CHERRY_PICK_HEAD aborts, integrates w2, then reports w1 failing SHA + conflicted file"
        Assert-Equal ([System.IO.File]::ReadAllText((Join-Path $v132R1Dir 'src\clean.txt'), $Utf8NoBom).Trim()) 'w2' "v1.3.2 R1: w2 was integrated after unresolved wave CHERRY_PICK_HEAD aborted"
        $stR1After = [System.IO.File]::ReadAllText($r1StatePath, $Utf8NoBom) | ConvertFrom-Json
        Assert-Equal $stR1After.waves[0].status 'dispatched' "v1.3.2 R3: status remains dispatched on cherry-pick conflict"
        Assert-True (@($stR1After.waves[0].integrated_workers) -contains 'speckit/wave-1-w2') "v1.3.2 R3: succeeded w2 persisted"
        Assert-True (@($stR1After.waves[0].integrated_workers) -notcontains 'speckit/wave-1-w1') "v1.3.2 R3: failing w1 NOT added to integrated_workers"
        Invoke-GitQuiet @('cherry-pick', '--abort')
    } finally { Pop-Location }

    Write-Host "=== [PS1] v1.3.2 R2: Fix-round re-check & partial downgrade cleanup ==="
    $v132R2Dir = Join-Path $TempRoot 'v132_r2_repo'
    New-Item -ItemType Directory -Force -Path (Join-Path $v132R2Dir 'src') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $v132R2Dir 'specs\001') | Out-Null
    Push-Location $v132R2Dir
    try {
        Invoke-GitQuiet @('init', '-b', 'main')
        Invoke-GitQuiet @('config', 'user.email', 'test@example.com')
        Invoke-GitQuiet @('config', 'user.name', 'Test')
        Invoke-GitQuiet @('config', 'core.autocrlf', 'false')
        [System.IO.File]::WriteAllText((Join-Path $v132R2Dir '.gitignore'), ".specify/.team-implement-state.json`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $v132R2Dir 'src\w1.txt'), "base`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $v132R2Dir 'src\w2.txt'), "base`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $v132R2Dir 'specs\001\tasks.md'), "# Tasks`n- [ ] T001`n- [ ] T002`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', '.')
        Invoke-GitQuiet @('commit', '-m', 'base')
        $r2Base = (git rev-parse HEAD).Trim()

        Invoke-GitQuiet @('checkout', '-b', 'speckit/wave-1-w1', $r2Base)
        [System.IO.File]::WriteAllText((Join-Path $v132R2Dir 'src\w1.txt'), "w1_v1`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/w1.txt')
        Invoke-GitQuiet @('commit', '-m', 'w1 v1')

        Invoke-GitQuiet @('checkout', '-b', 'speckit/wave-1-w2', $r2Base)
        [System.IO.File]::WriteAllText((Join-Path $v132R2Dir 'src\w2.txt'), "w2_v1`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/w2.txt')
        Invoke-GitQuiet @('commit', '-m', 'w2 v1')

        Invoke-GitQuiet @('checkout', 'main')
        New-Item -ItemType Directory -Force -Path (Join-Path $v132R2Dir '.specify') | Out-Null
        $r2StatePath = Join-Path $v132R2Dir '.specify\.team-implement-state.json'
        $r2State = [ordered]@{
            version = '1.3.2'
            feature_dir = 'specs/001'
            tasks_file = 'specs/001/tasks.md'
            isolation_mode = 'branch'
            updated_at = '2026-11-29T07:00:00Z'
            waves = @(
                [ordered]@{
                    wave_id = 'wave-1'
                    task_ids = @('T001', 'T002')
                    base_sha = $r2Base
                    integrated_sha = $null
                    status = 'dispatched'
                    worker_branches = @('speckit/wave-1-w1', 'speckit/wave-1-w2')
                    worker_commits = [ordered]@{}
                    integrated_workers = @()
                    fix_round = 0
                    updated_at = '2026-11-29T07:00:00Z'
                }
            )
        }
        [System.IO.File]::WriteAllText($r2StatePath, (($r2State | ConvertTo-Json -Depth 12) -replace "`r`n", "`n") + "`n", $Utf8NoBom)

        $wFirst = Invoke-WaveWorkerIntegration -StatePath $r2StatePath -WaveId 'wave-1'
        Assert-Equal $wFirst.status 'integrated' "v1.3.2 R2: initial integration succeeds"
        $afterW1Head = (git rev-parse HEAD~1).Trim()

        # Add a fix-round commit to w1 while w1 is already in integrated_workers & HEAD != base_sha
        Invoke-GitQuiet @('checkout', 'speckit/wave-1-w1')
        [System.IO.File]::WriteAllText((Join-Path $v132R2Dir 'src\w1.txt'), "w1_v2_fix`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/w1.txt')
        Invoke-GitQuiet @('commit', '-m', 'w1 fix round')
        Invoke-GitQuiet @('checkout', 'main')

        $wFix = Invoke-WaveWorkerIntegration -StatePath $r2StatePath -WaveId 'wave-1'
        Assert-Equal $wFix.status 'integrated' "v1.3.2 R2: fix-round re-integration succeeds"
        Assert-Equal ([System.IO.File]::ReadAllText((Join-Path $v132R2Dir 'src\w1.txt'), $Utf8NoBom).Trim()) 'w1_v2_fix' "v1.3.2 R2: fix-round commit applied despite integrated_workers already containing w1"
        Assert-Equal (@($wFix.worker_commits.'speckit/wave-1-w1')).Count 2 "v1.3.2 R2: worker_commits updated with fix-round commit"

        # Now capture verified trace, then reset main to $afterW1Head (keeps w1_v1, drops w2_v1 and w1_v2_fix)
        $trR2 = Get-WaveVerifiedTrace -BaseSha $r2Base -TasksPath 'specs/001/tasks.md' -WaveFiles @('src/w1.txt', 'src/w2.txt')
        $stObjR2 = [System.IO.File]::ReadAllText($r2StatePath, $Utf8NoBom) | ConvertFrom-Json
        $stObjR2.waves[0].status = 'verified'
        Add-Member -InputObject $stObjR2.waves[0] -MemberType NoteProperty -Name wave_files -Value @($trR2.wave_files) -Force
        Add-Member -InputObject $stObjR2.waves[0] -MemberType NoteProperty -Name verified_head_sha -Value $trR2.verified_head_sha -Force
        Add-Member -InputObject $stObjR2.waves[0] -MemberType NoteProperty -Name verified_fingerprint -Value $trR2.verified_fingerprint -Force
        Add-Member -InputObject $stObjR2.waves[0] -MemberType NoteProperty -Name verified_uncommitted -Value $trR2.verified_uncommitted -Force
        [System.IO.File]::WriteAllText($r2StatePath, (($stObjR2 | ConvertTo-Json -Depth 12) -replace "`r`n", "`n") + "`n", $Utf8NoBom)

        # Reset to $afterW1Head: w1 still has unapplied w1_v2_fix, and w2 was dropped
        Invoke-GitQuiet @('reset', '--hard', $afterW1Head)
        $resR2Down = Resolve-WaveVerifiedResume -StatePath $r2StatePath -WaveId 'wave-1' -TasksPath 'specs/001/tasks.md'
        Assert-Equal $resR2Down.status 'dispatched' "v1.3.2 R2: reset downgrades to dispatched"
        $stAfterDown = [System.IO.File]::ReadAllText($r2StatePath, $Utf8NoBom) | ConvertFrom-Json
        Assert-Equal (@($stAfterDown.waves[0].integrated_workers).Count) 0 "v1.3.2 R2: w1 (has unapplied fix) and w2 (reset) both removed on downgrade"

        # Now move w1 back to w1_v1 (so w1 IS fully applied at $afterW1Head, while w2 is NOT), re-verify at $afterW1Head+w2, then reset to $afterW1Head
        Invoke-GitQuiet @('branch', '-f', 'speckit/wave-1-w1', 'HEAD')
        $wBoth = Invoke-WaveWorkerIntegration -StatePath $r2StatePath -WaveId 'wave-1'
        Assert-Equal (@($wBoth.integrated_workers).Count) 2 "v1.3.2 R2: re-integration restores both workers"
        $trR2b = Get-WaveVerifiedTrace -BaseSha $r2Base -TasksPath 'specs/001/tasks.md' -WaveFiles @('src/w1.txt', 'src/w2.txt')
        $stObjR2b = [System.IO.File]::ReadAllText($r2StatePath, $Utf8NoBom) | ConvertFrom-Json
        $stObjR2b.waves[0].status = 'verified'
        Add-Member -InputObject $stObjR2b.waves[0] -MemberType NoteProperty -Name wave_files -Value @($trR2b.wave_files) -Force
        Add-Member -InputObject $stObjR2b.waves[0] -MemberType NoteProperty -Name verified_head_sha -Value $trR2b.verified_head_sha -Force
        Add-Member -InputObject $stObjR2b.waves[0] -MemberType NoteProperty -Name verified_fingerprint -Value $trR2b.verified_fingerprint -Force
        Add-Member -InputObject $stObjR2b.waves[0] -MemberType NoteProperty -Name verified_uncommitted -Value $trR2b.verified_uncommitted -Force
        [System.IO.File]::WriteAllText($r2StatePath, (($stObjR2b | ConvertTo-Json -Depth 12) -replace "`r`n", "`n") + "`n", $Utf8NoBom)

        Invoke-GitQuiet @('reset', '--hard', $afterW1Head)
        $resR2Partial = Resolve-WaveVerifiedResume -StatePath $r2StatePath -WaveId 'wave-1' -TasksPath 'specs/001/tasks.md'
        Assert-Equal $resR2Partial.status 'dispatched' "v1.3.2 R2: partial reset downgrades to dispatched"
        $stAfterPartial = [System.IO.File]::ReadAllText($r2StatePath, $Utf8NoBom) | ConvertFrom-Json
        Assert-Equal (@($stAfterPartial.waves[0].integrated_workers) -join ',') 'speckit/wave-1-w1' "v1.3.2 R2: partial reset keeps applied w1 and drops unapplied w2"
        Assert-True ($null -ne $stAfterPartial.waves[0].worker_commits.'speckit/wave-1-w1') "v1.3.2 R2: partial reset keeps w1 worker_commits"
        Assert-True ($null -eq $stAfterPartial.waves[0].worker_commits.'speckit/wave-1-w2') "v1.3.2 R2: partial reset removes w2 worker_commits"
    } finally { Pop-Location }

    Write-Host "=== [PS1] v1.3.2 R4: Verbatim whitespace-sensitive patch-id ('a b' vs 'ab') ==="
    $v132R4Dir = Join-Path $TempRoot 'v132_r4_repo'
    New-Item -ItemType Directory -Force -Path (Join-Path $v132R4Dir 'src') | Out-Null
    Push-Location $v132R4Dir
    try {
        Invoke-GitQuiet @('init', '-b', 'main')
        Invoke-GitQuiet @('config', 'user.email', 'test@example.com')
        Invoke-GitQuiet @('config', 'user.name', 'Test')
        Invoke-GitQuiet @('config', 'core.autocrlf', 'false')
        [System.IO.File]::WriteAllText((Join-Path $v132R4Dir '.gitignore'), ".specify/.team-implement-state.json`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $v132R4Dir 'src\ws.txt'), "val=old`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $v132R4Dir 'src\shift.txt'), "c1`nc2`nc3`nold_line`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', '.')
        Invoke-GitQuiet @('commit', '-m', 'base')
        $r4Base = (git rev-parse HEAD).Trim()

        Invoke-GitQuiet @('checkout', '-b', 'speckit/wave-1-w1', $r4Base)
        [System.IO.File]::WriteAllText((Join-Path $v132R4Dir 'src\ws.txt'), "val=a b`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/ws.txt')
        Invoke-GitQuiet @('commit', '-m', 'w1 space change')
        $w1SpaceSha = (git rev-parse HEAD).Trim()

        Invoke-GitQuiet @('checkout', '-b', 'speckit/wave-1-w2', $r4Base)
        [System.IO.File]::WriteAllText((Join-Path $v132R4Dir 'src\shift.txt'), "c1`nc2`nc3`na b`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/shift.txt')
        Invoke-GitQuiet @('commit', '-m', 'w2 shiftable change')

        Invoke-GitQuiet @('checkout', 'main')
        # Main commits 'ab' (git cherry -v reports '-' for w1!), plus shifted cherry-pick of w2
        [System.IO.File]::WriteAllText((Join-Path $v132R4Dir 'src\ws.txt'), "val=ab`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/ws.txt')
        Invoke-GitQuiet @('commit', '-m', 'main ab change')
        [System.IO.File]::WriteAllText((Join-Path $v132R4Dir 'src\shift.txt'), "header`nc1`nc2`nc3`nold_line`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/shift.txt')
        Invoke-GitQuiet @('commit', '-m', 'shift header')
        [System.IO.File]::WriteAllText((Join-Path $v132R4Dir 'src\shift.txt'), "header`nc1`nc2`nc3`na b`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/shift.txt')
        Invoke-GitQuiet @('commit', '-m', 'shifted w2 cherry-pick')

        New-Item -ItemType Directory -Force -Path (Join-Path $v132R4Dir '.specify') | Out-Null
        $r4StatePath = Join-Path $v132R4Dir '.specify\.team-implement-state.json'
        $r4State = [ordered]@{
            version = '1.3.2'
            feature_dir = 'specs/001'
            tasks_file = 'specs/001/tasks.md'
            isolation_mode = 'branch'
            updated_at = '2026-11-29T07:00:00Z'
            waves = @(
                [ordered]@{
                    wave_id = 'wave-1'
                    task_ids = @('T001', 'T002')
                    base_sha = $r4Base
                    integrated_sha = $null
                    status = 'dispatched'
                    worker_branches = @('speckit/wave-1-w2', 'speckit/wave-1-w1')
                    worker_commits = [ordered]@{}
                    integrated_workers = @()
                    fix_round = 0
                    updated_at = '2026-11-29T07:00:00Z'
                }
            )
        }
        [System.IO.File]::WriteAllText($r4StatePath, (($r4State | ConvertTo-Json -Depth 12) -replace "`r`n", "`n") + "`n", $Utf8NoBom)

        # Confirm git cherry -v indeed marks w1 with '-'
        $chCheck = (git cherry -v HEAD speckit/wave-1-w1 $r4Base) -join "`n"
        Assert-True ($chCheck -match ("^- " + [regex]::Escape($w1SpaceSha))) "Precondition: git cherry -v marks 'a b' vs 'ab' with '-'"

        # (a) w2 is genuinely applied (shifted lines -> skipped cleanly); w1 MUST NOT be skipped -> cherry-pick detects conflict
        $r4Err = ''
        try { Invoke-WaveWorkerIntegration -StatePath $r4StatePath -WaveId 'wave-1' | Out-Null } catch { $r4Err = $_.Exception.Message }
        Assert-True ($r4Err -match [regex]::Escape($w1SpaceSha) -and $r4Err -match 'src/ws\.txt') "v1.3.2 R4: 'a b' vs 'ab' is NOT skipped by '-', attempts cherry-pick and catches conflict"
        Invoke-GitQuiet @('cherry-pick', '--abort')

        # (b) Revert ws.txt back to val=old on main -> git cherry STILL marks w1 with '-' (due to earlier 'ab' commit),
        # and verbatim check applies w1 cleanly!
        [System.IO.File]::WriteAllText((Join-Path $v132R4Dir 'src\ws.txt'), "val=old`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/ws.txt')
        Invoke-GitQuiet @('commit', '-m', 'revert ws to old')
        $chCheck2 = (git cherry -v HEAD speckit/wave-1-w1 $r4Base) -join "`n"
        Assert-True ($chCheck2 -match ("^- " + [regex]::Escape($w1SpaceSha))) "Precondition: git cherry -v still marks w1 with '-' after revert"

        $r4Ok = Invoke-WaveWorkerIntegration -StatePath $r4StatePath -WaveId 'wave-1'
        Assert-Equal $r4Ok.status 'integrated' "v1.3.2 R4: wave integrates cleanly when verbatim check picks 'a b'"
        Assert-Equal ([System.IO.File]::ReadAllText((Join-Path $v132R4Dir 'src\ws.txt'), $Utf8NoBom)) "val=a b`n" "v1.3.2 R4: 'a b' content applied accurately"
    } finally { Pop-Location }

    Write-Host "=== [PS1] v1.3.2 R4-empty & UTF-8 conflict path: --allow-empty worker commits & UTF-8 filenames ==="
    $v132EmptyDir = Join-Path $TempRoot 'v132_empty_repo'
    New-Item -ItemType Directory -Force -Path (Join-Path $v132EmptyDir 'src') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $v132EmptyDir 'specs\001') | Out-Null
    Push-Location $v132EmptyDir
    try {
        Invoke-GitQuiet @('init', '-b', 'main')
        Invoke-GitQuiet @('config', 'user.email', 'test@example.com')
        Invoke-GitQuiet @('config', 'user.name', 'Test')
        Invoke-GitQuiet @('config', 'core.autocrlf', 'false')
        [System.IO.File]::WriteAllText((Join-Path $v132EmptyDir '.gitignore'), ".specify/.team-implement-state.json`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $v132EmptyDir 'src\a.txt'), "base`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $v132EmptyDir 'src\b.txt'), "base`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $v132EmptyDir 'specs\001\tasks.md'), "# Tasks`n- [ ] T001`n- [ ] T002`n- [ ] T003`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', '.')
        Invoke-GitQuiet @('commit', '-m', 'base')
        $emptyBase = (git rev-parse HEAD).Trim()

        Invoke-GitQuiet @('checkout', '-b', 'speckit/wave-1-w-empty', $emptyBase)
        Invoke-GitQuiet @('commit', '--allow-empty', '-m', 'empty marker')
        $emptyOnlySha = (git rev-parse HEAD).Trim()

        Invoke-GitQuiet @('checkout', '-b', 'speckit/wave-1-w-mixed', $emptyBase)
        [System.IO.File]::WriteAllText((Join-Path $v132EmptyDir 'src\a.txt'), "real_v1`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/a.txt')
        Invoke-GitQuiet @('commit', '-m', 'mixed real')
        Invoke-GitQuiet @('commit', '--allow-empty', '-m', 'mixed empty')

        Invoke-GitQuiet @('checkout', '-b', 'speckit/wave-1-w-drop', $emptyBase)
        [System.IO.File]::WriteAllText((Join-Path $v132EmptyDir 'src\b.txt'), "drop_v1`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/b.txt')
        Invoke-GitQuiet @('commit', '-m', 'drop real')

        Invoke-GitQuiet @('checkout', 'main')
        $chEmpty = (git cherry -v HEAD speckit/wave-1-w-empty $emptyBase) -join "`n"
        Assert-True ($chEmpty -match ("^\+ " + [regex]::Escape($emptyOnlySha))) "Precondition: git cherry -v emits '+' for --allow-empty commit"

        New-Item -ItemType Directory -Force -Path (Join-Path $v132EmptyDir '.specify') | Out-Null
        $emptyStatePath = Join-Path $v132EmptyDir '.specify\.team-implement-state.json'
        $emptyState = [ordered]@{
            version = '1.3.2'
            feature_dir = 'specs/001'
            tasks_file = 'specs/001/tasks.md'
            isolation_mode = 'branch'
            updated_at = '2026-11-29T07:00:00Z'
            waves = @(
                [ordered]@{
                    wave_id = 'wave-1'
                    task_ids = @('T001', 'T002', 'T003')
                    base_sha = $emptyBase
                    integrated_sha = $null
                    status = 'dispatched'
                    worker_branches = @('speckit/wave-1-w-empty', 'speckit/wave-1-w-mixed', 'speckit/wave-1-w-drop')
                    worker_commits = [ordered]@{}
                    integrated_workers = @()
                    fix_round = 0
                    updated_at = '2026-11-29T07:00:00Z'
                }
            )
        }
        [System.IO.File]::WriteAllText($emptyStatePath, (($emptyState | ConvertTo-Json -Depth 12) -replace "`r`n", "`n") + "`n", $Utf8NoBom)

        $resEmptyInt = Invoke-WaveWorkerIntegration -StatePath $emptyStatePath -WaveId 'wave-1'
        Assert-Equal $resEmptyInt.status 'integrated' "v1.3.2 R4-empty: wave integrates cleanly when branches contain --allow-empty commits"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $v132EmptyDir '.git\CHERRY_PICK_HEAD'))) "v1.3.2 R4-empty: no dangling CHERRY_PICK_HEAD after skipping --allow-empty"
        Assert-Equal ([System.IO.File]::ReadAllText((Join-Path $v132EmptyDir 'src\a.txt'), $Utf8NoBom).Trim()) 'real_v1' "v1.3.2 R4-empty: real commit from mixed branch applied"
        Assert-Equal ([System.IO.File]::ReadAllText((Join-Path $v132EmptyDir 'src\b.txt'), $Utf8NoBom).Trim()) 'drop_v1' "v1.3.2 R4-empty: third branch applied"
        Assert-Equal (@($resEmptyInt.integrated_workers).Count) 3 "v1.3.2 R4-empty: all 3 branches recorded in integrated_workers"

        # Verify Resolve-WaveVerifiedResume treats --allow-empty commits as applied on downgrade
        $trEmpty = Get-WaveVerifiedTrace -BaseSha $emptyBase -TasksPath 'specs/001/tasks.md' -WaveFiles @('src/a.txt', 'src/b.txt')
        $stEmptyObj = [System.IO.File]::ReadAllText($emptyStatePath, $Utf8NoBom) | ConvertFrom-Json
        $stEmptyObj.waves[0].status = 'verified'
        Add-Member -InputObject $stEmptyObj.waves[0] -MemberType NoteProperty -Name wave_files -Value @($trEmpty.wave_files) -Force
        Add-Member -InputObject $stEmptyObj.waves[0] -MemberType NoteProperty -Name verified_head_sha -Value $trEmpty.verified_head_sha -Force
        Add-Member -InputObject $stEmptyObj.waves[0] -MemberType NoteProperty -Name verified_fingerprint -Value $trEmpty.verified_fingerprint -Force
        Add-Member -InputObject $stEmptyObj.waves[0] -MemberType NoteProperty -Name verified_uncommitted -Value $trEmpty.verified_uncommitted -Force
        [System.IO.File]::WriteAllText($emptyStatePath, (($stEmptyObj | ConvertTo-Json -Depth 12) -replace "`r`n", "`n") + "`n", $Utf8NoBom)

        # Reset HEAD~1: drops w-drop, keeps w-mixed's real_v1 on HEAD; neither w-empty nor w-mixed is an ancestor of HEAD
        Invoke-GitQuiet @('reset', '--hard', 'HEAD~1')
        $resEmptyDown = Resolve-WaveVerifiedResume -StatePath $emptyStatePath -WaveId 'wave-1' -TasksPath 'specs/001/tasks.md'
        Assert-Equal $resEmptyDown.status 'dispatched' "v1.3.2 R4-empty: partial reset downgrades to dispatched"
        $stEmptyDown = [System.IO.File]::ReadAllText($emptyStatePath, $Utf8NoBom) | ConvertFrom-Json
        Assert-True (@($stEmptyDown.waves[0].integrated_workers) -contains 'speckit/wave-1-w-empty') "v1.3.2 R4-empty: pure --allow-empty branch retained as applied on downgrade"
        Assert-True (@($stEmptyDown.waves[0].integrated_workers) -contains 'speckit/wave-1-w-mixed') "v1.3.2 R4-empty: mixed real + --allow-empty branch retained as applied on downgrade"
        Assert-True (@($stEmptyDown.waves[0].integrated_workers) -notcontains 'speckit/wave-1-w-drop') "v1.3.2 R4-empty: dropped non-empty branch removed on downgrade"

        $resEmptyReInt = Invoke-WaveWorkerIntegration -StatePath $emptyStatePath -WaveId 'wave-1'
        Assert-Equal $resEmptyReInt.status 'integrated' "v1.3.2 R4-empty: re-integration after downgrade succeeds cleanly"
        Assert-Equal ([System.IO.File]::ReadAllText((Join-Path $v132EmptyDir 'src\b.txt'), $Utf8NoBom).Trim()) 'drop_v1' "v1.3.2 R4-empty: dropped branch re-applied cleanly"
    } finally { Pop-Location }

    $v132Utf8Dir = Join-Path $TempRoot 'v132_utf8_repo'
    New-Item -ItemType Directory -Force -Path (Join-Path $v132Utf8Dir 'src') | Out-Null
    Push-Location $v132Utf8Dir
    try {
        $utf8FileRel = "src/my file caf$([char]0x00E9).txt"
        $utf8FileFull = Join-Path $v132Utf8Dir ("src\my file caf$([char]0x00E9).txt")
        Invoke-GitQuiet @('init', '-b', 'main')
        Invoke-GitQuiet @('config', 'user.email', 'test@example.com')
        Invoke-GitQuiet @('config', 'user.name', 'Test')
        Invoke-GitQuiet @('config', 'core.autocrlf', 'false')
        [System.IO.File]::WriteAllText((Join-Path $v132Utf8Dir '.gitignore'), ".specify/.team-implement-state.json`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText($utf8FileFull, "base`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', '.')
        Invoke-GitQuiet @('commit', '-m', 'base')
        $uBase = (git rev-parse HEAD).Trim()

        Invoke-GitQuiet @('checkout', '-b', 'speckit/wave-1-w-utf8', $uBase)
        [System.IO.File]::WriteAllText($utf8FileFull, "worker`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', '--', $utf8FileRel)
        Invoke-GitQuiet @('commit', '-m', 'worker utf8')

        Invoke-GitQuiet @('checkout', 'main')
        [System.IO.File]::WriteAllText($utf8FileFull, "main_edit`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', '--', $utf8FileRel)
        Invoke-GitQuiet @('commit', '-m', 'main utf8')

        New-Item -ItemType Directory -Force -Path (Join-Path $v132Utf8Dir '.specify') | Out-Null
        $uStatePath = Join-Path $v132Utf8Dir '.specify\.team-implement-state.json'
        $uState = [ordered]@{
            version = '1.3.2'
            feature_dir = 'specs/001'
            tasks_file = 'specs/001/tasks.md'
            isolation_mode = 'branch'
            updated_at = '2026-11-29T07:00:00Z'
            waves = @(
                [ordered]@{
                    wave_id = 'wave-1'
                    task_ids = @('T001')
                    base_sha = $uBase
                    integrated_sha = $null
                    status = 'dispatched'
                    worker_branches = @('speckit/wave-1-w-utf8')
                    worker_commits = [ordered]@{}
                    integrated_workers = @()
                    fix_round = 0
                    updated_at = '2026-11-29T07:00:00Z'
                }
            )
        }
        [System.IO.File]::WriteAllText($uStatePath, (($uState | ConvertTo-Json -Depth 12) -replace "`r`n", "`n") + "`n", $Utf8NoBom)

        $uErr = ''
        try { Invoke-WaveWorkerIntegration -StatePath $uStatePath -WaveId 'wave-1' | Out-Null } catch { $uErr = $_.Exception.Message }
        Assert-True ($uErr -cmatch [regex]::Escape($utf8FileRel)) "v1.3.2 UTF-8: conflicted filename decoded as UTF-8 without PS 5.1 mojibake (actual: $uErr)"
        Invoke-GitQuiet @('cherry-pick', '--abort')
    } finally { Pop-Location }

    # ------------------------------------------------------------------
    # R3 & R4 (prior) + R5 (v1.3.2): rules/AGENTS.md, skills, READMEs
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] AGENTS.md, specify, converge, discuss, council rule checks (v1.3.2 R5) ==="
    $agentsMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'rules\AGENTS.md'), $Utf8NoBom)
    $specifyMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-specify\SKILL.md'), $Utf8NoBom)
    $convergeMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-converge\SKILL.md'), $Utf8NoBom)
    $discussMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-discuss\SKILL.md'), $Utf8NoBom)
    $councilMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-council\SKILL.md'), $Utf8NoBom)

    # R3 assertions
    Assert-True ($agentsMd -match '<feature_dir>/discussion\.md') "R3: AGENTS.md recognizes <feature_dir>/discussion.md ownership"
    Assert-True ($agentsMd -match 'primary.*OWNING_FEATURE_DIR' -and $agentsMd -match 'never overwrite') "R3: AGENTS.md preserves <feature_dir>/discussion.md as primary OWNING_FEATURE_DIR"
    Assert-True ($agentsMd -match 'For \*\*any\*\* `CANDIDATE_BRIEF`' -or $agentsMd -match 'For any `CANDIDATE_BRIEF`') "R3: AGENTS.md generalizes index.json matching to any CANDIDATE_BRIEF"
    Assert-True ($agentsMd -match 'SHA-256.*Created') "R3: AGENTS.md matches SHA-256 / content / title + Created timestamp"
    Assert-True ($specifyMd -match 'CANDIDATE_BRIEF' -and $specifyMd -match 'If both arguments and resolved discussion brief are empty/absent: ERROR "No feature description provided"') "R3: speckit-specify SKILL.md accepts resolved brief when arguments empty"

    # R4 assertions
    Assert-True ($agentsMd -match 'open_tasks_pending' -and $agentsMd -match 'tasks_appended' -and $agentsMd -match 'converged') "R4: AGENTS.md defines all 3 converge outcomes"
    Assert-True ($agentsMd -match 'forbid.*reporting `converged`') "R4: AGENTS.md forbids reporting converged on open_tasks_pending"
    Assert-True ($agentsMd -match 'Rule 3.*(\r?\n).*?/speckit-autoloop' -or ($agentsMd -match 'tasks_appended.*`/speckit-autoloop`' -and $agentsMd -match 'open_tasks_pending.*`/speckit-autoloop`')) "AUD-011: AGENTS.md Rule 3 recommends /speckit-autoloop on tasks_appended and open_tasks_pending"
    Assert-True ($agentsMd -notmatch 'without altering any core SKILL\.md file' -and $agentsMd -match '--addon-only') "AUD-012: AGENTS.md accurately describes bridge operation under --addon-only"
    Assert-True ($agentsMd -match '- \*\*Related Feature\*\*:' -and $agentsMd -match 'index\.json\.corrupt') "AUD-026/028: AGENTS.md updates Related Feature on bind and warns/backs up corrupt index.json"
    Assert-True ($convergeMd -match 'Mandatory Pre-Write Open `- \[ \]` Deduplication' -and $convergeMd -match 'open_tasks_pending') "R4: speckit-converge SKILL.md defines pre-write deduplication and open_tasks_pending"
    Assert-True ($convergeMd -match 'Do \*\*NOT\*\* report `converged`') "R4: speckit-converge forbids reporting converged on open_tasks_pending"
    Assert-True ($convergeMd -match '/speckit-implement.*`/speckit-team-implement`.*`/speckit-autoloop`') "AUD-011: speckit-converge recommends /speckit-implement, /speckit-team-implement, and /speckit-autoloop"
    Assert-True ($convergeMd -match 'completing the appended tasks is the\r?\n\s*job of `/speckit-implement` or `/speckit-team-implement`') "R4: speckit-converge Operating Constraints align with dual implementation commands"
    Assert-True ($discussMd -match 'Bound Feature:\s*Unbound' -and $discussMd -match 'index\.json\.corrupt|malformed') "AUD-027/028: speckit-discuss checks Bound Feature: Unbound and malformed index.json"
    Assert-True ($councilMd -match 'Bound Feature:\s*Unbound' -and $councilMd -match 'council-product.*if spawned' -and $councilMd -match 'index\.json\.corrupt|malformed') "AUD-027/028: speckit-council checks Bound Feature: Unbound, includes council-product in Step 2, and guards malformed index.json"

    # v1.3.2 R5 assertions: preserve Feature A's feature_directory & append Feature B's entry on brief reuse
    Assert-True ($agentsMd -match 'strict precedence order' -and $agentsMd -match 'never overwrite Feature A') "v1.3.2 R5: AGENTS.md prioritizes exact path/feature matches and forbids overwriting Feature A's feature_directory"
    Assert-True ($agentsMd -match 'append a new dedicated entry' -and $agentsMd -match '"file": "<SPECIFY_FEATURE_DIRECTORY>/discussion\.md"') "v1.3.2 R5: AGENTS.md appends dedicated index.json entry for Feature B"
    Assert-True ($discussMd -match 'preserves the original feature' -and $discussMd -match '<SPECIFY_FEATURE_DIRECTORY>/discussion\.md') "v1.3.2 R5: speckit-discuss SKILL.md documents brief reuse preservation"
    Assert-True ($councilMd -match 'preserves any original feature' -and $councilMd -match '<SPECIFY_FEATURE_DIRECTORY>/discussion\.md') "v1.3.2 R5: speckit-council SKILL.md documents brief reuse preservation"

    # v1.6.7 assertions: Constitution impact assessment, Section 2/7 templates, council roles, Rule 1 /speckit-constitution non-binding bridge & README parity
    $discussTplMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-discuss\references\brief-template.md'), $Utf8NoBom)
    $councilTplMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-council\references\council-brief-template.md'), $Utf8NoBom)
    $councilRolesMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-council\references\agent-roles-and-briefs.md'), $Utf8NoBom)
    foreach ($tplPair in @(
        @{ Label = 'brief-template.md'; Text = $discussTplMd; Pat = '/speckit-constitution Read \.specify/discussions/<YYYYMMDD-HHMMSS>-<slug>\.md' },
        @{ Label = 'council-brief-template.md'; Text = $councilTplMd; Pat = '/speckit-constitution Read \.specify/discussions/council-<YYYYMMDD-HHMMSS>-<slug>\.md' }
    )) {
        Assert-True ($tplPair.Text -match 'Constitution Status & Alignment' -and $tplPair.Text -match 'Constitution Action' -and $tplPair.Text -match 'Proposed Constitution Principles / Amendments') "v1.6.7: $($tplPair.Label) Section 2 defines structured Constitution assessment fields"
        Assert-True ($tplPair.Text -match $tplPair.Pat -and $tplPair.Text -notmatch '/speckit-constitution Read \.specify/discussions/latest\.md') "v1.6.7: $($tplPair.Label) Section 7 emits concrete archive /speckit-constitution handoff prompt (never latest.md)"
        $constPos = $tplPair.Text.IndexOf('/speckit-constitution Read .specify/discussions/')
        $specPos  = $tplPair.Text.IndexOf('/speckit-specify Read .specify/discussions/')
        Assert-True ($constPos -ge 0 -and $specPos -gt $constPos) "v1.6.7: $($tplPair.Label) Section 7 places /speckit-constitution BEFORE /speckit-specify"
    }
    Assert-True ($discussMd -match 'absent_or_template' -and $discussMd -match 'Constitution Action' -and $discussMd -match 'Step 1 \(Run First\) -> `/speckit-constitution`' -and $discussMd -match 'Constitution Action: None') "v1.6.7: speckit-discuss evaluates absent_or_template and recommends /speckit-constitution first when Create/Amend"
    Assert-True ($councilMd -match 'absent_or_template' -and $councilMd -match 'Constitution & Governance Impact' -and $councilMd -match 'Step 1 \(Run First\) -> `/speckit-constitution`' -and $councilMd -match 'Constitution Action: None') "v1.6.7: speckit-council evaluates absent_or_template, reports Constitution & Governance Impact, and recommends /speckit-constitution first when Create/Amend"
    Assert-True ($councilRolesMd -match 'unfilled template' -and $councilRolesMd -match '\[GOVERNANCE / CONSTITUTION UPDATE\]' -and $councilRolesMd -match 'candidates for \.specify/memory/constitution\.md') "v1.6.7: agent-roles-and-briefs.md aligns Explorer, Architect, and Challenger on constitution governance extraction"
    Assert-True ($agentsMd -match '- \*\*On `/speckit-constitution`\*\*:' -and $agentsMd -match 'Constitution Action' -and $agentsMd -match 'Never bind `CANDIDATE_BRIEF` to a `feature_directory`' -and $agentsMd -match 'never modify `\.specify/feature\.json` during `/speckit-constitution`') "v1.6.7: rules/AGENTS.md Rule 1 bridges /speckit-constitution with governance-only extraction and non-binding invariant"
    $readmeEnPre = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'README.md'), $Utf8NoBom)
    $readmeViPre = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'README.vi.md'), $Utf8NoBom)
    Assert-True ($readmeEnPre -match 'Constitution\["/speckit-constitution \(constitution\.md\)"\]' -and $readmeEnPre -match 'Constitution Action: None \| Create \| Amend') "v1.6.7: README.md documents Constitution assessment and Mermaid /speckit-constitution path"
    Assert-True ($readmeViPre -match 'Constitution\["/speckit-constitution \(constitution\.md\)"\]' -and $readmeViPre -match 'Constitution Action: None \| Create \| Amend') "v1.6.7: README.vi.md documents Constitution assessment and Mermaid /speckit-constitution path"

    # v1.3.2 R5 functional simulation of Priority 1 & Priority 2 resolution after brief reuse
    $v132R5Dir = Join-Path $TempRoot 'v132_r5_sim'
    New-Item -ItemType Directory -Force -Path (Join-Path $v132R5Dir '.specify\discussions') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $v132R5Dir 'specs\001-feature-a') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $v132R5Dir 'specs\002-feature-b') | Out-Null
    $briefContent = "# Discussion Brief: Auth`n- **Created**: 2026-11-29T06:00:00Z`n- **Mode**: speckit-discuss`n"
    $archiveRel = '.specify/discussions/20261129-060000-auth.md'
    [System.IO.File]::WriteAllText((Join-Path $v132R5Dir $archiveRel), $briefContent, $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $v132R5Dir 'specs\001-feature-a\discussion.md'), $briefContent, $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $v132R5Dir 'specs\002-feature-b\discussion.md'), $briefContent, $Utf8NoBom)
    $r5Index = [ordered]@{
        latest = $archiveRel
        entries = @(
            [ordered]@{
                slug = 'auth'
                topic = 'Auth'
                file = $archiveRel
                created_at = '2026-11-29T06:00:00Z'
                mode = 'speckit-discuss'
                feature_directory = 'specs/001-feature-a'
            },
            [ordered]@{
                slug = '002-feature-b'
                topic = 'Auth'
                file = 'specs/002-feature-b/discussion.md'
                created_at = '2026-11-29T07:00:00Z'
                mode = 'speckit-discuss'
                feature_directory = 'specs/002-feature-b'
            }
        )
    }
    $r5IdxPath = Join-Path $v132R5Dir '.specify\discussions\index.json'
    [System.IO.File]::WriteAllText($r5IdxPath, (($r5Index | ConvertTo-Json -Depth 6) -replace "`r`n", "`n") + "`n", $Utf8NoBom)
    $parsedIdx = [System.IO.File]::ReadAllText($r5IdxPath, $Utf8NoBom) | ConvertFrom-Json
    $entryA = @($parsedIdx.entries | Where-Object { $_.feature_directory -eq 'specs/001-feature-a' }) | Select-Object -First 1
    $entryB = @($parsedIdx.entries | Where-Object { $_.feature_directory -eq 'specs/002-feature-b' }) | Select-Object -First 1
    Assert-True ($null -ne $entryA -and (Test-Path -LiteralPath (Join-Path $v132R5Dir $entryA.file))) "v1.3.2 R5: Feature A retains Priority 2 index.json entry with existing file"
    Assert-True ($null -ne $entryB -and $entryB.file -eq 'specs/002-feature-b/discussion.md' -and (Test-Path -LiteralPath (Join-Path $v132R5Dir $entryB.file))) "v1.3.2 R5: Feature B has dedicated Priority 1 + Priority 2 entry"

    # ------------------------------------------------------------------
    # R5: GIT|NONE full-file SHA-256, cache + graphify-out exclusion, PS1 vs Bash parity
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] R5: GIT|NONE snapshot, exclusions (incl. graphify-out/), PS1/Bash parity, reviewer env ==="

    $r5Dir = Join-Path $TempRoot 'r5_nongit'
    New-Item -ItemType Directory -Force -Path (Join-Path $r5Dir 'specs\001') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $r5Dir 'src') | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $r5Dir 'src\app.py'), "print('app')`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $r5Dir 'src\other.py'), "print('other1')`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $r5Dir 'specs\001\tasks.md'), "# Tasks`n- [ ] T001`n", $Utf8NoBom)

    Push-Location $r5Dir
    try {
        $psSnap1 = Get-WaveReviewSnapshot -TasksPath 'specs/001/tasks.md' -WaveFiles @('src/app.py')
        Assert-True ($psSnap1 -match '(?m)^GIT\|NONE$') "R5: GIT|NONE emitted"
        Assert-True ($psSnap1 -match '(?m)^FILE\|src/other\.py\|[0-9a-f]{64}$') "R5: un-scoped src/other.py is SHA-256 hashed"

        # Modify un-scoped file -> snapshot MUST change
        [System.IO.File]::WriteAllText((Join-Path $r5Dir 'src\other.py'), "print('other2')`n", $Utf8NoBom)
        $psSnap2 = Get-WaveReviewSnapshot -TasksPath 'specs/001/tasks.md' -WaveFiles @('src/app.py')
        Assert-True ($psSnap1 -cne $psSnap2) "R5: modifying un-scoped src/other.py changes snapshot"

        # Add excluded cache/runtime dirs and graphify-out/ -> snapshot MUST NOT change (AUD-016)
        foreach ($sub in @('__pycache__', 'src\__pycache__', '.pytest_cache\v\cache', '.mypy_cache\3.14', '.ruff_cache\0.1', 'node_modules\pkg', '.venv', 'venv', '.specify\.worktrees\w1', 'graphify-out\deep')) {
            New-Item -ItemType Directory -Force -Path (Join-Path $r5Dir $sub) | Out-Null
        }
        [System.IO.File]::WriteAllText((Join-Path $r5Dir '__pycache__\a.cpython-314.pyc'), "pyc", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r5Dir 'src\__pycache__\b.pyc'), "pyc", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r5Dir 'root.pyc'), "pyc", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r5Dir 'UPPER.PYC'), "pyc", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r5Dir '.pytest_cache\v\cache\nodeids'), "[]", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r5Dir '.mypy_cache\3.14\meta.json'), "{}", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r5Dir '.ruff_cache\0.1\cache'), "x", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r5Dir 'node_modules\pkg\index.js'), "module.exports={}", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r5Dir '.venv\pyvenv.cfg'), "home=x", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r5Dir 'venv\pyvenv.cfg'), "home=y", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r5Dir '.specify\.team-implement-state.json'), "{}", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r5Dir '.specify\.autoloop-state.json'), "{}", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r5Dir '.specify\.worktrees\w1\f.py'), "x=1", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r5Dir 'graphify-out\graph.json'), '{"v":1}', $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r5Dir 'graphify-out\deep\sub.json'), '{"v":2}', $Utf8NoBom)

        $psSnap3 = Get-WaveReviewSnapshot -TasksPath 'specs/001/tasks.md' -WaveFiles @('src/app.py')
        Assert-Equal $psSnap3 $psSnap2 "R5(PS1)+AUD-016: excluded cache/runtime/graphify-out files do not alter GIT|NONE snapshot"

        # Compare PS1 output vs Bash output on the exact same directory (when Bash enabled)
        if ($useBash) {
            $bashBlockMatch = [regex]::Matches($orchText, '(?s)```bash\r?\n(.*?)```') | Where-Object { $_.Groups[1].Value -match 'wave_review_snapshot\(\)' } | Select-Object -First 1
            Assert-True ($null -ne $bashBlockMatch) "R5: could not find wave_review_snapshot bash block in teamwork-orchestration.md"
            $bashBlock = $bashBlockMatch.Groups[1].Value
            $bashSnapScript = Join-Path $TempRoot 'run_snap.sh'
            $bashScriptBody = (($bashBlock + "`nwave_review_snapshot `"`$`@`"`n") -replace "`r`n", "`n")
            [System.IO.File]::WriteAllText($bashSnapScript, $bashScriptBody, $Utf8NoBom)
            $bashSnapScriptUnix = ConvertTo-BashPath -HostPath $bashSnapScript -BashExe $gitBash
            $bashSnapOut = ((& $gitBash -lc "'$bashSnapScriptUnix' '' 'specs/001/tasks.md' 'src/app.py'") -join "`n")
            Assert-Equal $bashSnapOut $psSnap3 "R5: PS1 and Bash GIT|NONE snapshots match 100%"

            $psExcl = Get-WaveReviewSnapshot -TasksPath 'specs/001/tasks.md' -WaveFiles @('src/app.py') -ExcludeTasks
            $bashExcl = ((& $gitBash -lc "'$bashSnapScriptUnix' --exclude-tasks '' 'specs/001/tasks.md' 'src/app.py'") -join "`n")
            Assert-Equal $bashExcl $psExcl "R5: PS1 and Bash --exclude-tasks GIT|NONE snapshots match 100%"

            # AUD-004: Pure-Bash wave_review_snapshot --exclude-tasks with POSIX /tmp/... and lowercase drive c:/... paths
            $posixTasks = ConvertTo-BashPath -HostPath (Join-Path $r5Dir 'specs\001\tasks.md') -BashExe $gitBash
            $bashExclPosix = ((& $gitBash -lc "'$bashSnapScriptUnix' --exclude-tasks '' '$posixTasks' 'src/app.py'") -join "`n")
            Assert-Equal $bashExclPosix $psExcl "AUD-004: Bash wave_review_snapshot --exclude-tasks handles POSIX absolute path"
            if ($IsWinHost) {
                $winTasksLower = (Join-Path $r5Dir 'specs\001\tasks.md').Replace('\', '/')
                $winTasksLower = $winTasksLower.Substring(0, 1).ToLowerInvariant() + $winTasksLower.Substring(1)
                $bashExclLower = ((& $gitBash -lc "'$bashSnapScriptUnix' --exclude-tasks '' '$winTasksLower' 'src/app.py'") -join "`n")
                Assert-Equal $bashExclLower $psExcl "AUD-004: Bash wave_review_snapshot --exclude-tasks handles lowercase drive c:/... path"
            }
        }
    } finally { Pop-Location }

    $teamSkillMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-team-implement\SKILL.md'), $Utf8NoBom)
    Assert-True ($orchText -match 'PYTHONDONTWRITEBYTECODE=1' -and $orchText -match 'PYTHONPYCACHEPREFIX' -and $orchText -match 'PYTEST_ADDOPTS' -and $orchText -match 'RUFF_CACHE_DIR' -and $orchText -match 'MYPY_CACHE_DIR') "R5: orchestration docs instruct reviewer to disable bytecode and use temp caches"
    Assert-True ($teamSkillMd -match 'PYTHONDONTWRITEBYTECODE=1' -and $teamSkillMd -match 'PYTEST_ADDOPTS') "R5: speckit-team-implement SKILL.md mentions reviewer temp cache env"

    # ------------------------------------------------------------------
    # v1.4.0 Autoloop: Workspace inspector, state machine, 4 circuit breakers
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] v1.4.0 Autoloop: Inspector, parity with Bash, state machine & circuit breakers ==="
    $autoBashBlocks = [regex]::Matches($autoProtoText, '(?s)```bash\r?\n(.*?)```') | ForEach-Object { $_.Groups[1].Value }
    $autoWsBash = ($autoBashBlocks | Where-Object { $_ -match 'autoloop_workspace_status\(\)' } | Select-Object -First 1)
    Assert-True (-not [string]::IsNullOrWhiteSpace($autoWsBash)) "v1.4.0: could not find autoloop_workspace_status bash block"
    $autoWsScriptUnix = ''
    if ($useBash) {
        $autoWsScript = Join-Path $TempRoot 'run_autoloop_ws.sh'
        [System.IO.File]::WriteAllText($autoWsScript, (($autoWsBash + "`nautoloop_workspace_status `"`$`@`"`n") -replace "`r`n", "`n"), $Utf8NoBom)
        $autoWsScriptUnix = ConvertTo-BashPath -HostPath $autoWsScript -BashExe $gitBash
    }

    # 1. Git & Non-Git Workspace Inspector + PS1/Bash fingerprint parity
    $autoGitDir = Join-Path $TempRoot 'autoloop_git'
    New-Item -ItemType Directory -Force -Path (Join-Path $autoGitDir 'specs\001\checklists') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $autoGitDir 'src') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $autoGitDir '.specify') | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $autoGitDir '.gitignore'), ".specify/.autoloop-state.json`n.specify/.team-implement-state.json`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $autoGitDir 'src\app.py'), "def f(): return 1`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $autoGitDir 'specs\001\tasks.md'), "## Phase 1: Setup`n- [X] T001 Init`n## Phase 2: Core`n- [ ] T002 Build`n- [ ] T003 Test`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $autoGitDir 'specs\001\checklists\ux.md'), "- [x] Ready`n", $Utf8NoBom)

    Push-Location $autoGitDir
    try {
        Invoke-GitQuiet @('init', '-b', 'main')
        Invoke-GitQuiet @('config', 'user.email', 'test@example.com')
        Invoke-GitQuiet @('config', 'user.name', 'Test')
        Invoke-GitQuiet @('add', '.')
        Invoke-GitQuiet @('commit', '-m', 'init')

        $ws1 = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001/tasks.md' -RepoRoot $autoGitDir
        Assert-Equal ($ws1.open_task_ids -join ',') 'T002,T003' "v1.4.0: open_task_ids parsed accurately"
        Assert-Equal ($ws1.checked_task_ids -join ',') 'T001' "v1.4.0: checked_task_ids parsed accurately"
        Assert-Equal $ws1.max_task_num 3 "v1.4.0: max_task_num parsed accurately"
        Assert-Equal $ws1.max_phase_num 2 "v1.4.0: max_phase_num parsed accurately"

        # Editing tasks.md, checklists, and .autoloop-state.json MUST NOT alter code_fingerprint
        [System.IO.File]::WriteAllText((Join-Path $autoGitDir 'specs\001\tasks.md'), "## Phase 1: Setup`n- [X] T001 Init`n## Phase 2: Core`n- [X] T002 Build`n- [ ] T003 Test`n## Phase 3: Convergence`n- [ ] T004 Fix`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $autoGitDir 'specs\001\checklists\ux.md'), "- [ ] Reopen`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $autoGitDir '.specify\.autoloop-state.json'), "{`"k`":1}`n", $Utf8NoBom)
        $ws2 = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001/tasks.md' -RepoRoot $autoGitDir
        Assert-Equal $ws2.code_fingerprint $ws1.code_fingerprint "v1.4.0(Git): editing tasks.md/checklists/autoloop-state does NOT change code_fingerprint"
        Assert-True ($ws2.tasks_sha256 -cne $ws1.tasks_sha256) "v1.5.1(Git): editing tasks.md changes tasks_sha256"
        Assert-True ($ws2.checklists_sha256 -cne $ws1.checklists_sha256) "v1.5.1(Git): editing checklists/ux.md changes checklists_sha256"
        Assert-Equal $ws2.max_task_num 4 "v1.4.0: max_task_num updates after append"
        Assert-Equal $ws2.max_phase_num 3 "v1.4.0: max_phase_num updates after append"

        # Editing src/app.py MUST change code_fingerprint
        [System.IO.File]::WriteAllText((Join-Path $autoGitDir 'src\app.py'), "def f(): return 2`n", $Utf8NoBom)
        $ws3 = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001/tasks.md' -RepoRoot $autoGitDir
        Assert-True ($ws3.code_fingerprint -cne $ws1.code_fingerprint) "v1.4.0(Git): editing src/app.py changes code_fingerprint"

        # PS1 vs Bash code_fingerprint, tasks_sha256 & checklists_sha256 parity on Git repo
        if ($useBash) {
            $autoGitUnix = ConvertTo-BashPath -HostPath $autoGitDir -BashExe $gitBash
            $bashWsJson = ((& $gitBash -lc "'$autoWsScriptUnix' 'specs/001/tasks.md' '$autoGitUnix'") -join "`n") | ConvertFrom-Json
            Assert-Equal $bashWsJson.code_fingerprint $ws3.code_fingerprint "v1.4.0(Git): PS1 and Bash code_fingerprint match 100%"
            Assert-Equal $bashWsJson.tasks_sha256 $ws3.tasks_sha256 "v1.5.1(Git): PS1 and Bash tasks_sha256 match 100%"
            Assert-Equal $bashWsJson.checklists_sha256 $ws3.checklists_sha256 "v1.5.1(Git): PS1 and Bash checklists_sha256 match 100%"
        }
    } finally { Pop-Location }

    $autoNgDir = Join-Path $TempRoot 'autoloop_nongit'
    New-Item -ItemType Directory -Force -Path (Join-Path $autoNgDir 'specs\001') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $autoNgDir 'src') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $autoNgDir '.specify') | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $autoNgDir 'src\app.py'), "x = 1`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $autoNgDir 'specs\001\tasks.md'), "## Phase 1`n- [ ] T001 A`n", $Utf8NoBom)
    $ng1 = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001/tasks.md' -RepoRoot $autoNgDir
    [System.IO.File]::WriteAllText((Join-Path $autoNgDir '.specify\.autoloop-state.json'), "{`"a`":1}`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $autoNgDir 'specs\001\tasks.md'), "## Phase 1`n- [X] T001 A`n", $Utf8NoBom)
    $ng2 = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001/tasks.md' -RepoRoot $autoNgDir
    Assert-Equal $ng2.code_fingerprint $ng1.code_fingerprint "v1.4.0(Non-Git): tasks.md and .autoloop-state.json ignored in code_fingerprint"
    [System.IO.File]::WriteAllText((Join-Path $autoNgDir 'src\app.py'), "x = 2`n", $Utf8NoBom)
    $ng3 = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001/tasks.md' -RepoRoot $autoNgDir
    Assert-True ($ng3.code_fingerprint -cne $ng1.code_fingerprint) "v1.4.0(Non-Git): editing src/app.py changes code_fingerprint"
    Assert-Equal $ng3.checklists_sha256 'NONE' "v1.5.1(Non-Git): absent checklists dir yields checklists_sha256=NONE"
    if ($useBash) {
        $autoNgUnix = ConvertTo-BashPath -HostPath $autoNgDir -BashExe $gitBash
        $bashNgJson = ((& $gitBash -lc "'$autoWsScriptUnix' 'specs/001/tasks.md' '$autoNgUnix'") -join "`n") | ConvertFrom-Json
        Assert-Equal $bashNgJson.code_fingerprint $ng3.code_fingerprint "v1.4.0(Non-Git): PS1 and Bash code_fingerprint match 100%"
        Assert-Equal $bashNgJson.checklists_sha256 'NONE' "v1.5.1(Non-Git): PS1 and Bash checklists_sha256 match (NONE)"
    }

    # 2. Default 2-Pass Cold-Start Confirmation Gate happy path (Iter 1 tasks_appended -> Iter 2 primary clean -> confirm_required -> Pass 2 clean -> converged)
    $stHappy = Join-Path $TempRoot 'autoloop_happy.json'
    $initHappy = Initialize-AutoloopState -StatePath $stHappy -FeatureDir 'specs/001-auth' -TasksFile 'specs/001-auth/tasks.md' -ImplMode 'single' -MaxIterations 5
    Assert-Equal $initHappy.current_iteration 1 "v1.4.0: fresh state starts at iteration 1"
    Assert-Equal $initHappy.required_confirmations 2 "v1.5.1: default required_confirmations is 2"
    $dec1 = Step-AutoloopState -StatePath $stHappy -ConvergeOutcome 'tasks_appended' -OpenBefore @('T001','T002') -OpenAfterImplement @() -OpenAfterConverge @('T003') -CodeFingerprintBefore 'fp1' -CodeFingerprintAfter 'fp2' -FindingSignatures @('missing|HIGH|FR-003|missing-auth-guard')
    Assert-Equal $dec1 'continue' "v1.4.0: tasks_appended with progress returns continue"
    $dec2a = Step-AutoloopState -StatePath $stHappy -ConvergeOutcome 'converged' -OpenBefore @('T003') -OpenAfterImplement @() -OpenAfterConverge @() -CodeFingerprintBefore 'fp2' -CodeFingerprintAfter 'fp3' -FindingSignatures @()
    Assert-Equal $dec2a 'confirm_required' "v1.5.1: first clean audit requires cold-start confirmation pass (confirm_required)"
    $stHappyMid = [System.IO.File]::ReadAllText($stHappy, $Utf8NoBom) | ConvertFrom-Json
    Assert-Equal $stHappyMid.status 'awaiting_confirmation' "v1.5.1: status transitions to awaiting_confirmation"
    Assert-Equal $stHappyMid.current_iteration 2 "v1.5.1: confirmation pass does not consume an iteration slot"
    Assert-Equal $stHappyMid.consecutive_clean_audits 1 "v1.5.1: consecutive_clean_audits increments to 1"
    # Cross-feature protection also blocks switching while awaiting_confirmation
    $threwAwait = $false
    try {
        Initialize-AutoloopState -StatePath $stHappy -FeatureDir 'specs/999-other' -TasksFile 'specs/999-other/tasks.md' | Out-Null
    } catch { $threwAwait = ($_.Exception.Message -match 'ACTIVE_OTHER_FEATURE') }
    Assert-True $threwAwait "v1.5.1: awaiting_confirmation state for another feature throws unless -Reset is passed"
    $dec2b = Step-AutoloopState -StatePath $stHappy -ConvergeOutcome 'converged' -OpenBefore @() -OpenAfterImplement @() -OpenAfterConverge @() -CodeFingerprintBefore 'fp3' -CodeFingerprintAfter 'fp3' -FindingSignatures @()
    Assert-Equal $dec2b 'converged' "v1.5.1: second independent clean audit on same code_fingerprint returns converged"
    $stHappyObj = [System.IO.File]::ReadAllText($stHappy, $Utf8NoBom) | ConvertFrom-Json
    Assert-Equal $stHappyObj.status 'converged' "v1.4.0: happy path persists status=converged"
    Assert-Equal $stHappyObj.consecutive_clean_audits 2 "v1.5.1: consecutive_clean_audits reaches 2"
    Assert-Equal $stHappyObj.history[-1].pass_type 'confirmation' "v1.5.1: confirmation pass tagged in history"

    # 2b. Fast mode (-Fast -> required_confirmations = 1) converges on first clean audit
    $stFast = Join-Path $TempRoot 'autoloop_fast.json'
    $initFast = Initialize-AutoloopState -StatePath $stFast -FeatureDir 'specs/001-fast' -TasksFile 'specs/001-fast/tasks.md' -Fast
    Assert-Equal $initFast.required_confirmations 1 "v1.5.1: -Fast sets required_confirmations=1"
    Assert-Equal (Step-AutoloopState -StatePath $stFast -ConvergeOutcome 'converged' -OpenBefore @('T001') -OpenAfterImplement @() -OpenAfterConverge @() -CodeFingerprintBefore 'fp1' -CodeFingerprintAfter 'fp2' -FindingSignatures @()) 'converged' "v1.5.1: -Fast converges on single clean audit"

    # 2c. Confirmation Pass 2 catches missed gap -> heals cleanly (resets clean count, no false stall, loops to Iter 2)
    $stHeal = Join-Path $TempRoot 'autoloop_confirm_heal.json'
    Initialize-AutoloopState -StatePath $stHeal -FeatureDir 'specs/001-heal' -TasksFile 'specs/001-heal/tasks.md' -MaxIterations 5 | Out-Null
    Assert-Equal (Step-AutoloopState -StatePath $stHeal -ConvergeOutcome 'converged' -OpenBefore @('T001') -OpenAfterImplement @() -OpenAfterConverge @() -CodeFingerprintBefore 'fp1' -CodeFingerprintAfter 'fp2' -FindingSignatures @()) 'confirm_required' "v1.5.1(Heal): primary pass returns confirm_required"
    Assert-Equal (Step-AutoloopState -StatePath $stHeal -ConvergeOutcome 'tasks_appended' -OpenBefore @() -OpenAfterImplement @() -OpenAfterConverge @('T002') -CodeFingerprintBefore 'fp2' -CodeFingerprintAfter 'fp2' -FindingSignatures @('missing|HIGH|FR-008|missing-edge-case')) 'continue' "v1.5.1(Heal): confirmation pass catching missed gap returns continue without false stall"
    $stHealMid = [System.IO.File]::ReadAllText($stHeal, $Utf8NoBom) | ConvertFrom-Json
    Assert-Equal $stHealMid.consecutive_clean_audits 0 "v1.5.1(Heal): consecutive_clean_audits resets to 0 when Pass 2 catches gap"
    Assert-Equal $stHealMid.current_iteration 2 "v1.5.1(Heal): advances to iteration 2 to fix newly caught gap"

    # 2d. External code mutation between Pass 1 and Confirmation Pass 2 resets confirmation counter to 1
    $stMut = Join-Path $TempRoot 'autoloop_confirm_mut.json'
    Initialize-AutoloopState -StatePath $stMut -FeatureDir 'specs/001-mut' -TasksFile 'specs/001-mut/tasks.md' -MaxIterations 2 | Out-Null
    Assert-Equal (Step-AutoloopState -StatePath $stMut -ConvergeOutcome 'tasks_appended' -OpenBefore @('T001') -OpenAfterImplement @() -OpenAfterConverge @('T002') -CodeFingerprintBefore 'fp1' -CodeFingerprintAfter 'fp2' -FindingSignatures @('partial|HIGH|FR-003|missing-retry')) 'continue' "v1.5.1(Mut): iter 1 continues"
    Assert-Equal (Step-AutoloopState -StatePath $stMut -ConvergeOutcome 'converged' -OpenBefore @('T002') -OpenAfterImplement @() -OpenAfterConverge @() -CodeFingerprintBefore 'fp2' -CodeFingerprintAfter 'fp3' -FindingSignatures @()) 'confirm_required' "v1.5.1(Mut): iter 2 of 2 primary clean returns confirm_required without hitting max_iterations"
    Assert-Equal (Step-AutoloopState -StatePath $stMut -ConvergeOutcome 'converged' -OpenBefore @() -OpenAfterImplement @() -OpenAfterConverge @() -CodeFingerprintBefore 'fp3' -CodeFingerprintAfter 'fp4' -FindingSignatures @()) 'confirm_required' "v1.5.1(Mut): external code change fp3->fp4 invalidates confirmation and requires fresh confirmation on fp4"
    Assert-Equal (Step-AutoloopState -StatePath $stMut -ConvergeOutcome 'converged' -OpenBefore @() -OpenAfterImplement @() -OpenAfterConverge @() -CodeFingerprintBefore 'fp4' -CodeFingerprintAfter 'fp4' -FindingSignatures @()) 'converged' "v1.5.1(Mut): second consecutive clean pass on fp4 converges even on max_iterations boundary"

    # 2e. 4-field FindingSignatures allows narrowing a partial requirement without false oscillation halt, while catching cross-iteration oscillation through a false primary pass
    $stNarrow = Join-Path $TempRoot 'autoloop_narrow.json'
    Initialize-AutoloopState -StatePath $stNarrow -FeatureDir 'specs/001-narrow' -TasksFile 'specs/001-narrow/tasks.md' -MaxIterations 5 | Out-Null
    Assert-Equal (Step-AutoloopState -StatePath $stNarrow -ConvergeOutcome 'tasks_appended' -OpenBefore @('T001') -OpenAfterImplement @() -OpenAfterConverge @('T002') -CodeFingerprintBefore 'fp1' -CodeFingerprintAfter 'fp2' -FindingSignatures @('partial|HIGH|FR-003|missing-retry')) 'continue' "v1.5.1(4-field): iter 1 partial gap A continues"
    Assert-Equal (Step-AutoloopState -StatePath $stNarrow -ConvergeOutcome 'tasks_appended' -OpenBefore @('T002') -OpenAfterImplement @() -OpenAfterConverge @('T003') -CodeFingerprintBefore 'fp2' -CodeFingerprintAfter 'fp3' -FindingSignatures @('partial|HIGH|FR-003|missing-backoff')) 'continue' "v1.5.1(4-field): narrowing FR-003 to distinct gap-key continues without false oscillation"
    Assert-Equal (Step-AutoloopState -StatePath $stNarrow -ConvergeOutcome 'converged' -OpenBefore @('T003') -OpenAfterImplement @() -OpenAfterConverge @() -CodeFingerprintBefore 'fp3' -CodeFingerprintAfter 'fp4' -FindingSignatures @()) 'confirm_required' "v1.5.1(4-field): iter 3 primary clean requests confirmation"
    Assert-Equal (Step-AutoloopState -StatePath $stNarrow -ConvergeOutcome 'tasks_appended' -OpenBefore @() -OpenAfterImplement @() -OpenAfterConverge @('T004') -CodeFingerprintBefore 'fp4' -CodeFingerprintAfter 'fp4' -FindingSignatures @('partial|HIGH|FR-003|missing-backoff')) 'halt:repeated_findings_oscillation' "v1.5.1(4-field): confirmation pass catching identical gap from iter 2 triggers repeated_findings_oscillation"

    # 3. Iteration-1 zero-open-task fast-forward (OpenBefore = @() + tasks_appended -> continue, NOT stalled)
    $stFf = Join-Path $TempRoot 'autoloop_ff.json'
    Initialize-AutoloopState -StatePath $stFf -FeatureDir 'specs/002-ff' -TasksFile 'specs/002-ff/tasks.md' -ImplMode 'team' -MaxIterations 5 | Out-Null
    $decFf = Step-AutoloopState -StatePath $stFf -ConvergeOutcome 'tasks_appended' -OpenBefore @() -OpenAfterImplement @() -OpenAfterConverge @('T010') -CodeFingerprintBefore 'fpA' -CodeFingerprintAfter 'fpA' -FindingSignatures @('partial|HIGH|US1/AC1')
    Assert-Equal $decFf 'continue' "v1.4.0: Iteration 1 with 0 open tasks fast-forwards cleanly without false stall"

    # 4. Invariant violation guard: cannot report converged when open tasks or findings remain
    $threwInv = $false
    try {
        Step-AutoloopState -StatePath $stFf -ConvergeOutcome 'converged' -OpenBefore @('T010') -OpenAfterImplement @('T010') -OpenAfterConverge @('T010') -CodeFingerprintBefore 'fpA' -CodeFingerprintAfter 'fpB' -FindingSignatures @() | Out-Null
    } catch { $threwInv = ($_.Exception.Message -match 'INVALID_CONVERGE_OUTCOME') }
    Assert-True $threwInv "v1.4.0: Step-AutoloopState rejects converged when open tasks remain"

    # 5. Circuit Breaker 1: human_decision_required (all findings are unrequested)
    $stCb1 = Join-Path $TempRoot 'autoloop_cb1.json'
    Initialize-AutoloopState -StatePath $stCb1 -FeatureDir 'specs/003-cb1' -TasksFile 'specs/003-cb1/tasks.md' -MaxIterations 5 | Out-Null
    $decCb1 = Step-AutoloopState -StatePath $stCb1 -ConvergeOutcome 'tasks_appended' -OpenBefore @('T001') -OpenAfterImplement @() -OpenAfterConverge @('T002') -CodeFingerprintBefore 'fp1' -CodeFingerprintAfter 'fp2' -FindingSignatures @('unrequested|MEDIUM|src/extra.py')
    Assert-Equal $decCb1 'halt:human_decision_required' "v1.4.0: CB1 halts when all remaining findings are unrequested"

    # 6. Circuit Breaker 2: stalled_no_progress (open_before > 0, 0 completed, 0 code change)
    $stCb2 = Join-Path $TempRoot 'autoloop_cb2.json'
    Initialize-AutoloopState -StatePath $stCb2 -FeatureDir 'specs/004-cb2' -TasksFile 'specs/004-cb2/tasks.md' -MaxIterations 5 | Out-Null
    $decCb2 = Step-AutoloopState -StatePath $stCb2 -ConvergeOutcome 'open_tasks_pending' -OpenBefore @('T001') -OpenAfterImplement @('T001') -OpenAfterConverge @('T001') -CodeFingerprintBefore 'fpSame' -CodeFingerprintAfter 'fpSame' -FindingSignatures @('missing|HIGH|FR-001')
    Assert-Equal $decCb2 'halt:stalled_no_progress' "v1.4.0: CB2 halts on zero task completion and zero code change"

    # 7. Circuit Breaker 3: repeated_findings_oscillation (consecutive AND 2-cycle A -> B -> A oscillation, AUD-005)
    $stCb3 = Join-Path $TempRoot 'autoloop_cb3.json'
    Initialize-AutoloopState -StatePath $stCb3 -FeatureDir 'specs/005-cb3' -TasksFile 'specs/005-cb3/tasks.md' -MaxIterations 5 | Out-Null
    $decCb3a = Step-AutoloopState -StatePath $stCb3 -ConvergeOutcome 'tasks_appended' -OpenBefore @('T001') -OpenAfterImplement @() -OpenAfterConverge @('T002') -CodeFingerprintBefore 'fp1' -CodeFingerprintAfter 'fp2' -FindingSignatures @('missing|HIGH|FR-009')
    Assert-Equal $decCb3a 'continue' "v1.4.0: CB3 pass 1 continues"
    $decCb3b = Step-AutoloopState -StatePath $stCb3 -ConvergeOutcome 'tasks_appended' -OpenBefore @('T002') -OpenAfterImplement @() -OpenAfterConverge @('T003') -CodeFingerprintBefore 'fp2' -CodeFingerprintAfter 'fp3' -FindingSignatures @('missing|HIGH|FR-009')
    Assert-Equal $decCb3b 'halt:repeated_findings_oscillation' "v1.4.0: CB3 halts on repeated identical finding_signatures"

    $stOsc2 = Join-Path $TempRoot 'autoloop_osc2.json'
    Initialize-AutoloopState -StatePath $stOsc2 -FeatureDir 'specs/005-osc2' -TasksFile 'specs/005-osc2/tasks.md' -MaxIterations 5 | Out-Null
    Assert-Equal (Step-AutoloopState -StatePath $stOsc2 -ConvergeOutcome 'tasks_appended' -OpenBefore @('T001') -OpenAfterImplement @() -OpenAfterConverge @('T002') -CodeFingerprintBefore 'fp1' -CodeFingerprintAfter 'fp2' -FindingSignatures @('partial|HIGH|FR-001|gap-a')) 'continue' "AUD-005: 2-cycle iter 1 (A) continues"
    Assert-Equal (Step-AutoloopState -StatePath $stOsc2 -ConvergeOutcome 'tasks_appended' -OpenBefore @('T002') -OpenAfterImplement @() -OpenAfterConverge @('T003') -CodeFingerprintBefore 'fp2' -CodeFingerprintAfter 'fp3' -FindingSignatures @('partial|HIGH|FR-002|gap-b')) 'continue' "AUD-005: 2-cycle iter 2 (B) continues"
    Assert-Equal (Step-AutoloopState -StatePath $stOsc2 -ConvergeOutcome 'tasks_appended' -OpenBefore @('T003') -OpenAfterImplement @() -OpenAfterConverge @('T004') -CodeFingerprintBefore 'fp3' -CodeFingerprintAfter 'fp4' -FindingSignatures @('partial|HIGH|FR-001|gap-a')) 'halt:repeated_findings_oscillation' "AUD-005: 2-cycle iter 3 (A -> B -> A) halts with repeated_findings_oscillation"

    # 8. Circuit Breaker 4: max_iterations_reached + AUD-033 MAX_ITERATIONS_ALREADY_REACHED + resume with higher MaxIterations + -Reset
    $stCb4 = Join-Path $TempRoot 'autoloop_cb4.json'
    Initialize-AutoloopState -StatePath $stCb4 -FeatureDir 'specs/006-cb4' -TasksFile 'specs/006-cb4/tasks.md' -MaxIterations 2 | Out-Null
    Assert-Equal (Step-AutoloopState -StatePath $stCb4 -ConvergeOutcome 'tasks_appended' -OpenBefore @('T001') -OpenAfterImplement @() -OpenAfterConverge @('T002') -CodeFingerprintBefore 'fp1' -CodeFingerprintAfter 'fp2' -FindingSignatures @('missing|HIGH|FR-001')) 'continue' "v1.4.0: CB4 iter 1 continues"
    Assert-Equal (Step-AutoloopState -StatePath $stCb4 -ConvergeOutcome 'tasks_appended' -OpenBefore @('T002') -OpenAfterImplement @() -OpenAfterConverge @('T003') -CodeFingerprintBefore 'fp2' -CodeFingerprintAfter 'fp3' -FindingSignatures @('partial|MEDIUM|FR-002')) 'halt:max_iterations_reached' "v1.4.0: CB4 halts when current_iteration == max_iterations"
    $threwMaxReached = $false
    try {
        Initialize-AutoloopState -StatePath $stCb4 -FeatureDir 'specs/006-cb4' -TasksFile 'specs/006-cb4/tasks.md' -MaxIterations 2 | Out-Null
    } catch { $threwMaxReached = ($_.Exception.Message -match 'MAX_ITERATIONS_ALREADY_REACHED') }
    Assert-True $threwMaxReached "AUD-033: resuming max_iterations_reached with unchanged MaxIterations=2 without -Reset throws MAX_ITERATIONS_ALREADY_REACHED"
    $resumedCb4 = Initialize-AutoloopState -StatePath $stCb4 -FeatureDir 'specs/006-cb4' -TasksFile 'specs/006-cb4/tasks.md' -MaxIterations 4
    Assert-Equal $resumedCb4.current_iteration 3 "v1.4.0: resuming from max_iterations_reached with higher limit advances to iteration 3"
    $resetCb4 = Initialize-AutoloopState -StatePath $stCb4 -FeatureDir 'specs/006-cb4' -TasksFile 'specs/006-cb4/tasks.md' -MaxIterations 2 -Reset
    Assert-Equal $resetCb4.current_iteration 1 "AUD-033: resuming with -Reset resets to iteration 1"

    # 8b. AUD-018: MaxIterations bounds (1 <= N <= 20 -> INVALID_MAX_ITERATIONS)
    $stBounds = Join-Path $TempRoot 'autoloop_bounds.json'
    foreach ($badMax in @(0, 21, 100)) {
        $threwBadMax = $false
        try {
            Initialize-AutoloopState -StatePath $stBounds -FeatureDir 'specs/007-bounds' -TasksFile 'specs/007-bounds/tasks.md' -MaxIterations $badMax | Out-Null
        } catch { $threwBadMax = ($_.Exception.Message -match 'INVALID_MAX_ITERATIONS') }
        Assert-True $threwBadMax "AUD-018: MaxIterations=$badMax throws INVALID_MAX_ITERATIONS"
    }

    # 8c. AUD-019: awaiting_confirmation resume resets to running on external code_fingerprint change OR OpenCount > 0
    $stAwaitReset = Join-Path $TempRoot 'autoloop_await_reset.json'
    Initialize-AutoloopState -StatePath $stAwaitReset -FeatureDir 'specs/008-await' -TasksFile 'specs/008-await/tasks.md' -MaxIterations 5 | Out-Null
    Assert-Equal (Step-AutoloopState -StatePath $stAwaitReset -ConvergeOutcome 'converged' -OpenBefore @('T001') -OpenAfterImplement @() -OpenAfterConverge @() -CodeFingerprintBefore 'fp1' -CodeFingerprintAfter 'fpClean' -FindingSignatures @()) 'confirm_required' "AUD-019: enters awaiting_confirmation"
    $resAwaitKeep = Initialize-AutoloopState -StatePath $stAwaitReset -FeatureDir 'specs/008-await' -TasksFile 'specs/008-await/tasks.md' -MaxIterations 5 -CurrentCodeFingerprint 'fpClean' -OpenCount 0
    Assert-Equal $resAwaitKeep.status 'awaiting_confirmation' "AUD-019: unchanged code_fingerprint + OpenCount=0 stays awaiting_confirmation"
    Assert-Equal $resAwaitKeep.consecutive_clean_audits 1 "AUD-019: unchanged resume keeps consecutive_clean_audits=1"
    $resAwaitFpChg = Initialize-AutoloopState -StatePath $stAwaitReset -FeatureDir 'specs/008-await' -TasksFile 'specs/008-await/tasks.md' -MaxIterations 5 -CurrentCodeFingerprint 'fpExternalEdit' -OpenCount 0
    Assert-Equal $resAwaitFpChg.status 'running' "AUD-019: external code_fingerprint change resets awaiting_confirmation -> running"
    Assert-Equal $resAwaitFpChg.consecutive_clean_audits 0 "AUD-019: external code_fingerprint change resets consecutive_clean_audits=0"
    Assert-True ($null -eq $resAwaitFpChg.confirmed_code_fingerprint) "AUD-019: external code_fingerprint change clears confirmed_code_fingerprint"
    # Re-enter awaiting_confirmation and test OpenCount > 0 reset
    Assert-Equal (Step-AutoloopState -StatePath $stAwaitReset -ConvergeOutcome 'converged' -OpenBefore @() -OpenAfterImplement @() -OpenAfterConverge @() -CodeFingerprintBefore 'fpExternalEdit' -CodeFingerprintAfter 'fpClean2' -FindingSignatures @()) 'confirm_required' "AUD-019: re-enters awaiting_confirmation"
    $resAwaitOpen = Initialize-AutoloopState -StatePath $stAwaitReset -FeatureDir 'specs/008-await' -TasksFile 'specs/008-await/tasks.md' -MaxIterations 5 -CurrentCodeFingerprint 'fpClean2' -OpenCount 2
    Assert-Equal $resAwaitOpen.status 'running' "AUD-019: OpenCount > 0 resets awaiting_confirmation -> running"
    Assert-Equal $resAwaitOpen.consecutive_clean_audits 0 "AUD-019: OpenCount > 0 resets consecutive_clean_audits=0"
    Assert-True ($null -eq $resAwaitOpen.confirmed_code_fingerprint) "AUD-019: OpenCount > 0 clears confirmed_code_fingerprint"

    # 9. Cross-feature active-state protection
    $threwOther = $false
    try {
        Initialize-AutoloopState -StatePath $stCb4 -FeatureDir 'specs/999-other' -TasksFile 'specs/999-other/tasks.md' | Out-Null
    } catch { $threwOther = ($_.Exception.Message -match 'ACTIVE_OTHER_FEATURE') }
    Assert-True $threwOther "v1.4.0: active running state for another feature throws unless -Reset is passed"

    # ------------------------------------------------------------------
    # v1.5.1 / v1.6.8: Upstream Spec Kit v1.5.1 sync, BOM tolerance & bracketed paths
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] v1.5.1 / v1.6.8: Core skills sync, BOM tolerance & bracketed-path tests ==="
    $coreSkillChecks = @(
        @{ Name = 'speckit-analyze';      Source = 'templates/commands/analyze.md';      PyScript = 'check_prerequisites.py --json --require-spec --require-tasks --include-tasks' },
        @{ Name = 'speckit-checklist';    Source = 'templates/commands/checklist.md';    PyScript = 'check_prerequisites.py --json --require-spec --template checklist-template' },
        @{ Name = 'speckit-clarify';      Source = 'templates/commands/clarify.md';      PyScript = 'check_prerequisites.py --json --paths-only' },
        @{ Name = 'speckit-constitution'; Source = 'templates/commands/constitution.md'; PyScript = 'resolve_template.py constitution-template --json' },
        @{ Name = 'speckit-converge';     Source = 'templates/commands/converge.md';     PyScript = 'check_prerequisites.py --json --require-spec --require-tasks --include-tasks' },
        @{ Name = 'speckit-implement';    Source = 'templates/commands/implement.md';    PyScript = 'check_prerequisites.py --json --require-tasks --include-tasks' },
        @{ Name = 'speckit-plan';         Source = 'templates/commands/plan.md';         PyScript = 'setup_plan.py --json' },
        @{ Name = 'speckit-specify';      Source = 'templates/commands/specify.md';      PyScript = 'resolve_template.py spec-template --json' },
        @{ Name = 'speckit-tasks';        Source = 'templates/commands/tasks.md';        PyScript = 'setup_tasks.py --json' }
    )
    foreach ($cs in $coreSkillChecks) {
        $csText = [System.IO.File]::ReadAllText((Join-Path $RepoRoot ("skills\" + $cs.Name + "\SKILL.md")), $Utf8NoBom)
        Assert-True ($csText -match 'author:\s*"github-spec-kit"' -and $csText -match ([regex]::Escape($cs.Source)) -and $csText -match 'version:\s*"1\.5\.1"' -and $csText -match 'speckit_plus_version:\s*"1\.7\.2"') "v1.5.1(#5456)+AUD-012: $($cs.Name) has metadata.version 1.5.1 and speckit_plus_version 1.7.2 provenance"
        Assert-True ($csText -match '--script py' -and $csText -match ([regex]::Escape(".specify/scripts/python/$($cs.PyScript)"))) "v1.5.1: $($cs.Name) supports --script py ($($cs.PyScript))"
        Assert-True ($csText -match 'Windows PowerShell 5\.1') "v1.5.1(#5788): $($cs.Name) documents PowerShell 5.1 deprecation / pwsh guidance"
    }

    $checklistMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-checklist\SKILL.md'), $Utf8NoBom)
    Assert-True ($checklistMd -match 'check-prerequisites\.ps1 -Json -RequireSpec -Template checklist-template') "v1.5.1(#5785): speckit-checklist PS requires spec"
    Assert-True ($checklistMd -match 'check-prerequisites\.sh --json --require-spec --template checklist-template') "v1.5.1(#5785): speckit-checklist Bash requires spec"
    Assert-True ($checklistMd -match 'check_prerequisites\.py --json --require-spec --template checklist-template') "v1.5.1(#5785): speckit-checklist Python requires spec"
    Assert-True ($checklistMd -match '(?m)^   - plan\.md: Technical details, dependencies\r?$' -and $checklistMd -notmatch 'plan\.md \(if exists\)') "v1.5.1(#5785)+AUD-001: speckit-checklist loads plan.md unconditionally"
    Assert-True ($checklistMd -match '```powershell' -and $checklistMd -match '\(matching the host OS if multiple exist\)') "AUD-032: speckit-checklist uses fenced Auto-Bootstrap blocks and host-OS script hint"

    $tasksMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-tasks\SKILL.md'), $Utf8NoBom)
    Assert-True ($tasksMd -match 'Extract entities and constrained fields, including constraints encoded in field types') "v1.5.1(#5458): speckit-tasks extracts constrained fields"
    Assert-True ($tasksMd -match 'Verify every constrained field has an explicit, resolving citation to `data-model\.md` and its `Entity\.field`') "v1.5.1(#5458): speckit-tasks validates resolving citations"
    Assert-True ($tasksMd -match 'Use citations instead of duplicated constraint prose' -and $tasksMd -notmatch 'quote the constraint verbatim') "v1.5.1(#5458): speckit-tasks uses citation-first constraint rules"

    $analyzeMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-analyze\SKILL.md'), $Utf8NoBom)
    Assert-True ($analyzeMd -match 'SPECIFY_FEATURE_NO_PERSIST=1' -and $analyzeMd -match '\$env:SPECIFY_FEATURE_NO_PERSIST\s*=\s*"1"') "v1.5.1(#5851): speckit-analyze enforces SPECIFY_FEATURE_NO_PERSIST=1 across PS/Bash/Python"
    Assert-True ($analyzeMd -match '/speckit-implement.*`/speckit-team-implement`.*`/speckit-autoloop`') "AUD-011: speckit-analyze recommends /speckit-implement, /speckit-team-implement, and /speckit-autoloop"
    Assert-True ($analyzeMd -match 'DATA_MODEL = FEATURE_DIR/data-model\.md \(optional\)') "v1.5.1(#5458): speckit-analyze declares optional DATA_MODEL"
    Assert-True ($analyzeMd -match 'Constrained-field inventory' -and $analyzeMd -match 'Field citation mapping') "v1.5.1(#5458): speckit-analyze builds constrained-field models"
    Assert-True ($analyzeMd -match 'Constrained-Field Coverage \(when applicable\):') "v1.5.1(#5458): speckit-analyze includes Constrained-Field Coverage report table"
    Assert-True ($analyzeMd -match 'missing/unresolved constrained-field citations \(Coverage\), or contradictory task constraints \(Inconsistency\)') "v1.5.1(#5458): speckit-analyze classifies field drift as HIGH"

    $autoloopSkillMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-autoloop\SKILL.md'), $Utf8NoBom)
    Assert-True ($teamSkillMd -match 'check_prerequisites\.py --json --require-tasks --include-tasks' -and $teamSkillMd -match 'Entity\.field') "v1.5.1: speckit-team-implement supports --script py and data-model.md Entity.field citations"
    Assert-True ($autoloopSkillMd -match 'check_prerequisites\.py --json --require-spec --require-tasks --include-tasks' -and $autoloopSkillMd -match 'Entity\.field' -and $autoloopSkillMd -match 'integration_settings\.<integration>\.script' -and $autoloopSkillMd -match 'DATA_MODEL = FEATURE_DIR/data-model\.md') "v1.5.1: speckit-autoloop supports --script py, integration_settings schema, and data-model.md Entity.field citations"
    Assert-True ($autoloopSkillMd -match 'speckit-implementer' -and $autoloopSkillMd -match 'speckit-converge-auditor' -and $autoloopSkillMd -match 'confirm_required' -and $autoloopSkillMd -match '--fast' -and $autoloopSkillMd -match 'tasks_sha256' -and $autoloopSkillMd -match 'checklists_sha256' -and $autoloopSkillMd -match 'Edge Cases' -and $autoloopSkillMd -match 'contracts/' -and $autoloopSkillMd -match '<gap-type>\|<severity>\|<source-ref>\|<gap-key>' -and $autoloopSkillMd -match 'Non-Dismissal' -and $autoloopSkillMd -match 'hooks\.after_autoloop') "v1.6.3: speckit-autoloop defines 3-agent separation, blind confirmation gate, SHA-256 audit guard, full converge coverage, 4-field finding signatures, and after_autoloop hooks"

    # Functional UTF-8 BOM tolerance + bracketed path [v1.5] + Unicode path & JSON round-trip (AUD-023, AUD-029)
    $utf8WithBom = $Utf8WithBom
    $bomBracketDir = Join-Path $TempRoot 'proj[v1.5]'
    [void][System.IO.Directory]::CreateDirectory((Join-Path $bomBracketDir 'specs\001'))
    [void][System.IO.Directory]::CreateDirectory((Join-Path $bomBracketDir 'src'))
    [System.IO.File]::WriteAllText((Join-Path $bomBracketDir 'src\app.py'), "x = 1`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $bomBracketDir 'specs\001\tasks.md'), "## Phase 1: Setup`n- [ ] T001 Init`n", $utf8WithBom)
    $wsBom = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001/tasks.md' -RepoRoot $bomBracketDir
    Assert-Equal $wsBom.max_phase_num 1 "v1.5.0(BOM+Bracket): Get-AutoloopWorkspaceStatus parses Phase 1 after UTF-8 BOM"
    Assert-Equal ($wsBom.open_task_ids -join ',') 'T001' "v1.5.0(BOM+Bracket): Get-AutoloopWorkspaceStatus parses T001 in bracketed repo"

    # Upstream PR #5417 + AUD-023/AUD-029: -AsJson escapes non-ASCII as \uXXXX AND decodes back equal to original Unicode
    $viLabel = "$([char]0x0110)$([char]0x0103)ng nh$([char]0x1EAD)p"
    $nonAsciiDir = Join-Path $TempRoot ("proj_vi_" + $viLabel.Replace(' ', '_'))
    [void][System.IO.Directory]::CreateDirectory((Join-Path $nonAsciiDir 'specs\001'))
    [void][System.IO.Directory]::CreateDirectory((Join-Path $nonAsciiDir 'src'))
    [System.IO.File]::WriteAllText((Join-Path $nonAsciiDir 'src\app.py'), "x = 1`n", $Utf8NoBom)
    $viTaskRel = "specs/001/tasks_$viLabel.md"
    $viTaskPath = Join-Path $nonAsciiDir ("specs\001\tasks_$viLabel.md")
    [System.IO.File]::WriteAllText($viTaskPath, "## Phase 1: $viLabel`n- [ ] T001 $viLabel`n- [ ] No ID $viLabel`n", $Utf8NoBom)
    $wsJsonAscii = Get-AutoloopWorkspaceStatus -TasksPath $viTaskRel -RepoRoot $nonAsciiDir -AsJson
    Assert-True ($wsJsonAscii -notmatch '[^\x00-\x7F]') "v1.5.0(#5417): Get-AutoloopWorkspaceStatus -AsJson emits pure 7-bit ASCII JSON"
    $wsJsonDecoded = $wsJsonAscii | ConvertFrom-Json
    Assert-Equal $wsJsonDecoded.open_count 2 "AUD-023/029: ASCII JSON round-trips open_count=2"
    Assert-Equal $wsJsonDecoded.open_task_ids[0] 'T001' "AUD-023/029: ASCII JSON round-trips T001"
    # Verify ConvertFrom-Json round-trip on non-ASCII state JSON fields (feature_dir & tasks_file with Unicode)
    $viStatePath = Join-Path $nonAsciiDir '.specify\.autoloop-state.json'
    $viInit = Initialize-AutoloopState -StatePath $viStatePath -FeatureDir ("specs/001-$viLabel") -TasksFile $viTaskRel -MaxIterations 3 -Fast
    $viStateRoundTrip = [System.IO.File]::ReadAllText($viStatePath, $Utf8NoBom) | ConvertFrom-Json
    Assert-Equal $viStateRoundTrip.feature_dir ("specs/001-$viLabel") "AUD-023/029: Unicode feature_dir round-trips identically through JSON"
    Assert-Equal $viStateRoundTrip.tasks_file $viTaskRel "AUD-023/029: Unicode tasks_file round-trips identically through JSON"
    # Also verify non-ASCII Git repo root smoke check (AUD-029)
    Push-Location -LiteralPath $nonAsciiDir
    try {
        Invoke-GitQuiet @('init', '-b', 'main')
        Invoke-GitQuiet @('config', 'user.email', 'test@example.com')
        Invoke-GitQuiet @('config', 'user.name', 'Test')
        Invoke-GitQuiet @('add', 'src/app.py')
        Invoke-GitQuiet @('commit', '-m', 'unicode root init')
        $wsUniGit = Get-AutoloopWorkspaceStatus -TasksPath $viTaskRel -RepoRoot '.'
        Assert-Equal $wsUniGit.open_count 2 "AUD-029: Get-AutoloopWorkspaceStatus succeeds in Unicode Git repo root"
    } finally { Pop-Location }

    # Relative StatePath / RepoRoot after Push-Location inside bracketed cwd proj[v1.5]
    Push-Location -LiteralPath $bomBracketDir
    try {
        $wsRel = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001/tasks.md' -RepoRoot '.'
        Assert-Equal ($wsRel.open_task_ids -join ',') 'T001' "v1.5.0(Rel+Bracket): Get-AutoloopWorkspaceStatus handles relative RepoRoot '.' after Push-Location"

        $initRel = Initialize-AutoloopState -StatePath '.specify/.autoloop-state.json' -FeatureDir 'specs/001' -TasksFile 'specs/001/tasks.md' -MaxIterations 3 -Fast
        Assert-Equal $initRel.version '1.7.2' "v1.7.2(Rel+Bracket): Initialize-AutoloopState creates relative state inside bracketed PS cwd"
        $stBracket = Join-Path $bomBracketDir '.specify\.autoloop-state.json'
        Assert-True (Test-Path -LiteralPath $stBracket -PathType Leaf) "v1.5.0(Rel+Bracket): relative state file written to PS cwd, not .NET CurrentDirectory"

        # Re-write state with UTF-8 BOM, then run Step-AutoloopState with relative StatePath inside bracketed cwd
        $rawStBracket = [System.IO.File]::ReadAllText($stBracket, $Utf8NoBom)
        [System.IO.File]::WriteAllText($stBracket, $rawStBracket, $utf8WithBom)
        $decBom = Step-AutoloopState -StatePath '.specify/.autoloop-state.json' -ConvergeOutcome 'converged' -OpenBefore @('T001') -OpenAfterImplement @() -OpenAfterConverge @() -CodeFingerprintBefore 'fp1' -CodeFingerprintAfter 'fp2' -FindingSignatures @()
        Assert-Equal $decBom 'converged' "v1.5.1(BOM+Rel+Bracket): Step-AutoloopState reads BOM state via relative path in bracketed cwd"
        $stBomBytes = [System.IO.File]::ReadAllBytes($stBracket)
        Assert-True (-not ($stBomBytes.Length -ge 3 -and $stBomBytes[0] -eq 0xEF -and $stBomBytes[1] -eq 0xBB -and $stBomBytes[2] -eq 0xBF)) "v1.5.0(BOM): Step-AutoloopState rewrites BOM-free UTF-8"

        # Teamwork helpers (Get-WaveVerifiedTrace + Resolve-WaveVerifiedResume) with relative StatePath inside bracketed Non-Git cwd
        $trBracket = Get-WaveVerifiedTrace -TasksPath 'specs/001/tasks.md' -WaveFiles @('src/app.py')
        $teamStateBracket = Join-Path $bomBracketDir '.specify\.team-implement-state.json'
        $teamObjBracket = [ordered]@{
            version = '1.5.0'; feature_dir = 'specs/001'; tasks_file = 'specs/001/tasks.md'; isolation_mode = 'inherit'; updated_at = '2026-12-15T00:00:00Z'
            waves = @([ordered]@{
                wave_id = 'wave-1'; task_ids = @('T001'); base_sha = $null; integrated_sha = $null; status = 'verified'
                worker_branches = @(); worker_commits = @{}; integrated_workers = @()
                wave_files = @($trBracket.wave_files); verified_head_sha = $trBracket.verified_head_sha
                verified_fingerprint = $trBracket.verified_fingerprint; verified_uncommitted = $trBracket.verified_uncommitted
                fix_round = 0; updated_at = '2026-12-15T00:00:00Z'
            })
        }
        [System.IO.File]::WriteAllText($teamStateBracket, (($teamObjBracket | ConvertTo-Json -Depth 10) -replace "`r`n", "`n") + "`n", $utf8WithBom)
        $resRelBracket = Resolve-WaveVerifiedResume -StatePath '.specify/.team-implement-state.json' -WaveId 'wave-1' -TasksPath 'specs/001/tasks.md'
        Assert-True $resRelBracket.valid "v1.5.0(BOM+Rel+Bracket): Resolve-WaveVerifiedResume validates BOM state via relative path in bracketed cwd"

        # Invoke-WaveWorkerIntegration with relative StatePath inside bracketed Git repo
        git init -q
        git config user.name 'SpecKit Test'
        git config user.email 'test@example.com'
        git add src/app.py specs/001/tasks.md
        git commit -q -m 'init bracket repo'
        $brHead = (git rev-parse HEAD).Trim()
        $teamGitObj = [ordered]@{
            version = '1.5.0'; feature_dir = 'specs/001'; tasks_file = 'specs/001/tasks.md'; isolation_mode = 'branch'; updated_at = '2026-12-15T00:00:00Z'
            waves = @([ordered]@{
                wave_id = 'wave-1'; task_ids = @('T001'); base_sha = $brHead; integrated_sha = $null; status = 'dispatched'
                worker_branches = @(); worker_commits = @{}; integrated_workers = @()
                wave_files = @(); verified_head_sha = $null; verified_fingerprint = $null; verified_uncommitted = $null
                fix_round = 0; updated_at = '2026-12-15T00:00:00Z'
            })
        }
        [System.IO.File]::WriteAllText($teamStateBracket, (($teamGitObj | ConvertTo-Json -Depth 10) -replace "`r`n", "`n") + "`n", $utf8WithBom)
        $intRelBracket = Invoke-WaveWorkerIntegration -StatePath '.specify/.team-implement-state.json' -WaveId 'wave-1'
        Assert-Equal $intRelBracket.status 'integrated' "v1.5.0(BOM+Rel+Bracket): Invoke-WaveWorkerIntegration integrates via relative StatePath in bracketed Git repo"
    } finally {
        Pop-Location
    }

    # Bracketed + relative path install.ps1 tests across ALL 6 targets (antigravity, agy, codex, claude, cursor, workspace)
    $relInstBase = Join-Path $TempRoot 'rel_targets[v1.6]'
    [void][System.IO.Directory]::CreateDirectory($relInstBase)
    Push-Location -LiteralPath $relInstBase
    try {
        & (Join-Path $RepoRoot 'install.ps1') -Target antigravity -ConfigRoot '.\cfg_ag[v1.6]' | Out-Null
        Assert-Equal ((Get-ChildItem -LiteralPath (Join-Path $relInstBase 'cfg_ag[v1.6]\skills') -Directory -Filter 'speckit-*').Count) 14 "v1.7.0(Rel+Bracket): install.ps1 antigravity installs 14 skills into relative bracketed ConfigRoot"
        Assert-True (Test-Path -LiteralPath (Join-Path $relInstBase 'cfg_ag[v1.6]\plugins\speckit-bridge\plugin.json')) "v1.6.3(Rel+Bracket): install.ps1 antigravity writes bridge plugin to PS cwd"
        Assert-True (Test-Path -LiteralPath (Join-Path $relInstBase 'cfg_ag[v1.6]\plugins\speckit-bridge\assets\logo.svg') -PathType Leaf) "AUD-032: antigravity speckit-bridge bundles assets/logo.svg"
        Assert-True (([System.IO.File]::ReadAllText((Join-Path $relInstBase 'cfg_ag[v1.6]\plugins\speckit-bridge\plugin.json'), $Utf8NoBom)) -match '"logo":\s*"assets/logo\.svg"') "AUD-032: antigravity speckit-bridge plugin.json sets logo: assets/logo.svg"
        Assert-DirTextFilesUtf8NoBomLf -LiteralPath (Join-Path $relInstBase 'cfg_ag[v1.6]') -Context "AUD-001(install.ps1 antigravity)"

        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target agy -ConfigRoot '.\cfg_agy[v1.6]' | Out-Null
        Assert-True (Test-Path -LiteralPath (Join-Path $relInstBase 'cfg_agy[v1.6]\plugins\speckit-bridge\rules\AGENTS.md')) "v1.6.3(Rel+Bracket): install.ps1 agy target writes bridge rules"
        Assert-True (Test-Path -LiteralPath (Join-Path $relInstBase 'cfg_agy[v1.6]\plugins\speckit-bridge\assets\logo.svg') -PathType Leaf) "AUD-032: agy speckit-bridge bundles assets/logo.svg"
        Assert-True (([System.IO.File]::ReadAllText((Join-Path $relInstBase 'cfg_agy[v1.6]\plugins\speckit-bridge\plugin.json'), $Utf8NoBom)) -match '"logo":\s*"assets/logo\.svg"') "AUD-032: agy speckit-bridge plugin.json sets logo: assets/logo.svg"
        Assert-DirTextFilesUtf8NoBomLf -LiteralPath (Join-Path $relInstBase 'cfg_agy[v1.6]') -Context "AUD-001(install.ps1 agy)"

        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target codex -ConfigRoot '.\cfg_codex[v1.6]' | Out-Null
        Assert-True (([System.IO.File]::ReadAllText((Join-Path $relInstBase 'cfg_codex[v1.6]\AGENTS.md'), $Utf8NoBom)) -match 'v1\.7\.2') "v1.7.2(Rel+Bracket): install.ps1 codex writes v1.7.2 AGENTS.md"
        Assert-DirTextFilesUtf8NoBomLf -LiteralPath (Join-Path $relInstBase 'cfg_codex[v1.6]') -Context "AUD-001(install.ps1 codex)"

        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target claude -ConfigRoot '.\cfg_claude[v1.6]' | Out-Null
        Assert-True (([System.IO.File]::ReadAllText((Join-Path $relInstBase 'cfg_claude[v1.6]\rules\speckit-bridge.md'), $Utf8NoBom)) -match 'v1\.7\.2') "v1.7.2(Rel+Bracket): install.ps1 claude writes v1.7.2 speckit-bridge.md"
        Assert-DirTextFilesUtf8NoBomLf -LiteralPath (Join-Path $relInstBase 'cfg_claude[v1.6]') -Context "AUD-001(install.ps1 claude)"

        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target cursor -ConfigRoot '.\cfg_cursor[v1.6]' | Out-Null
        $cursorMdc = [System.IO.File]::ReadAllText((Join-Path $relInstBase 'cfg_cursor[v1.6]\rules\speckit-bridge.mdc'), $Utf8NoBom)
        Assert-True ($cursorMdc -match 'alwaysApply: true' -and $cursorMdc -match 'v1\.7\.2') "v1.7.2(Rel+Bracket): install.ps1 cursor writes v1.7.2 speckit-bridge.mdc"
        Assert-DirTextFilesUtf8NoBomLf -LiteralPath (Join-Path $relInstBase 'cfg_cursor[v1.6]') -Context "AUD-001(install.ps1 cursor)"

        $wsRelDir = Join-Path $relInstBase 'ws[v1.6]'
        [void][System.IO.Directory]::CreateDirectory($wsRelDir)
        [System.IO.File]::WriteAllText((Join-Path $wsRelDir 'AGENTS.md'), "# User Rules`n`n<!-- SPECKIT-PLUS-BRIDGE:START -->`nSTALE_DUP_1`n<!-- SPECKIT-PLUS-BRIDGE:END -->`n`n<!-- SPECKIT-PLUS-BRIDGE:START -->`nSTALE_DUP_2`n<!-- SPECKIT-PLUS-BRIDGE:END -->`n", $utf8WithBom)
        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target workspace -WorkspacePath '.\ws[v1.6]' | Out-Null
        $wsAgentsBytes = [System.IO.File]::ReadAllBytes((Join-Path $wsRelDir 'AGENTS.md'))
        Assert-True (-not ($wsAgentsBytes.Length -ge 3 -and $wsAgentsBytes[0] -eq 0xEF -and $wsAgentsBytes[1] -eq 0xBB -and $wsAgentsBytes[2] -eq 0xBF)) "v1.6.8(BOM+Rel+Bracket): install.ps1 workspace writes BOM-free AGENTS.md"
        $wsAgentsText = $Utf8NoBom.GetString($wsAgentsBytes)
        Assert-True ($wsAgentsText -match '# User Rules' -and $wsAgentsText -match 'SPECKIT-PLUS-BRIDGE:START' -and $wsAgentsText -match 'v1\.7\.2' -and $wsAgentsText -notmatch 'STALE_DUP_1' -and $wsAgentsText -notmatch 'STALE_DUP_2' -and ([regex]::Matches($wsAgentsText, '<!-- SPECKIT-PLUS-BRIDGE:START -->').Count -eq 1)) "v1.7.2+AUD-025: install.ps1 workspace preserves user content, collapses duplicate blocks to 1, and injects v1.7.2 bridge"
        Assert-DirTextFilesUtf8NoBomLf -LiteralPath $wsRelDir -Context "AUD-001(install.ps1 workspace)"

        # AUD-014: Reject empty/whitespace -WorkspacePath and warn when -ConfigRoot is passed with -Target workspace
        foreach ($badWs in @('', '   ')) {
            $threwBadWs = $false
            try {
                & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target workspace -WorkspacePath $badWs | Out-Null
            } catch { $threwBadWs = $true }
            Assert-True $threwBadWs "AUD-014: install.ps1 rejects empty/whitespace -WorkspacePath ('$badWs')"
        }
        Assert-Equal (@(Get-ChildItem -LiteralPath $relInstBase -Force | Where-Object { $_.Name -match '^\s+$' }).Count) 0 "AUD-014: whitespace -WorkspacePath did NOT create whitespace directory"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $relInstBase '.agents')) -and -not (Test-Path -LiteralPath (Join-Path $relInstBase 'AGENTS.md'))) "AUD-014: empty/whitespace -WorkspacePath did NOT write into cwd"
        $wsWarnDir = Join-Path $relInstBase 'ws_warn'
        $ignoredCfgDir = Join-Path $relInstBase 'ignored_cfg'
        [void][System.IO.Directory]::CreateDirectory($wsWarnDir)
        $warnOut = (& (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target workspace -WorkspacePath $wsWarnDir -ConfigRoot $ignoredCfgDir *>&1 | ForEach-Object { $_.ToString() }) -join "`n"
        Assert-True ($warnOut -match '\[WARN\].*-ConfigRoot') "AUD-014: install.ps1 emits [WARN] when -ConfigRoot is passed with -Target workspace"
        Assert-True (Test-Path -LiteralPath (Join-Path $wsWarnDir 'AGENTS.md') -PathType Leaf) "AUD-014: install.ps1 workspace target still writes to -WorkspacePath"
        Assert-True (-not (Test-Path -LiteralPath $ignoredCfgDir)) "AUD-014: ignored -ConfigRoot directory was not created"

        # NEW-005: Reject empty/whitespace -ConfigRoot on non-workspace targets without creating whitespace directories
        foreach ($badCfg in @('', '   ')) {
            $threwBadCfg = $false
            try {
                & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target antigravity -ConfigRoot $badCfg | Out-Null
            } catch { $threwBadCfg = $true }
            Assert-True $threwBadCfg "NEW-005: install.ps1 rejects empty/whitespace -ConfigRoot ('$badCfg') on antigravity"
        }
        Assert-Equal (@(Get-ChildItem -LiteralPath $relInstBase -Force | Where-Object { $_.Name -match '^\s+$' }).Count) 0 "NEW-005: whitespace -ConfigRoot did NOT create whitespace directory"

        # AUD-013: Re-running install.ps1 WITHOUT -WithGraphify auto-upgrades pre-existing speckit-graph while fresh install leaves it absent
        $upgAgDir = Join-Path $relInstBase 'upg_ag'
        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target antigravity -ConfigRoot $upgAgDir -WithGraphify | Out-Null
        $upgAgSkill = Join-Path $upgAgDir 'plugins\speckit-graph\skills\speckit-graph\SKILL.md'
        [System.IO.File]::WriteAllText($upgAgSkill, "STALE_GRAPH_SENTINEL`n", $Utf8NoBom)
        $upgAgOut = (& (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target antigravity -ConfigRoot $upgAgDir *>&1 | ForEach-Object { $_.ToString() }) -join "`n"
        Assert-True ($upgAgOut -match '\[OK\] Upgraded existing') "AUD-013: antigravity reinstall without -WithGraphify logs [OK] Upgraded existing"
        Assert-True (([System.IO.File]::ReadAllText($upgAgSkill, $Utf8NoBom)) -notmatch 'STALE_GRAPH_SENTINEL') "AUD-013: antigravity pre-existing speckit-graph upgraded in place"

        $upgCodexDir = Join-Path $relInstBase 'upg_codex'
        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target codex -ConfigRoot $upgCodexDir -WithGraphify | Out-Null
        $upgCodexSkill = Join-Path $upgCodexDir 'skills\speckit-graph\SKILL.md'
        [System.IO.File]::WriteAllText($upgCodexSkill, "STALE_CODEX_GRAPH`n", $Utf8NoBom)
        $upgCodexOut = (& (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target codex -ConfigRoot $upgCodexDir *>&1 | ForEach-Object { $_.ToString() }) -join "`n"
        Assert-True ($upgCodexOut -match '\[OK\] Upgraded existing') "AUD-013: codex reinstall without -WithGraphify logs [OK] Upgraded existing"
        Assert-True (([System.IO.File]::ReadAllText($upgCodexSkill, $Utf8NoBom)) -notmatch 'STALE_CODEX_GRAPH') "AUD-013: codex pre-existing speckit-graph upgraded in place"
    } finally {
        Pop-Location
    }

    # AUD-001: Install from a temp copy whose rules/AGENTS.md, assets/logo.svg, a skill, and speckit-graph are CRLF -> all 6 targets MUST emit strict LF & 0 BOM
    Write-Host "=== [PS1] AUD-001: CRLF-source install.ps1 strict LF normalization across all 6 targets ==="
    $crlfSrcRepo = Join-Path $TempRoot 'crlf_src_repo'
    foreach ($d in @('rules', 'assets', 'skills', 'addons')) {
        [void][System.IO.Directory]::CreateDirectory((Join-Path $crlfSrcRepo $d))
    }
    Copy-Item -LiteralPath (Join-Path $RepoRoot 'install.ps1') -Destination (Join-Path $crlfSrcRepo 'install.ps1') -Force
    foreach ($plusSk in @('speckit-discuss', 'speckit-council', 'speckit-team-implement', 'speckit-autoloop', 'speckit-qa')) {
        Copy-Item -LiteralPath (Join-Path $RepoRoot "skills\$plusSk") -Destination (Join-Path $crlfSrcRepo "skills\$plusSk") -Recurse -Force
    }
    Copy-Item -LiteralPath (Join-Path $RepoRoot 'addons\speckit-graph') -Destination (Join-Path $crlfSrcRepo 'addons\speckit-graph') -Recurse -Force
    # Write CRLF versions of rules/AGENTS.md, assets/logo.svg, speckit-discuss/SKILL.md, speckit-qa/SKILL.md, and addons/speckit-graph/plugin.json
    $agentsCrlf = ([System.IO.File]::ReadAllText((Join-Path $RepoRoot 'rules\AGENTS.md'), $Utf8NoBom) -replace "`r?`n", "`r`n")
    [System.IO.File]::WriteAllText((Join-Path $crlfSrcRepo 'rules\AGENTS.md'), $agentsCrlf, $Utf8WithBom)
    $logoCrlf = ([System.IO.File]::ReadAllText((Join-Path $RepoRoot 'assets\logo.svg'), $Utf8NoBom) -replace "`r?`n", "`r`n")
    [System.IO.File]::WriteAllText((Join-Path $crlfSrcRepo 'assets\logo.svg'), $logoCrlf, $Utf8NoBom)
    $discCrlf = ([System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-discuss\SKILL.md'), $Utf8NoBom) -replace "`r?`n", "`r`n")
    [System.IO.File]::WriteAllText((Join-Path $crlfSrcRepo 'skills\speckit-discuss\SKILL.md'), $discCrlf, $Utf8WithBom)
    $qaCrlf = ([System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-qa\SKILL.md'), $Utf8NoBom) -replace "`r?`n", "`r`n")
    [System.IO.File]::WriteAllText((Join-Path $crlfSrcRepo 'skills\speckit-qa\SKILL.md'), $qaCrlf, $Utf8WithBom)
    $gpJsonCrlf = ([System.IO.File]::ReadAllText((Join-Path $RepoRoot 'addons\speckit-graph\plugin.json'), $Utf8NoBom) -replace "`r?`n", "`r`n")
    [System.IO.File]::WriteAllText((Join-Path $crlfSrcRepo 'addons\speckit-graph\plugin.json'), $gpJsonCrlf, $Utf8NoBom)

    $crlfOutBase = Join-Path $TempRoot 'crlf_out_targets'
    [void][System.IO.Directory]::CreateDirectory($crlfOutBase)
    foreach ($tgt in @('antigravity', 'agy', 'codex', 'claude', 'cursor')) {
        $tOut = Join-Path $crlfOutBase $tgt
        & (Join-Path $crlfSrcRepo 'install.ps1') -AddonOnly -WithGraphify -Target $tgt -ConfigRoot $tOut | Out-Null
        Assert-DirTextFilesUtf8NoBomLf -LiteralPath $tOut -Context "AUD-001(CRLF-src $tgt)"
    }
    # NEW-004: Cursor speckit-bridge.mdc must have ZERO BOM sequences anywhere (byte 0 OR mid-file) and ZERO CR bytes
    $psCursorMdcBytes = [System.IO.File]::ReadAllBytes((Join-Path $crlfOutBase 'cursor\rules\speckit-bridge.mdc'))
    $psCursorMdcHasAnyBom = $false
    for ($bi = 0; $bi -le ($psCursorMdcBytes.Length - 3); $bi++) {
        if ($psCursorMdcBytes[$bi] -eq 0xEF -and $psCursorMdcBytes[$bi + 1] -eq 0xBB -and $psCursorMdcBytes[$bi + 2] -eq 0xBF) {
            $psCursorMdcHasAnyBom = $true; break
        }
    }
    Assert-True (-not $psCursorMdcHasAnyBom) "NEW-004: install.ps1 cursor speckit-bridge.mdc contains 0 BOM sequences (including mid-file)"
    Assert-True ([Array]::IndexOf($psCursorMdcBytes, [byte]13) -lt 0) "NEW-004: install.ps1 cursor speckit-bridge.mdc contains 0 CR bytes"

    # NEW-007: Test Convert-DirectoryTextFilesToUtf8Lf across all new extensions, mixed-case, dotfiles, trailing-nl, BOM-only, empty & \r\r\n
    $instAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $RepoRoot 'install.ps1'), [ref]$null, [ref]$null)
    $normFnDefs = $instAst.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and ($node.Name -in @('Clear-FileReadOnly', 'ConvertTo-Utf8LfString', 'Write-Utf8NoBomFile', 'Convert-DirectoryTextFilesToUtf8Lf'))
    }, $true)
    Assert-Equal $normFnDefs.Count 4 "NEW-007: extracted Clear-FileReadOnly, ConvertTo-Utf8LfString, Write-Utf8NoBomFile, and Convert-DirectoryTextFilesToUtf8Lf from install.ps1"
    foreach ($fnDef in $normFnDefs) { Invoke-Expression $fnDef.Extent.Text }
    $normTestDir = Join-Path $TempRoot 'norm_edge_ps'
    [void][System.IO.Directory]::CreateDirectory($normTestDir)
    $bomHdr = [byte[]]@(0xEF, 0xBB, 0xBF)
    $normFixtures = [ordered]@{
        'a.js'       = @{ in = ($bomHdr + $Utf8NoBom.GetBytes("const x = 1;`r`nconst y = 2;`r`n")); exp = $Utf8NoBom.GetBytes("const x = 1;`nconst y = 2;`n") }
        'b.txt'      = @{ in = ($bomHdr + $Utf8NoBom.GetBytes("no trailing nl`r`nline2"));        exp = $Utf8NoBom.GetBytes("no trailing nl`nline2") }
        'c.psm1'     = @{ in = ($bomHdr + $Utf8NoBom.GetBytes("a`r`r`nb`rc"));                    exp = $Utf8NoBom.GetBytes("a`n`nb`nc") }
        'd.bash'     = @{ in = $Utf8NoBom.GetBytes("echo hi`r");                                   exp = $Utf8NoBom.GetBytes("echo hi`n") }
        'e.Md'       = @{ in = ($bomHdr + $Utf8NoBom.GetBytes("# Title`r`n"));                     exp = $Utf8NoBom.GetBytes("# Title`n") }
        'f.Json'     = @{ in = ($bomHdr + $Utf8NoBom.GetBytes("{`"k`":1}`r`n"));                   exp = $Utf8NoBom.GetBytes("{`"k`":1}`n") }
        'g.mjs'      = @{ in = $Utf8NoBom.GetBytes("export default 1;`r`n");                       exp = $Utf8NoBom.GetBytes("export default 1;`n") }
        'h.cjs'      = @{ in = $Utf8NoBom.GetBytes("module.exports = 1;`r`n");                     exp = $Utf8NoBom.GetBytes("module.exports = 1;`n") }
        'bomonly.md' = @{ in = $bomHdr;                                                             exp = [byte[]]@() }
        'empty.txt'  = @{ in = [byte[]]@();                                                         exp = [byte[]]@() }
        '.md'        = @{ in = ($bomHdr + $Utf8NoBom.GetBytes("dotfile`r`n"));                     exp = ($bomHdr + $Utf8NoBom.GetBytes("dotfile`r`n")) }
    }
    foreach ($fn in $normFixtures.Keys) {
        [System.IO.File]::WriteAllBytes((Join-Path $normTestDir $fn), $normFixtures[$fn].in)
    }
    Convert-DirectoryTextFilesToUtf8Lf -DirPath $normTestDir
    foreach ($fn in $normFixtures.Keys) {
        $actB = [System.IO.File]::ReadAllBytes((Join-Path $normTestDir $fn))
        $expB = [byte[]]$normFixtures[$fn].exp
        Assert-Equal (([System.BitConverter]::ToString($actB)).Replace('-', '')) (([System.BitConverter]::ToString($expB)).Replace('-', '')) "NEW-007(PS1): Convert-DirectoryTextFilesToUtf8Lf byte parity for '$fn'"
    }
    $tWsOut = Join-Path $crlfOutBase 'workspace'
    [void][System.IO.Directory]::CreateDirectory($tWsOut)
    [System.IO.File]::WriteAllText((Join-Path $tWsOut 'AGENTS.md'), "# Existing CRLF`r`n", $Utf8WithBom)
    & (Join-Path $crlfSrcRepo 'install.ps1') -AddonOnly -WithGraphify -Target workspace -WorkspacePath $tWsOut | Out-Null
    Assert-DirTextFilesUtf8NoBomLf -LiteralPath $tWsOut -Context "AUD-001(CRLF-src workspace)"

    # AUD-031: Default codex layout without -ConfigRoot + $env:USERPROFILE fallback on Windows
    if ($IsWinHost) {
        $upHome = Join-Path $TempRoot 'userprofile_codex_fallback'
        [void][System.IO.Directory]::CreateDirectory($upHome)
        $savedHomeUp = $env:HOME
        $savedUserProfile = $env:USERPROFILE
        try {
            Remove-Item Env:HOME -ErrorAction SilentlyContinue
            $env:USERPROFILE = $upHome
            & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target codex | Out-Null
        } finally {
            if ($null -eq $savedHomeUp) { Remove-Item Env:HOME -ErrorAction SilentlyContinue } else { $env:HOME = $savedHomeUp }
            if ($null -eq $savedUserProfile) { Remove-Item Env:USERPROFILE -ErrorAction SilentlyContinue } else { $env:USERPROFILE = $savedUserProfile }
        }
        Assert-True (Test-Path -LiteralPath (Join-Path $upHome '.codex\AGENTS.md') -PathType Leaf) "AUD-031(USERPROFILE): codex writes .codex\AGENTS.md without -ConfigRoot"
        Assert-True (Test-Path -LiteralPath (Join-Path $upHome '.agents\skills\speckit-discuss\SKILL.md') -PathType Leaf) "AUD-031(USERPROFILE): codex writes .agents\skills\speckit-discuss without -ConfigRoot"
        Assert-DirTextFilesUtf8NoBomLf -LiteralPath $upHome -Context "AUD-031(USERPROFILE codex)"
    }

    # Live specify-cli v1.5.1 --script py smoke test (when specify is installed locally)
    $specifyCmd = Get-Command specify -ErrorAction SilentlyContinue
    if ($null -ne $specifyCmd) {
        $pyProj = Join-Path $TempRoot 'py_e2e_v151'
        [void][System.IO.Directory]::CreateDirectory($pyProj)
        Push-Location -LiteralPath $pyProj
        try {
            & $specifyCmd.Source init --here --force --non-interactive --ignore-agent-tools --integration agy --script py | Out-Null
            Assert-True ($LASTEXITCODE -eq 0) "v1.5.1(--script py): specify init --script py succeeds"
            $pyFeat = Join-Path $pyProj 'specs\001-demo'
            [void][System.IO.Directory]::CreateDirectory($pyFeat)
            [System.IO.File]::WriteAllText((Join-Path $pyProj '.specify\feature.json'), '{"feature_directory":"specs/001-demo"}', $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $pyFeat 'plan.md'), "# Plan`n", $Utf8NoBom)
            # Without spec.md, checklist prerequisite check MUST fail (#5785)
            $prevPyEap = $ErrorActionPreference
            $ErrorActionPreference = 'Continue'
            try {
                & python .specify/scripts/python/check_prerequisites.py --json --require-spec --template checklist-template *> $null
                $noSpecExit = $LASTEXITCODE
            } finally { $ErrorActionPreference = $prevPyEap }
            Assert-True ($noSpecExit -ne 0) "v1.5.1(#5785): check_prerequisites.py --require-spec fails when spec.md is missing"
            # With spec.md + data-model.md + tasks.md, all Python setup scripts succeed
            [System.IO.File]::WriteAllText((Join-Path $pyFeat 'spec.md'), "# Spec`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $pyFeat 'data-model.md'), "# Data Model`n## User`n- email: string max 254`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $pyFeat 'tasks.md'), "# Tasks`n- [ ] T001 Implement User.email per data-model.md`n", $Utf8NoBom)
            $chkPy = (& python .specify/scripts/python/check_prerequisites.py --json --require-spec --template checklist-template) | ConvertFrom-Json
            Assert-True ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($chkPy.TEMPLATE_CONTENT)) "v1.5.1(--script py): check_prerequisites.py --require-spec --template returns TEMPLATE_CONTENT"
            $tasksPy = (& python .specify/scripts/python/setup_tasks.py --json) | ConvertFrom-Json
            Assert-True ($LASTEXITCODE -eq 0 -and ($tasksPy.AVAILABLE_DOCS -contains 'data-model.md')) "v1.5.1(--script py): setup_tasks.py detects data-model.md"
            $planPy = (& python .specify/scripts/python/setup_plan.py --json) | ConvertFrom-Json
            Assert-True ($LASTEXITCODE -eq 0 -and $planPy.BRANCH -eq '001-demo') "v1.5.1(--script py): setup_plan.py returns valid JSON"
            $tplPy = (& python .specify/scripts/python/resolve_template.py spec-template --json) | ConvertFrom-Json
            Assert-True ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($tplPy.TEMPLATE_CONTENT)) "v1.5.1(--script py): resolve_template.py returns spec-template content"
        } finally {
            Pop-Location
        }
    }

    # ------------------------------------------------------------------
    # ------------------------------------------------------------------
    # R6: Version 1.7.2, .gitattributes, UTF-8 no-BOM LF encoding, zero static secrets, installers, agy strict
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] R6: Version 1.7.2, .gitattributes, UTF-8 no-BOM LF, zero static secrets, installers ==="
    $gitAttrsPath = Join-Path $RepoRoot '.gitattributes'
    Assert-True (Test-Path -LiteralPath $gitAttrsPath -PathType Leaf) "AUD-001: root .gitattributes must exist"
    $gitAttrsTxt = [System.IO.File]::ReadAllText($gitAttrsPath, $Utf8NoBom)
    Assert-True ($gitAttrsTxt -match '(?m)^\*\s+text=auto\s+eol=lf\r?$') "AUD-001: .gitattributes must enforce '* text=auto eol=lf'"

    $staleVersionPattern = '(?<!\d)(?:1\.3\.[012]|1\.4\.0|1\.5\.0|1\.6\.(?:10|[0-9])|1\.7\.[01])(?!\d)'
    # FR-008: Token-bounded SemVer unit assertions (v1.7.2 valid, v1.5.1 upstream, v1.7.1..1.3.0 stale)
    foreach ($validSample in @('"version": "1.7.2"', 'SpecKit Plus v1.7.2', '(v1.7.2)', 'metadata.version: "1.5.1"')) {
        Assert-True ($validSample -notmatch $staleVersionPattern) "FR-008(VER-VALID): token-bounded stale pattern must accept '$validSample'"
    }
    foreach ($staleSample in @('"version": "1.7.1"', 'SpecKit Plus v1.7.1', '(v1.7.1)', '"version": "1.7.0"', 'SpecKit Plus v1.7.0', '(v1.7.0)', '"version": "1.6.10"', 'SpecKit Plus v1.6.10', '"version": "1.6.9"', 'SpecKit Plus v1.6.9', '"version": "1.6.1"', 'SpecKit Plus v1.6.1', 'v1.5.0', '1.4.0', '1.3.2')) {
        Assert-True ($staleSample -match $staleVersionPattern) "FR-008(VER-STALE): token-bounded stale pattern must reject '$staleSample'"
    }

    # FR-009 (Contract § 5.4): Zero contiguous static live-key secret-scanner literals across all 38 tracked files
    $secretScannerPattern = '(?:' + ('sk' + '_live_') + '[A-Za-z0-9_]{6,}|' + ('sk' + '_test_') + '[A-Za-z0-9_]{6,}|' + ('rk' + '_live_') + '[A-Za-z0-9_]{6,}|gh[pousr]_[A-Za-z0-9_]{8,}|' + ('github' + '_pat_') + '[A-Za-z0-9_]{8,}|' + ('AK' + 'IA') + '[0-9A-Z]{8,}|' + ('AS' + 'IA') + '[0-9A-Z]{8,}|xox[baprs]-[0-9A-Za-z-]{8,}|' + ('eyJhb' + 'Gci') + '[A-Za-z0-9_.-]{10,}|' + ('BEG' + 'IN ') + '[A-Z ]*PRIVATE KEY)'

    $allRepoFiles = Get-TrackedRepoFiles -RootDir $RepoRoot
    Assert-True ($allRepoFiles.Count -ge 38) "AUD-001/009: expected >= 38 tracked repo files (found $($allRepoFiles.Count))"
    foreach ($rfPath in $allRepoFiles) {
        Assert-FileUtf8NoBomLf -LiteralPath $rfPath -Context "R6"
        $text = [System.IO.File]::ReadAllText($rfPath, $Utf8NoBom)
        Assert-True ($text -notmatch $secretScannerPattern) "v1.7.2(FR-009): Static live-key secret-scanner literal found in $rfPath"
        $rfName = [System.IO.Path]::GetFileName($rfPath)
        if ($rfName -ne 'Verify-SpecKitPlus.ps1' -and $rfName -ne 'verify_bash.sh') {
            Assert-True ($text -notmatch $staleVersionPattern) "R6: Stale 1.3.x/1.4.0/1.5.0/1.6.0-1.6.10/1.7.0-1.7.1 reference found in $rfPath"
        }
    }

    $pluginJson = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'plugin.json'), $Utf8NoBom)
    Assert-True ($pluginJson -match '"version":\s*"1\.7\.2"' -and $pluginJson -match '/speckit-qa') "R6: plugin.json version is 1.7.2 and includes /speckit-qa"
    Assert-True ($agentsMd -match 'v1\.7\.2' -and $agentsMd -match '/speckit-autoloop' -and $agentsMd -match '/speckit-qa') "R6: rules/AGENTS.md version is v1.7.2 and bridges /speckit-autoloop + /speckit-qa"
    Assert-True ($discussMd -match 'version:\s*"1\.7\.2"') "R6: speckit-discuss version is 1.7.2"
    Assert-True ($councilMd -match 'version:\s*"1\.7\.2"') "R6: speckit-council version is 1.7.2"
    Assert-True ($teamSkillMd -match 'version:\s*"1\.7\.2"') "R6: speckit-team-implement version is 1.7.2"
    Assert-True ($orchText -match 'v1\.7\.2' -and $orchText -match '"version":\s*"1\.7\.2"') "R6: teamwork-orchestration.md version is 1.7.2"
    Assert-True ($autoloopSkillMd -match 'name:\s*"speckit-autoloop"' -and $autoloopSkillMd -match 'version:\s*"1\.7\.2"' -and $autoloopSkillMd -match '--team' -and $autoloopSkillMd -match 'stalled_no_progress' -and $autoloopSkillMd -match 'human_decision_required') "R6: speckit-autoloop SKILL.md metadata and circuit breakers verified"
    Assert-True ($autoProtoText -match 'v1\.7\.2' -and $autoProtoText -match '"version":\s*"1\.7\.2"') "R6: autoloop-protocol.md version is 1.7.2"

    $readmeEn = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'README.md'), $Utf8NoBom)
    $readmeVi = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'README.vi.md'), $Utf8NoBom)
    Assert-True ($readmeEn -match 'v1\.7\.2' -and $readmeEn -match 'v1\.5\.1' -and $readmeEn -match '/speckit-autoloop' -and $readmeEn -match '/speckit-qa' -and $readmeEn -match '--fast' -and $readmeEn -match 'speckit-converge-auditor' -and $readmeEn -match '--script py' -and $readmeEn -match 'PowerShell 5\.1' -and $readmeEn -match 'Constrained-Field' -and $readmeEn -match '--require-spec' -and $readmeEn -match '/speckit-graph' -and $readmeEn -match '-WithGraphify' -and $readmeEn -match '--with-graphify' -and $readmeEn -match 'hooks' -and $readmeEn -match '--graph' -and $readmeEn -match 'before_plan' -and $readmeEn -match 'after_tasks' -and $readmeEn -match 'GitHub Copilot') "R6: README.md updates to v1.7.2 and documents /speckit-qa + Spec Kit v1.5.1 + backbone hooks + GitHub Copilot"
    Assert-True ($readmeVi -match 'v1\.7\.2' -and $readmeVi -match 'v1\.5\.1' -and $readmeVi -match '/speckit-autoloop' -and $readmeVi -match '/speckit-qa' -and $readmeVi -match '--fast' -and $readmeVi -match 'speckit-converge-auditor' -and $readmeVi -match '--script py' -and $readmeVi -match 'PowerShell 5\.1' -and $readmeVi -match 'Constrained-Field' -and $readmeVi -match '--require-spec' -and $readmeVi -match '/speckit-graph' -and $readmeVi -match '-WithGraphify' -and $readmeVi -match '--with-graphify' -and $readmeVi -match 'hooks' -and $readmeVi -match '--graph' -and $readmeVi -match 'before_plan' -and $readmeVi -match 'after_tasks' -and $readmeVi -match 'GitHub Copilot') "R6: README.vi.md updates to v1.7.2 and documents /speckit-qa + Spec Kit v1.5.1 + backbone hooks + GitHub Copilot"

    # Test install.ps1 against isolated temp -ConfigRoot (default 14 skills & -AddonOnly)
    $psInstFull = Join-Path $TempRoot 'ps_inst_full'
    & (Join-Path $RepoRoot 'install.ps1') -Target antigravity -ConfigRoot $psInstFull | Out-Null
    $fullSkillCount = (Get-ChildItem -LiteralPath (Join-Path $psInstFull 'skills') -Directory -Filter 'speckit-*').Count
    Assert-Equal $fullSkillCount 14 "R6: install.ps1 default installs 14 skills"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $psInstFull 'plugins\speckit-graph'))) "R6: install.ps1 without -WithGraphify does NOT create plugins\speckit-graph"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $psInstFull 'skills\speckit-graph'))) "R6: install.ps1 without -WithGraphify does NOT create skills\speckit-graph"
    $bridgeJson = [System.IO.File]::ReadAllText((Join-Path $psInstFull 'plugins\speckit-bridge\plugin.json'), $Utf8NoBom)
    Assert-True ($bridgeJson -match '"version":\s*"1\.7\.2"' -and $bridgeJson -match '"logo":\s*"assets/logo\.svg"') "R6+AUD-032: install.ps1 writes speckit-bridge version 1.7.2 with logo: assets/logo.svg"
    Assert-True (Test-Path -LiteralPath (Join-Path $psInstFull 'plugins\speckit-bridge\assets\logo.svg') -PathType Leaf) "AUD-032: install.ps1 copies assets/logo.svg into speckit-bridge"

    $psInstAddon = Join-Path $TempRoot 'ps_inst_addon'
    New-Item -ItemType Directory -Force -Path (Join-Path $psInstAddon 'skills\speckit-specify') | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $psInstAddon 'skills\speckit-specify\SKILL.md'), "CORE_KEEP`n", $Utf8NoBom)
    & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target antigravity -ConfigRoot $psInstAddon | Out-Null
    Assert-Equal ([System.IO.File]::ReadAllText((Join-Path $psInstAddon 'skills\speckit-specify\SKILL.md'), $Utf8NoBom)) "CORE_KEEP`n" "R6: install.ps1 -AddonOnly preserves existing core skill"
    Assert-True (Test-Path -LiteralPath (Join-Path $psInstAddon 'skills\speckit-discuss\SKILL.md')) "R6: install.ps1 -AddonOnly installs speckit-discuss"
    Assert-True (Test-Path -LiteralPath (Join-Path $psInstAddon 'skills\speckit-council\SKILL.md')) "R6: install.ps1 -AddonOnly installs speckit-council"
    Assert-True (Test-Path -LiteralPath (Join-Path $psInstAddon 'skills\speckit-team-implement\SKILL.md')) "R6: install.ps1 -AddonOnly installs speckit-team-implement"
    Assert-True (Test-Path -LiteralPath (Join-Path $psInstAddon 'skills\speckit-autoloop\SKILL.md')) "R6: install.ps1 -AddonOnly installs speckit-autoloop"
    Assert-True (Test-Path -LiteralPath (Join-Path $psInstAddon 'skills\speckit-autoloop\references\autoloop-protocol.md')) "R6: install.ps1 -AddonOnly installs autoloop-protocol.md"
    Assert-True (Test-Path -LiteralPath (Join-Path $psInstAddon 'skills\speckit-qa\SKILL.md')) "R6: install.ps1 -AddonOnly installs speckit-qa"
    Assert-True (Test-Path -LiteralPath (Join-Path $psInstAddon 'skills\speckit-qa\references\qa-protocol.md')) "R6: install.ps1 -AddonOnly installs qa-protocol.md"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $psInstAddon 'plugins\speckit-graph'))) "R6: install.ps1 -AddonOnly without -WithGraphify does NOT create plugins\speckit-graph"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $psInstAddon 'skills\speckit-graph'))) "R6: install.ps1 -AddonOnly without -WithGraphify does NOT create skills\speckit-graph"
    Assert-True (Test-Path -LiteralPath (Join-Path $psInstAddon 'plugins\speckit-bridge\assets\logo.svg') -PathType Leaf) "AUD-032: install.ps1 -AddonOnly copies assets/logo.svg into speckit-bridge"

    # NEW-165-005: install.ps1 with ReadOnly source copy & reinstalling over ReadOnly destinations across all 5 targets
    Write-Host "=== [PS1] NEW-165-005: install.ps1 ReadOnly source & ReadOnly destination reinstall across 5 targets ==="
    $ro165Src = Join-Path $TempRoot 'ro_src_new165_005'
    $ro165Out = Join-Path $TempRoot 'ro_out_new165_005'
    try {
        foreach ($roSub in @('assets', 'rules', 'skills', 'addons')) {
            [void][System.IO.Directory]::CreateDirectory((Join-Path $ro165Src $roSub))
        }
        [void][System.IO.Directory]::CreateDirectory($ro165Out)
        Copy-Item -LiteralPath (Join-Path $RepoRoot 'install.ps1') -Destination (Join-Path $ro165Src 'install.ps1') -Force
        Copy-Item -LiteralPath (Join-Path $RepoRoot 'assets\logo.svg') -Destination (Join-Path $ro165Src 'assets\logo.svg') -Force
        Copy-Item -LiteralPath (Join-Path $RepoRoot 'rules\AGENTS.md') -Destination (Join-Path $ro165Src 'rules\AGENTS.md') -Force
        foreach ($skDir in @(Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'skills') -Directory -Filter 'speckit-*')) {
            Copy-Item -LiteralPath $skDir.FullName -Destination (Join-Path $ro165Src ('skills\' + $skDir.Name)) -Recurse -Force
        }
        Copy-Item -LiteralPath (Join-Path $RepoRoot 'addons\speckit-graph') -Destination (Join-Path $ro165Src 'addons\speckit-graph') -Recurse -Force

        # Inject CRLF + BOM on sample text files in temp source copy before marking ReadOnly
        foreach ($bomRel in @('rules\AGENTS.md', 'skills\speckit-discuss\SKILL.md', 'addons\speckit-graph\plugin.json')) {
            $bp = Join-Path $ro165Src $bomRel
            $bTxt = ([System.IO.File]::ReadAllText($bp, $Utf8NoBom) -replace "`r`n", "`n") -replace "`n", "`r`n"
            $bEnc = if ($bomRel.EndsWith('.md')) { $Utf8WithBom } else { $Utf8NoBom }
            [System.IO.File]::WriteAllText($bp, $bTxt, $bEnc)
        }
        foreach ($roF in @(Get-ChildItem -LiteralPath $ro165Src -Recurse -File -Force)) {
            $roF.Attributes = $roF.Attributes -bor [System.IO.FileAttributes]::ReadOnly
        }

        $roTargets = @('antigravity', 'claude', 'cursor', 'codex', 'workspace')
        foreach ($roPass in @('first_install', 'reinstall_over_readonly')) {
            if ($roPass -eq 'reinstall_over_readonly') {
                foreach ($destF in @(Get-ChildItem -LiteralPath $ro165Out -Recurse -File -Force)) {
                    $destF.Attributes = $destF.Attributes -bor [System.IO.FileAttributes]::ReadOnly
                }
            }
            foreach ($roTgt in $roTargets) {
                $roTgtOut = Join-Path $ro165Out $roTgt
                if ($roTgt -eq 'workspace') {
                    [void][System.IO.Directory]::CreateDirectory($roTgtOut)
                    & (Join-Path $ro165Src 'install.ps1') -WithGraphify -Target workspace -WorkspacePath $roTgtOut | Out-Null
                } else {
                    & (Join-Path $ro165Src 'install.ps1') -WithGraphify -Target $roTgt -ConfigRoot $roTgtOut | Out-Null
                }
                Assert-DirTextFilesUtf8NoBomLf -LiteralPath $roTgtOut -Context "NEW-165-005($roPass $roTgt)"
                foreach ($chkF in @(Get-ChildItem -LiteralPath $roTgtOut -Recurse -File -Force)) {
                    Assert-True (($chkF.Attributes -band [System.IO.FileAttributes]::ReadOnly) -eq 0) "NEW-165-005($roPass $roTgt): installed file must be writable: $($chkF.FullName)"
                }
            }
            Assert-True (([System.IO.File]::ReadAllText((Join-Path $ro165Out 'antigravity\plugins\speckit-bridge\plugin.json'), $Utf8NoBom)) -match '"version":\s*"1\.7\.2"') "NEW-165-005($roPass antigravity): bridge plugin version is 1.7.2"
            Assert-True (([System.IO.File]::ReadAllText((Join-Path $ro165Out 'antigravity\plugins\speckit-bridge\rules\AGENTS.md'), $Utf8NoBom)) -match 'v1\.7\.2') "NEW-165-005($roPass antigravity): bridge AGENTS.md has v1.7.2"
            Assert-True (([System.IO.File]::ReadAllText((Join-Path $ro165Out 'antigravity\plugins\speckit-graph\plugin.json'), $Utf8NoBom)) -match '"version":\s*"1\.7\.2"') "NEW-165-005($roPass antigravity): speckit-graph plugin version is 1.7.2"
            Assert-Equal (@(Get-ChildItem -LiteralPath (Join-Path $ro165Out 'antigravity') -Recurse -File -Force).Count) 28 "v1.7.0(NEW-165-005 $roPass antigravity): full +WithGraphify installs exact 28 files"
            Assert-True (Test-Path -LiteralPath (Join-Path $ro165Out 'antigravity\skills\speckit-qa\SKILL.md') -PathType Leaf) "v1.7.0(NEW-165-005 $roPass antigravity): speckit-qa SKILL.md present"
            Assert-True (([System.IO.File]::ReadAllText((Join-Path $ro165Out 'claude\rules\speckit-bridge.md'), $Utf8NoBom)) -match 'v1\.7\.2') "NEW-165-005($roPass claude): speckit-bridge.md has v1.7.2"
            Assert-True (Test-Path -LiteralPath (Join-Path $ro165Out 'claude\skills\speckit-graph\SKILL.md') -PathType Leaf) "NEW-165-005($roPass claude): speckit-graph SKILL.md present"
            Assert-True (Test-Path -LiteralPath (Join-Path $ro165Out 'claude\skills\speckit-qa\SKILL.md') -PathType Leaf) "v1.7.0(NEW-165-005 $roPass claude): speckit-qa SKILL.md present"
            Assert-Equal (@(Get-ChildItem -LiteralPath (Join-Path $ro165Out 'claude') -Recurse -File -Force).Count) 23 "v1.7.0(NEW-165-005 $roPass claude): full +WithGraphify installs exact 23 files"
            Assert-True (([System.IO.File]::ReadAllText((Join-Path $ro165Out 'cursor\rules\speckit-bridge.mdc'), $Utf8NoBom)) -match 'v1\.7\.2') "NEW-165-005($roPass cursor): speckit-bridge.mdc has v1.7.2"
            Assert-True (Test-Path -LiteralPath (Join-Path $ro165Out 'cursor\skills\speckit-graph\SKILL.md') -PathType Leaf) "NEW-165-005($roPass cursor): speckit-graph SKILL.md present"
            Assert-True (Test-Path -LiteralPath (Join-Path $ro165Out 'cursor\skills\speckit-qa\SKILL.md') -PathType Leaf) "v1.7.0(NEW-165-005 $roPass cursor): speckit-qa SKILL.md present"
            Assert-Equal (@(Get-ChildItem -LiteralPath (Join-Path $ro165Out 'cursor') -Recurse -File -Force).Count) 23 "v1.7.0(NEW-165-005 $roPass cursor): full +WithGraphify installs exact 23 files"
            Assert-True (([System.IO.File]::ReadAllText((Join-Path $ro165Out 'codex\AGENTS.md'), $Utf8NoBom)) -match 'v1\.7\.2') "NEW-165-005($roPass codex): AGENTS.md has v1.7.2"
            Assert-True (Test-Path -LiteralPath (Join-Path $ro165Out 'codex\skills\speckit-graph\SKILL.md') -PathType Leaf) "NEW-165-005($roPass codex): speckit-graph SKILL.md present"
            Assert-True (Test-Path -LiteralPath (Join-Path $ro165Out 'codex\skills\speckit-qa\SKILL.md') -PathType Leaf) "v1.7.0(NEW-165-005 $roPass codex): speckit-qa SKILL.md present"
            Assert-Equal (@(Get-ChildItem -LiteralPath (Join-Path $ro165Out 'codex') -Recurse -File -Force).Count) 23 "v1.7.0(NEW-165-005 $roPass codex): full +WithGraphify installs exact 23 files"
            Assert-True (([System.IO.File]::ReadAllText((Join-Path $ro165Out 'workspace\AGENTS.md'), $Utf8NoBom)) -match 'v1\.7\.2') "NEW-165-005($roPass workspace): AGENTS.md has v1.7.2"
            Assert-True (Test-Path -LiteralPath (Join-Path $ro165Out 'workspace\.agents\skills\speckit-graph\SKILL.md') -PathType Leaf) "NEW-165-005($roPass workspace): .agents\skills\speckit-graph\SKILL.md present"
            Assert-True (Test-Path -LiteralPath (Join-Path $ro165Out 'workspace\.agents\skills\speckit-qa\SKILL.md') -PathType Leaf) "v1.7.0(NEW-165-005 $roPass workspace): .agents\skills\speckit-qa\SKILL.md present"
            Assert-Equal (@(Get-ChildItem -LiteralPath (Join-Path $ro165Out 'workspace') -Recurse -File -Force).Count) 23 "v1.7.0(NEW-165-005 $roPass workspace): full +WithGraphify installs exact 23 files"
        }
    } finally {
        foreach ($clDir in @($ro165Src, $ro165Out)) {
            if (Test-Path -LiteralPath $clDir) {
                Get-ChildItem -LiteralPath $clDir -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
                    try {
                        if (($_.Attributes -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
                            $_.Attributes = $_.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly)
                        }
                    } catch {}
                }
            }
        }
    }

    # ------------------------------------------------------------------
    # v1.7.2: Core SHA-256 Guardrails, Unified 15-Skill Size Cap, speckit-graph Addon & Helpers
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] v1.7.2: Core LF SHA-256 guardrails, 15-skill caps, speckit-graph addon & helper suite ==="
    $expectedCoreHashes = [ordered]@{
        'speckit-analyze'      = 'B2D0683B583EC93C10187161ADBE468E80E4DE4D22AB53EAE47071DAE4F04752'
        'speckit-checklist'    = '19F7C1FC28B01F5BE867789A7D575ED712BA9A772C5F7DE5901B839E5BEDA728'
        'speckit-clarify'      = '1E38BDEACE21ED700403BDA606888D669902E9C7DD439EEE4FAF6EAEF7189318'
        'speckit-constitution' = '02010E76108D9B7ED703310989C675582AD96260C4D199A9A6B795FB30E9563E'
        'speckit-converge'     = 'AB7A8048A5EAB38A3F5EB973AAC6FDED43A0A8DD4DBF84739FA414BBDA31B6F7'
        'speckit-implement'    = '5153ED05462317FF7DB3630C0F3107D348EFFBB21FFA6C4365DE20CD29C30D24'
        'speckit-plan'         = 'A702675ACB02F2AC79547DEEA809239F1C31D852795375475A8C1D4D18F991DD'
        'speckit-specify'      = 'E38EEAB1331BC9ACBDFBDF9794A07DBE623CF01134EED7BBF3970C67A5AFA84B'
        'speckit-tasks'        = '284400E0C43B20B9A293225D53162A34929FD1F0363A5122D1C79A3FD06E657B'
    }
    foreach ($coreName in $expectedCoreHashes.Keys) {
        $coreSkillFile = Join-Path $RepoRoot "skills\$coreName\SKILL.md"
        $actualUpper = (Get-FileSha256Lower -LiteralPath $coreSkillFile).ToUpperInvariant()
        Assert-Equal $actualUpper $expectedCoreHashes[$coreName] "v1.7.2: Core skill $coreName/SKILL.md matches locked v1.5.1+1.7.2 LF SHA-256"
    }

    # Single unified 15-skill < 24,000 B, qa < 19,500 B, checklist < 22,500 B (AUD-010), autoloop < 22,700 B (NEW-164-008), & rules/AGENTS.md < 24,000 B check
    $allSkillMds = @(
        Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'skills') -Recurse -Filter 'SKILL.md' -File
        Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'addons\speckit-graph\skills') -Recurse -Filter 'SKILL.md' -File
    )
    Assert-Equal $allSkillMds.Count 15 "v1.7.0: Expected 15 SKILL.md files across skills/ (14) and addons/speckit-graph/skills/ (1)"
    foreach ($skf in $allSkillMds) {
        Assert-True ($skf.Length -lt 24000) "v1.7.0: $($skf.FullName) total size ($($skf.Length) B) must be < 24000 bytes"
        if ($skf.Directory.Name -eq 'speckit-qa') {
            Assert-True ($skf.Length -lt 19500) "v1.7.0: skills/speckit-qa/SKILL.md total size ($($skf.Length) B) must be < 19500 bytes"
        }
        if ($skf.Directory.Name -eq 'speckit-checklist') {
            Assert-True ($skf.Length -lt 22500) "AUD-010: skills/speckit-checklist/SKILL.md size ($($skf.Length) B) must be < 22500 bytes"
        }
        if ($skf.Directory.Name -eq 'speckit-autoloop') {
            Assert-True ($skf.Length -lt 22700) "NEW-164-008: skills/speckit-autoloop/SKILL.md size ($($skf.Length) B) must be < 22700 bytes (> 1,300 B headroom below 24,000 B)"
        }
        $skRawText = [System.IO.File]::ReadAllText($skf.FullName, $Utf8NoBom)
        $skFm = [regex]::Match($skRawText, '(?s)^---\r?\n.*?\r?\n---\r?\n(.*)$')
        Assert-True $skFm.Success "v1.7.0: $($skf.FullName) has valid YAML frontmatter"
        $skBodyBytes = $Utf8NoBom.GetByteCount($skFm.Groups[1].Value)
        Assert-True ($skBodyBytes -lt 24000) "v1.7.0: $($skf.FullName) body size ($skBodyBytes B) must be < 24000 bytes"
        if ($skf.Directory.Name -eq 'speckit-qa') {
            Assert-True ($skBodyBytes -lt 19500) "v1.7.0: skills/speckit-qa/SKILL.md YAML-stripped body size ($skBodyBytes B) must be < 19500 bytes"
        }
    }
    $agentsBytesLen = (Get-Item -LiteralPath (Join-Path $RepoRoot 'rules\AGENTS.md')).Length
    Assert-True ($agentsBytesLen -lt 24000) "v1.7.0: rules/AGENTS.md size ($agentsBytesLen B) must be < 24000 bytes"

    $graphAddonRoot = Join-Path $RepoRoot 'addons\speckit-graph'
    $graphPluginObj = [System.IO.File]::ReadAllText((Join-Path $graphAddonRoot 'plugin.json'), $Utf8NoBom) | ConvertFrom-Json
    Assert-Equal $graphPluginObj.name 'speckit-graph' "v1.6.3: addons/speckit-graph/plugin.json name is speckit-graph"
    Assert-Equal $graphPluginObj.version '1.7.2' "v1.7.2: addons/speckit-graph/plugin.json version is 1.7.2"
    Assert-True (Test-Path -LiteralPath (Join-Path $graphAddonRoot 'assets\logo.svg') -PathType Leaf) "v1.7.0: addons/speckit-graph/assets/logo.svg exists"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $graphAddonRoot 'mcp_config.json'))) "v1.7.0: addons/speckit-graph/mcp_config.json must NOT exist"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $RepoRoot 'mcp_config.json'))) "v1.7.0: repo root mcp_config.json must NOT exist"
    $graphSkillMd = [System.IO.File]::ReadAllText((Join-Path $graphAddonRoot 'skills\speckit-graph\SKILL.md'), $Utf8NoBom)
    $graphReadmeMd = [System.IO.File]::ReadAllText((Join-Path $graphAddonRoot 'README.md'), $Utf8NoBom)
    Assert-True ($graphSkillMd -match 'version:\s*"1\.7\.2"' -and $graphSkillMd -match 'uv tool install graphifyy' -and $graphSkillMd -match "two '?y'?s" -and $graphSkillMd -match 'Automatic Hook Invocation' -and $graphSkillMd -match 'Direct Interactive' -and $graphSkillMd -match 'NEVER silently install `graphifyy`') "v1.7.0: speckit-graph SKILL.md v1.7.2 documents graphifyy (two y's) CLI guidance, hook vs interactive Priority 3 branching, and no silent installs"
    Assert-True ($graphSkillMd -match 'check_prerequisites\.py' -and $graphSkillMd -notmatch 'check-prerequisites\.\*') "AUD-021: speckit-graph SKILL.md cites check_prerequisites.py instead of non-existent check-prerequisites.*"
    Assert-True ($graphSkillMd -match 'hooks\s+<on\s*\\?\|\s*off\s*\\?\|\s*status>' -and $graphSkillMd -match 'INVALID_GRAPH_HOOK_ACTION' -and $graphSkillMd -match 'before_plan' -and $graphSkillMd -match 'after_tasks' -and $graphSkillMd -match 'after_converge' -and $graphSkillMd -match 'after_clarify' -and $graphSkillMd -match 'before_analyze' -and $graphSkillMd -match 'INVALID_GRAPH_PATH') "v1.6.8(R1)+AUD-022: speckit-graph SKILL.md documents backbone hooks (before_plan/after_tasks/after_converge), legacy routing, and INVALID_GRAPH_PATH"
    # NEW-002: Zero stale 1.5.0 references in speckit-graph SKILL.md and references/graph-protocol.md
    Assert-Equal ([regex]::Matches($graphSkillMd, '1\.5\.0').Count) 0 "NEW-002: speckit-graph SKILL.md has 0 occurrences of 1.5.0"
    Assert-Equal ([regex]::Matches($graphProtoText, '1\.5\.0').Count) 0 "NEW-002: graph-protocol.md has 0 occurrences of 1.5.0"
    Assert-True ($graphReadmeMd -match 'v1\.7\.2' -and $graphReadmeMd -match 'v1\.5\.1' -and $graphReadmeMd -match 'uv tool install graphifyy' -and $graphReadmeMd -match 'two `?y`?s' -and $graphReadmeMd -match 'Optional Backend Prerequisites' -and $graphReadmeMd -match 'hooks' -and $graphReadmeMd -match 'before_plan' -and $graphReadmeMd -match 'after_tasks' -and $graphReadmeMd -match 'self-gated') "v1.7.0+AUD-020: addons/speckit-graph/README.md documents v1.7.2, v1.5.1, backbone hooks, and self-gated after_converge"
    Assert-True ($readmeEn -match 'uv tool install graphifyy' -and $readmeVi -match 'uv tool install graphifyy') "v1.6.3: README.md and README.vi.md document optional uv tool install graphifyy"
    Assert-True ($agentsMd -match '## Rule 4' -and $agentsMd -match 'graph-context\.md' -and $agentsMd -match 'impact-report\.md' -and $agentsMd -match 'speckit-reviewer' -and $agentsMd -match 'speckit-converge-auditor') "v1.6.3: rules/AGENTS.md defines Rule 4 optional graph artifacts and read-only reviewer/auditor non-mutation guard"

    # 1. Resolve-SpecKitGraphMode (auto-detect, BOM + bracketed path, 0-checkbox tasks.md, explicit override, invalid mode)
    $modeBase = Join-Path $TempRoot 'graph_modes_proj[v1.6]'
    Assert-Equal (Resolve-SpecKitGraphMode -FeatureDir '') 'scout' "v1.6.0(Mode): empty FeatureDir -> scout"
    Assert-Equal (Resolve-SpecKitGraphMode -FeatureDir (Join-Path $modeBase 'missing_feat')) 'scout' "v1.6.0(Mode): missing dir -> scout"
    $emptyFeat = Join-Path $modeBase 'specs\001-empty'
    [void][System.IO.Directory]::CreateDirectory($emptyFeat)
    Assert-Equal (Resolve-SpecKitGraphMode -FeatureDir $emptyFeat) 'scout' "v1.6.0(Mode): empty dir -> scout"
    [System.IO.File]::WriteAllText((Join-Path $emptyFeat 'tasks.md'), "# Tasks`n`nNo checkboxes yet.`n", $utf8WithBom)
    Assert-Equal (Resolve-SpecKitGraphMode -FeatureDir $emptyFeat) 'impact' "AUD-031(Mode): 0-checkbox tasks.md without plan.md -> impact"
    Remove-Item -LiteralPath (Join-Path $emptyFeat 'tasks.md') -Force
    [System.IO.File]::WriteAllText((Join-Path $emptyFeat 'plan.md'), "# Plan`n", $utf8WithBom)
    Assert-Equal (Resolve-SpecKitGraphMode -FeatureDir $emptyFeat) 'impact' "v1.6.0(Mode): plan.md only -> impact"
    [System.IO.File]::WriteAllText((Join-Path $emptyFeat 'tasks.md'), "## Phase 1`n- [ ] T001 Init`n", $utf8WithBom)
    Assert-Equal (Resolve-SpecKitGraphMode -FeatureDir $emptyFeat) 'impact' "v1.6.0(Mode): BOM tasks.md with open - [ ] in bracketed path -> impact"
    [System.IO.File]::WriteAllText((Join-Path $emptyFeat 'tasks.md'), "## Phase 1`n- [X] T001 Init`n- [x] T002 Done`n", $utf8WithBom)
    Assert-Equal (Resolve-SpecKitGraphMode -FeatureDir $emptyFeat) 'sync' "v1.6.0(Mode): tasks.md with 0 open and >=1 completed -> sync"
    Assert-Equal (Resolve-SpecKitGraphMode -FeatureDir $emptyFeat -ExplicitMode 'SCOUT') 'scout' "v1.6.0(Mode): explicit override -> scout"
    $threwInvalidMode = $false
    try {
        Resolve-SpecKitGraphMode -FeatureDir $emptyFeat -ExplicitMode 'bogus' | Out-Null
    } catch { $threwInvalidMode = ($_.Exception.Message -match 'INVALID_GRAPH_MODE') }
    Assert-True $threwInvalidMode "v1.6.0(Mode): invalid mode throws INVALID_GRAPH_MODE"

    # 1b. AUD-022: Resolve-SpecKitGraphPath rejects ./, ., .., sub/.., and directories; $GRAPHIFY_OUT safely ignores ./ & sub/..
    $rpDir = Join-Path $TempRoot 'graph_resolve_path[v1.6]'
    [void][System.IO.Directory]::CreateDirectory((Join-Path $rpDir 'sub'))
    [void][System.IO.Directory]::CreateDirectory((Join-Path $rpDir 'custom_out'))
    foreach ($badGp in @('./', '.', '..', 'sub/..', 'sub/', 'sub')) {
        $threwBadGp = $false
        try {
            Resolve-SpecKitGraphPath -RepoRoot $rpDir -GraphPath $badGp | Out-Null
        } catch { $threwBadGp = ($_.Exception.Message -match 'INVALID_GRAPH_PATH') }
        Assert-True $threwBadGp "AUD-022: Resolve-SpecKitGraphPath rejects -GraphPath '$badGp' with INVALID_GRAPH_PATH"
    }
    $expectedDefaultGp = ([System.IO.Path]::GetFullPath((Join-Path $rpDir 'graphify-out\graph.json'))).Replace('\', '/')
    foreach ($badGo in @('./', 'sub/..', '.', '..', '../outside')) {
        $resolvedGo = Resolve-SpecKitGraphPath -RepoRoot $rpDir -GraphifyOut $badGo
        Assert-Equal $resolvedGo $expectedDefaultGp "AUD-022: unsafe -GraphifyOut '$badGo' falls back to default graphify-out/graph.json"
    }
    $expectedCustomGp = ([System.IO.Path]::GetFullPath((Join-Path $rpDir 'custom_out\graph.json'))).Replace('\', '/')
    Assert-Equal (Resolve-SpecKitGraphPath -RepoRoot $rpDir -GraphifyOut 'custom_out') $expectedCustomGp "AUD-022: valid repo-relative -GraphifyOut resolves to custom_out/graph.json"

    # 1b-ext. NEW-165-007: Resolve-SpecKitGraphPath CWD fallback symmetry (no sibling/child-subdir decoy fallback; parent-CWD no doubling)
    $rp165Par = Join-Path $TempRoot 'rp165_007_par'
    $rp165Repo = Join-Path $rp165Par 'proj[v1.6]'
    $rp165Sib = Join-Path $TempRoot 'rp165_007_sib'
    $rp165Sub = Join-Path $rp165Repo 'sub'
    foreach ($rpSubDir in @(
        (Join-Path $rp165Repo 'graphify-out'),
        (Join-Path $rp165Sib 'custom'),
        (Join-Path $rp165Sub 'custom')
    )) {
        [void][System.IO.Directory]::CreateDirectory($rpSubDir)
    }
    [System.IO.File]::WriteAllText((Join-Path $rp165Repo 'graphify-out\graph.json'), "{}`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $rp165Sib 'custom\graph.json'), "{`"decoy`":`"sib`"}`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $rp165Sub 'custom\graph.json'), "{`"decoy`":`"sub`"}`n", $Utf8NoBom)
    $exp165Custom = ([System.IO.Path]::GetFullPath((Join-Path $rp165Repo 'custom\graph.json'))).Replace('\', '/')
    $exp165ParGp = ([System.IO.Path]::GetFullPath((Join-Path $rp165Repo 'graphify-out\graph.json'))).Replace('\', '/')
    Push-Location -LiteralPath $rp165Sib
    try {
        Assert-Equal (Resolve-SpecKitGraphPath -RepoRoot $rp165Repo -GraphPath 'custom/graph.json') $exp165Custom "NEW-165-007(PS1 sib abs): missing RepoRoot/custom/graph.json must NOT fall back to sibling CWD decoy"
        Assert-Equal (Resolve-SpecKitGraphPath -RepoRoot '..\rp165_007_par\proj[v1.6]' -GraphPath 'custom/graph.json') $exp165Custom "NEW-165-007(PS1 sib rel): relative RepoRoot must NOT fall back to sibling CWD decoy"
    } finally { Pop-Location }
    Push-Location -LiteralPath $rp165Sub
    try {
        Assert-Equal (Resolve-SpecKitGraphPath -RepoRoot $rp165Repo -GraphPath 'custom/graph.json') $exp165Custom "NEW-165-007(PS1 sub abs): missing RepoRoot/custom/graph.json must NOT fall back to child-subdir decoy"
        Assert-Equal (Resolve-SpecKitGraphPath -RepoRoot '..' -GraphPath 'custom/graph.json') $exp165Custom "NEW-165-007(PS1 sub rel): relative RepoRoot '..' must NOT fall back to child-subdir decoy"
    } finally { Pop-Location }
    Push-Location -LiteralPath $rp165Par
    try {
        $parRes165 = Resolve-SpecKitGraphPath -RepoRoot 'proj[v1.6]' -GraphPath 'proj[v1.6]/graphify-out/graph.json'
        Assert-Equal $parRes165 $exp165ParGp "NEW-165-007(PS1 parent): parent-CWD invocation resolves proj[v1.6]/graphify-out/graph.json without doubling"
        Assert-True (-not $parRes165.Contains('proj[v1.6]/proj[v1.6]')) "NEW-165-007(PS1 parent): no proj[v1.6]/proj[v1.6] doubling"
    } finally { Pop-Location }

    # 1c. AUD-030: --graph-path src/graph.json excludes src/graph.json ONLY, not sibling code files in src/
    $gpDriftDir = Join-Path $TempRoot 'graph_src_drift[v1.6]'
    [void][System.IO.Directory]::CreateDirectory((Join-Path $gpDriftDir 'src'))
    [System.IO.File]::WriteAllText((Join-Path $gpDriftDir 'src\app.py'), "def f(): return 1`n", $Utf8NoBom)
    Push-Location -LiteralPath $gpDriftDir
    try {
        Invoke-GitQuiet @('init', '-b', 'main')
        Invoke-GitQuiet @('config', 'user.name', 'SpecKit Test')
        Invoke-GitQuiet @('config', 'user.email', 'test@example.com')
        Invoke-GitQuiet @('add', 'src/app.py')
        Invoke-GitQuiet @('commit', '-m', 'base src')
        $srcBaseSha = (& git rev-parse HEAD).Trim()
        [System.IO.File]::WriteAllText((Join-Path $gpDriftDir 'src\graph.json'), "{`"built_at_commit`":`"$srcBaseSha`",`"nodes`":[],`"edges`":[]}`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $gpDriftDir 'src\app.py'), "def f(): return 2`n", $Utf8NoBom)
        $srcDrift = Get-SpecKitGraphGitDrift -RepoRoot $gpDriftDir -GraphFullPath 'src/graph.json' -GraphCommit $srcBaseSha
        Assert-Equal ($srcDrift.stale_files -join ',') 'src/app.py' "AUD-030: --graph-path src/graph.json excludes src/graph.json without hiding drifted src/app.py"
    } finally { Pop-Location }

    # 2. Invoke-SpecKitGraphLocalScout (BOM-free graph-context.md, Git drift exclusions, unreachable SHA, missing SHA, unborn HEAD, Non-Git, node filtering)
    $gGitDir = Join-Path $TempRoot 'graph_git_proj[v1.6]'
    foreach ($sub in @('src', 'tests', 'specs\001-demo', 'graphify-out', '.specify')) {
        [void][System.IO.Directory]::CreateDirectory((Join-Path $gGitDir $sub))
    }
    [System.IO.File]::WriteAllText((Join-Path $gGitDir 'src\auth.py'), "def verify_token(): return True`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $gGitDir 'src\api.py'), "def handle_login(): return True`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $gGitDir 'src\cli.py'), "def run_cli(): return True`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $gGitDir 'src\worker.py'), "def run_worker(): return True`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $gGitDir 'src\billing.py'), "def charge_card(): return True`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $gGitDir 'tests\test_auth.py'), "def test_verify_token(): assert True`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $gGitDir 'specs\001-demo\spec.md'), "# Demo Spec`n", $Utf8NoBom)
    Push-Location -LiteralPath $gGitDir
    try {
        Invoke-GitQuiet @('init', '-b', 'main')
        Invoke-GitQuiet @('config', 'user.name', 'SpecKit Test')
        Invoke-GitQuiet @('config', 'user.email', 'test@example.com')
        Invoke-GitQuiet @('add', 'src', 'tests', 'specs/001-demo/spec.md')
        Invoke-GitQuiet @('commit', '-m', 'base commit')
        $gBaseSha = (& git rev-parse HEAD).Trim()
        [System.IO.File]::WriteAllText((Join-Path $gGitDir 'src\auth.py'), "def verify_token(): return 2`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/auth.py')
        Invoke-GitQuiet @('commit', '-m', 'update auth')
        $gHeadSha = (& git rev-parse HEAD).Trim()
    } finally {
        Pop-Location
    }
    [System.IO.File]::WriteAllText((Join-Path $gGitDir 'src\untracked.py'), "x = 1`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $gGitDir '.specify\state.json'), "{}`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $gGitDir 'specs\001-demo\impact-report.md'), "# Temp`n", $Utf8NoBom)

    $linksGraphObj = [ordered]@{
        built_at_commit = $gBaseSha
        nodes = @(
            [ordered]@{ id = 'f_auth'; label = 'auth.py'; source_file = 'src/auth.py'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_verify'; label = 'verify_token()'; source_file = 'src/auth.py'; source_location = 'L10'; file_type = 'code' }
            [ordered]@{ id = 'f_api'; label = 'src/api.py'; source_file = 'src/api.py'; source_location = 'L5'; file_type = 'code' }
            [ordered]@{ id = 'n_login'; label = 'handle_login()'; source_file = 'src/api.py'; source_location = 'L12'; file_type = 'code' }
            [ordered]@{ id = 'n_cli'; label = 'run_cli()'; source_file = 'src/cli.py'; source_location = 'L8'; file_type = 'code' }
            [ordered]@{ id = 'n_worker'; label = 'run_worker()'; source_file = 'src/worker.py'; source_location = 'L4'; file_type = 'code' }
            [ordered]@{ id = 'n_charge'; label = 'charge_card()'; source_file = 'src/billing.py'; source_location = 'L9'; file_type = 'code' }
            [ordered]@{ id = 'n_tauth'; label = 'test_verify_token()'; source_file = 'tests/test_auth.py'; source_location = 'L3'; file_type = 'code' }
            [ordered]@{ id = 'n_ext1'; label = 'jwt.decode()'; source_file = 'jwt.py'; external = $true; file_type = 'code' }
            [ordered]@{ id = 'n_ext2'; label = 'os.getenv()'; source_file = 'os.py'; type = 'external'; file_type = 'code' }
            [ordered]@{ id = 'n_doc'; label = 'Spec Doc'; source_file = 'specs/001-demo/spec.md'; file_type = 'document' }
            [ordered]@{ id = 'n_concept'; label = 'Auth Concept'; source_file = 'src/auth.py'; file_type = 'concept' }
            [ordered]@{ id = 'n_mdcode'; label = 'Readme Sym'; source_file = 'README.md'; file_type = 'code' }
        )
        links = @(
            [ordered]@{ source = 'f_auth'; target = 'n_verify'; relation = 'defines' }
            [ordered]@{ source = 'f_api'; target = 'n_login'; relation = 'defines' }
            [ordered]@{ source = 'n_login'; target = 'n_verify'; relation = 'calls'; source_location = 'L14' }
            [ordered]@{ source = 'n_verify'; target = 'n_cli'; relation = 'calls'; reverse_call = [ordered]@{ source_location = 'L9' } }
            [ordered]@{ source = 'n_worker'; target = 'n_verify'; relation = 'calls'; source_location = 'L6' }
            [ordered]@{ source = 'n_tauth'; target = 'n_verify'; relation = 'calls'; source_location = 'L4' }
            [ordered]@{ source = 'n_verify'; target = 'n_ext1'; relation = 'calls' }
            [ordered]@{ source = 'n_verify'; target = 'n_ext2'; relation = 'calls' }
        )
    }
    $linksGraphPath = Join-Path $gGitDir 'graphify-out\graph.json'
    [System.IO.File]::WriteAllText($linksGraphPath, (($linksGraphObj | ConvertTo-Json -Depth 10) -replace "`r`n", "`n") + "`n", $utf8WithBom)
    $graphCtxPath = Join-Path $gGitDir 'specs\001-demo\graph-context.md'
    $scoutRes = Invoke-SpecKitGraphLocalScout -GraphPath $linksGraphPath -RepoRoot $gGitDir -Query 'auth token' -FeatureTopic 'Auth Hardening' -BoundFeature 'specs/001-demo' -OutputMarkdownPath $graphCtxPath
    Assert-Equal $scoutRes.backend 'local_graph_json' "v1.6.0(Scout): backend is local_graph_json"
    Assert-Equal $scoutRes.graph_commit $gBaseSha "v1.6.0(Scout): reads built_at_commit"
    Assert-Equal $scoutRes.head_sha $gHeadSha "v1.6.0(Scout): resolves local HEAD sha"
    Assert-True $scoutRes.graph_commit_reachable "v1.6.0(Scout): reachable built_at_commit detected"
    Assert-Equal ($scoutRes.stale_files -join ',') 'src/auth.py,src/untracked.py' "v1.6.0(Scout): detects drifted & untracked code files while excluding graphify-out/, .specify/, and specs/*/{graph-context,impact-report}.md"
    $symLabels = @($scoutRes.reusable_symbols | ForEach-Object { $_.label })
    Assert-True (($symLabels -contains 'verify_token()') -and ($symLabels -notcontains 'auth.py') -and ($symLabels -notcontains 'src/api.py') -and ($symLabels -notcontains 'jwt.decode()') -and ($symLabels -notcontains 'os.getenv()') -and ($symLabels -notcontains 'Spec Doc') -and ($symLabels -notcontains 'Auth Concept') -and ($symLabels -notcontains 'Readme Sym')) "v1.6.0(Scout): filters out external, type=external, document, concept, .md, and file-container nodes"
    Assert-Equal $scoutRes.ranked_files[0].file 'src/auth.py' "v1.6.0(Scout): deterministic ranking places queried high-degree src/auth.py first"
    Assert-Equal $scoutRes.reusable_symbols[0].label 'verify_token()' "v1.6.0(Scout): deterministic reusable_symbols ranks verify_token() first"
    $ctxBytes = [System.IO.File]::ReadAllBytes($graphCtxPath)
    Assert-True (-not ($ctxBytes.Length -ge 3 -and $ctxBytes[0] -eq 0xEF -and $ctxBytes[1] -eq 0xBB -and $ctxBytes[2] -eq 0xBF)) "v1.6.0(Scout): graph-context.md is BOM-free"
    $ctxText = $Utf8NoBom.GetString($ctxBytes)
    Assert-True (-not $ctxText.Contains("`r")) "v1.6.0(Scout): graph-context.md uses pure LF"
    foreach ($sec in @('# Graph Context (Auth Hardening)', '## Snapshot & Integrity Metadata', '- **Feature / Topic**: Auth Hardening', '- **Bound Feature**: specs/001-demo', '## Relevant Touchpoints & Ranked Files', '## Reuse Map (Existing Utilities, Patterns & Contracts)', '## Prior Workspace Memory & Gotchas')) {
        Assert-True ($ctxText.Contains($sec)) "v1.6.0(Scout): graph-context.md contains '$sec'"
    }

    # Unreachable synthetic built_at_commit, missing built_at_commit, unborn HEAD, and Non-Git scout edge cases
    $unreachGraphPath = Join-Path $gGitDir 'graphify-out\graph_unreach.json'
    $linksGraphObj.built_at_commit = 'deadbeefdeadbeefdeadbeefdeadbeefdeadbeef'
    [System.IO.File]::WriteAllText($unreachGraphPath, (($linksGraphObj | ConvertTo-Json -Depth 10) -replace "`r`n", "`n"), $Utf8NoBom)
    $scoutUnreach = Invoke-SpecKitGraphLocalScout -GraphPath $unreachGraphPath -RepoRoot $gGitDir
    Assert-True (-not $scoutUnreach.graph_commit_reachable) "v1.6.0(Scout): unreachable synthetic built_at_commit sets graph_commit_reachable=false"

    $unbornDir = Join-Path $TempRoot 'graph_unborn[v1.6]'
    [void][System.IO.Directory]::CreateDirectory((Join-Path $unbornDir 'src'))
    [void][System.IO.Directory]::CreateDirectory((Join-Path $unbornDir 'graphify-out'))
    [System.IO.File]::WriteAllText((Join-Path $unbornDir 'src\seed.py'), "a = 1`n", $Utf8NoBom)
    Push-Location -LiteralPath $unbornDir
    try { Invoke-GitQuiet @('init', '-b', 'main') } finally { Pop-Location }
    $noShaGraphObj = [ordered]@{
        nodes = @([ordered]@{ id = 'n_seed'; label = 'seed_fn()'; source_file = 'src/seed.py'; source_location = 'L1'; file_type = 'code' })
        edges = @()
    }
    $unbornGraphPath = Join-Path $unbornDir 'graphify-out\graph.json'
    [System.IO.File]::WriteAllText($unbornGraphPath, (($noShaGraphObj | ConvertTo-Json -Depth 8) -replace "`r`n", "`n"), $Utf8NoBom)
    $scoutUnborn = Invoke-SpecKitGraphLocalScout -GraphPath $unbornGraphPath -RepoRoot $unbornDir
    Assert-True ($null -eq $scoutUnborn.graph_commit -and $null -eq $scoutUnborn.head_sha -and (-not $scoutUnborn.graph_commit_reachable)) "v1.6.0(Scout): missing built_at_commit + unborn 0-commit HEAD succeeds cleanly"
    Assert-Equal ($scoutUnborn.stale_files -join ',') 'src/seed.py' "v1.6.0(Scout): unborn HEAD still detects untracked code file"

    $nonGitGraphDir = Join-Path $TempRoot 'graph_nongit[v1.6]'
    [void][System.IO.Directory]::CreateDirectory((Join-Path $nonGitGraphDir 'graphify-out'))
    $nonGitGraphPath = Join-Path $nonGitGraphDir 'graphify-out\graph.json'
    [System.IO.File]::WriteAllText($nonGitGraphPath, (($noShaGraphObj | ConvertTo-Json -Depth 8) -replace "`r`n", "`n"), $Utf8NoBom)
    $scoutNonGit = Invoke-SpecKitGraphLocalScout -GraphPath $nonGitGraphPath -RepoRoot $nonGitGraphDir
    Assert-True ($null -eq $scoutNonGit.head_sha -and (-not $scoutNonGit.graph_commit_reachable) -and $scoutNonGit.stale_files.Count -eq 0) "v1.6.0(Scout): Non-Git workspace succeeds without crashing"

    # 3. Invoke-SpecKitGraphLocalImpact (links+reverse_call AND edges schemas, Entity.field & spec.md guards, callers, tests, [P] collisions)
    $linksGraphObj.built_at_commit = $gBaseSha
    [System.IO.File]::WriteAllText($linksGraphPath, (($linksGraphObj | ConvertTo-Json -Depth 10) -replace "`r`n", "`n") + "`n", $utf8WithBom)
    $impPlanPath = Join-Path $gGitDir 'specs\001-demo\plan.md'
    $impTasksPath = Join-Path $gGitDir 'specs\001-demo\tasks.md'
    [System.IO.File]::WriteAllText($impPlanPath, "# Plan`nValidate User.email max 254 on Node.js v1.6.0 per specs/001-demo/spec.md.`nTouchpoints: `src/auth.py`, `src/api.py`.`n", $utf8WithBom)
    $impTasksContent = @(
        '## Phase 1: Setup'
        '- [X] T001 Review addressed caller `src/worker.py` and `specs/001-demo/spec.md` for `User.email` on `Node.js` `v1.6.0`'
        ''
        '## Phase 2: Core'
        '- [ ] T100 [P] Harden token expiry in `src/auth.py` for `User.email`'
        '- [ ] T010 [P] Update login handler in `src/api.py` per `specs/001-demo/spec.md` (`v1.6.0`, `Node.js`)'
        '- [ ] T002 [P] Validate token claims in `src/auth.py`'
        '- [ ] T050 [P] Add independent billing logic in `src/billing.py`'
        ''
        '## Phase 3: Follow-up'
        '- [ ] T110 [P] Cross-phase follow-up cleanup in `src/api.py`'
    ) -join "`n"
    [System.IO.File]::WriteAllText($impTasksPath, $impTasksContent + "`n", $utf8WithBom)
    $impReportPath = Join-Path $gGitDir 'specs\001-demo\impact-report.md'

    $impLinks = Invoke-SpecKitGraphLocalImpact -GraphPath $linksGraphPath -TasksPath $impTasksPath -PlanPath $impPlanPath -RepoRoot $gGitDir -OutputMarkdownPath $impReportPath
    Assert-Equal ($impLinks.target_files -join ',') 'src/api.py,src/auth.py,src/billing.py' "v1.6.0(Impact-links): resolves exact code targets and rejects User.email, Node.js, v1.6.0, and specs/001-demo/spec.md"
    Assert-Equal $impLinks.unaddressed_callers.Count 1 "v1.6.0(Impact-links): detects 1 unaddressed caller (excludes addressed src/worker.py and test file tests/test_auth.py)"
    Assert-Equal $impLinks.unaddressed_callers[0].caller_file 'src/cli.py' "v1.6.0(Impact-links): detects reverse_call caller src/cli.py -> src/auth.py"
    Assert-Equal $impLinks.linked_tests.Count 1 "v1.6.0(Impact-links): detects 1 linked test and never classifies specs/001-demo/spec.md as test"
    Assert-Equal $impLinks.linked_tests[0].test_file 'tests/test_auth.py' "v1.6.0(Impact-links): linked test is tests/test_auth.py"
    Assert-Equal (($impLinks.missing_tests | ForEach-Object { $_.target_file }) -join ',') 'src/api.py,src/billing.py' "v1.6.0(Impact-links): detects missing tests for uncovered targets only"
    $colSummaryLinks = ($impLinks.parallel_collisions | ForEach-Object { "$($_.task_a)<->$($_.task_b):$($_.relation)" }) -join ','
    Assert-Equal $colSummaryLinks 'T002<->T010:calls,T002<->T100:same_file,T010<->T100:calls' "v1.6.0(Impact-links): detects same-phase [P] collisions ordered numerically T002 < T010 < T100 while ignoring T050 and cross-phase T110"

    $impBytes = [System.IO.File]::ReadAllBytes($impReportPath)
    Assert-True (-not ($impBytes.Length -ge 3 -and $impBytes[0] -eq 0xEF -and $impBytes[1] -eq 0xBB -and $impBytes[2] -eq 0xBF)) "v1.6.0(Impact): impact-report.md is BOM-free"
    $impText = $Utf8NoBom.GetString($impBytes)
    Assert-True (-not $impText.Contains("`r")) "v1.6.0(Impact): impact-report.md uses pure LF"
    foreach ($sec in @('# Change Impact Report (001-demo)', '## Snapshot & Scope Metadata', '## Unaddressed Callers & Cross-Repository Consumers', '## Linked Tests & Missing Test Coverage Gaps', '## Parallel [P] Task Dependency Collisions & Safe Wave Splitting', '## Recommended Remediation Tasks')) {
        Assert-True ($impText.Contains($sec)) "v1.6.0(Impact): impact-report.md contains '$sec'"
    }

    # edges-keyed graph.json (missing built_at_commit)
    $edgesGraphObj = [ordered]@{
        nodes = $linksGraphObj.nodes
        edges = @(
            [ordered]@{ source = 'n_login'; target = 'n_verify'; relation = 'calls'; source_location = 'L14' }
            [ordered]@{ source = 'n_cli'; target = 'n_verify'; relation = 'imports'; source_location = 'L2' }
            [ordered]@{ source = 'n_worker'; target = 'n_verify'; relation = 'calls'; source_location = 'L6' }
            [ordered]@{ source = 'n_tauth'; target = 'n_verify'; relation = 'calls'; source_location = 'L4' }
        )
    }
    $edgesGraphPath = Join-Path $gGitDir 'graphify-out\graph_edges.json'
    [System.IO.File]::WriteAllText($edgesGraphPath, (($edgesGraphObj | ConvertTo-Json -Depth 10) -replace "`r`n", "`n"), $Utf8NoBom)
    $impEdges = Invoke-SpecKitGraphLocalImpact -GraphPath $edgesGraphPath -TasksPath $impTasksPath -PlanPath $impPlanPath -RepoRoot $gGitDir
    Assert-True ($null -eq $impEdges.graph_commit -and (-not $impEdges.graph_commit_reachable)) "v1.6.0(Impact-edges): handles missing built_at_commit"
    Assert-Equal ($impEdges.target_files -join ',') 'src/api.py,src/auth.py,src/billing.py' "v1.6.0(Impact-edges): target_files match"
    Assert-Equal "$($impEdges.unaddressed_callers[0].caller_file):$($impEdges.unaddressed_callers[0].relation)" 'src/cli.py:imports' "v1.6.0(Impact-edges): detects imports caller from edges array"
    Assert-Equal (($impEdges.missing_tests | ForEach-Object { $_.target_file }) -join ',') 'src/api.py,src/billing.py' "v1.6.0(Impact-edges): missing_tests match"
    $colSummaryEdges = ($impEdges.parallel_collisions | ForEach-Object { "$($_.task_a)<->$($_.task_b):$($_.relation)" }) -join ','
    Assert-Equal $colSummaryEdges 'T002<->T010:calls,T002<->T100:same_file,T010<->T100:calls' "v1.6.0(Impact-edges): parallel_collisions match"

    # 4. Update-SpecKitGraphTasks (empty @() -> no_gaps, Read-Only 0-byte, completed - [X] non-suppression, open - [ ] deduplication)
    $applyTasksPath = Join-Path $gGitDir 'specs\001-demo\tasks_apply.md'
    $applyInitial = @(
        '## Phase 1: Setup'
        "- [X] T001 Verify and update impacted caller 'src/cli.py' for changes in 'src/auth.py' per impact:caller:src/cli.py->src/auth.py"
        ''
        '## Phase 2: Core'
        '- [ ] T010 Implement login handler in `src/api.py`'
    ) -join "`n"
    [System.IO.File]::WriteAllText($applyTasksPath, $applyInitial + "`n", $Utf8NoBom)
    $shaBeforeApply = Get-FileSha256Lower -LiteralPath $applyTasksPath

    $resNoGaps = Update-SpecKitGraphTasks -TasksPath $applyTasksPath -Findings @()
    Assert-Equal $resNoGaps.outcome 'no_gaps' "v1.6.0(Tasks): empty -Findings @() returns no_gaps without ParameterBindingValidationException"
    Assert-True (-not $resNoGaps.tasks_modified) "v1.6.0(Tasks): empty findings sets tasks_modified=false"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $applyTasksPath) $shaBeforeApply "v1.6.0(Tasks): empty findings leaves tasks.md 0-byte unchanged"

    $resPreview = Update-SpecKitGraphTasks -TasksPath $applyTasksPath -Findings $impLinks.recommended_findings
    Assert-Equal $resPreview.outcome 'preview_ready' "v1.6.0(Tasks): default Read-Only returns preview_ready"
    Assert-True (-not $resPreview.tasks_modified) "v1.6.0(Tasks): preview_ready sets tasks_modified=false"
    Assert-Equal $resPreview.net_new_count 3 "v1.6.0(Tasks): completed - [X] task does NOT suppress net-new finding count"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $applyTasksPath) $shaBeforeApply "v1.6.0(Tasks): Read-Only preview leaves tasks.md SHA-256 0-byte unchanged"

    $resApplied = Update-SpecKitGraphTasks -TasksPath $applyTasksPath -Findings $impLinks.recommended_findings -Apply
    Assert-Equal $resApplied.outcome 'tasks_appended' "v1.6.0(Tasks): -Apply appends remediation phase even when prior - [X] matched"
    Assert-True $resApplied.tasks_modified "v1.6.0(Tasks): -Apply sets tasks_modified=true"
    Assert-Equal $resApplied.phase_header '## Phase 3: Graph Impact Remediation' "v1.6.0(Tasks): -Apply computes next phase header"
    Assert-Equal $resApplied.appended_count 3 "v1.6.0(Tasks): -Apply appends 3 tasks (T011..T013)"
    $appliedText = [System.IO.File]::ReadAllText($applyTasksPath, $Utf8NoBom)
    Assert-True ($appliedText.Contains('## Phase 3: Graph Impact Remediation') -and $appliedText.Contains('- [ ] T011 ') -and $appliedText.Contains('- [ ] T012 ') -and $appliedText.Contains('- [ ] T013 ') -and (-not $appliedText.Contains("`r"))) "v1.6.0(Tasks): appended tasks use T011..T013 and pure LF"
    $shaAfterFirstApply = Get-FileSha256Lower -LiteralPath $applyTasksPath

    $resIdemp = Update-SpecKitGraphTasks -TasksPath $applyTasksPath -Findings $impLinks.recommended_findings -Apply
    Assert-Equal $resIdemp.outcome 'open_tasks_pending' "v1.6.0(Tasks): re-running -Apply with open covering tasks returns open_tasks_pending"
    Assert-True (-not $resIdemp.tasks_modified) "v1.6.0(Tasks): open_tasks_pending sets tasks_modified=false"
    Assert-Equal ($resIdemp.covering_open_tasks -join ',') 'T011,T012,T013' "v1.6.0(Tasks): reports covering open task IDs"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $applyTasksPath) $shaAfterFirstApply "v1.6.0(Tasks): open_tasks_pending leaves tasks.md SHA-256 0-byte unchanged"

    # 5. install.ps1 6-target -WithGraphify matrix (relative + bracketed paths cfg[v1.6] + idempotence)
    $gInstBase = Join-Path $TempRoot 'graph_targets[v1.6]'
    [void][System.IO.Directory]::CreateDirectory($gInstBase)
    Push-Location -LiteralPath $gInstBase
    try {
        # Without -WithGraphify on codex -> must NOT install skills\speckit-graph
        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target codex -ConfigRoot '.\no_graph_codex[v1.6]' | Out-Null
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $gInstBase 'no_graph_codex[v1.6]\skills\speckit-graph'))) "v1.6.0(Install): codex without -WithGraphify does NOT create skills\speckit-graph"

        # antigravity (full + -WithGraphify + idempotent reinstall into .\cfg[v1.6])
        & (Join-Path $RepoRoot 'install.ps1') -Target antigravity -ConfigRoot '.\cfg[v1.6]' -WithGraphify | Out-Null
        & (Join-Path $RepoRoot 'install.ps1') -Target antigravity -ConfigRoot '.\cfg[v1.6]' -WithGraphify | Out-Null
        $agGraphCfg = Join-Path $gInstBase 'cfg[v1.6]'
        Assert-Equal ((Get-ChildItem -LiteralPath (Join-Path $agGraphCfg 'skills') -Directory -Filter 'speckit-*').Count) 14 "v1.7.0(Install): antigravity -WithGraphify keeps 14 skills in skills/ without duplicating speckit-graph"
        Assert-Equal (@(Get-ChildItem -LiteralPath $agGraphCfg -Recurse -File -Force).Count) 28 "v1.7.0(Install): antigravity full -WithGraphify installs exact 28 files"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $agGraphCfg 'skills\speckit-graph'))) "v1.6.0(Install): antigravity -WithGraphify does not duplicate skills\speckit-graph"
        Assert-True (Test-Path -LiteralPath (Join-Path $agGraphCfg 'plugins\speckit-graph\plugin.json') -PathType Leaf) "v1.6.0(Install): antigravity -WithGraphify installs plugins\speckit-graph\plugin.json"
        Assert-True (Test-Path -LiteralPath (Join-Path $agGraphCfg 'plugins\speckit-graph\skills\speckit-graph\SKILL.md') -PathType Leaf) "v1.6.0(Install): antigravity -WithGraphify installs plugin SKILL.md"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $agGraphCfg 'plugins\speckit-graph\speckit-graph'))) "v1.6.0(Install): idempotent antigravity reinstall does NOT nest speckit-graph\speckit-graph"

        # agy (full + -WithGraphify total file count 28, plus -AddonOnly -WithGraphify + idempotent reinstall)
        & (Join-Path $RepoRoot 'install.ps1') -Target agy -ConfigRoot '.\cfg_agy_full[v1.7]' -WithGraphify | Out-Null
        $agyFullCfg = Join-Path $gInstBase 'cfg_agy_full[v1.7]'
        Assert-Equal ((Get-ChildItem -LiteralPath (Join-Path $agyFullCfg 'skills') -Directory -Filter 'speckit-*').Count) 14 "v1.7.0(Install): agy full -WithGraphify keeps 14 skills in skills/"
        Assert-Equal (@(Get-ChildItem -LiteralPath $agyFullCfg -Recurse -File -Force).Count) 28 "v1.7.0(Install): agy full -WithGraphify installs exact 28 files"
        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target agy -ConfigRoot '.\cfg_agy[v1.6]' -WithGraphify | Out-Null
        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target agy -ConfigRoot '.\cfg_agy[v1.6]' -WithGraphify | Out-Null
        $agyGraphCfg = Join-Path $gInstBase 'cfg_agy[v1.6]'
        Assert-Equal ((Get-ChildItem -LiteralPath (Join-Path $agyGraphCfg 'skills') -Directory -Filter 'speckit-*').Count) 5 "v1.7.0(Install): agy -AddonOnly -WithGraphify keeps 5 Plus skills in skills/"
        Assert-True (Test-Path -LiteralPath (Join-Path $agyGraphCfg 'plugins\speckit-graph\plugin.json') -PathType Leaf) "v1.6.0(Install): agy -WithGraphify installs plugins\speckit-graph\plugin.json"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $agyGraphCfg 'plugins\speckit-graph\speckit-graph'))) "v1.6.0(Install): idempotent agy reinstall does NOT nest speckit-graph\speckit-graph"

        # codex, claude, cursor (-AddonOnly -WithGraphify + idempotent reinstall)
        foreach ($tName in @('codex', 'claude', 'cursor')) {
            $relCfg = ".\cfg_${tName}[v1.6]"
            & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target $tName -ConfigRoot $relCfg -WithGraphify | Out-Null
            & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target $tName -ConfigRoot $relCfg -WithGraphify | Out-Null
            $absCfg = Join-Path $gInstBase "cfg_${tName}[v1.6]"
            Assert-Equal ((Get-ChildItem -LiteralPath (Join-Path $absCfg 'skills') -Directory -Filter 'speckit-*').Count) 6 "v1.7.0(Install): $tName -AddonOnly -WithGraphify installs 6 skills (5 Plus + speckit-graph)"
            Assert-True (Test-Path -LiteralPath (Join-Path $absCfg 'skills\speckit-graph\SKILL.md') -PathType Leaf) "v1.6.0(Install): $tName -WithGraphify installs skills\speckit-graph\SKILL.md"
            Assert-True (Test-Path -LiteralPath (Join-Path $absCfg 'skills\speckit-graph\references\graph-protocol.md') -PathType Leaf) "v1.6.0(Install): $tName -WithGraphify installs graph-protocol.md"
            Assert-True (-not (Test-Path -LiteralPath (Join-Path $absCfg 'skills\speckit-graph\speckit-graph'))) "v1.6.0(Install): idempotent $tName reinstall does NOT nest speckit-graph\speckit-graph"
            Assert-True (-not (Test-Path -LiteralPath (Join-Path $absCfg 'plugins\speckit-graph'))) "v1.6.0(Install): $tName does not create plugins\speckit-graph"
        }

        # workspace (-AddonOnly -WithGraphify + idempotent reinstall)
        [void][System.IO.Directory]::CreateDirectory((Join-Path $gInstBase 'ws[v1.6]'))
        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target workspace -WorkspacePath '.\ws[v1.6]' -WithGraphify | Out-Null
        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target workspace -WorkspacePath '.\ws[v1.6]' -WithGraphify | Out-Null
        $wsGraphAbs = Join-Path $gInstBase 'ws[v1.6]'
        Assert-Equal ((Get-ChildItem -LiteralPath (Join-Path $wsGraphAbs '.agents\skills') -Directory -Filter 'speckit-*').Count) 6 "v1.7.0(Install): workspace -AddonOnly -WithGraphify installs 6 skills"
        Assert-True (Test-Path -LiteralPath (Join-Path $wsGraphAbs '.agents\skills\speckit-graph\SKILL.md') -PathType Leaf) "v1.6.0(Install): workspace -WithGraphify installs .agents\skills\speckit-graph\SKILL.md"
        Assert-True (Test-Path -LiteralPath (Join-Path $wsGraphAbs '.agents\skills\speckit-graph\references\graph-protocol.md') -PathType Leaf) "v1.6.0(Install): workspace -WithGraphify installs graph-protocol.md"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $wsGraphAbs '.agents\skills\speckit-graph\speckit-graph'))) "v1.6.0(Install): idempotent workspace reinstall does NOT nest speckit-graph\speckit-graph"
    } finally {
        Pop-Location
    }

    # 6. M2 Regression tests: Defect #1, Defect #2, Gap #3, spaces+brackets, -AddonOnly -WithGraphify temp HOME, PS1-vs-Bash parity
    Write-Host "=== [PS1] v1.6.0 M2: Regression tests (Defect #1/#2, Gap #3, spaces+brackets, temp HOME, PS1/Bash parity) ==="

    # 6a. Defect #1 regression: spec.md / verify in implementation tasks must NOT suppress missing_test; genuine test tasks & 1-char stem isolation
    $def1Dir = Join-Path $TempRoot 'graph_defect1'
    [void][System.IO.Directory]::CreateDirectory($def1Dir)
    $def1Tasks = Join-Path $def1Dir 'tasks_impl.md'
    $def1Finding = @([pscustomobject]@{
        source_ref  = 'impact:test:src/api.py'
        category    = 'missing_test'
        target_file = 'src/api.py'
        caller_file = ''
        summary     = "Add or update automated tests covering 'src/api.py'"
    })
    [System.IO.File]::WriteAllText($def1Tasks, (@(
        '## Phase 1: Core'
        '- [ ] T001 Implement login handler in `src/api.py` per specs/001/spec.md'
        '- [ ] T002 Verify login handler in `src/api.py` per spec.md'
    ) -join "`n") + "`n", $Utf8NoBom)
    $def1ShaBefore = Get-FileSha256Lower -LiteralPath $def1Tasks
    $def1Preview = Update-SpecKitGraphTasks -TasksPath $def1Tasks -Findings $def1Finding
    Assert-Equal $def1Preview.outcome 'preview_ready' "M2(Defect #1): impl task citing specs/001/spec.md and Verify/spec.md does NOT suppress missing_test (preview_ready)"
    Assert-Equal $def1Preview.net_new_count 1 "M2(Defect #1): preview net_new_count is 1"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $def1Tasks) $def1ShaBefore "M2(Defect #1): preview leaves tasks.md unchanged"

    $def1Apply = Update-SpecKitGraphTasks -TasksPath $def1Tasks -Findings $def1Finding -Apply
    Assert-Equal $def1Apply.outcome 'tasks_appended' "M2(Defect #1): -Apply appends missing_test task despite spec.md/Verify impl tasks"
    Assert-Equal $def1Apply.appended_count 1 "M2(Defect #1): appended_count is 1"

    foreach ($genCase in @(
        @{ Name = 'tests/test_api.py'; Line = '- [ ] T010 Add tests in tests/test_api.py' },
        @{ Name = 'api_test.py';       Line = '- [ ] T010 Add root test api_test.py' },
        @{ Name = 'tests/verify_api.sh'; Line = '- [ ] T010 Add verification script tests/verify_api.sh' },
        @{ Name = 'pytest unit tests'; Line = '- [ ] T010 Add pytest unit tests for `src/api.py`' }
    )) {
        $genPath = Join-Path $def1Dir 'tasks_genuine.md'
        [System.IO.File]::WriteAllText($genPath, "## Phase 1: Tests`n$($genCase.Line)`n", $Utf8NoBom)
        $genRes = Update-SpecKitGraphTasks -TasksPath $genPath -Findings $def1Finding -Apply
        Assert-Equal $genRes.outcome 'open_tasks_pending' "M2(Defect #1): genuine test task ($($genCase.Name)) suppresses missing_test"
        Assert-Equal ($genRes.covering_open_tasks -join ',') 'T010' "M2(Defect #1): genuine test task ($($genCase.Name)) reports covering T010"
    }

    # 1-char stem isolation in Update-SpecKitGraphTasks (src/a.py)
    $stem1Finding = @([pscustomobject]@{
        source_ref  = 'impact:test:src/a.py'
        category    = 'missing_test'
        target_file = 'src/a.py'
        caller_file = ''
        summary     = "Add or update automated tests covering 'src/a.py'"
    })
    foreach ($bad1 in @('tests/test_ab.py', 'tests/ba_test.py')) {
        $p1 = Join-Path $def1Dir 'tasks_1char_bad.md'
        [System.IO.File]::WriteAllText($p1, "## Phase 1: Tests`n- [ ] T010 Add tests in $bad1`n", $Utf8NoBom)
        $r1 = Update-SpecKitGraphTasks -TasksPath $p1 -Findings $stem1Finding
        Assert-Equal $r1.outcome 'preview_ready' "M2(Defect #1 1-char): $bad1 must NOT falsely cover src/a.py"
    }
    foreach ($good1 in @('tests/test_a.py', 'a_test.py')) {
        $p1g = Join-Path $def1Dir 'tasks_1char_good.md'
        [System.IO.File]::WriteAllText($p1g, "## Phase 1: Tests`n- [ ] T010 Add tests in $good1`n", $Utf8NoBom)
        $r1g = Update-SpecKitGraphTasks -TasksPath $p1g -Findings $stem1Finding -Apply
        Assert-Equal $r1g.outcome 'open_tasks_pending' "M2(Defect #1 1-char): $good1 DOES cover src/a.py"
    }

    # 6b. Defect #2 regression: file:line with trailing punctuation preserved in Get-SpecKitGraphExtractedPaths & Invoke-SpecKitGraphLocalImpact
    $def2Dir = Join-Path $TempRoot 'graph_defect2_gap3'
    foreach ($sub in @('src', 'tests', 'specs\001-reg', 'graphify-out')) {
        [void][System.IO.Directory]::CreateDirectory((Join-Path $def2Dir $sub))
    }
    foreach ($cf in @('src\auth.py', 'src\api.py', 'src\id.py', 'src\b.py', 'src\a.py', 'tests\test_id.py', 'tests\test_validation.py', 'tests\test_identity.py', 'tests\test_a.py', 'tests\test_ab.py', 'tests\ba_test.py')) {
        [System.IO.File]::WriteAllText((Join-Path $def2Dir $cf), "x = 1`n", $Utf8NoBom)
    }
    $regGraphObj = [ordered]@{
        nodes = @(
            [ordered]@{ id = 'n_auth'; label = 'auth_fn()'; source_file = 'src/auth.py'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_api'; label = 'api_fn()'; source_file = 'src/api.py'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_id'; label = 'get_id()'; source_file = 'src/id.py'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_b'; label = 'b_fn()'; source_file = 'src/b.py'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_a'; label = 'a_fn()'; source_file = 'src/a.py'; source_location = 'L1'; file_type = 'code' }
        )
        edges = @()
    }
    $regGraphPath = Join-Path $def2Dir 'graphify-out\graph.json'
    [System.IO.File]::WriteAllText($regGraphPath, (($regGraphObj | ConvertTo-Json -Depth 8) -replace "`r`n", "`n"), $Utf8NoBom)

    $codeSet = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
    foreach ($gf in @('src/auth.py', 'src/api.py', 'src/id.py', 'src/b.py', 'src/a.py')) { [void]$codeSet.Add($gf) }
    $directExtracted = @(Get-SpecKitGraphExtractedPaths -Text 'Review `src/auth.py:10`, src/api.py:L20., (src/id.py:10-20), "src/b.py:3";' -GraphCodeFiles $codeSet -RepoFull $def2Dir)
    [System.Array]::Sort($directExtracted, [System.StringComparer]::Ordinal)
    Assert-Equal ($directExtracted -join ',') 'src/api.py,src/auth.py,src/b.py,src/id.py' "M2(Defect #2): Get-SpecKitGraphExtractedPaths preserves punctuated file:line citations"

    $def2TasksPath = Join-Path $def2Dir 'specs\001-reg\tasks_def2.md'
    [System.IO.File]::WriteAllText($def2TasksPath, "## Phase 1: Core`n- [ ] T001 Touch ``src/auth.py:10``, src/api.py:L20., (src/id.py:10-20), `"src/b.py:3`";`n", $Utf8NoBom)
    $def2Impact = Invoke-SpecKitGraphLocalImpact -GraphPath $regGraphPath -TasksPath $def2TasksPath -RepoRoot $def2Dir
    Assert-Equal ($def2Impact.target_files -join ',') 'src/api.py,src/auth.py,src/b.py,src/id.py' "M2(Defect #2): Invoke-SpecKitGraphLocalImpact preserves punctuated file:line citations in target_files"

    # 6c. Gap #3 regression: short-stem paired test isolation (src/id.py vs tests/test_validation.py / tests/test_identity.py vs tests/test_id.py; src/a.py vs test_ab / ba_test vs test_a)
    $gap3FalseTasks = Join-Path $def2Dir 'specs\001-reg\tasks_gap3_false.md'
    [System.IO.File]::WriteAllText($gap3FalseTasks, (@(
        '## Phase 1: Core'
        '- [ ] T001 Update `src/id.py` and `src/a.py`'
        '- [ ] T002 Run `tests/test_validation.py`, `tests/test_identity.py`, `tests/test_ab.py`, and `tests/ba_test.py`'
    ) -join "`n") + "`n", $Utf8NoBom)
    $gap3FalseImp = Invoke-SpecKitGraphLocalImpact -GraphPath $regGraphPath -TasksPath $gap3FalseTasks -RepoRoot $def2Dir
    Assert-Equal (($gap3FalseImp.missing_tests | ForEach-Object { $_.target_file }) -join ',') 'src/a.py,src/id.py' "M2(Gap #3): unrelated tests (test_validation, test_identity, test_ab, ba_test) do NOT falsely cover src/id.py or src/a.py"

    $gap3TrueTasks = Join-Path $def2Dir 'specs\001-reg\tasks_gap3_true.md'
    [System.IO.File]::WriteAllText($gap3TrueTasks, (@(
        '## Phase 1: Core'
        '- [ ] T001 Update `src/id.py` and `src/a.py`'
        '- [ ] T002 Add `tests/test_id.py` and `tests/test_a.py`'
    ) -join "`n") + "`n", $Utf8NoBom)
    $gap3TrueImp = Invoke-SpecKitGraphLocalImpact -GraphPath $regGraphPath -TasksPath $gap3TrueTasks -RepoRoot $def2Dir
    Assert-Equal @($gap3TrueImp.missing_tests).Count 0 "M2(Gap #3): genuine tests/test_id.py and tests/test_a.py DO cover src/id.py and src/a.py"

    # 6c-ext. Gate 2 Regression tests: Markdown links & #L fragments + src/[id].tsx, uppercase canonicalization, spec/ parity, and links:[] + edges:[...] fallback
    $g2Dir = Join-Path $TempRoot 'graph_gate2[v1.6]'
    foreach ($sub in @('src', 'spec', 'specs\001-g2', 'graphify-out')) {
        [void][System.IO.Directory]::CreateDirectory((Join-Path $g2Dir $sub))
    }
    foreach ($cf in @('src\api.py', 'src\caller.py', 'src\[id].tsx', 'src\foo.rb', 'spec\foo.rb')) {
        [System.IO.File]::WriteAllText((Join-Path $g2Dir $cf), "x = 1`n", $Utf8NoBom)
    }
    [System.IO.File]::WriteAllText((Join-Path $g2Dir 'specs\001-g2\spec.md'), "# Spec`n", $Utf8NoBom)
    $g2GraphObj = [ordered]@{
        nodes = @(
            [ordered]@{ id = 'n_api'; label = 'handle_login()'; source_file = 'src/api.py'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_caller'; label = 'call_login()'; source_file = 'src/caller.py'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_idtsx'; label = 'IdPage()'; source_file = 'src/[id].tsx'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_foo'; label = 'foo_fn()'; source_file = 'src/foo.rb'; source_location = 'L1'; file_type = 'code' }
        )
        links = @()
        edges = @(
            [ordered]@{ source = 'n_caller'; target = 'n_api'; relation = 'calls'; source_location = 'L1' }
        )
    }
    $g2GraphPath = Join-Path $g2Dir 'graphify-out\graph.json'
    [System.IO.File]::WriteAllText($g2GraphPath, (($g2GraphObj | ConvertTo-Json -Depth 8) -replace "`r`n", "`n"), $Utf8NoBom)

    # Gate 2(5): "links": [] + "edges": [...] fallback
    $g2Scout = Invoke-SpecKitGraphLocalScout -GraphPath $g2GraphPath -RepoRoot $g2Dir
    Assert-Equal $g2Scout.edge_count 1 "Gate 2(5): links:[] falls back to populated edges[] (edge_count=1)"
    $g2ApiSym = @($g2Scout.reusable_symbols | Where-Object { $_.file -eq 'src/api.py' })[0]
    Assert-Equal $g2ApiSym.in_degree 1 "Gate 2(5): links:[] + edges[] computes handle_login() in_degree=1"

    # Gate 2(2): Markdown links & #L... fragments + src/[id].tsx preservation
    $g2Set = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::Ordinal)
    foreach ($gf in @('src/api.py', 'src/[id].tsx', 'src/foo.rb')) { [void]$g2Set.Add($gf) }
    $g2Ext = @(Get-SpecKitGraphExtractedPaths -Text 'Update [src/api.py](src/api.py), [src/api.py:42](src/api.py#L42), [login](src/api.py#L10-L20), and src/[id].tsx' -GraphCodeFiles $g2Set -RepoFull $g2Dir)
    [System.Array]::Sort($g2Ext, [System.StringComparer]::Ordinal)
    Assert-Equal ($g2Ext -join ',') 'src/[id].tsx,src/api.py' "Gate 2(2): Get-SpecKitGraphExtractedPaths extracts markdown links, #L fragments, and src/[id].tsx cleanly"

    $g2MdTasks = Join-Path $g2Dir 'specs\001-g2\tasks_mdlinks.md'
    [System.IO.File]::WriteAllText($g2MdTasks, "## Phase 1: Core`n- [ ] T001 Edit [src/api.py](src/api.py), [src/api.py:42](src/api.py#L42), [login](src/api.py#L10-L20), and src/[id].tsx`n", $Utf8NoBom)
    $g2MdImp = Invoke-SpecKitGraphLocalImpact -GraphPath $g2GraphPath -TasksPath $g2MdTasks -RepoRoot $g2Dir
    Assert-Equal ($g2MdImp.target_files -join ',') 'src/[id].tsx,src/api.py' "Gate 2(2): local_impact preserves src/[id].tsx and src/api.py from markdown links/#L fragments"
    Assert-Equal $g2MdImp.unaddressed_callers[0].caller_file 'src/caller.py' "Gate 2(2+5): local_impact surfaces src/caller.py via edges[] fallback"

    # Gate 2(3): Uppercase path canonicalization (SRC/API.PY -> src/api.py) in tasks.md and TargetPaths
    $g2UpperTasks = Join-Path $g2Dir 'specs\001-g2\tasks_upper.md'
    [System.IO.File]::WriteAllText($g2UpperTasks, "## Phase 1: Core`n- [ ] T001 Update SRC/API.PY`n", $Utf8NoBom)
    $g2UpperImp = Invoke-SpecKitGraphLocalImpact -GraphPath $g2GraphPath -TasksPath $g2UpperTasks -RepoRoot $g2Dir
    Assert-Equal ($g2UpperImp.target_files -join ',') 'src/api.py' "Gate 2(3): SRC/API.PY in tasks.md canonicalizes to src/api.py"
    Assert-Equal $g2UpperImp.unaddressed_callers[0].caller_file 'src/caller.py' "Gate 2(3): SRC/API.PY in tasks.md detects unaddressed caller src/caller.py"
    $g2UpperParamImp = Invoke-SpecKitGraphLocalImpact -GraphPath $g2GraphPath -TargetPaths @('SRC/API.PY') -RepoRoot $g2Dir
    Assert-Equal ($g2UpperParamImp.target_files -join ',') 'src/api.py' "Gate 2(3): SRC/API.PY in -TargetPaths canonicalizes to src/api.py"
    Assert-Equal $g2UpperParamImp.unaddressed_callers[0].caller_file 'src/caller.py' "Gate 2(3): SRC/API.PY in -TargetPaths detects unaddressed caller src/caller.py"

    # Gate 2(4): spec/ directory parity (spec/foo.rb suppresses missing_test; specs/001/spec.md & spec.md do NOT)
    $fooFinding = @([pscustomobject]@{
        source_ref  = 'impact:test:src/foo.rb'
        category    = 'missing_test'
        target_file = 'src/foo.rb'
        caller_file = ''
        summary     = "Add or update automated tests covering 'src/foo.rb'"
    })
    $g2SpecOk = Join-Path $g2Dir 'specs\001-g2\tasks_spec_ok.md'
    [System.IO.File]::WriteAllText($g2SpecOk, "## Phase 1: Tests`n- [ ] T010 Add spec/foo.rb`n", $Utf8NoBom)
    $g2SpecOkRes = Update-SpecKitGraphTasks -TasksPath $g2SpecOk -Findings $fooFinding
    Assert-Equal $g2SpecOkRes.outcome 'open_tasks_pending' "Gate 2(4): spec/foo.rb suppresses missing_test (open_tasks_pending)"
    Assert-Equal ($g2SpecOkRes.covering_open_tasks -join ',') 'T010' "Gate 2(4): spec/foo.rb reports covering T010"

    foreach ($nonSpecCase in @('specs/001/spec.md', 'spec.md')) {
        $g2SpecBad = Join-Path $g2Dir 'specs\001-g2\tasks_spec_bad.md'
        [System.IO.File]::WriteAllText($g2SpecBad, "## Phase 1: Core`n- [ ] T010 Implement src/foo.rb per $nonSpecCase`n", $Utf8NoBom)
        $g2SpecBadRes = Update-SpecKitGraphTasks -TasksPath $g2SpecBad -Findings $fooFinding
        Assert-Equal $g2SpecBadRes.outcome 'preview_ready' "Gate 2(4): $nonSpecCase does NOT suppress missing_test (preview_ready)"
    }
    $g2SpecImpTasks = Join-Path $g2Dir 'specs\001-g2\tasks_spec_imp.md'
    [System.IO.File]::WriteAllText($g2SpecImpTasks, "## Phase 1: Core`n- [ ] T001 Implement src/foo.rb`n- [ ] T002 Add spec/foo.rb`n", $Utf8NoBom)
    $g2SpecImp = Invoke-SpecKitGraphLocalImpact -GraphPath $g2GraphPath -TasksPath $g2SpecImpTasks -RepoRoot $g2Dir
    Assert-Equal @($g2SpecImp.missing_tests).Count 0 "Gate 2(4): spec/foo.rb is recognized as paired test in local_impact"

    # 6d. Space + bracket path fixture ('my proj[v1.6]') across scout, impact, apply_tasks, and install.ps1 -WithGraphify
    $spBrDir = Join-Path $TempRoot 'my proj[v1.6]'
    foreach ($sub in @('src', 'tests', 'specs\001-sp', 'graphify-out')) {
        [void][System.IO.Directory]::CreateDirectory((Join-Path $spBrDir $sub))
    }
    [System.IO.File]::WriteAllText((Join-Path $spBrDir 'src\core.py'), "def core_fn(): return 1`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $spBrDir 'src\caller.py'), "def caller_fn(): return core_fn()`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $spBrDir 'tests\test_core.py'), "def test_core(): assert True`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $spBrDir 'specs\001-sp\plan.md'), "# Plan`nUpdate ``src/core.py``.`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $spBrDir 'specs\001-sp\tasks.md'), "## Phase 1: Core`n- [ ] T001 Harden ``src/core.py```n", $Utf8NoBom)
    Push-Location -LiteralPath $spBrDir
    try {
        Invoke-GitQuiet @('init', '-b', 'main')
        Invoke-GitQuiet @('config', 'user.name', 'SpecKit Test')
        Invoke-GitQuiet @('config', 'user.email', 'test@example.com')
        Invoke-GitQuiet @('add', 'src', 'tests', 'specs/001-sp/plan.md', 'specs/001-sp/tasks.md')
        Invoke-GitQuiet @('commit', '-m', 'sp br init')
        $spBrSha = (& git rev-parse HEAD).Trim()
        $spBrGraph = [ordered]@{
            built_at_commit = $spBrSha
            nodes = @(
                [ordered]@{ id = 'n_core'; label = 'core_fn()'; source_file = 'src/core.py'; source_location = 'L1'; file_type = 'code' }
                [ordered]@{ id = 'n_caller'; label = 'caller_fn()'; source_file = 'src/caller.py'; source_location = 'L1'; file_type = 'code' }
                [ordered]@{ id = 'n_tcore'; label = 'test_core()'; source_file = 'tests/test_core.py'; source_location = 'L1'; file_type = 'code' }
            )
            links = @(
                [ordered]@{ source = 'n_caller'; target = 'n_core'; relation = 'calls'; source_location = 'L1' }
                [ordered]@{ source = 'n_tcore'; target = 'n_core'; relation = 'calls'; source_location = 'L1' }
            )
        }
        [System.IO.File]::WriteAllText((Join-Path $spBrDir 'graphify-out\graph.json'), (($spBrGraph | ConvertTo-Json -Depth 8) -replace "`r`n", "`n"), $Utf8NoBom)

        Assert-Equal (Resolve-SpecKitGraphMode -FeatureDir 'specs/001-sp') 'impact' "M2(Space+Bracket): Resolve-SpecKitGraphMode returns impact"
        $spScout = Invoke-SpecKitGraphLocalScout -GraphPath 'graphify-out/graph.json' -RepoRoot '.' -Query 'core' -OutputMarkdownPath 'specs/001-sp/graph-context.md'
        Assert-Equal $spScout.backend 'local_graph_json' "M2(Space+Bracket): scout succeeds in 'my proj[v1.6]'"
        Assert-True (Test-Path -LiteralPath (Join-Path $spBrDir 'specs\001-sp\graph-context.md') -PathType Leaf) "M2(Space+Bracket): graph-context.md written"
        $spImp = Invoke-SpecKitGraphLocalImpact -GraphPath 'graphify-out/graph.json' -TasksPath 'specs/001-sp/tasks.md' -PlanPath 'specs/001-sp/plan.md' -RepoRoot '.' -OutputMarkdownPath 'specs/001-sp/impact-report.md'
        Assert-Equal $spImp.unaddressed_callers[0].caller_file 'src/caller.py' "M2(Space+Bracket): impact detects caller in 'my proj[v1.6]'"
        Assert-True (Test-Path -LiteralPath (Join-Path $spBrDir 'specs\001-sp\impact-report.md') -PathType Leaf) "M2(Space+Bracket): impact-report.md written"
        $spApply = Update-SpecKitGraphTasks -TasksPath 'specs/001-sp/tasks.md' -Findings $spImp.recommended_findings -Apply
        Assert-Equal $spApply.outcome 'tasks_appended' "M2(Space+Bracket): apply_tasks appends in 'my proj[v1.6]'"

        & (Join-Path $RepoRoot 'install.ps1') -Target antigravity -ConfigRoot '.\my cfg[v1.6]' -WithGraphify | Out-Null
        Assert-True (Test-Path -LiteralPath (Join-Path $spBrDir 'my cfg[v1.6]\plugins\speckit-graph\plugin.json') -PathType Leaf) "M2(Space+Bracket): install.ps1 -WithGraphify installs plugin under 'my proj[v1.6]'"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $spBrDir 'my cfg[v1.6]\plugins\speckit-graph\mcp_config.json'))) "M2(Space+Bracket): mcp_config.json absent"
        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target workspace -WorkspacePath '.\my ws[v1.6]' -WithGraphify | Out-Null
        Assert-True (Test-Path -LiteralPath (Join-Path $spBrDir 'my ws[v1.6]\.agents\skills\speckit-graph\SKILL.md') -PathType Leaf) "M2(Space+Bracket): install.ps1 workspace -WithGraphify installs skill under 'my proj[v1.6]'"
    } finally {
        Pop-Location
    }

    # 6e. -AddonOnly -WithGraphify -Target antigravity in temp HOME (without -ConfigRoot)
    $tempHomeAg = Join-Path $TempRoot 'temp home[ag]'
    $tempHomeCfg = Join-Path $tempHomeAg '.gemini\config'
    [void][System.IO.Directory]::CreateDirectory((Join-Path $tempHomeCfg 'skills\speckit-specify'))
    [System.IO.File]::WriteAllText((Join-Path $tempHomeCfg 'skills\speckit-specify\SKILL.md'), "CORE_HOME_KEEP`n", $Utf8NoBom)
    $savedEnvHome = $env:HOME
    try {
        $env:HOME = $tempHomeAg
        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -WithGraphify -Target antigravity | Out-Null
    } finally {
        $env:HOME = $savedEnvHome
    }
    Assert-Equal ([System.IO.File]::ReadAllText((Join-Path $tempHomeCfg 'skills\speckit-specify\SKILL.md'), $Utf8NoBom)) "CORE_HOME_KEEP`n" "M2(TempHome): -AddonOnly -WithGraphify -Target antigravity preserves existing core skill"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $tempHomeCfg 'skills\speckit-analyze'))) "M2(TempHome): -AddonOnly skips installing core skills"
    Assert-Equal ((Get-ChildItem -LiteralPath (Join-Path $tempHomeCfg 'skills') -Directory -Filter 'speckit-*').Count) 6 "M2(TempHome): 1 preserved core + 5 Plus skills in skills/"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $tempHomeCfg 'skills\speckit-graph'))) "M2(TempHome): does not duplicate skills\speckit-graph"
    Assert-True (Test-Path -LiteralPath (Join-Path $tempHomeCfg 'plugins\speckit-bridge\plugin.json') -PathType Leaf) "M2(TempHome): installs plugins\speckit-bridge"
    Assert-True (Test-Path -LiteralPath (Join-Path $tempHomeCfg 'plugins\speckit-graph\plugin.json') -PathType Leaf) "M2(TempHome): installs plugins\speckit-graph"
    Assert-True (Test-Path -LiteralPath (Join-Path $tempHomeCfg 'plugins\speckit-graph\skills\speckit-graph\SKILL.md') -PathType Leaf) "M2(TempHome): installs plugins\speckit-graph SKILL.md"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $tempHomeCfg 'plugins\speckit-graph\mcp_config.json'))) "M2(TempHome): mcp_config.json absent"

    # 6f. Direct PS1-vs-Bash JSON & Markdown parity assertion on identical fixture
    $parDir = Join-Path $TempRoot 'graph_parity[v1.6]'
    foreach ($sub in @('src', 'tests', 'specs\001-par', 'graphify-out')) {
        [void][System.IO.Directory]::CreateDirectory((Join-Path $parDir $sub))
    }
    [System.IO.File]::WriteAllText((Join-Path $parDir 'src\auth.py'), "def verify_token(): return True`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $parDir 'src\api.py'), "def handle_login(): return verify_token()`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $parDir 'src\cli.py'), "def run_cli(): return verify_token()`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $parDir 'tests\test_auth.py'), "def test_v(): assert True`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $parDir 'specs\001-par\plan.md'), "# Plan`nTouchpoints: ``src/auth.py``, src/api.py:L1.`n", $Utf8NoBom)
    $parTasksInit = (@(
        '## Phase 1: Setup'
        '- [X] T001 Completed prior task'
        ''
        '## Phase 2: Core'
        '- [ ] T002 [P] Update `src/auth.py`'
        '- [ ] T003 [P] Implement `src/api.py` per specs/001-par/spec.md'
    ) -join "`n") + "`n"
    $parTasksFile = Join-Path $parDir 'specs\001-par\tasks.md'
    [System.IO.File]::WriteAllText($parTasksFile, $parTasksInit, $Utf8NoBom)
    Push-Location -LiteralPath $parDir
    try {
        Invoke-GitQuiet @('init', '-b', 'main')
        Invoke-GitQuiet @('config', 'user.name', 'SpecKit Test')
        Invoke-GitQuiet @('config', 'user.email', 'test@example.com')
        Invoke-GitQuiet @('config', 'core.autocrlf', 'false')
        Invoke-GitQuiet @('add', 'src', 'tests', 'specs/001-par/plan.md', 'specs/001-par/tasks.md')
        Invoke-GitQuiet @('commit', '-m', 'parity base')
        $parBaseSha = (& git rev-parse HEAD).Trim()
        [System.IO.File]::WriteAllText((Join-Path $parDir 'src\auth.py'), "def verify_token(): return 2`n", $Utf8NoBom)
        Invoke-GitQuiet @('add', 'src/auth.py')
        Invoke-GitQuiet @('commit', '-m', 'parity drift')
    } finally {
        Pop-Location
    }
    $parGraphObj = [ordered]@{
        built_at_commit = $parBaseSha
        nodes = @(
            [ordered]@{ id = 'f_auth'; label = 'auth.py'; source_file = 'src/auth.py'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_verify'; label = 'verify_token()'; source_file = 'src/auth.py'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_login'; label = 'handle_login()'; source_file = 'src/api.py'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_cli'; label = 'run_cli()'; source_file = 'src/cli.py'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_tauth'; label = 'test_v()'; source_file = 'tests/test_auth.py'; source_location = 'L1'; file_type = 'code' }
        )
        links = @(
            [ordered]@{ source = 'f_auth'; target = 'n_verify'; relation = 'defines' }
            [ordered]@{ source = 'n_login'; target = 'n_verify'; relation = 'calls'; source_location = 'L1' }
            [ordered]@{ source = 'n_cli'; target = 'n_verify'; relation = 'calls'; source_location = 'L1' }
            [ordered]@{ source = 'n_tauth'; target = 'n_verify'; relation = 'calls'; source_location = 'L1' }
        )
    }
    $parGraphPath = Join-Path $parDir 'graphify-out\graph.json'
    [System.IO.File]::WriteAllText($parGraphPath, (($parGraphObj | ConvertTo-Json -Depth 8) -replace "`r`n", "`n"), $Utf8NoBom)

    $parCtxFile = Join-Path $parDir 'specs\001-par\graph-context.md'
    $parImpFile = Join-Path $parDir 'specs\001-par\impact-report.md'
    Push-Location -LiteralPath $parDir
    try {
        $psParScout = Invoke-SpecKitGraphLocalScout -GraphPath 'graphify-out/graph.json' -RepoRoot '.' -Query 'auth token' -FeatureTopic 'Parity' -BoundFeature 'specs/001-par' -OutputMarkdownPath 'specs/001-par/graph-context.md'
        $psParImpact = Invoke-SpecKitGraphLocalImpact -GraphPath 'graphify-out/graph.json' -TasksPath 'specs/001-par/tasks.md' -PlanPath 'specs/001-par/plan.md' -RepoRoot '.' -OutputMarkdownPath 'specs/001-par/impact-report.md'
        $psParApply = Update-SpecKitGraphTasks -TasksPath 'specs/001-par/tasks.md' -Findings $psParImpact.recommended_findings -Apply
    } finally {
        Pop-Location
    }
    $psCtxText = [System.IO.File]::ReadAllText($parCtxFile, $Utf8NoBom)
    $psImpText = [System.IO.File]::ReadAllText($parImpFile, $Utf8NoBom)
    $psTasksText = [System.IO.File]::ReadAllText($parTasksFile, $Utf8NoBom)

    # 6f-adv. AUD-007, AUD-008, AUD-030: Adversarial local_impact & Update-SpecKitGraphTasks tests
    Write-Host "=== [PS1] AUD-007/008/030: Adversarial local_impact, dedup, nested links, :line:col & [P] formats ==="
    $advDir = Join-Path $TempRoot 'graph_adv[v1.6.3]'
    foreach ($sub in @('src\v1', 'src\v2', 'src\routes', 'tests\v1', 'specs\001-adv', 'graphify-out')) {
        [void][System.IO.Directory]::CreateDirectory((Join-Path $advDir $sub))
    }
    foreach ($af in @('src\api.py', 'src\auth.py', 'src\cli.py', 'src\worker.py', 'src\v1\auth.py', 'src\v2\auth.py', 'src\routes\index.ts', 'src\[id].tsx', 'tests\test_api.py', 'tests\v1\test_auth.py')) {
        [System.IO.File]::WriteAllText((Join-Path $advDir $af), "x = 1`n", $Utf8NoBom)
    }
    $advGraphObj = [ordered]@{
        nodes = @(
            [ordered]@{ id = 'n_api'; label = 'handle_api()'; source_file = 'src/api.py'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_auth'; label = 'verify_auth()'; source_file = 'src/auth.py'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_cli'; label = 'run_cli()'; source_file = 'src/cli.py'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_worker'; label = 'run_worker()'; source_file = 'src/worker.py'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_v1auth'; label = 'v1_auth()'; source_file = 'src/v1/auth.py'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_v2auth'; label = 'v2_auth()'; source_file = 'src/v2/auth.py'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_idx'; label = 'index_route()'; source_file = 'src/routes/index.ts'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_idtsx'; label = 'IdPage()'; source_file = 'src/[id].tsx'; source_location = 'L1'; file_type = 'code' }
        )
        links = @(
            [ordered]@{ source = 'n_cli'; target = 'n_auth'; relation = 'calls'; source_location = 'L5' }
            [ordered]@{ source = 'n_worker'; target = 'n_auth'; relation = 'calls'; source_location = 'L6' }
            [ordered]@{ source = 'n_api'; target = 'n_auth'; relation = 'calls'; source_location = 'L7' }
        )
    }
    $advGraphPath = Join-Path $advDir 'graphify-out\graph.json'
    [System.IO.File]::WriteAllText($advGraphPath, (($advGraphObj | ConvertTo-Json -Depth 8) -replace "`r`n", "`n"), $Utf8NoBom)

    # AUD-007: Completed [X] test task & non-task prose note do NOT suppress missing_tests,
    # while `- [X] T001 Review addressed caller src/worker.py` STILL marks src/worker.py addressed!
    $advTasks7 = Join-Path $advDir 'specs\001-adv\tasks_aud007.md'
    [System.IO.File]::WriteAllText($advTasks7, (@(
        '## Phase 1: Prior'
        '- [X] T001 Add `tests/test_api.py` and review addressed caller `src/worker.py`'
        '> Note: `tests/test_api.py` is deferred until follow-up.'
        ''
        '## Phase 2: Active'
        '- [ ] [P] T002 Refactor `src/api.py:10:5` and `[src/[id].tsx](src/[id].tsx#L12)`'
        '- [ ] T003 [P][US1] Harden `src/auth.py:L12:3-L20:8`'
    ) -join "`n") + "`n", $Utf8NoBom)
    $advImp7 = Invoke-SpecKitGraphLocalImpact -GraphPath $advGraphPath -TasksPath $advTasks7 -RepoRoot $advDir
    Assert-Equal ($advImp7.target_files -join ',') 'src/[id].tsx,src/api.py,src/auth.py' "AUD-030: extracts nested [src/[id].tsx](src/[id].tsx#L12) and :line:col citations cleanly"
    Assert-Equal (($advImp7.missing_tests | ForEach-Object { $_.target_file }) -join ',') 'src/[id].tsx,src/api.py,src/auth.py' "AUD-007: completed [X] test task and non-task prose note do NOT suppress missing_tests for src/api.py"
    Assert-Equal (($advImp7.unaddressed_callers | ForEach-Object { $_.caller_file }) -join ',') 'src/cli.py' "AUD-007: completed [X] Review addressed caller src/worker.py still marks src/worker.py addressed while flagging src/cli.py"
    $advCol7 = ($advImp7.parallel_collisions | ForEach-Object { "$($_.task_a)<->$($_.task_b):$($_.relation)" }) -join ','
    Assert-Equal $advCol7 'T002<->T003:calls' "AUD-030: detects parallel collision between '- [ ] [P] T002' and '- [ ] T003 [P][US1]'"

    # AUD-008: Cross-dir same-stem (v1 vs v2), generic stem prose ('search index'), negated test ('no tests yet'), and caller-only unrelated task
    $advTasks8 = Join-Path $advDir 'specs\001-adv\tasks_aud008.md'
    [System.IO.File]::WriteAllText($advTasks8, (@(
        '## Phase 1: Core'
        '- [ ] T010 Add unit tests for `src/v1/auth.py`'
        '- [ ] T011 Update `src/v2/auth.py` token signing'
        '- [ ] T012 Add tests for search index behavior'
        '- [ ] T013 Refactor `src/routes/index.ts` routing'
        '- [ ] T014 Implement `src/auth.py` (no tests yet)'
        '- [ ] T015 Format logging messages in `src/cli.py`'
    ) -join "`n") + "`n", $Utf8NoBom)
    $advImp8 = Invoke-SpecKitGraphLocalImpact -GraphPath $advGraphPath -TasksPath $advTasks8 -RepoRoot $advDir
    $advMiss8 = @($advImp8.missing_tests | ForEach-Object { $_.target_file })
    Assert-True ($advMiss8 -contains 'src/v2/auth.py') "AUD-008(local_impact): src/v1/auth.py tests do NOT suppress missing_tests for src/v2/auth.py"
    Assert-True ($advMiss8 -contains 'src/routes/index.ts') "AUD-008(local_impact): 'search index' does NOT suppress missing_tests for src/routes/index.ts"
    Assert-True ($advMiss8 -contains 'src/auth.py') "AUD-008(local_impact): '(no tests yet)' does NOT suppress missing_tests for src/auth.py"

    # Also verify explicit tests/v1/test_auth.py covers src/v1/auth.py without suppressing src/v2/auth.py
    $advTasks8V1 = Join-Path $advDir 'specs\001-adv\tasks_aud008_v1.md'
    [System.IO.File]::WriteAllText($advTasks8V1, (@(
        '## Phase 1: Core'
        '- [ ] T010 Add unit tests for `src/v1/auth.py` in `tests/v1/test_auth.py`'
        '- [ ] T011 Update `src/v2/auth.py` token signing'
    ) -join "`n") + "`n", $Utf8NoBom)
    $advImp8V1 = Invoke-SpecKitGraphLocalImpact -GraphPath $advGraphPath -TasksPath $advTasks8V1 -RepoRoot $advDir
    $advMiss8V1 = @($advImp8V1.missing_tests | ForEach-Object { $_.target_file })
    Assert-True ($advMiss8V1 -notcontains 'src/v1/auth.py') "AUD-008(local_impact): tests/v1/test_auth.py DOES cover src/v1/auth.py"
    Assert-True ($advMiss8V1 -contains 'src/v2/auth.py') "AUD-008(local_impact): tests/v1/test_auth.py does NOT suppress missing_tests for src/v2/auth.py"

    $advFindings8 = @(
        [pscustomobject]@{ source_ref = 'impact:test:src/v2/auth.py'; category = 'missing_test'; target_file = 'src/v2/auth.py'; caller_file = ''; summary = "Add tests for 'src/v2/auth.py'" },
        [pscustomobject]@{ source_ref = 'impact:test:src/routes/index.ts'; category = 'missing_test'; target_file = 'src/routes/index.ts'; caller_file = ''; summary = "Add tests for 'src/routes/index.ts'" },
        [pscustomobject]@{ source_ref = 'impact:test:src/auth.py'; category = 'missing_test'; target_file = 'src/auth.py'; caller_file = ''; summary = "Add tests for 'src/auth.py'" },
        [pscustomobject]@{ source_ref = 'impact:caller:src/cli.py->src/auth.py'; category = 'unaddressed_caller'; target_file = 'src/auth.py'; caller_file = 'src/cli.py'; summary = "Verify caller 'src/cli.py' for 'src/auth.py'" }
    )
    $advPrev8 = Update-SpecKitGraphTasks -TasksPath $advTasks8 -Findings $advFindings8
    Assert-Equal $advPrev8.outcome 'preview_ready' "AUD-008(apply): adversarial tasks do not falsely suppress findings"
    Assert-Equal $advPrev8.net_new_count 4 "AUD-008(apply): all 4 adversarial findings remain net-new (v1!=v2, search index!=index.ts, no tests yet, unrelated cli.py edit)"
    # Verify genuine caller task DOES suppress unaddressed_caller
    $advTasks8Covered = Join-Path $advDir 'specs\001-adv\tasks_aud008_cov.md'
    [System.IO.File]::WriteAllText($advTasks8Covered, "## Phase 1: Core`n- [ ] T020 Update call site in ``src/cli.py`` for ``src/auth.py`` contract change`n", $Utf8NoBom)
    $advCovRes = Update-SpecKitGraphTasks -TasksPath $advTasks8Covered -Findings @($advFindings8[3])
    Assert-Equal $advCovRes.outcome 'open_tasks_pending' "AUD-008(apply): genuine caller task mentioning caller+target suppresses unaddressed_caller"
    Assert-Equal ($advCovRes.covering_open_tasks -join ',') 'T020' "AUD-008(apply): reports covering open task T020"

    # NEW-003: Caller refactor & negated test gerund regression checks (PS1)
    $new3TasksDir = Join-Path $advDir 'specs\001-adv'
    $n3RefOnly = Join-Path $new3TasksDir 'tasks_new003_ref_only.md'
    [System.IO.File]::WriteAllText($n3RefOnly, "## Phase 1: Core`n- [ ] T015 Refactor ``src/cli.py```n", $Utf8NoBom)
    $n3RefOnlyRes = Update-SpecKitGraphTasks -TasksPath $n3RefOnly -Findings @($advFindings8[3])
    Assert-Equal $n3RefOnlyRes.outcome 'preview_ready' "NEW-003(PS1): 'Refactor src/cli.py' does NOT suppress impact:caller:src/cli.py->src/auth.py"
    Assert-Equal $n3RefOnlyRes.net_new_count 1 "NEW-003(PS1): 'Refactor src/cli.py' leaves caller finding net-new"

    $n3RefFor = Join-Path $new3TasksDir 'tasks_new003_ref_for.md'
    [System.IO.File]::WriteAllText($n3RefFor, "## Phase 1: Core`n- [ ] T015 Refactor ``src/cli.py`` for ``src/auth.py```n", $Utf8NoBom)
    $n3RefForRes = Update-SpecKitGraphTasks -TasksPath $n3RefFor -Findings @($advFindings8[3])
    Assert-Equal $n3RefForRes.outcome 'open_tasks_pending' "NEW-003(PS1): 'Refactor src/cli.py for src/auth.py' DOES suppress caller finding"
    Assert-Equal ($n3RefForRes.covering_open_tasks -join ',') 'T015' "NEW-003(PS1): reports T015"

    $n3ImpCaller = Join-Path $new3TasksDir 'tasks_new003_imp_caller.md'
    [System.IO.File]::WriteAllText($n3ImpCaller, "## Phase 1: Core`n- [ ] T015 Update impacted caller ``src/cli.py```n", $Utf8NoBom)
    $n3ImpCallerRes = Update-SpecKitGraphTasks -TasksPath $n3ImpCaller -Findings @($advFindings8[3])
    Assert-Equal $n3ImpCallerRes.outcome 'open_tasks_pending' "NEW-003(PS1): 'Update impacted caller src/cli.py' DOES suppress caller finding"
    Assert-Equal ($n3ImpCallerRes.covering_open_tasks -join ',') 'T015' "NEW-003(PS1): reports T015 for impacted caller"

    $n3NegTest = Join-Path $new3TasksDir 'tasks_new003_neg_test.md'
    [System.IO.File]::WriteAllText($n3NegTest, "## Phase 1: Core`n- [ ] T014 Implement ``src/auth.py`` (without adding tests)`n- [ ] T016 Implement ``src/api.py`` (without writing unit tests)`n", $Utf8NoBom)
    $n3NegImp = Invoke-SpecKitGraphLocalImpact -GraphPath $advGraphPath -TasksPath $n3NegTest -RepoRoot $advDir
    $n3NegMiss = @($n3NegImp.missing_tests | ForEach-Object { $_.target_file })
    Assert-True ($n3NegMiss -contains 'src/auth.py' -and $n3NegMiss -contains 'src/api.py') "NEW-003(PS1 local_impact): '(without adding tests)' and '(without writing unit tests)' do NOT suppress missing_tests"
    $n3NegApply = Update-SpecKitGraphTasks -TasksPath $n3NegTest -Findings @(
        $advFindings8[2],
        [pscustomobject]@{ source_ref = 'impact:test:src/api.py'; category = 'missing_test'; target_file = 'src/api.py'; caller_file = ''; summary = "Add tests for 'src/api.py'" }
    )
    Assert-Equal $n3NegApply.outcome 'preview_ready' "NEW-003(PS1 apply): negated test gerund phrases do NOT suppress impact:test findings"
    Assert-Equal $n3NegApply.net_new_count 2 "NEW-003(PS1 apply): both missing_test findings remain net-new"

    # NEW-163-003: Full 8 negative + 4 positive test-coverage classification matrix (PS1)
    $n163AuthFinding = @([pscustomobject]@{ source_ref = 'impact:test:src/auth.py'; category = 'missing_test'; target_file = 'src/auth.py'; caller_file = ''; summary = "Add tests for 'src/auth.py'" })
    $n163NegCases = @(
        '- [ ] T003 Edit src/auth.py (without implementing tests)',
        '- [ ] T006 Edit src/auth.py (tests not added)',
        '- [ ] T010 Edit src/auth.py (do not add tests)',
        '- [ ] T011 Edit src/auth.py (excluding tests)',
        '- [ ] T012 Edit src/auth.py (without testing)',
        '- [ ] T013 Edit src/auth.py (no new tests)',
        '- [ ] T008 Edit src/auth.py (without tests; add unit tests for src/other.py)',
        '- [ ] T014 Edit src/auth.py and add unit tests for src/other.py'
    )
    $n163Idx = 0
    foreach ($nc in $n163NegCases) {
        $n163Idx++
        $nf = Join-Path $new3TasksDir "tasks_new163_neg_$n163Idx.md"
        [System.IO.File]::WriteAllText($nf, "## Phase 1: Core`n$nc`n", $Utf8NoBom)
        $nres = Update-SpecKitGraphTasks -TasksPath $nf -Findings $n163AuthFinding
        Assert-Equal $nres.outcome 'preview_ready' "NEW-163-003(PS1 neg #$n163Idx): '$nc' must NOT cover src/auth.py tests"
        Assert-Equal $nres.net_new_count 1 "NEW-163-003(PS1 neg #$n163Idx): net_new_count must be 1"
    }
    $n163PosCases = @(
        @{ id = 'T020'; line = '- [ ] T020 Add unit tests for src/auth.py' },
        @{ id = 'T021'; line = '- [ ] T021 Edit src/auth.py and add unit tests' },
        @{ id = 'T022'; line = '- [ ] T022 Add unit tests for src/auth.py and src/other.py' },
        @{ id = 'T023'; line = '- [ ] T023 Write tests/test_auth.py for src/auth.py' }
    )
    foreach ($pc in $n163PosCases) {
        $pf = Join-Path $new3TasksDir "tasks_new163_pos_$($pc.id).md"
        [System.IO.File]::WriteAllText($pf, "## Phase 1: Core`n$($pc.line)`n", $Utf8NoBom)
        $pres = Update-SpecKitGraphTasks -TasksPath $pf -Findings $n163AuthFinding
        Assert-Equal $pres.outcome 'open_tasks_pending' "NEW-163-003(PS1 pos $($pc.id)): '$($pc.line)' MUST cover src/auth.py tests"
        Assert-Equal ($pres.covering_open_tasks -join ',') $pc.id "NEW-163-003(PS1 pos $($pc.id)): covering_open_tasks must be $($pc.id)"
    }

    # NEW-164-004: Rule 3 reverse-order clauses & negations (8 negative + 2 positive, PS1 apply + local_impact)
    $n164NegCases = @(
        '- [ ] T101 Add unit tests for src/other.py, and refactor src/auth.py',
        '- [ ] T102 While adding unit tests for src/other.py, edit src/auth.py',
        '- [ ] T103 Add unit tests (for src/other.py), edit src/auth.py',
        '- [ ] T104 Edit src/auth.py and update tests/test_other.py',
        '- [ ] T105 Edit src/auth.py (tests will not be written)',
        '- [ ] T106 Edit src/auth.py (do not test src/auth.py)',
        '- [ ] T107 Edit src/auth.py (tests to be added later)',
        '- [ ] T108 Edit src/auth.py (no regression tests)'
    )
    $n164Idx = 0
    foreach ($nc4 in $n164NegCases) {
        $n164Idx++
        $nf4 = Join-Path $new3TasksDir "tasks_new164_neg_$n164Idx.md"
        [System.IO.File]::WriteAllText($nf4, "## Phase 1: Core`n$nc4`n", $Utf8NoBom)
        $nres4 = Update-SpecKitGraphTasks -TasksPath $nf4 -Findings $n163AuthFinding
        Assert-Equal $nres4.outcome 'preview_ready' "NEW-164-004(PS1 apply neg #$n164Idx): '$nc4' must NOT cover src/auth.py tests"
        Assert-Equal $nres4.net_new_count 1 "NEW-164-004(PS1 apply neg #$n164Idx): net_new_count must be 1"
        $nimp4 = Invoke-SpecKitGraphLocalImpact -GraphPath $advGraphPath -TasksPath $nf4 -RepoRoot $advDir
        $nmiss4 = @($nimp4.missing_tests | ForEach-Object { $_.target_file })
        Assert-True ($nmiss4 -contains 'src/auth.py') "NEW-164-004(PS1 local_impact neg #$n164Idx): '$nc4' must report src/auth.py in missing_tests"
    }
    $n164PosCases = @(
        @{ id = 'T120'; line = '- [ ] T120 Add unit tests for src/update.py, src/other.py, and src/auth.py' },
        @{ id = 'T121'; line = '- [ ] T121 Edit src/auth.py and update tests/test_auth.py' }
    )
    foreach ($pc4 in $n164PosCases) {
        $pf4 = Join-Path $new3TasksDir "tasks_new164_pos_$($pc4.id).md"
        [System.IO.File]::WriteAllText($pf4, "## Phase 1: Core`n$($pc4.line)`n", $Utf8NoBom)
        $pres4 = Update-SpecKitGraphTasks -TasksPath $pf4 -Findings $n163AuthFinding
        Assert-Equal $pres4.outcome 'open_tasks_pending' "NEW-164-004(PS1 apply pos $($pc4.id)): '$($pc4.line)' MUST cover src/auth.py tests"
        Assert-Equal ($pres4.covering_open_tasks -join ',') $pc4.id "NEW-164-004(PS1 apply pos $($pc4.id)): covering_open_tasks must be $($pc4.id)"
        $pimp4 = Invoke-SpecKitGraphLocalImpact -GraphPath $advGraphPath -TasksPath $pf4 -RepoRoot $advDir
        $pmiss4 = @($pimp4.missing_tests | ForEach-Object { $_.target_file })
        Assert-True ($pmiss4 -notcontains 'src/auth.py') "NEW-164-004(PS1 local_impact pos $($pc4.id)): '$($pc4.line)' MUST suppress missing_tests for src/auth.py"
    }

    # NEW-165-004: Rule 3 negations, unlisted/clause verbs, trailing (unit tests) & multi-intent T302 (11 negative + 3 positive, PS1 apply + local_impact)
    $n165NegCases = @(
        '- [ ] T201 Add unit tests for src/other.py then patch src/auth.py',
        '- [ ] T202 Add unit tests for src/other.py, also configure src/auth.py',
        '- [ ] T203 Add unit tests for src/other.py, and document src/auth.py',
        '- [ ] T204 Add tests/test_other.py and patch src/auth.py',
        '- [ ] T205 Add unit tests for src/other.py then frobnicate src/auth.py',
        "- [ ] T206 Edit src/auth.py (won't add tests yet)",
        "- [ ] T207 Edit src/auth.py (tests won't be written in this wave)",
        "- [ ] T208 Edit src/auth.py (doesn't test src/auth.py)",
        "- [ ] T209 Edit src/auth.py (shouldn't write unit tests)",
        '- [ ] T210 Edit src/auth.py and avoid testing src/auth.py',
        '- [ ] T211 Edit src/auth.py and update tests/test_other.py (unit tests)'
    )
    $n165Idx = 0
    foreach ($nc5 in $n165NegCases) {
        $n165Idx++
        $nf5 = Join-Path $new3TasksDir "tasks_new165_neg_$n165Idx.md"
        [System.IO.File]::WriteAllText($nf5, "## Phase 1: Core`n$nc5`n", $Utf8NoBom)
        $nres5 = Update-SpecKitGraphTasks -TasksPath $nf5 -Findings $n163AuthFinding
        Assert-Equal $nres5.outcome 'preview_ready' "NEW-165-004(PS1 apply neg #$n165Idx): '$nc5' must NOT cover src/auth.py tests"
        Assert-Equal $nres5.net_new_count 1 "NEW-165-004(PS1 apply neg #$n165Idx): net_new_count must be 1"
        $nimp5 = Invoke-SpecKitGraphLocalImpact -GraphPath $advGraphPath -TasksPath $nf5 -RepoRoot $advDir
        $nmiss5 = @($nimp5.missing_tests | ForEach-Object { $_.target_file })
        Assert-True ($nmiss5 -contains 'src/auth.py') "NEW-165-004(PS1 local_impact neg #$n165Idx): '$nc5' must report src/auth.py in missing_tests"
    }
    $n165PosCases = @(
        @{ id = 'T302'; line = '- [ ] T302 Add unit tests for src/other.py (fix edge cases) and add unit tests for src/auth.py' },
        @{ id = 'T303'; line = '- [ ] T303 Update src/auth.py and src/other.py with unit tests' },
        @{ id = 'T304'; line = '- [ ] T304 Add unit tests for src/other.py and also src/auth.py' }
    )
    foreach ($pc5 in $n165PosCases) {
        $pf5 = Join-Path $new3TasksDir "tasks_new165_pos_$($pc5.id).md"
        [System.IO.File]::WriteAllText($pf5, "## Phase 1: Core`n$($pc5.line)`n", $Utf8NoBom)
        $pres5 = Update-SpecKitGraphTasks -TasksPath $pf5 -Findings $n163AuthFinding
        Assert-Equal $pres5.outcome 'open_tasks_pending' "NEW-165-004(PS1 apply pos $($pc5.id)): '$($pc5.line)' MUST cover src/auth.py tests"
        Assert-Equal ($pres5.covering_open_tasks -join ',') $pc5.id "NEW-165-004(PS1 apply pos $($pc5.id)): covering_open_tasks must be $($pc5.id)"
        $pimp5 = Invoke-SpecKitGraphLocalImpact -GraphPath $advGraphPath -TasksPath $pf5 -RepoRoot $advDir
        $pmiss5 = @($pimp5.missing_tests | ForEach-Object { $_.target_file })
        Assert-True ($pmiss5 -notcontains 'src/auth.py') "NEW-165-004(PS1 local_impact pos $($pc5.id)): '$($pc5.line)' MUST suppress missing_tests for src/auth.py"
    }

    $graphBashBlocks = [regex]::Matches($graphProtoText, '(?ms)^```bash\r?\n(.*?)^```[ \t]*\r?$') | ForEach-Object { $_.Groups[1].Value }
    $graphBashCode = ($graphBashBlocks | Where-Object { $_ -match 'speckit_graph_local_scout\(\)' } | Select-Object -First 1)
    Assert-True (-not [string]::IsNullOrWhiteSpace($graphBashCode)) "M2(Parity): could not find bash helper block in graph-protocol.md"
    if ($useBash) {
        $parBashScript = Join-Path $TempRoot 'run_graph_parity.sh'
        $parBashBody = @'
#!/usr/bin/env bash
set -euo pipefail
'@ + "`n" + $graphBashCode + @'

PAR_DIR="$1"
RUNTIME_MODE="$2"
if [ "$RUNTIME_MODE" = "node" ]; then
  python3() { return 127; }
  python() { return 127; }
fi
cd "$PAR_DIR"
S_JSON="$(speckit_graph_local_scout "graphify-out/graph.json" "." "auth token" "specs/001-par/graph-context.md" "15" "Parity" "specs/001-par" | tr -d '\r')"
I_JSON="$(speckit_graph_local_impact "graphify-out/graph.json" "specs/001-par/tasks.md" "specs/001-par/plan.md" "" "." "specs/001-par/impact-report.md" | tr -d '\r')"
F_JSON="$(node -e 'process.stdout.write(JSON.stringify(JSON.parse(process.argv[1]).recommended_findings));' "$I_JSON")"
A_JSON="$(speckit_graph_apply_tasks "specs/001-par/tasks.md" "$F_JSON" --apply | tr -d '\r')"
node -e 'console.log(JSON.stringify({scout:JSON.parse(process.argv[1]),impact:JSON.parse(process.argv[2]),apply:JSON.parse(process.argv[3])}));' "$S_JSON" "$I_JSON" "$A_JSON"
'@
        [System.IO.File]::WriteAllText($parBashScript, ($parBashBody -replace "`r`n", "`n"), $Utf8NoBom)
        $parBashScriptUnix = ConvertTo-BashPath -HostPath $parBashScript -BashExe $gitBash
        $parDirUnix = ConvertTo-BashPath -HostPath $parDir -BashExe $gitBash

        $psParPayload = [ordered]@{
            scout  = $psParScout
            impact = $psParImpact
            apply  = $psParApply
        } | ConvertTo-Json -Depth 10
        $psParJsonFile = Join-Path $TempRoot 'ps_parity.json'
        [System.IO.File]::WriteAllText($psParJsonFile, ($psParPayload -replace "`r`n", "`n"), $Utf8NoBom)

        foreach ($rtMode in @('python', 'node')) {
            Remove-Item -LiteralPath $parCtxFile -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $parImpFile -Force -ErrorAction SilentlyContinue
            [System.IO.File]::WriteAllText($parTasksFile, $parTasksInit, $Utf8NoBom)
            $bashParOut = ((& $gitBash -lc "'$parBashScriptUnix' '$parDirUnix' '$rtMode'") -join "`n")
            $bashParJsonFile = Join-Path $TempRoot "bash_parity_$rtMode.json"
            [System.IO.File]::WriteAllText($bashParJsonFile, ($bashParOut -replace "`r`n", "`n"), $Utf8NoBom)

            Assert-Equal ([System.IO.File]::ReadAllText($parCtxFile, $Utf8NoBom)) $psCtxText "M2(Parity-$rtMode): PS1 and Bash graph-context.md match 100%"
            Assert-Equal ([System.IO.File]::ReadAllText($parImpFile, $Utf8NoBom)) $psImpText "M2(Parity-$rtMode): PS1 and Bash impact-report.md match 100%"
            Assert-Equal ([System.IO.File]::ReadAllText($parTasksFile, $Utf8NoBom)) $psTasksText "M2(Parity-$rtMode): PS1 and Bash tasks_apply output match 100%"

            $cmpJs = @'
const assert = require("assert");
const fs = require("fs");
const psRaw = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
const bRaw = JSON.parse(fs.readFileSync(process.argv[3], "utf8"));
const arr = (v) => Array.isArray(v) ? v : (v === null || v === undefined ? [] : [v]);
const normScout = (o) => ({
  backend: o.backend,
  graph_path: o.graph_path,
  graph_commit: o.graph_commit,
  head_sha: o.head_sha,
  graph_commit_reachable: Boolean(o.graph_commit_reachable),
  stale_files: arr(o.stale_files),
  node_count: o.node_count,
  code_node_count: o.code_node_count,
  edge_count: o.edge_count,
  ranked_files: arr(o.ranked_files),
  reusable_symbols: arr(o.reusable_symbols),
});
const normImpact = (o) => ({
  backend: o.backend,
  graph_path: o.graph_path,
  graph_commit: o.graph_commit,
  head_sha: o.head_sha,
  graph_commit_reachable: Boolean(o.graph_commit_reachable),
  stale_files: arr(o.stale_files),
  target_files: arr(o.target_files),
  unaddressed_callers: arr(o.unaddressed_callers),
  linked_tests: arr(o.linked_tests),
  missing_tests: arr(o.missing_tests),
  parallel_collisions: arr(o.parallel_collisions),
  recommended_findings: arr(o.recommended_findings),
});
const normApply = (o) => ({
  outcome: o.outcome,
  tasks_modified: Boolean(o.tasks_modified),
  phase_number: o.phase_number,
  phase_header: o.phase_header,
  total_findings: o.total_findings,
  skipped_count: o.skipped_count,
  net_new_count: o.net_new_count,
  appended_count: o.appended_count,
  covering_open_tasks: arr(o.covering_open_tasks),
  preview_lines: arr(o.preview_lines),
  appended_tasks: arr(o.appended_tasks),
});
assert.deepStrictEqual(normScout(psRaw.scout), normScout(bRaw.scout));
assert.deepStrictEqual(normImpact(psRaw.impact), normImpact(bRaw.impact));
assert.deepStrictEqual(normApply(psRaw.apply), normApply(bRaw.apply));
'@
            $cmpJsFile = Join-Path $TempRoot 'cmp_parity.js'
            [System.IO.File]::WriteAllText($cmpJsFile, ($cmpJs -replace "`r`n", "`n"), $Utf8NoBom)
            & node $cmpJsFile $psParJsonFile $bashParJsonFile
            Assert-True ($LASTEXITCODE -eq 0) "M2(Parity-$rtMode): PS1 and Bash JSON outputs match 100%"
        }
    }

    # ------------------------------------------------------------------
    # v1.6.3: R1 (/speckit-graph hooks on|off|status: before_plan/after_tasks/after_converge + legacy migration + AUD-006 YAML surgery) & R2 (/speckit-autoloop --graph)
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] v1.6.3: R1 (backbone hooks + legacy migration + AUD-006 YAML) & R2 (autoloop --graph) ==="

    # R1 Contract checks in SKILL.md & graph-protocol.md
    Assert-True ($graphSkillMd -match 'hooks\s+<on\s*\\?\|\s*off\s*\\?\|\s*status>' -and $graphSkillMd -match 'INVALID_GRAPH_HOOK_ACTION') "v1.6.3(R1): speckit-graph SKILL.md documents hooks <on|off|status> and INVALID_GRAPH_HOOK_ACTION"
    Assert-True ($graphSkillMd -match 'before_plan' -and $graphSkillMd -match 'after_tasks' -and $graphSkillMd -match 'after_converge' -and $graphSkillMd -match 'after_clarify' -and $graphSkillMd -match 'before_analyze') "v1.6.3(R1): speckit-graph SKILL.md documents backbone hooks (before_plan, after_tasks, after_converge) and legacy routing"
    Assert-True ($graphSkillMd -match 'tasks_appended' -and $graphSkillMd -match 'open_tasks_pending' -and ($graphSkillMd -match 'Converged' -or $graphSkillMd -match 'converged')) "v1.6.3(R1): speckit-graph SKILL.md gates after_converge sync strictly on converged (never tasks_appended/open_tasks_pending)"
    Assert-True ($graphProtoText -match 'v1\.7\.2' -and $graphProtoText -match 'function Invoke-SpecKitGraphHooks' -and $graphProtoText -match 'speckit_graph_hooks\(\)') "v1.7.2(R1): graph-protocol.md v1.7.2 defines PS1 and Bash hooks helpers"

    # R1 Functional tests (Invoke-SpecKitGraphHooks) in bracketed + spaced path
    $r1HooksDir = Join-Path $TempRoot 'hooks proj[v1.6.3]'
    [void][System.IO.Directory]::CreateDirectory($r1HooksDir)

    # 1a. Absent .specify/extensions.yml -> status is Read-Only, off is no-op, invalid action fails
    $hkAbsentStatus = Invoke-SpecKitGraphHooks -RepoRoot $r1HooksDir -Action 'status'
    Assert-Equal $hkAbsentStatus.action 'status' "v1.6.3(R1): absent status action=status"
    Assert-Equal $hkAbsentStatus.extensions_file '.specify/extensions.yml' "v1.6.3(R1): extensions_file normalized"
    Assert-True (-not $hkAbsentStatus.file_exists) "v1.6.3(R1): absent file_exists=false"
    Assert-Equal $hkAbsentStatus.overall_state 'off' "v1.6.3(R1): absent overall_state=off"
    Assert-True (-not $hkAbsentStatus.modified) "v1.6.3(R1): absent status modified=false"
    Assert-Equal $hkAbsentStatus.removed_count 0 "v1.6.3(R1): absent status removed_count=0"
    Assert-Equal $hkAbsentStatus.unrelated_hook_count 0 "v1.6.3(R1): absent status unrelated_hook_count=0"
    Assert-Equal (@($hkAbsentStatus.managed_hooks.Keys) -join ',') 'before_plan,after_tasks,after_converge' "v1.6.3(R1): managed_hooks keys ordered (before_plan,after_tasks,after_converge)"
    $hkAbsentJson = Invoke-SpecKitGraphHooks -RepoRoot $r1HooksDir -Action 'status' -AsJson
    Assert-Equal ((($hkAbsentJson | ConvertFrom-Json).managed_hooks.PSObject.Properties.Name) -join ',') 'before_plan,after_tasks,after_converge' "v1.6.3(R1): -AsJson managed_hooks keys ordered"
    Assert-Equal $hkAbsentStatus.managed_hooks.before_plan.effective_status 'missing' "v1.6.3(R1): absent before_plan=missing"
    Assert-Equal $hkAbsentStatus.managed_hooks.after_tasks.effective_status 'missing' "v1.6.3(R1): absent after_tasks=missing"
    Assert-Equal $hkAbsentStatus.managed_hooks.after_converge.effective_status 'missing' "v1.6.3(R1): absent after_converge=missing"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $r1HooksDir '.specify'))) "v1.6.3(R1): status does NOT create .specify directory"

    $hkAbsentOff = Invoke-SpecKitGraphHooks -RepoRoot $r1HooksDir -Action 'off'
    Assert-Equal $hkAbsentOff.overall_state 'off' "v1.6.3(R1): absent off overall_state=off"
    Assert-True (-not $hkAbsentOff.file_exists -and -not $hkAbsentOff.modified -and $hkAbsentOff.removed_count -eq 0) "v1.6.3(R1): absent off is clean no-op"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $r1HooksDir '.specify'))) "v1.6.3(R1): off on absent file does NOT create .specify"

    $threwBadAction = $false
    try {
        Invoke-SpecKitGraphHooks -RepoRoot $r1HooksDir -Action 'invalid_cmd' | Out-Null
    } catch { $threwBadAction = ($_.Exception.Message -match 'INVALID_GRAPH_HOOK_ACTION') }
    Assert-True $threwBadAction "v1.6.3(R1): invalid action throws INVALID_GRAPH_HOOK_ACTION"

    # 1b. hooks on creates BOM-free LF extensions.yml; idempotent on repeat
    $hkOn1 = Invoke-SpecKitGraphHooks -RepoRoot $r1HooksDir -Action 'on'
    $extYmlPath = Join-Path $r1HooksDir '.specify\extensions.yml'
    Assert-True (Test-Path -LiteralPath $extYmlPath -PathType Leaf) "v1.6.3(R1): hooks on creates .specify/extensions.yml"
    Assert-True ($hkOn1.file_exists -and $hkOn1.modified -and $hkOn1.overall_state -eq 'on') "v1.6.3(R1): hooks on returns overall_state=on"
    Assert-Equal $hkOn1.managed_hooks.before_plan.mode 'scout' "v1.6.3(R1): before_plan mode=scout"
    Assert-Equal $hkOn1.managed_hooks.after_tasks.mode 'impact' "v1.6.3(R1): after_tasks mode=impact"
    Assert-Equal $hkOn1.managed_hooks.after_converge.mode 'sync' "v1.6.3(R1): after_converge mode=sync"
    foreach ($ev in @('before_plan', 'after_tasks', 'after_converge')) {
        $m = $hkOn1.managed_hooks.$ev
        Assert-True ($m.present -and $m.enabled -and (-not $m.optional) -and ($null -eq $m.condition) -and $m.effective_status -eq 'active') "v1.6.3(R1): $ev active with enabled=true optional=false condition=null"
    }
    $extBytes1 = [System.IO.File]::ReadAllBytes($extYmlPath)
    Assert-True (-not ($extBytes1.Length -ge 3 -and $extBytes1[0] -eq 0xEF -and $extBytes1[1] -eq 0xBB -and $extBytes1[2] -eq 0xBF)) "v1.6.3(R1): extensions.yml is BOM-free"
    $extTxt1 = $Utf8NoBom.GetString($extBytes1)
    Assert-True (-not $extTxt1.Contains("`r")) "v1.6.3(R1): extensions.yml uses pure LF"
    Assert-True ($extTxt1 -match 'command:\s*speckit\.graph' -and $extTxt1 -match 'condition:\s*null' -and $extTxt1 -match 'optional:\s*false' -and $extTxt1 -match 'enabled:\s*true') "v1.6.3(R1): extensions.yml contains Spec Kit v1.5.1 fields"

    $hkOn2 = Invoke-SpecKitGraphHooks -RepoRoot $r1HooksDir -Action 'on'
    Assert-Equal $hkOn2.overall_state 'on' "v1.6.3(R1): repeated hooks on keeps overall_state=on"
    Assert-True (-not $hkOn2.modified) "v1.6.3(R1): repeated hooks on is 0-byte idempotent (modified=false)"
    $extTxt2 = [System.IO.File]::ReadAllText($extYmlPath, $Utf8NoBom)
    Assert-Equal ([regex]::Matches($extTxt2, 'command:\s*speckit\.graph').Count) 3 "v1.6.3(R1): repeated hooks on does not duplicate entries (3 total)"

    # 1c. hooks off on hooks-only file writes valid hooks: {} YAML
    $hkOffOnly = Invoke-SpecKitGraphHooks -RepoRoot $r1HooksDir -Action 'off'
    Assert-Equal $hkOffOnly.overall_state 'off' "v1.6.3(R1): hooks off sets overall_state=off"
    Assert-Equal $hkOffOnly.removed_count 3 "v1.6.3(R1): hooks off removes 3 entries"
    Assert-True $hkOffOnly.modified "v1.6.3(R1): hooks off sets modified=true"
    $extOffBytes = [System.IO.File]::ReadAllBytes($extYmlPath)
    Assert-True (-not ($extOffBytes.Length -ge 3 -and $extOffBytes[0] -eq 0xEF -and $extOffBytes[1] -eq 0xBB -and $extOffBytes[2] -eq 0xBF)) "v1.6.3(R1): off extensions.yml is BOM-free"
    $extOffTxt = $Utf8NoBom.GetString($extOffBytes)
    Assert-True (-not $extOffTxt.Contains("`r") -and $extOffTxt -match '(?m)^hooks:\s*\{\}') "v1.6.3(R1): off on hooks-only file writes valid LF hooks: {}"
    $hkPostOffSt = Invoke-SpecKitGraphHooks -RepoRoot $r1HooksDir -Action 'status'
    Assert-True ($hkPostOffSt.file_exists -and $hkPostOffSt.overall_state -eq 'off') "v1.6.3(R1): status after off reports file_exists=true, overall_state=off"

    # 1d. AUD-006 + Legacy Migration: Preserve # Top comment, # inline comment, blank lines, --- marker, |/> block scalars, multiline [...],
    #     unrelated hooks (other-ext, other-analyzer, custom-ext), AND auto-migrate legacy speckit-graph from after_clarify & before_analyze!
    $richHooksDir = Join-Path $TempRoot 'hooks rich[v1.6.3]'
    [void][System.IO.Directory]::CreateDirectory((Join-Path $richHooksDir '.specify'))
    $richExtPath = Join-Path $richHooksDir '.specify\extensions.yml'
    $richYaml = @(
        '---'
        '# Top comment'
        ''
        'installed: ['
        '  ext-alpha,'
        '  ext-beta'
        ']'
        'settings:'
        '  note: "team: alpha # test" # inline comment'
        '  literal_block: |'
        '    line one'
        '    line two'
        '  folded_block: >'
        '    folded text'
        '    continues here'
        'custom_empty: {}'
        'null_section:'
        ''
        'hooks: # hooks inline'
        '  after_clarify:'
        '    - extension: other-ext'
        '      command: speckit.other'
        '      enabled: true'
        '      optional: true'
        '      condition: "env.CI is set"'
        '    - extension: speckit-graph'
        '      command: speckit.graph'
        '      enabled: true'
        '  before_analyze:'
        '    - extension: other-analyzer'
        '      command: other.cmd'
        '      enabled: true'
        '      prompt: "Check: [a] #b"'
        '    - extension: speckit-graph'
        '      command: speckit.graph'
        '      enabled: true'
        '  before_specify: [] # keep empty'
        '  custom_event:'
        '    - extension: custom-ext'
        '      command: custom.cmd'
        '      enabled: true'
    ) -join "`n"
    [System.IO.File]::WriteAllText($richExtPath, $richYaml + "`n", $utf8WithBom)

    $richPreSt = Invoke-SpecKitGraphHooks -RepoRoot $richHooksDir -Action 'status'
    Assert-Equal $richPreSt.overall_state 'partial' "v1.6.3(R1-Legacy): legacy after_clarify/before_analyze entries report overall_state=partial before migration"

    $richOn = Invoke-SpecKitGraphHooks -RepoRoot $richHooksDir -Action 'on'
    Assert-Equal $richOn.overall_state 'on' "v1.6.3(R1): rich hooks on -> overall_state=on"
    Assert-Equal $richOn.removed_count 2 "v1.6.3(R1-Legacy): hooks on auto-migrates (removes) 2 legacy speckit-graph entries from after_clarify & before_analyze"
    Assert-Equal $richOn.unrelated_hook_count 3 "v1.6.3(R1): preserves 3 unrelated hooks (other-ext, other-analyzer, custom-ext)"
    $richAfterOnTxt = [System.IO.File]::ReadAllText($richExtPath, $Utf8NoBom)
    Assert-True ($richAfterOnTxt -match '(?m)^---\r?$' -and $richAfterOnTxt -match '(?m)^# Top comment\r?$' -and $richAfterOnTxt -match '# inline comment' -and $richAfterOnTxt -match '(?m)^$' -and $richAfterOnTxt -match 'literal_block:\s*\|' -and $richAfterOnTxt -match 'folded_block:\s*>' -and $richAfterOnTxt -match 'ext-alpha' -and $richAfterOnTxt -match 'ext-beta' -and $richAfterOnTxt -match 'team: alpha # test' -and $richAfterOnTxt -match 'other-ext' -and $richAfterOnTxt -match 'other-analyzer' -and $richAfterOnTxt -match 'custom-ext' -and $richAfterOnTxt -match 'before_specify:\s*\[\]\s*# keep empty') "AUD-006: hooks on preserves ---, # Top comment, # inline comment, blank lines, |/> block scalars, multiline [...], unrelated hooks, and empty arrays"
    Assert-Equal ([regex]::Matches($richAfterOnTxt, 'command:\s*speckit\.graph').Count) 3 "v1.6.3(R1-Legacy): exactly 3 canonical speckit.graph hooks after legacy migration"

    # PyYAML round-trip check when PyYAML is available; probe python then python3 (AUD-023 + NEW-006)
    $prevPyYamlEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $pyYamlBin = $null
    try {
        foreach ($pyCand in @('python', 'python3')) {
            $cmd = Get-Command $pyCand -ErrorAction SilentlyContinue
            if ($null -ne $cmd) {
                & $pyCand -c "import yaml" 2>$null
                if ($LASTEXITCODE -eq 0) {
                    $pyYamlBin = $pyCand
                    break
                }
            }
        }
    } finally { $ErrorActionPreference = $prevPyYamlEap }
    if (-not [string]::IsNullOrWhiteSpace($pyYamlBin)) {
        $pyYamlCheck = & $pyYamlBin -c "import json, sys, yaml; d = yaml.safe_load(open(sys.argv[1], 'r', encoding='utf-8')); h = d['hooks']; print(json.dumps({'installed': d.get('installed'), 'note': d.get('settings', {}).get('note'), 'lit': d.get('settings', {}).get('literal_block'), 'before_specify': h.get('before_specify'), 'ac_exts': [x['extension'] for x in h['after_clarify']], 'ba_exts': [x['extension'] for x in h['before_analyze']], 'bp_len': len(h['before_plan']), 'at_len': len(h['after_tasks']), 'av_len': len(h['after_converge'])}))" $richExtPath
        Assert-True ($LASTEXITCODE -eq 0) "v1.6.3(R1): serialized extensions.yml parses via yaml.safe_load ($pyYamlBin)"
        $pyYamlObj = $pyYamlCheck | ConvertFrom-Json
        Assert-Equal ($pyYamlObj.installed -join ',') 'ext-alpha,ext-beta' "AUD-006: PyYAML round-trip preserves multiline installed list"
        Assert-Equal $pyYamlObj.note 'team: alpha # test' "AUD-006: PyYAML round-trip preserves quoted colon+hash scalar"
        Assert-True ($pyYamlObj.lit -match 'line one' -and $pyYamlObj.lit -match 'line two') "AUD-006: PyYAML round-trip preserves | literal block scalar"
        Assert-Equal (@($pyYamlObj.before_specify).Count) 0 "AUD-006: PyYAML round-trip preserves before_specify: []"
        Assert-Equal ($pyYamlObj.ac_exts -join ',') 'other-ext' "v1.6.3(R1-Legacy): PyYAML verifies after_clarify keeps other-ext and removed speckit-graph"
        Assert-Equal ($pyYamlObj.ba_exts -join ',') 'other-analyzer' "v1.6.3(R1-Legacy): PyYAML verifies before_analyze keeps other-analyzer and removed speckit-graph"
        Assert-Equal $pyYamlObj.bp_len 1 "v1.6.3(R1): PyYAML round-trip has 1 entry in before_plan"
        Assert-Equal $pyYamlObj.at_len 1 "v1.6.3(R1): PyYAML round-trip has 1 entry in after_tasks"
        Assert-Equal $pyYamlObj.av_len 1 "v1.6.3(R1): PyYAML round-trip has 1 entry in after_converge"
    } else {
        Write-Host "[INFO] Skipping PyYAML round-trip check (PyYAML not installed in python or python3)."
    }

    $richOff = Invoke-SpecKitGraphHooks -RepoRoot $richHooksDir -Action 'off'
    Assert-Equal $richOff.overall_state 'off' "v1.6.3(R1): rich hooks off -> overall_state=off"
    Assert-Equal $richOff.removed_count 3 "v1.6.3(R1): rich hooks off removes only 3 speckit-graph entries"
    Assert-Equal $richOff.unrelated_hook_count 3 "v1.6.3(R1): rich hooks off keeps 3 unrelated hooks"
    $richAfterOffTxt = [System.IO.File]::ReadAllText($richExtPath, $Utf8NoBom)
    Assert-True ($richAfterOffTxt -notmatch 'speckit-graph' -and $richAfterOffTxt -notmatch 'speckit\.graph') "v1.6.3(R1): rich hooks off removes all speckit-graph entries"
    Assert-True ($richAfterOffTxt -match '(?m)^---\r?$' -and $richAfterOffTxt -match '(?m)^# Top comment\r?$' -and $richAfterOffTxt -match '# inline comment' -and $richAfterOffTxt -match 'literal_block:\s*\|' -and $richAfterOffTxt -match 'folded_block:\s*>' -and $richAfterOffTxt -match 'other-ext' -and $richAfterOffTxt -match 'other-analyzer' -and $richAfterOffTxt -match 'custom-ext' -and $richAfterOffTxt -match 'before_specify:\s*\[\]\s*# keep empty' -and $richAfterOffTxt -match 'ext-alpha') "AUD-006: rich hooks off preserves comments, blank lines, ---, |/>, unrelated hooks, empty arrays, and top-level keys"

    # 1e. Partial, YAML 1.1 booleans (enabled: no / off -> disabled, AUD-006), skipped_by_condition, single-mapping status, and INVALID_EXTENSIONS_YAML
    $partHooksDir = Join-Path $TempRoot 'hooks_partial'
    [void][System.IO.Directory]::CreateDirectory((Join-Path $partHooksDir '.specify'))
    $partExtPath = Join-Path $partHooksDir '.specify\extensions.yml'
    $partYaml = @(
        'hooks:'
        '  before_plan:'
        '    extension: speckit-graph'
        '    command: speckit.graph'
        '    enabled: yes'
        '    optional: no'
        '    condition: null'
        '  after_tasks:'
        '    - extension: speckit-graph'
        '      command: speckit.graph'
        '      enabled: no'
        '  after_converge:'
        '    - extension: speckit-graph'
        '      command: speckit.graph'
        '      enabled: off'
    ) -join "`n"
    [System.IO.File]::WriteAllText($partExtPath, $partYaml + "`n", $Utf8NoBom)
    $partStatus = Invoke-SpecKitGraphHooks -RepoRoot $partHooksDir -Action 'status'
    Assert-Equal $partStatus.overall_state 'partial' "AUD-006(R1): mixed yes/no/off -> overall_state=partial"
    Assert-Equal $partStatus.managed_hooks.before_plan.effective_status 'active' "AUD-006(R1): enabled:yes single-mapping before_plan -> active"
    Assert-True ($partStatus.managed_hooks.before_plan.enabled -and (-not $partStatus.managed_hooks.before_plan.optional)) "AUD-006(R1): enabled:yes -> true, optional:no -> false"
    Assert-Equal $partStatus.managed_hooks.after_tasks.effective_status 'disabled' "AUD-006(R1): enabled:no -> disabled"
    Assert-Equal $partStatus.managed_hooks.after_converge.effective_status 'disabled' "AUD-006(R1): enabled:off -> disabled"

    $condYaml = @(
        'hooks:'
        '  before_plan:'
        '    extension: speckit-graph'
        '    command: speckit.graph'
        '    enabled: true'
        '    condition: null'
        '  after_tasks:'
        '    - extension: speckit-graph'
        '      command: speckit.graph'
        '      enabled: false'
        '  after_converge:'
        '    - extension: speckit-graph'
        '      command: speckit.graph'
        '      enabled: true'
        '      condition: "env.CI == 1"'
    ) -join "`n"
    [System.IO.File]::WriteAllText($partExtPath, $condYaml + "`n", $Utf8NoBom)
    $condStatus = Invoke-SpecKitGraphHooks -RepoRoot $partHooksDir -Action 'status'
    Assert-Equal $condStatus.overall_state 'partial' "v1.6.3(R1): mixed active/disabled/condition -> overall_state=partial"
    Assert-Equal $condStatus.managed_hooks.before_plan.effective_status 'active' "v1.6.3(R1): single-mapping before_plan -> active"
    Assert-Equal $condStatus.managed_hooks.after_tasks.effective_status 'disabled' "v1.6.3(R1): enabled:false -> disabled"
    Assert-Equal $condStatus.managed_hooks.after_converge.effective_status 'skipped_by_condition' "v1.6.3(R1): non-empty condition -> skipped_by_condition"

    foreach ($badYaml in @(
        "`thooks:`n  before_plan: []`n",
        "hooks:`n  before_plan: `"unclosed`n",
        "- item1`n- item2`n"
    )) {
        [System.IO.File]::WriteAllText($partExtPath, $badYaml, $Utf8NoBom)
        $badShaBefore = Get-FileSha256Lower -LiteralPath $partExtPath
        foreach ($act in @('status', 'on', 'off')) {
            $threwInvalidYaml = $false
            try {
                Invoke-SpecKitGraphHooks -RepoRoot $partHooksDir -Action $act | Out-Null
            } catch { $threwInvalidYaml = ($_.Exception.Message -match 'INVALID_EXTENSIONS_YAML') }
            Assert-True $threwInvalidYaml "v1.6.3(R1): invalid YAML throws INVALID_EXTENSIONS_YAML on $act"
        }
        Assert-Equal (Get-FileSha256Lower -LiteralPath $partExtPath) $badShaBefore "v1.6.3(R1): invalid YAML never clobbers extensions.yml"
    }

    # R1 PS1 vs Bash (Python 3 + Node.js) parity for hooks on | status | off
    $allGraphBashBlocks = @($graphBashBlocks | Where-Object { $_ -match 'speckit_graph_hooks\(\)' -or $_ -match 'speckit_graph_local_scout\(\)' })
    Assert-True ($allGraphBashBlocks.Count -ge 1) "v1.6.3(R1): found bash hooks helper block in graph-protocol.md"
    if ($useBash) {
        $hooksParBashScript = Join-Path $TempRoot 'run_hooks_parity.sh'
        $hooksParBody = @'
#!/usr/bin/env bash
set -euo pipefail
'@ + "`n" + ($allGraphBashBlocks -join "`n") + @'

HK_DIR="$1"
RT_MODE="$2"
if [ "$RT_MODE" = "node" ]; then
  python3() { return 127; }
  python() { return 127; }
fi
S0="$(speckit_graph_hooks "$HK_DIR" status | tr -d '\r')"
ON1="$(speckit_graph_hooks "$HK_DIR" on | tr -d '\r')"
cp "$HK_DIR/.specify/extensions.yml" "$HK_DIR/.specify/extensions.on.yml"
S1="$(speckit_graph_hooks "$HK_DIR" status | tr -d '\r')"
OFF1="$(speckit_graph_hooks "$HK_DIR" off | tr -d '\r')"
S2="$(speckit_graph_hooks "$HK_DIR" status | tr -d '\r')"
YML_ON_PATH="$(cygpath -w "$HK_DIR/.specify/extensions.on.yml" 2>/dev/null || printf '%s' "$HK_DIR/.specify/extensions.on.yml")"
YML_OFF_PATH="$(cygpath -w "$HK_DIR/.specify/extensions.yml" 2>/dev/null || printf '%s' "$HK_DIR/.specify/extensions.yml")"
node -e 'const fs=require("fs"); console.log(JSON.stringify({s0:JSON.parse(process.argv[1]),on1:JSON.parse(process.argv[2]),ymlOn:fs.readFileSync(process.argv[3],"utf8"),s1:JSON.parse(process.argv[4]),off1:JSON.parse(process.argv[5]),ymlOff:fs.readFileSync(process.argv[6],"utf8"),s2:JSON.parse(process.argv[7])}));' "$S0" "$ON1" "$YML_ON_PATH" "$S1" "$OFF1" "$YML_OFF_PATH" "$S2"
'@
        [System.IO.File]::WriteAllText($hooksParBashScript, ($hooksParBody -replace "`r`n", "`n"), $Utf8NoBom)
        $hooksParBashUnix = ConvertTo-BashPath -HostPath $hooksParBashScript -BashExe $gitBash

        $hkParPsDir = Join-Path $TempRoot 'hk_par_ps[v1.6.3]'
        [void][System.IO.Directory]::CreateDirectory($hkParPsDir)
        $psHkS0 = Invoke-SpecKitGraphHooks -RepoRoot $hkParPsDir -Action 'status'
        $psHkOn1 = Invoke-SpecKitGraphHooks -RepoRoot $hkParPsDir -Action 'on'
        $psYmlOn = [System.IO.File]::ReadAllText((Join-Path $hkParPsDir '.specify\extensions.yml'), $Utf8NoBom)
        $psHkS1 = Invoke-SpecKitGraphHooks -RepoRoot $hkParPsDir -Action 'status'
        $psHkOff1 = Invoke-SpecKitGraphHooks -RepoRoot $hkParPsDir -Action 'off'
        $psYmlOff = [System.IO.File]::ReadAllText((Join-Path $hkParPsDir '.specify\extensions.yml'), $Utf8NoBom)
        $psHkS2 = Invoke-SpecKitGraphHooks -RepoRoot $hkParPsDir -Action 'status'
        $psHkPayloadFile = Join-Path $TempRoot 'ps_hooks_par.json'
        [System.IO.File]::WriteAllText($psHkPayloadFile, (([ordered]@{ s0 = $psHkS0; on1 = $psHkOn1; ymlOn = $psYmlOn; s1 = $psHkS1; off1 = $psHkOff1; ymlOff = $psYmlOff; s2 = $psHkS2 } | ConvertTo-Json -Depth 10) -replace "`r`n", "`n"), $Utf8NoBom)

        $hkCmpJs = Join-Path $TempRoot 'cmp_hooks_par.js'
        [System.IO.File]::WriteAllText($hkCmpJs, @'
const assert = require("assert");
const fs = require("fs");
const a = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
const b = JSON.parse(fs.readFileSync(process.argv[3], "utf8"));
assert.deepStrictEqual(a, b);
'@ + "`n", $Utf8NoBom)
        foreach ($hkRt in @('python', 'node')) {
            $hkParBashDir = Join-Path $TempRoot "hk_par_${hkRt}[v1.6.3]"
            [void][System.IO.Directory]::CreateDirectory($hkParBashDir)
            $hkParBashUnixDir = ConvertTo-BashPath -HostPath $hkParBashDir -BashExe $gitBash
            $bashHkOut = ((& $gitBash -lc "'$hooksParBashUnix' '$hkParBashUnixDir' '$hkRt'") -join "`n")
            $bashHkPayloadFile = Join-Path $TempRoot "bash_hooks_par_$hkRt.json"
            [System.IO.File]::WriteAllText($bashHkPayloadFile, ($bashHkOut -replace "`r`n", "`n"), $Utf8NoBom)
            & node $hkCmpJs $psHkPayloadFile $bashHkPayloadFile
            Assert-True ($LASTEXITCODE -eq 0) "v1.6.3(R1-Parity-$hkRt): PS1 and Bash hooks JSON and YAML match 100%"
        }

        # NEW-006: PS1 vs Bash (Python + Node) byte-for-byte JSON & YAML parity on richYaml (comments, ---, |/>, [...], legacy migration)
        $hkRichParPsDir = Join-Path $TempRoot 'hk_rich_par_ps[v1.6.3]'
        [void][System.IO.Directory]::CreateDirectory((Join-Path $hkRichParPsDir '.specify'))
        [System.IO.File]::WriteAllText((Join-Path $hkRichParPsDir '.specify\extensions.yml'), $richYaml + "`n", $utf8WithBom)
        $psRkS0 = Invoke-SpecKitGraphHooks -RepoRoot $hkRichParPsDir -Action 'status'
        $psRkOn1 = Invoke-SpecKitGraphHooks -RepoRoot $hkRichParPsDir -Action 'on'
        $psRkYmlOn = [System.IO.File]::ReadAllText((Join-Path $hkRichParPsDir '.specify\extensions.yml'), $Utf8NoBom)
        $psRkS1 = Invoke-SpecKitGraphHooks -RepoRoot $hkRichParPsDir -Action 'status'
        $psRkOff1 = Invoke-SpecKitGraphHooks -RepoRoot $hkRichParPsDir -Action 'off'
        $psRkYmlOff = [System.IO.File]::ReadAllText((Join-Path $hkRichParPsDir '.specify\extensions.yml'), $Utf8NoBom)
        $psRkS2 = Invoke-SpecKitGraphHooks -RepoRoot $hkRichParPsDir -Action 'status'
        $psRkPayloadFile = Join-Path $TempRoot 'ps_hooks_rich_par.json'
        [System.IO.File]::WriteAllText($psRkPayloadFile, (([ordered]@{ s0 = $psRkS0; on1 = $psRkOn1; ymlOn = $psRkYmlOn; s1 = $psRkS1; off1 = $psRkOff1; ymlOff = $psRkYmlOff; s2 = $psRkS2 } | ConvertTo-Json -Depth 10) -replace "`r`n", "`n"), $Utf8NoBom)
        foreach ($hkRt in @('python', 'node')) {
            $hkRichParBashDir = Join-Path $TempRoot "hk_rich_par_${hkRt}[v1.6.3]"
            [void][System.IO.Directory]::CreateDirectory((Join-Path $hkRichParBashDir '.specify'))
            [System.IO.File]::WriteAllText((Join-Path $hkRichParBashDir '.specify\extensions.yml'), $richYaml + "`n", $utf8WithBom)
            $hkRichParBashUnixDir = ConvertTo-BashPath -HostPath $hkRichParBashDir -BashExe $gitBash
            $bashRkOut = ((& $gitBash -lc "'$hooksParBashUnix' '$hkRichParBashUnixDir' '$hkRt'") -join "`n")
            $bashRkPayloadFile = Join-Path $TempRoot "bash_hooks_rich_par_$hkRt.json"
            [System.IO.File]::WriteAllText($bashRkPayloadFile, ($bashRkOut -replace "`r`n", "`n"), $Utf8NoBom)
            & node $hkCmpJs $psRkPayloadFile $bashRkPayloadFile
            Assert-True ($LASTEXITCODE -eq 0) "NEW-006(R1-RichParity-$hkRt): PS1 and Bash richYaml hooks JSON and YAML match 100%"
        }
    }

    # R2 Contract checks in skills/speckit-autoloop/SKILL.md & autoloop-protocol.md
    Assert-True ($autoloopSkillMd -match '--graph' -and $autoloopSkillMd -match 'graphify-out/graph\.json' -and $autoloopSkillMd -match 'code_tasks_sha256' -and $autoloopSkillMd -match 'impact_report_sha256') "v1.6.1(R2): speckit-autoloop SKILL.md documents --graph, graph.json auto-detection, code_tasks_sha256, and impact_report_sha256"
    Assert-True ($autoloopSkillMd -match 'Get-AutoloopGraphImpactDecision' -and $autoloopSkillMd -match 'Set-AutoloopImpactReportHash' -and $autoloopSkillMd -match 'audit_mutation_violation') "v1.6.1(R2): speckit-autoloop SKILL.md references cache helpers and Phase B audit_mutation_violation guard"
    Assert-True ($autoloopSkillMd -match '\.team-implement-state\.json' -and $autoloopSkillMd -match 'after_converge' -and $autoloopSkillMd -match '/speckit-graph sync') "v1.6.1(R2): speckit-autoloop SKILL.md documents crash/resume deferral, Phase B after_converge suppression, and single post-converge sync"

    # R2 Functional tests: exclusions, $GRAPHIFY_OUT safety, Windows case-insensitivity, Non-Git pruning, cache decision, hash stamping, state, WaveReviewSnapshot
    $r2AutoGit = Join-Path $TempRoot 'autoloop_r2_git[v1.6.1]'
    foreach ($sub in @('src', 'specs\001-r2', 'graphify-out', 'custom_graph', '.specify\discussions')) {
        [void][System.IO.Directory]::CreateDirectory((Join-Path $r2AutoGit $sub))
    }
    [System.IO.File]::WriteAllText((Join-Path $r2AutoGit '.gitignore'), ".specify/.autoloop-state.json`n.specify/.team-implement-state.json`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $r2AutoGit 'src\app.py'), "def main(): return 1`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $r2AutoGit 'specs\001-r2\tasks.md'), "## Phase 1`n- [ ] T001 [P] Task A`n- [ ] T002 [P] Task B`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $r2AutoGit 'graphify-out\graph.json'), "{}`n", $Utf8NoBom)
    Push-Location -LiteralPath $r2AutoGit
    try {
        Invoke-GitQuiet @('init', '-b', 'main')
        Invoke-GitQuiet @('config', 'user.email', 'test@example.com')
        Invoke-GitQuiet @('config', 'user.name', 'Test')
        Invoke-GitQuiet @('add', '.')
        Invoke-GitQuiet @('commit', '-m', 'r2 init')

        $r2WsBase = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001-r2/tasks.md' -RepoRoot $r2AutoGit
        Assert-Equal $r2WsBase.impact_report_sha256 'MISSING' "v1.6.1(R2): absent impact-report.md reports MISSING"
        Assert-True ($r2WsBase.code_tasks_sha256 -match '^[0-9a-f]{64}$') "v1.6.1(R2): code_tasks_sha256 is 64-char hex"

        # Untracked + modified graph artifacts must NOT change code_fingerprint or code_tasks_sha256
        [System.IO.File]::WriteAllText((Join-Path $r2AutoGit 'specs\001-r2\impact-report.md'), "# Impact Report`n`n- **Target Files**: src/app.py`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r2AutoGit 'specs\001-r2\graph-context.md'), "# Context v1`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r2AutoGit '.specify\discussions\graph-context-latest.md'), "# Latest v1`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r2AutoGit 'graphify-out\graph.json'), "{`"v`":2}`n", $Utf8NoBom)
        $r2WsGraph = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001-r2/tasks.md' -RepoRoot $r2AutoGit
        Assert-Equal $r2WsGraph.code_fingerprint $r2WsBase.code_fingerprint "v1.6.1(R2): graph-context/impact-report/graphify-out do NOT alter code_fingerprint"
        Assert-Equal $r2WsGraph.code_tasks_sha256 $r2WsBase.code_tasks_sha256 "v1.6.1(R2): impact-report/graph-context/graphify-out do NOT alter code_tasks_sha256"
        Assert-True ($r2WsGraph.impact_report_sha256 -ne 'MISSING' -and ($r2WsGraph.impact_report_sha256 -match '^[0-9a-f]{64}$')) "v1.6.1(R2): impact_report_sha256 tracks impact-report.md"

        # Editing impact-report.md changes impact_report_sha256 ONLY
        [System.IO.File]::WriteAllText((Join-Path $r2AutoGit 'specs\001-r2\impact-report.md'), "# Impact Report`n`n- **Target Files**: src/app.py (edited)`n", $Utf8NoBom)
        $r2WsImpEdit = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001-r2/tasks.md' -RepoRoot $r2AutoGit
        Assert-Equal $r2WsImpEdit.code_fingerprint $r2WsBase.code_fingerprint "v1.6.1(R2): editing impact-report.md preserves code_fingerprint"
        Assert-Equal $r2WsImpEdit.code_tasks_sha256 $r2WsBase.code_tasks_sha256 "v1.6.1(R2): editing impact-report.md preserves code_tasks_sha256"
        Assert-True ($r2WsImpEdit.impact_report_sha256 -cne $r2WsGraph.impact_report_sha256) "v1.6.1(R2): editing impact-report.md changes impact_report_sha256"

        # Valid $GRAPHIFY_OUT excluded, dangerous $GRAPHIFY_OUT ('.', '..', '../outside') ignored
        $savedGraphifyOut = $env:GRAPHIFY_OUT
        try {
            $env:GRAPHIFY_OUT = 'custom_graph'
            [System.IO.File]::WriteAllText((Join-Path $r2AutoGit 'custom_graph\sub.json'), "{`"c`":1}`n", $Utf8NoBom)
            $r2WsCustom = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001-r2/tasks.md' -RepoRoot $r2AutoGit
            Assert-Equal $r2WsCustom.code_fingerprint $r2WsBase.code_fingerprint "v1.6.1(R2): valid repo-relative GRAPHIFY_OUT is excluded from code_fingerprint"

            foreach ($badGOut in @('.', '..', '../outside_graph')) {
                $env:GRAPHIFY_OUT = $badGOut
                $r2WsBadG = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001-r2/tasks.md' -RepoRoot $r2AutoGit
                Assert-True ($r2WsBadG.code_fingerprint -ne 'EMPTY') "v1.6.1(R2): dangerous GRAPHIFY_OUT='$badGOut' does not exclude repo root"
            }
            $env:GRAPHIFY_OUT = 'custom_graph'
            [System.IO.File]::WriteAllText((Join-Path $r2AutoGit 'src\app.py'), "def main(): return 2`n", $Utf8NoBom)
            $r2WsCodeMut = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001-r2/tasks.md' -RepoRoot $r2AutoGit
            Assert-True ($r2WsCodeMut.code_tasks_sha256 -cne $r2WsBase.code_tasks_sha256) "v1.6.1(R2): code edit changes code_tasks_sha256 even when GRAPHIFY_OUT set"
        } finally {
            if ($null -eq $savedGraphifyOut) { Remove-Item Env:GRAPHIFY_OUT -ErrorAction SilentlyContinue } else { $env:GRAPHIFY_OUT = $savedGraphifyOut }
        }

        # Get-WaveReviewSnapshot MUST still include impact-report.md (reviewer non-tampering isolation)
        $wrSnap1 = Get-WaveReviewSnapshot -TasksPath 'specs/001-r2/tasks.md' -WaveFiles @('src/app.py')
        $wrExcl1 = Get-WaveReviewSnapshot -TasksPath 'specs/001-r2/tasks.md' -WaveFiles @('src/app.py') -ExcludeTasks
        [System.IO.File]::WriteAllText((Join-Path $r2AutoGit 'specs\001-r2\impact-report.md'), "# Tampered by reviewer`n", $Utf8NoBom)
        $wrSnap2 = Get-WaveReviewSnapshot -TasksPath 'specs/001-r2/tasks.md' -WaveFiles @('src/app.py')
        $wrExcl2 = Get-WaveReviewSnapshot -TasksPath 'specs/001-r2/tasks.md' -WaveFiles @('src/app.py') -ExcludeTasks
        Assert-True ($wrSnap2 -cne $wrSnap1) "v1.6.1(R2): Get-WaveReviewSnapshot detects impact-report.md tampering"
        Assert-True ($wrExcl2 -cne $wrExcl1) "v1.6.1(R2): Get-WaveReviewSnapshot -ExcludeTasks detects impact-report.md tampering"
    } finally { Pop-Location }

    # Non-Git directory pruning + Windows case-insensitive exclusion
    $r2AutoNg = Join-Path $TempRoot 'autoloop_r2_ng[v1.6.1]'
    foreach ($sub in @('src', 'specs\001-r2', 'graphify-out\deep', 'custom_ng')) {
        [void][System.IO.Directory]::CreateDirectory((Join-Path $r2AutoNg $sub))
    }
    [System.IO.File]::WriteAllText((Join-Path $r2AutoNg 'src\app.py'), "x = 1`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $r2AutoNg 'specs\001-r2\tasks.md'), "## Phase 1`n- [ ] T001 [P] Task 1`n- [ ] T002 [P] Task 2`n", $Utf8NoBom)
    $ngR2_1 = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001-r2/tasks.md' -RepoRoot $r2AutoNg
    [System.IO.File]::WriteAllText((Join-Path $r2AutoNg 'graphify-out\deep\huge.json'), "{`"big`":true}`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $r2AutoNg 'specs\001-r2\impact-report.md'), "# Change Impact Report (001-r2)`n", $Utf8NoBom)
    $savedGraphifyOut2 = $env:GRAPHIFY_OUT
    try {
        $env:GRAPHIFY_OUT = 'CUSTOM_NG'
        [System.IO.File]::WriteAllText((Join-Path $r2AutoNg 'custom_ng\g.json'), "{}`n", $Utf8NoBom)
        $ngR2_2 = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001-r2/tasks.md' -RepoRoot $r2AutoNg
        Assert-Equal $ngR2_2.code_fingerprint $ngR2_1.code_fingerprint "v1.6.1(R2-NonGit): graphify-out and case-insensitive GRAPHIFY_OUT pruned/excluded"
        $ngR2_upper = Get-AutoloopWorkspaceStatus -TasksPath 'SPECS/001-R2/TASKS.MD' -RepoRoot $r2AutoNg
        Assert-Equal $ngR2_upper.code_fingerprint $ngR2_1.code_fingerprint "v1.6.1(R2-NonGit): uppercase SPECS/001-R2/TASKS.MD excluded case-insensitively on Windows"
        Assert-Equal $ngR2_upper.code_tasks_sha256 $ngR2_2.code_tasks_sha256 "v1.6.1(R2-NonGit): uppercase TASKS.MD matches canonical code_tasks_sha256"
    } finally {
        if ($null -eq $savedGraphifyOut2) { Remove-Item Env:GRAPHIFY_OUT -ErrorAction SilentlyContinue } else { $env:GRAPHIFY_OUT = $savedGraphifyOut2 }
    }

    # R2 Cache Decision & Hash Stamping (Get-AutoloopGraphImpactDecision + Set-AutoloopImpactReportHash)
    $r2CacheDir = Join-Path $TempRoot 'autoloop_r2_cache[v1.6.1]'
    [void][System.IO.Directory]::CreateDirectory((Join-Path $r2CacheDir 'src'))
    [void][System.IO.Directory]::CreateDirectory((Join-Path $r2CacheDir 'specs\001-cache'))
    [System.IO.File]::WriteAllText((Join-Path $r2CacheDir 'src\core.py'), "def f(): return 1`n", $Utf8NoBom)
    $cacheTasks = Join-Path $r2CacheDir 'specs\001-cache\tasks.md'
    $cacheImp = Join-Path $r2CacheDir 'specs\001-cache\impact-report.md'
    [System.IO.File]::WriteAllText($cacheTasks, "## Phase 1`n- [ ] T001 [P] A`n- [ ] T002 [P] B`n- [ ] T003 [P] C`n", $Utf8NoBom)

    $cd1 = Get-AutoloopGraphImpactDecision -TasksPath $cacheTasks -RepoRoot $r2CacheDir -ImplMode 'single' -CurrentIteration 1 -Status 'running'
    Assert-True ($cd1.should_run -and $cd1.action -eq 'run_impact') "v1.6.1(R2-Cache): Iter 1 missing impact-report.md -> run_impact"
    Assert-Equal $cd1.open_count 3 "v1.6.1(R2-Cache): open_count=3"
    Assert-Equal $cd1.open_parallel_count 3 "v1.6.1(R2-Cache): open_parallel_count=3"

    # Stamp with ## Snapshot & Scope Metadata and - **Target Files**:
    $impBodyFull = @(
        '# Change Impact Report (001-cache)'
        ''
        '## Snapshot & Scope Metadata'
        ''
        '- **Graph Commit**: `HEAD`'
        '- **Target Files**: `src/core.py`'
        ''
        '## Unaddressed Callers & Cross-Repository Consumers'
        '- None.'
    ) -join "`n"
    [System.IO.File]::WriteAllText($cacheImp, $impBodyFull + "`n", $Utf8NoBom)
    Set-AutoloopImpactReportHash -ImpactReportPath $cacheImp -CodeTasksSha256 $cd1.current_hash | Out-Null
    $stampedBytes = [System.IO.File]::ReadAllBytes($cacheImp)
    Assert-True (-not ($stampedBytes.Length -ge 3 -and $stampedBytes[0] -eq 0xEF -and $stampedBytes[1] -eq 0xBB -and $stampedBytes[2] -eq 0xBF)) "v1.6.1(R2-Stamp): BOM-free"
    $stampedTxt = $Utf8NoBom.GetString($stampedBytes)
    Assert-True (-not $stampedTxt.Contains("`r") -and $stampedTxt.Contains("- **Code + Tasks SHA-256**: $($cd1.current_hash)")) "v1.6.1(R2-Stamp): LF-only with stamped Code + Tasks SHA-256"

    $cdReuse = Get-AutoloopGraphImpactDecision -TasksPath $cacheTasks -RepoRoot $r2CacheDir -ImplMode 'single' -CurrentIteration 1 -Status 'running'
    Assert-True ((-not $cdReuse.should_run) -and $cdReuse.action -eq 'reuse' -and $cdReuse.recorded_hash -eq $cdReuse.current_hash) "v1.6.1(R2-Cache): Iter 1 exact SHA-256 match -> reuse"

    # 1-byte code edit invalidates cache -> run_impact
    [System.IO.File]::WriteAllText((Join-Path $r2CacheDir 'src\core.py'), "def f(): return 2`n", $Utf8NoBom)
    $cdCodeEdit = Get-AutoloopGraphImpactDecision -TasksPath $cacheTasks -RepoRoot $r2CacheDir -ImplMode 'single' -CurrentIteration 1 -Status 'running'
    Assert-True ($cdCodeEdit.should_run -and $cdCodeEdit.action -eq 'run_impact') "v1.6.1(R2-Cache): 1-byte code edit -> run_impact"

    # Re-stamp, then 1-byte tasks.md edit invalidates cache -> run_impact
    Set-AutoloopImpactReportHash -ImpactReportPath $cacheImp -CodeTasksSha256 $cdCodeEdit.current_hash | Out-Null
    $cdReuse2 = Get-AutoloopGraphImpactDecision -TasksPath $cacheTasks -RepoRoot $r2CacheDir -ImplMode 'single' -CurrentIteration 1 -Status 'running'
    Assert-Equal $cdReuse2.action 'reuse' "v1.6.1(R2-Cache): re-stamped hash reuses"
    [System.IO.File]::WriteAllText($cacheTasks, "## Phase 1`n- [ ] T001 [P] A`n- [ ] T002 [P] B`n- [ ] T003 [P] C!`n", $Utf8NoBom)
    $cdTaskEdit = Get-AutoloopGraphImpactDecision -TasksPath $cacheTasks -RepoRoot $r2CacheDir -ImplMode 'single' -CurrentIteration 1 -Status 'running'
    Assert-True ($cdTaskEdit.should_run -and $cdTaskEdit.action -eq 'run_impact') "v1.6.1(R2-Cache): 1-byte tasks.md edit -> run_impact"

    # Fallback stamping (no Snapshot section, with # title and without # title)
    [System.IO.File]::WriteAllText($cacheImp, "# Minimal Report`n`nBody line.`n", $Utf8NoBom)
    Set-AutoloopImpactReportHash -ImpactReportPath $cacheImp -CodeTasksSha256 $cdTaskEdit.current_hash | Out-Null
    $fbTxt1 = [System.IO.File]::ReadAllText($cacheImp, $Utf8NoBom)
    Assert-True ($fbTxt1 -match '## Snapshot & Scope Metadata' -and $fbTxt1.Contains("- **Code + Tasks SHA-256**: $($cdTaskEdit.current_hash)") -and (-not $fbTxt1.Contains("`r"))) "v1.6.1(R2-Stamp): fallback with # heading inserts Snapshot section cleanly"
    Assert-Equal (Get-AutoloopGraphImpactDecision -TasksPath $cacheTasks -RepoRoot $r2CacheDir -ImplMode 'single' -CurrentIteration 1 -Status 'running').action 'reuse' "v1.6.1(R2-Cache): fallback stamped report reuses"

    [System.IO.File]::WriteAllText($cacheImp, "Plain text only.`n", $Utf8NoBom)
    Set-AutoloopImpactReportHash -ImpactReportPath $cacheImp -CodeTasksSha256 $cdTaskEdit.current_hash | Out-Null
    $fbTxt2 = [System.IO.File]::ReadAllText($cacheImp, $Utf8NoBom)
    Assert-True ($fbTxt2 -match '## Snapshot & Scope Metadata' -and $fbTxt2.Contains("- **Code + Tasks SHA-256**: $($cdTaskEdit.current_hash)")) "v1.6.1(R2-Stamp): fallback without heading appends Snapshot section cleanly"

    # Loop 2+ gating & awaiting_confirmation & 0-open tasks
    Assert-Equal (Get-AutoloopGraphImpactDecision -TasksPath $cacheTasks -RepoRoot $r2CacheDir -ImplMode 'single' -CurrentIteration 2 -Status 'running').action 'skip_loop2_gate' "v1.6.1(R2-Loop2): single mode with 3 [P] tasks -> skip_loop2_gate"
    Assert-Equal (Get-AutoloopGraphImpactDecision -TasksPath $cacheTasks -RepoRoot $r2CacheDir -ImplMode 'team' -CurrentIteration 2 -Status 'running').action 'reuse' "v1.6.1(R2-Loop2): team mode with 3 [P] tasks + matching hash -> reuse"
    [System.IO.File]::WriteAllText((Join-Path $r2CacheDir 'src\core.py'), "def f(): return 3`n", $Utf8NoBom)
    $cdLoop2Run = Get-AutoloopGraphImpactDecision -TasksPath $cacheTasks -RepoRoot $r2CacheDir -ImplMode 'team' -CurrentIteration 2 -Status 'running'
    Assert-True ($cdLoop2Run.should_run -and $cdLoop2Run.action -eq 'run_impact') "v1.6.1(R2-Loop2): team mode with >=2 [P] tasks + mismatch -> run_impact"
    Assert-Equal (Get-AutoloopGraphImpactDecision -TasksPath $cacheTasks -RepoRoot $r2CacheDir -ImplMode 'team' -CurrentIteration 2 -Status 'awaiting_confirmation').action 'skip_confirmation' "v1.6.1(R2): awaiting_confirmation -> skip_confirmation"

    [System.IO.File]::WriteAllText($cacheTasks, "## Phase 1`n- [ ] T001 [P] Only one parallel`n- [ ] T002 Sequential`n", $Utf8NoBom)
    Assert-Equal (Get-AutoloopGraphImpactDecision -TasksPath $cacheTasks -RepoRoot $r2CacheDir -ImplMode 'team' -CurrentIteration 2 -Status 'running').action 'skip_loop2_gate' "v1.6.1(R2-Loop2): team mode with only 1 [P] task -> skip_loop2_gate"

    [System.IO.File]::WriteAllText($cacheTasks, "## Phase 1`n- [X] T001 Done`n", $Utf8NoBom)
    Assert-Equal (Get-AutoloopGraphImpactDecision -TasksPath $cacheTasks -RepoRoot $r2CacheDir -ImplMode 'team' -CurrentIteration 1 -Status 'running').action 'skip_no_open_tasks' "v1.6.1(R2): iter 1 with 0 open tasks -> skip_no_open_tasks"

    # NEW-001: End-to-end hooks.after_tasks -> /speckit-autoloop --graph cache interop (Non-Git + Git), HTML comment reuse & stale comment stripping
    $oldHex = ('a' * 64)
    $n1ImpHtml = Join-Path $r2CacheDir 'specs\001-cache\impact-report.md'
    $n1Tasks = Join-Path $r2CacheDir 'specs\001-cache\tasks.md'
    [System.IO.File]::WriteAllText($n1Tasks, "## Phase 1`n- [ ] T001 [P] A`n- [ ] T002 [P] B`n", $Utf8NoBom)
    $n1Ws = Get-AutoloopWorkspaceStatus -TasksPath $n1Tasks -RepoRoot $r2CacheDir
    [System.IO.File]::WriteAllText($n1ImpHtml, "# Impact Report`n`n<!-- speckit-graph-impact-sha256: $($n1Ws.code_tasks_sha256) -->`n", $Utf8NoBom)
    $n1HtmlDec = Get-AutoloopGraphImpactDecision -TasksPath $n1Tasks -RepoRoot $r2CacheDir -ImplMode 'single' -CurrentIteration 1 -Status 'running'
    Assert-True ((-not $n1HtmlDec.should_run) -and $n1HtmlDec.action -eq 'reuse' -and $n1HtmlDec.recorded_hash -eq $n1Ws.code_tasks_sha256) "NEW-001(PS1): HTML comment-only speckit-graph-impact-sha256 triggers reuse"

    # Stale HTML comments (standalone + inline) must be stripped by Set-AutoloopImpactReportHash
    $n1NewHex = ('b' * 64)
    [System.IO.File]::WriteAllText($n1ImpHtml, "# Impact Report`n<!-- speckit-graph-impact-sha256: $oldHex -->`nBody line <!-- speckit-graph-impact-sha256: $oldHex -->`n", $Utf8NoBom)
    Set-AutoloopImpactReportHash -ImpactReportPath $n1ImpHtml -CodeTasksSha256 $n1NewHex | Out-Null
    $n1Stripped = [System.IO.File]::ReadAllText($n1ImpHtml, $Utf8NoBom)
    Assert-True (-not $n1Stripped.Contains('speckit-graph-impact-sha256') -and -not $n1Stripped.Contains($oldHex) -and $n1Stripped.Contains("- **Code + Tasks SHA-256**: $n1NewHex")) "NEW-001(PS1): Set-AutoloopImpactReportHash strips stale standalone and inline HTML hash comments"

    # Non-Git & Git end-to-end local_impact -> autoloop cache hit
    foreach ($n1Mode in @('nongit', 'git')) {
        $n1Dir = Join-Path $TempRoot "new001_interop_${n1Mode}[v1.6.3]"
        foreach ($sub in @('src', 'specs\001-n1', 'graphify-out')) {
            [void][System.IO.Directory]::CreateDirectory((Join-Path $n1Dir $sub))
        }
        [System.IO.File]::WriteAllText((Join-Path $n1Dir 'src\app.py'), "def hello(): return 1`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $n1Dir 'specs\001-n1\tasks.md'), "## Phase 1`n- [ ] T001 [P] Update ``src/app.py```n- [ ] T002 [P] Document API`n", $Utf8NoBom)
        $n1Graph = [ordered]@{
            nodes = @([ordered]@{ id = 'n_app'; label = 'hello()'; source_file = 'src/app.py'; source_location = 'L1'; file_type = 'code' })
            links = @()
        }
        [System.IO.File]::WriteAllText((Join-Path $n1Dir 'graphify-out\graph.json'), (($n1Graph | ConvertTo-Json -Depth 6) -replace "`r`n", "`n") + "`n", $Utf8NoBom)
        if ($n1Mode -eq 'git') {
            Push-Location -LiteralPath $n1Dir
            try {
                Invoke-GitQuiet @('init', '-b', 'main')
                Invoke-GitQuiet @('config', 'user.email', 'test@example.com')
                Invoke-GitQuiet @('config', 'user.name', 'Test User')
                Invoke-GitQuiet @('add', '.')
                Invoke-GitQuiet @('commit', '-m', 'init')
            } finally { Pop-Location }
        }
        $n1ImpPath = Join-Path $n1Dir 'specs\001-n1\impact-report.md'
        $n1ImpRes = Invoke-SpecKitGraphLocalImpact -GraphPath (Join-Path $n1Dir 'graphify-out\graph.json') -TasksPath (Join-Path $n1Dir 'specs\001-n1\tasks.md') -RepoRoot $n1Dir -OutputMarkdownPath $n1ImpPath
        $n1AutoWs = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001-n1/tasks.md' -RepoRoot $n1Dir
        Assert-Equal $n1ImpRes.code_tasks_sha256 $n1AutoWs.code_tasks_sha256 "NEW-001(PS1 $n1Mode): local_impact code_tasks_sha256 matches Get-AutoloopWorkspaceStatus"
        $n1ImpTxt = [System.IO.File]::ReadAllText($n1ImpPath, $Utf8NoBom)
        Assert-True ($n1ImpTxt.Contains("- **Code + Tasks SHA-256**: $($n1AutoWs.code_tasks_sha256)")) "NEW-001(PS1 $n1Mode): impact-report.md contains stamped Code + Tasks SHA-256"
        $n1Dec = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-n1/tasks.md' -RepoRoot $n1Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
        Assert-True ((-not $n1Dec.should_run) -and $n1Dec.action -eq 'reuse' -and $n1Dec.recorded_hash -eq $n1Dec.current_hash) "NEW-001(PS1 $n1Mode): autoloop gets immediate cache reuse after local_impact"
    }

    # NEW-163-001: Invoke-SpecKitGraphLocalImpact from PWD != RepoRoot with decoy specs/ in CWD
    $n163Repo = Join-Path $TempRoot 'new163_001_repo[v1.6.7]'
    $n163Decoy = Join-Path $TempRoot 'new163_001_decoy_cwd'
    foreach ($sub in @('src', 'specs\001-n1', 'graphify-out')) {
        [void][System.IO.Directory]::CreateDirectory((Join-Path $n163Repo $sub))
    }
    [void][System.IO.Directory]::CreateDirectory((Join-Path $n163Decoy 'specs\001-n1'))
    [void][System.IO.Directory]::CreateDirectory((Join-Path $n163Decoy 'src'))
    [System.IO.File]::WriteAllText((Join-Path $n163Repo 'src\real_mod.py'), "def real_fn(): return 42`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $n163Repo 'specs\001-n1\tasks.md'), "## Phase 1`n- [ ] T001 [P] Update ``src/real_mod.py```n- [ ] T002 [P] Document API`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $n163Repo 'specs\001-n1\plan.md'), "# Real Plan`nTouch ``src/real_mod.py```n", $Utf8NoBom)
    $n163Graph = [ordered]@{
        nodes = @([ordered]@{ id = 'n_real'; label = 'real_fn()'; source_file = 'src/real_mod.py'; source_location = 'L1'; file_type = 'code' })
        links = @()
    }
    [System.IO.File]::WriteAllText((Join-Path $n163Repo 'graphify-out\graph.json'), (($n163Graph | ConvertTo-Json -Depth 6) -replace "`r`n", "`n") + "`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $n163Decoy 'src\decoy_mod.py'), "def decoy_fn(): return 0`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $n163Decoy 'specs\001-n1\tasks.md'), "## Phase 1`n- [ ] T001 [P] Update ``src/decoy_mod.py```n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $n163Decoy 'specs\001-n1\plan.md'), "# Decoy Plan`nTouch ``src/decoy_mod.py```n", $Utf8NoBom)
    Push-Location -LiteralPath $n163Decoy
    try {
        $n163ImpRes = Invoke-SpecKitGraphLocalImpact -GraphPath 'graphify-out/graph.json' -TasksPath 'specs/001-n1/tasks.md' -PlanPath 'specs/001-n1/plan.md' -RepoRoot $n163Repo -OutputMarkdownPath 'specs/001-n1/impact-report.md'
    } finally { Pop-Location }
    $n163Ws = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001-n1/tasks.md' -RepoRoot $n163Repo
    Assert-True ($n163ImpRes.target_files -contains 'src/real_mod.py') "NEW-163-001(PS1): target_files includes src/real_mod.py from RepoRoot"
    Assert-True ($n163ImpRes.target_files -notcontains 'src/decoy_mod.py') "NEW-163-001(PS1): target_files excludes decoy src/decoy_mod.py from CWD"
    Assert-True ((-not [string]::IsNullOrWhiteSpace($n163ImpRes.code_tasks_sha256)) -and $n163ImpRes.code_tasks_sha256 -eq $n163Ws.code_tasks_sha256) "NEW-163-001(PS1): code_tasks_sha256 non-null and matches Get-AutoloopWorkspaceStatus"
    $n163ImpFile = Join-Path $n163Repo 'specs\001-n1\impact-report.md'
    Assert-True (Test-Path -LiteralPath $n163ImpFile -PathType Leaf) "NEW-163-001(PS1): impact-report.md created under RepoRoot"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $n163Decoy 'specs\001-n1\impact-report.md'))) "NEW-163-001(PS1): impact-report.md NOT created in decoy CWD"
    $n163ImpTxt = [System.IO.File]::ReadAllText($n163ImpFile, $Utf8NoBom)
    Assert-True ($n163ImpTxt.Contains("- **Code + Tasks SHA-256**: $($n163Ws.code_tasks_sha256)")) "NEW-163-001(PS1): impact-report.md contains Code + Tasks SHA-256"
    $n163Dec = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-n1/tasks.md' -RepoRoot $n163Repo -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ((-not $n163Dec.should_run) -and $n163Dec.action -eq 'reuse' -and $n163Dec.recorded_hash -eq $n163Ws.code_tasks_sha256) "NEW-163-001(PS1): autoloop decision reuses stamped report"

    # NEW-163-002: Fenced code block comment/hash MUST be ignored & preserved verbatim; stamp outside fence
    $n163FakeHex = ('f' * 64)
    $n163FenceDir = Join-Path $TempRoot 'new163_002_fence'
    [void][System.IO.Directory]::CreateDirectory((Join-Path $n163FenceDir 'specs\001-f'))
    $n163FenceTasks = Join-Path $n163FenceDir 'specs\001-f\tasks.md'
    $n163FenceImp = Join-Path $n163FenceDir 'specs\001-f\impact-report.md'
    [System.IO.File]::WriteAllText($n163FenceTasks, "## Phase 1`n- [ ] T001 [P] A`n- [ ] T002 [P] B`n", $Utf8NoBom)
    $n163FenceBlock = "``````bash`n# shell comment heading`n- **Code + Tasks SHA-256**: $n163FakeHex`n<!-- speckit-graph-impact-sha256: $n163FakeHex -->`necho hello`n``````"
    $n163FenceInit = "$n163FenceBlock`n`nBody text without H1.`n"
    [System.IO.File]::WriteAllText($n163FenceImp, $n163FenceInit, $Utf8NoBom)
    $n163FDec1 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-f/tasks.md' -RepoRoot $n163FenceDir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ($null -eq $n163FDec1.recorded_hash -and $n163FDec1.should_run -and $n163FDec1.action -eq 'run_impact') "NEW-163-002(PS1): fake hash inside fenced block must yield recorded_hash=null and run_impact"
    $n163RealHex = $n163FDec1.current_hash
    Set-AutoloopImpactReportHash -ImpactReportPath $n163FenceImp -CodeTasksSha256 $n163RealHex | Out-Null
    $n163FenceAfter = [System.IO.File]::ReadAllText($n163FenceImp, $Utf8NoBom)
    Assert-True ($n163FenceAfter.StartsWith($n163FenceBlock + "`n")) "NEW-163-002(PS1): fenced block preserved 100% verbatim at top of file"
    Assert-True ($n163FenceAfter.Contains("`n## Snapshot & Scope Metadata`n") -and $n163FenceAfter.Contains("- **Code + Tasks SHA-256**: $n163RealHex")) "NEW-163-002(PS1): Snapshot & Scope Metadata + real hash appended outside fence"
    Assert-True ($n163FenceAfter.IndexOf('## Snapshot & Scope Metadata') -gt $n163FenceAfter.IndexOf('echo hello')) "NEW-163-002(PS1): stamped metadata section is strictly after fenced block"
    $n163FDec2 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-f/tasks.md' -RepoRoot $n163FenceDir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ((-not $n163FDec2.should_run) -and $n163FDec2.action -eq 'reuse' -and $n163FDec2.recorded_hash -eq $n163RealHex) "NEW-163-002(PS1): re-check returns action=reuse with recorded_hash==real_hex"

    # NEW-164-001: ForOutput decoy CWD (sibling + child subdir) vs parent-CWD invocation for BOTH local_scout and local_impact
    Write-Host "=== [PS1] NEW-164-001/002/003: ForOutput decoy/parent-CWD, RepoRoot='' inferred root, Markdown edge cases ==="
    $n164Parent = Join-Path $TempRoot 'new164_001_parent'
    $n164Repo = Join-Path $n164Parent 'proj[v1.6]'
    $n164SibDecoy = Join-Path $TempRoot 'new164_001_sib_decoy'
    $n164SubDecoy = Join-Path $n164Repo 'sub'
    foreach ($d164 in @(
        (Join-Path $n164Repo 'src'),
        (Join-Path $n164Repo 'specs\001-base'),
        (Join-Path $n164Repo 'graphify-out'),
        (Join-Path $n164SubDecoy 'specs\new-feat-sub-scout'),
        (Join-Path $n164SubDecoy 'specs\new-feat-sub-impact'),
        (Join-Path $n164SibDecoy 'specs\new-feat-sib-scout'),
        (Join-Path $n164SibDecoy 'specs\new-feat-sib-impact')
    )) {
        [void][System.IO.Directory]::CreateDirectory($d164)
    }
    [System.IO.File]::WriteAllText((Join-Path $n164Repo 'src\real.py'), "def real_fn(): return 1`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $n164Repo 'specs\001-base\tasks.md'), "## Phase 1`n- [ ] T001 Update ``src/real.py```n", $Utf8NoBom)
    $n164GraphJson = '{"nodes":[{"id":"n_real","label":"real_fn()","source_file":"src/real.py","source_location":"L1","file_type":"code"}],"links":[]}' + "`n"
    [System.IO.File]::WriteAllText((Join-Path $n164Repo 'graphify-out\graph.json'), $n164GraphJson, $Utf8NoBom)

    # (a) Sibling decoy CWD containing pre-existing specs/new-feat-sib-*
    Push-Location -LiteralPath $n164SibDecoy
    try {
        [void](Invoke-SpecKitGraphLocalScout -GraphPath 'graphify-out/graph.json' -RepoRoot $n164Repo -OutputMarkdownPath 'specs/new-feat-sib-scout/graph-context.md')
        [void](Invoke-SpecKitGraphLocalImpact -GraphPath 'graphify-out/graph.json' -TasksPath 'specs/001-base/tasks.md' -RepoRoot $n164Repo -OutputMarkdownPath 'specs/new-feat-sib-impact/impact-report.md')
    } finally { Pop-Location }
    Assert-True (Test-Path -LiteralPath (Join-Path $n164Repo 'specs\new-feat-sib-scout\graph-context.md') -PathType Leaf) "NEW-164-001(PS1 sib scout): written under RepoRoot"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $n164SibDecoy 'specs\new-feat-sib-scout\graph-context.md'))) "NEW-164-001(PS1 sib scout): NOT written into sibling decoy"
    Assert-True (Test-Path -LiteralPath (Join-Path $n164Repo 'specs\new-feat-sib-impact\impact-report.md') -PathType Leaf) "NEW-164-001(PS1 sib impact): written under RepoRoot"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $n164SibDecoy 'specs\new-feat-sib-impact\impact-report.md'))) "NEW-164-001(PS1 sib impact): NOT written into sibling decoy"

    # (b) Child-subdir decoy RepoRoot/sub containing pre-existing RepoRoot/sub/specs/new-feat-sub-*
    Push-Location -LiteralPath $n164SubDecoy
    try {
        [void](Invoke-SpecKitGraphLocalScout -GraphPath 'graphify-out/graph.json' -RepoRoot $n164Repo -OutputMarkdownPath 'specs/new-feat-sub-scout/graph-context.md')
        [void](Invoke-SpecKitGraphLocalImpact -GraphPath 'graphify-out/graph.json' -TasksPath 'specs/001-base/tasks.md' -RepoRoot $n164Repo -OutputMarkdownPath 'specs/new-feat-sub-impact/impact-report.md')
    } finally { Pop-Location }
    Assert-True (Test-Path -LiteralPath (Join-Path $n164Repo 'specs\new-feat-sub-scout\graph-context.md') -PathType Leaf) "NEW-164-001(PS1 sub scout): written under RepoRoot"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $n164SubDecoy 'specs\new-feat-sub-scout\graph-context.md'))) "NEW-164-001(PS1 sub scout): NOT written into child-subdir decoy"
    Assert-True (Test-Path -LiteralPath (Join-Path $n164Repo 'specs\new-feat-sub-impact\impact-report.md') -PathType Leaf) "NEW-164-001(PS1 sub impact): written under RepoRoot"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $n164SubDecoy 'specs\new-feat-sub-impact\impact-report.md'))) "NEW-164-001(PS1 sub impact): NOT written into child-subdir decoy"

    # (c) Parent-CWD invocation (PWD = parent of proj[v1.6], RepoRoot = 'proj[v1.6]', OutputMarkdownPath = 'proj[v1.6]/specs/new-feat/...')
    Push-Location -LiteralPath $n164Parent
    try {
        [void](Invoke-SpecKitGraphLocalScout -GraphPath 'proj[v1.6]/graphify-out/graph.json' -RepoRoot 'proj[v1.6]' -OutputMarkdownPath 'proj[v1.6]/specs/new-feat-par-scout/graph-context.md')
        [void](Invoke-SpecKitGraphLocalImpact -GraphPath 'proj[v1.6]/graphify-out/graph.json' -TasksPath 'proj[v1.6]/specs/001-base/tasks.md' -RepoRoot 'proj[v1.6]' -OutputMarkdownPath 'proj[v1.6]/specs/new-feat-par-impact/impact-report.md')
    } finally { Pop-Location }
    Assert-True (Test-Path -LiteralPath (Join-Path $n164Repo 'specs\new-feat-par-scout\graph-context.md') -PathType Leaf) "NEW-164-001(PS1 parent scout): written cleanly to proj[v1.6]/specs/new-feat-par-scout/graph-context.md"
    Assert-True (Test-Path -LiteralPath (Join-Path $n164Repo 'specs\new-feat-par-impact\impact-report.md') -PathType Leaf) "NEW-164-001(PS1 parent impact): written cleanly to proj[v1.6]/specs/new-feat-par-impact/impact-report.md"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $n164Repo 'proj[v1.6]'))) "NEW-164-001(PS1 parent): must NOT double proj[v1.6]/proj[v1.6]"

    # NEW-164-002: RepoRoot='' inferred root for non-graphify-out GraphPath (relative + absolute) across local_scout and local_impact
    $n164_2Repo = Join-Path $TempRoot 'new164_002_repo[v1.6]'
    $n164_2Plain = Join-Path $TempRoot 'new164_002_plain'
    $n164_2Other = Join-Path $TempRoot 'new164_002_other_cwd'
    foreach ($d2 in @(
        (Join-Path $n164_2Repo 'src'),
        (Join-Path $n164_2Repo 'custom'),
        (Join-Path $n164_2Repo 'specs\001-t'),
        (Join-Path $n164_2Repo '.specify'),
        (Join-Path $n164_2Plain 'src'),
        (Join-Path $n164_2Plain 'custom'),
        $n164_2Other
    )) {
        [void][System.IO.Directory]::CreateDirectory($d2)
    }
    $n164_2GraphJson = '{"nodes":[{"id":"n_app","label":"app_fn()","source_file":"src/app.py","source_location":"L1","file_type":"code"}],"links":[]}' + "`n"
    [System.IO.File]::WriteAllText((Join-Path $n164_2Repo 'src\app.py'), "def app_fn(): return 1`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $n164_2Repo 'specs\001-t\tasks.md'), "## Phase 1`n- [ ] T001 Update ``src/app.py```n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $n164_2Repo 'custom\graph.json'), $n164_2GraphJson, $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $n164_2Plain 'src\app.py'), "def app_fn(): return 1`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $n164_2Plain 'custom\graph.json'), $n164_2GraphJson, $Utf8NoBom)

    Push-Location -LiteralPath $n164_2Repo
    try {
        [void](Invoke-SpecKitGraphLocalScout -GraphPath 'custom/graph.json' -RepoRoot '' -OutputMarkdownPath 'out.md')
        [void](Invoke-SpecKitGraphLocalScout -GraphPath 'custom/graph.json' -RepoRoot '' -OutputMarkdownPath 'specs/brand_new/graph-context.md')
        [void](Invoke-SpecKitGraphLocalImpact -GraphPath 'custom/graph.json' -TasksPath 'specs/001-t/tasks.md' -RepoRoot '' -OutputMarkdownPath 'out_imp.md')
        [void](Invoke-SpecKitGraphLocalImpact -GraphPath 'custom/graph.json' -TasksPath 'specs/001-t/tasks.md' -RepoRoot '' -OutputMarkdownPath 'specs/brand_new_imp/impact-report.md')
    } finally { Pop-Location }
    Assert-True (Test-Path -LiteralPath (Join-Path $n164_2Repo 'out.md') -PathType Leaf) "NEW-164-002(PS1 rel scout out.md): written under repo root"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $n164_2Repo 'custom\out.md'))) "NEW-164-002(PS1 rel scout out.md): NOT written under custom/"
    Assert-True (Test-Path -LiteralPath (Join-Path $n164_2Repo 'specs\brand_new\graph-context.md') -PathType Leaf) "NEW-164-002(PS1 rel scout nested): written under repo root"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $n164_2Repo 'custom\specs\brand_new\graph-context.md'))) "NEW-164-002(PS1 rel scout nested): NOT written under custom/"
    Assert-True (Test-Path -LiteralPath (Join-Path $n164_2Repo 'out_imp.md') -PathType Leaf) "NEW-164-002(PS1 rel impact out_imp.md): written under repo root"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $n164_2Repo 'custom\out_imp.md'))) "NEW-164-002(PS1 rel impact out_imp.md): NOT written under custom/"
    Assert-True (Test-Path -LiteralPath (Join-Path $n164_2Repo 'specs\brand_new_imp\impact-report.md') -PathType Leaf) "NEW-164-002(PS1 rel impact nested): written under repo root"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $n164_2Repo 'custom\specs\brand_new_imp\impact-report.md'))) "NEW-164-002(PS1 rel impact nested): NOT written under custom/"

    Push-Location -LiteralPath $n164_2Plain
    try {
        [void](Invoke-SpecKitGraphLocalScout -GraphPath 'custom/graph.json' -RepoRoot '' -OutputMarkdownPath 'specs/brand_new/graph-context.md')
        [void](Invoke-SpecKitGraphLocalImpact -GraphPath 'custom/graph.json' -TargetPaths @('src/app.py') -RepoRoot '' -OutputMarkdownPath 'out.md')
    } finally { Pop-Location }
    Assert-True (Test-Path -LiteralPath (Join-Path $n164_2Plain 'specs\brand_new\graph-context.md') -PathType Leaf) "NEW-164-002(PS1 plain rel scout): written under plain repo root"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $n164_2Plain 'custom\specs\brand_new\graph-context.md'))) "NEW-164-002(PS1 plain rel scout): NOT written under custom/"
    Assert-True (Test-Path -LiteralPath (Join-Path $n164_2Plain 'out.md') -PathType Leaf) "NEW-164-002(PS1 plain rel impact): written under plain repo root"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $n164_2Plain 'custom\out.md'))) "NEW-164-002(PS1 plain rel impact): NOT written under custom/"

    $n164_2AbsGraph = Join-Path $n164_2Repo 'custom\graph.json'
    Push-Location -LiteralPath $n164_2Other
    try {
        [void](Invoke-SpecKitGraphLocalScout -GraphPath $n164_2AbsGraph -RepoRoot '' -OutputMarkdownPath 'out_abs.md')
        [void](Invoke-SpecKitGraphLocalScout -GraphPath $n164_2AbsGraph -RepoRoot '' -OutputMarkdownPath 'specs/brand_new_abs/graph-context.md')
        [void](Invoke-SpecKitGraphLocalImpact -GraphPath $n164_2AbsGraph -TasksPath 'specs/001-t/tasks.md' -RepoRoot '' -OutputMarkdownPath 'out_imp_abs.md')
        [void](Invoke-SpecKitGraphLocalImpact -GraphPath $n164_2AbsGraph -TasksPath 'specs/001-t/tasks.md' -RepoRoot '' -OutputMarkdownPath 'specs/brand_new_imp_abs/impact-report.md')
    } finally { Pop-Location }
    foreach ($absRel in @('out_abs.md', 'specs\brand_new_abs\graph-context.md', 'out_imp_abs.md', 'specs\brand_new_imp_abs\impact-report.md')) {
        Assert-True (Test-Path -LiteralPath (Join-Path $n164_2Repo $absRel) -PathType Leaf) "NEW-164-002(PS1 abs): $absRel written under repo root"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path (Join-Path $n164_2Repo 'custom') $absRel))) "NEW-164-002(PS1 abs): $absRel NOT written under custom/"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $n164_2Other $absRel))) "NEW-164-002(PS1 abs): $absRel NOT written under other CWD"
    }

    # NEW-165-001: inferRepoRoot Tier 4 gp + CWD upper-bound guard against parent decoy par_with_specs/specs/decoy/
    Write-Host "=== [PS1] NEW-165-001/002/003/006/007: inferRepoRoot upper-bound, CR-only, multiline HTML, list-item fence, CodeTasksSha256 decoy CWD ==="
    $n165Par = Join-Path $TempRoot 'par_with_specs'
    $n165PlainCustom = Join-Path $n165Par 'repo_plain_custom'
    $n165RootPlain = Join-Path $n165Par 'root_plain'
    $n165RootPlainNoSpecs = Join-Path $n165Par 'root_plain_no_specs'
    foreach ($d165 in @(
        (Join-Path $n165Par 'specs\decoy'),
        (Join-Path $n165PlainCustom 'src'),
        (Join-Path $n165PlainCustom 'custom'),
        (Join-Path $n165RootPlain 'src'),
        (Join-Path $n165RootPlain 'specs\001-t'),
        (Join-Path $n165RootPlainNoSpecs 'src')
    )) {
        [void][System.IO.Directory]::CreateDirectory($d165)
    }
    $n165GraphJson = '{"nodes":[{"id":"n_a","label":"a_fn()","source_file":"src/a.py","source_location":"L1","file_type":"code"}],"links":[]}' + "`n"
    foreach ($r165 in @($n165PlainCustom, $n165RootPlain, $n165RootPlainNoSpecs)) {
        [System.IO.File]::WriteAllText((Join-Path $r165 'src\a.py'), "def a_fn(): return 1`n", $Utf8NoBom)
    }
    [System.IO.File]::WriteAllText((Join-Path $n165PlainCustom 'custom\graph.json'), $n165GraphJson, $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $n165RootPlain 'graph.json'), $n165GraphJson, $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $n165RootPlain 'specs\001-t\tasks.md'), "## Phase 1`n- [ ] T001 Update ``src/a.py```n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $n165RootPlainNoSpecs 'graph.json'), $n165GraphJson, $Utf8NoBom)

    # (a) repo_plain_custom: CWD = repo_plain_custom, RepoRoot = '', GraphPath = './custom/graph.json'
    Push-Location -LiteralPath $n165PlainCustom
    try {
        [void](Invoke-SpecKitGraphLocalScout -GraphPath './custom/graph.json' -RepoRoot '' -OutputMarkdownPath 'out_a.md')
        [void](Invoke-SpecKitGraphLocalImpact -GraphPath './custom/graph.json' -TargetPaths @('src/a.py') -RepoRoot '' -OutputMarkdownPath 'out_a_imp.md')
    } finally { Pop-Location }
    foreach ($outA in @('out_a.md', 'out_a_imp.md')) {
        Assert-True (Test-Path -LiteralPath (Join-Path $n165PlainCustom $outA) -PathType Leaf) "NEW-165-001(PS1 a): $outA written under repo_plain_custom/"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $n165Par $outA))) "NEW-165-001(PS1 a): $outA NOT leaked under par_with_specs/"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path (Join-Path $n165PlainCustom 'custom') $outA))) "NEW-165-001(PS1 a): $outA NOT leaked under custom/"
    }

    # (b) root_plain: invoked from BOTH CWD = root_plain ('./graph.json') AND CWD = par_with_specs ('root_plain/graph.json')
    Push-Location -LiteralPath $n165RootPlain
    try {
        [void](Invoke-SpecKitGraphLocalScout -GraphPath './graph.json' -RepoRoot '' -OutputMarkdownPath 'specs/out_b1.md')
        [void](Invoke-SpecKitGraphLocalImpact -GraphPath './graph.json' -TasksPath 'specs/001-t/tasks.md' -RepoRoot '' -OutputMarkdownPath 'specs/out_b1_imp.md')
    } finally { Pop-Location }
    Push-Location -LiteralPath $n165Par
    try {
        [void](Invoke-SpecKitGraphLocalScout -GraphPath 'root_plain/graph.json' -RepoRoot '' -OutputMarkdownPath 'specs/out_b2.md')
        [void](Invoke-SpecKitGraphLocalImpact -GraphPath 'root_plain/graph.json' -TasksPath 'specs/001-t/tasks.md' -RepoRoot '' -OutputMarkdownPath 'specs/out_b2_imp.md')
    } finally { Pop-Location }
    foreach ($outB in @('out_b1.md', 'out_b1_imp.md', 'out_b2.md', 'out_b2_imp.md')) {
        Assert-True (Test-Path -LiteralPath (Join-Path (Join-Path $n165RootPlain 'specs') $outB) -PathType Leaf) "NEW-165-001(PS1 b): specs/$outB written under root_plain/specs/"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path (Join-Path $n165Par 'specs') $outB))) "NEW-165-001(PS1 b): specs/$outB NOT leaked under par_with_specs/specs/"
    }

    # (c) root_plain_no_specs: CWD = root_plain_no_specs, RepoRoot = '', GraphPath = './graph.json'
    Push-Location -LiteralPath $n165RootPlainNoSpecs
    try {
        [void](Invoke-SpecKitGraphLocalScout -GraphPath './graph.json' -RepoRoot '' -OutputMarkdownPath 'out_c.md')
        [void](Invoke-SpecKitGraphLocalImpact -GraphPath './graph.json' -TargetPaths @('src/a.py') -RepoRoot '' -OutputMarkdownPath 'out_c_imp.md')
    } finally { Pop-Location }
    foreach ($outC in @('out_c.md', 'out_c_imp.md')) {
        Assert-True (Test-Path -LiteralPath (Join-Path $n165RootPlainNoSpecs $outC) -PathType Leaf) "NEW-165-001(PS1 c): $outC written under root_plain_no_specs/"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $n165Par $outC))) "NEW-165-001(PS1 c): $outC NOT leaked under par_with_specs/"
    }

    # NEW-165-007 (Part 2): Direct PS1 decoy-CWD test for Get-SpecKitGraphCodeTasksSha256
    $n165CtRepo = Join-Path $TempRoot 'new165_007_ct_repo[v1.6]'
    $n165CtDecoy = Join-Path $TempRoot 'new165_007_ct_decoy'
    foreach ($dCt in @(
        (Join-Path $n165CtRepo 'src'),
        (Join-Path $n165CtRepo 'specs\001-t'),
        (Join-Path $n165CtDecoy 'specs\001-t')
    )) {
        [void][System.IO.Directory]::CreateDirectory($dCt)
    }
    [System.IO.File]::WriteAllText((Join-Path $n165CtRepo 'src\app.py'), "def real(): return 1`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $n165CtRepo 'specs\001-t\tasks.md'), "## Phase 1`n- [ ] T001 Real task`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $n165CtDecoy 'specs\001-t\tasks.md'), "## Phase 1`n- [ ] T001 Conflicting decoy task`n", $Utf8NoBom)
    Push-Location -LiteralPath $n165CtDecoy
    try {
        $n165CtGot = Get-SpecKitGraphCodeTasksSha256 -TasksPath 'specs/001-t/tasks.md' -RepoRoot $n165CtRepo
    } finally { Pop-Location }
    $n165CtWs = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001-t/tasks.md' -RepoRoot $n165CtRepo
    Assert-True ($n165CtGot.code_tasks_sha256 -match '^[0-9a-f]{64}$') "NEW-165-007(PS1): Get-SpecKitGraphCodeTasksSha256 returns 64-hex hash"
    Assert-Equal $n165CtGot.code_tasks_sha256 $n165CtWs.code_tasks_sha256 "NEW-165-007(PS1): code_tasks_sha256 matches Get-AutoloopWorkspaceStatus from decoy CWD"
    Assert-Equal $n165CtGot.code_fingerprint $n165CtWs.code_fingerprint "NEW-165-007(PS1): code_fingerprint matches Get-AutoloopWorkspaceStatus from decoy CWD"
    Assert-Equal $n165CtGot.tasks_sha256 $n165CtWs.tasks_sha256 "NEW-165-007(PS1): tasks_sha256 matches Get-AutoloopWorkspaceStatus from decoy CWD"

    # NEW-164-003: Markdown fence/indented/inline-backtick edge cases in autoloop-protocol.md (PS1)
    $n164_3Dir = Join-Path $TempRoot 'new164_003_md'
    [void][System.IO.Directory]::CreateDirectory((Join-Path $n164_3Dir 'specs\001-m'))
    $n164_3Tasks = Join-Path $n164_3Dir 'specs\001-m\tasks.md'
    $n164_3Imp = Join-Path $n164_3Dir 'specs\001-m\impact-report.md'
    [System.IO.File]::WriteAllText($n164_3Tasks, "## Phase 1`n- [ ] T001 [P] A`n- [ ] T002 [P] B`n", $Utf8NoBom)
    $n164Fake = ('e' * 64)
    $bt3 = '```'
    $bt4 = '````'
    $n164MdCases = @(
        @{
            name = '01_tilde_fence'
            preserve = (@('~~~bash', '# tilde heading', "- **Code + Tasks SHA-256**: $n164Fake", "<!-- speckit-graph-impact-sha256: $n164Fake -->", 'echo tilde', '~~~') -join "`n")
            body = (@('~~~bash', '# tilde heading', "- **Code + Tasks SHA-256**: $n164Fake", "<!-- speckit-graph-impact-sha256: $n164Fake -->", 'echo tilde', '~~~', '', 'Body after tilde fence.') -join "`n") + "`n"
            beforeToken = ''
        },
        @{
            name = '02_four_backtick_fence'
            preserve = (@("${bt4}markdown", "${bt3}bash", "- **Code + Tasks SHA-256**: $n164Fake", "<!-- speckit-graph-impact-sha256: $n164Fake -->", $bt3, $bt4) -join "`n")
            body = (@("${bt4}markdown", "${bt3}bash", "- **Code + Tasks SHA-256**: $n164Fake", "<!-- speckit-graph-impact-sha256: $n164Fake -->", $bt3, $bt4, '', 'Body after 4-backtick fence.') -join "`n") + "`n"
            beforeToken = ''
        },
        @{
            name = '06_unclosed_fence'
            preserve = (@("${bt3}bash", "- **Code + Tasks SHA-256**: $n164Fake", "<!-- speckit-graph-impact-sha256: $n164Fake -->", 'echo unclosed') -join "`n")
            body = (@("${bt3}bash", "- **Code + Tasks SHA-256**: $n164Fake", "<!-- speckit-graph-impact-sha256: $n164Fake -->", 'echo unclosed') -join "`n") + "`n"
            beforeToken = "${bt3}bash"
        },
        @{
            name = '08_4space_indented'
            preserve = (@("    ${bt3}bash", "    - **Code + Tasks SHA-256**: $n164Fake", "    <!-- speckit-graph-impact-sha256: $n164Fake -->", "    ${bt3}") -join "`n")
            body = (@('Example indented block:', '', "    ${bt3}bash", "    - **Code + Tasks SHA-256**: $n164Fake", "    <!-- speckit-graph-impact-sha256: $n164Fake -->", "    ${bt3}", '', 'Trailing text.') -join "`n") + "`n"
            beforeToken = ''
        },
        @{
            name = '09_4space_comment_nofence'
            preserve = (@("    - **Code + Tasks SHA-256**: $n164Fake", "    <!-- speckit-graph-impact-sha256: $n164Fake -->") -join "`n")
            body = (@('Example indented comment without fence:', '', "    - **Code + Tasks SHA-256**: $n164Fake", "    <!-- speckit-graph-impact-sha256: $n164Fake -->", '', 'Trailing text.') -join "`n") + "`n"
            beforeToken = ''
        },
        @{
            name = '10_inline_backtick_comment'
            preserve = ('Example: `' + "<!-- speckit-graph-impact-sha256: $n164Fake -->" + '` inline')
            body = (@('# Impact Report', '', ('Example: `' + "<!-- speckit-graph-impact-sha256: $n164Fake -->" + '` inline')) -join "`n") + "`n"
            beforeToken = ''
        }
    )
    foreach ($mc in $n164MdCases) {
        [System.IO.File]::WriteAllText($n164_3Imp, $mc.body, $Utf8NoBom)
        $mDec1 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-m/tasks.md' -RepoRoot $n164_3Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
        Assert-True ($null -eq $mDec1.recorded_hash -and $mDec1.should_run -and $mDec1.action -eq 'run_impact') "NEW-164-003(PS1 $($mc.name)): fake hash must be ignored (recorded_hash=null, action=run_impact)"
        $mRealHex = $mDec1.current_hash
        [void](Set-AutoloopImpactReportHash -ImpactReportPath $n164_3Imp -CodeTasksSha256 $mRealHex)
        $mAfter = [System.IO.File]::ReadAllText($n164_3Imp, $Utf8NoBom)
        Assert-True (-not $mAfter.Contains("`r")) "NEW-164-003(PS1 $($mc.name)): stamped file is pure LF"
        Assert-True ($mAfter.Contains($mc.preserve)) "NEW-164-003(PS1 $($mc.name)): original fenced/indented/inline-backtick snippet preserved untouched"
        Assert-True ($mAfter.Contains("- **Code + Tasks SHA-256**: $mRealHex")) "NEW-164-003(PS1 $($mc.name)): real SHA-256 stamped"
        if (-not [string]::IsNullOrEmpty($mc.beforeToken)) {
            $snapPos = $mAfter.IndexOf('## Snapshot & Scope Metadata')
            $tokPos = $mAfter.IndexOf($mc.beforeToken)
            Assert-True ($snapPos -ge 0 -and $tokPos -gt $snapPos) "NEW-164-003(PS1 $($mc.name)): metadata stamped strictly BEFORE unclosed fence"
        }
        $mDec2 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-m/tasks.md' -RepoRoot $n164_3Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
        Assert-True ((-not $mDec2.should_run) -and $mDec2.action -eq 'reuse' -and $mDec2.recorded_hash -eq $mRealHex -and $mDec2.recorded_hash -eq $mDec2.current_hash) "NEW-164-003(PS1 $($mc.name)): re-check returns action=reuse with recorded_hash==current_hash"
    }

    # NEW-165-002: Standalone CR-only (\r) line endings parity in autoloop-protocol.md (PS1)
    $n165CurHash = (Get-AutoloopWorkspaceStatus -TasksPath 'specs/001-m/tasks.md' -RepoRoot $n164_3Dir).code_tasks_sha256
    $n165CrReuse = "# Impact Report`r- **Code + Tasks SHA-256**: $n165CurHash`r"
    [System.IO.File]::WriteAllText($n164_3Imp, $n165CrReuse, $Utf8NoBom)
    $n165CrDec1 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-m/tasks.md' -RepoRoot $n164_3Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ((-not $n165CrDec1.should_run) -and $n165CrDec1.action -eq 'reuse' -and $n165CrDec1.recorded_hash -eq $n165CurHash) "NEW-165-002(PS1 CR-only reuse): CR-only real hash triggers reuse"

    $n165CrFence = "# Impact Report`r${bt3}bash`r- **Code + Tasks SHA-256**: $n164Fake`r${bt3}`r"
    [System.IO.File]::WriteAllText($n164_3Imp, $n165CrFence, $Utf8NoBom)
    $n165CrFDec1 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-m/tasks.md' -RepoRoot $n164_3Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ($null -eq $n165CrFDec1.recorded_hash -and $n165CrFDec1.should_run -and $n165CrFDec1.action -eq 'run_impact') "NEW-165-002(PS1 CR-only fence): fenced fake hash ignored (recorded_hash=null, action=run_impact)"
    [void](Set-AutoloopImpactReportHash -ImpactReportPath $n164_3Imp -CodeTasksSha256 $n165CurHash)
    Assert-FileUtf8NoBomLf -LiteralPath $n164_3Imp -Context "NEW-165-002(PS1 CR-only fence stamped)"
    $n165CrAfter = [System.IO.File]::ReadAllText($n164_3Imp, $Utf8NoBom)
    $n165CrPres = (@("${bt3}bash", "- **Code + Tasks SHA-256**: $n164Fake", $bt3) -join "`n")
    Assert-True ($n165CrAfter.Contains($n165CrPres)) "NEW-165-002(PS1 CR-only fence): preserves LF-normalized fenced fake hash"
    Assert-True ($n165CrAfter.Contains("- **Code + Tasks SHA-256**: $n165CurHash")) "NEW-165-002(PS1 CR-only fence): stamps real hash"
    $n165CrFDec2 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-m/tasks.md' -RepoRoot $n164_3Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ((-not $n165CrFDec2.should_run) -and $n165CrFDec2.action -eq 'reuse' -and $n165CrFDec2.recorded_hash -eq $n165CurHash) "NEW-165-002(PS1 CR-only fence): dec2 returns action=reuse"

    # NEW-165-003: Multiline HTML comments (<!-- ... -->) in autoloop-protocol.md (PS1)
    # (a) Multiline general comment containing current hash
    $n165MlGenComment = (@('<!--', "- **Code + Tasks SHA-256**: $n165CurHash", '-->') -join "`n")
    [System.IO.File]::WriteAllText($n164_3Imp, "# Impact Report`n`n$n165MlGenComment`n", $Utf8NoBom)
    $n165MlDec1 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-m/tasks.md' -RepoRoot $n164_3Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ($null -eq $n165MlDec1.recorded_hash -and $n165MlDec1.should_run -and $n165MlDec1.action -eq 'run_impact') "NEW-165-003(PS1 ml-general): multiline general comment hash ignored"
    [void](Set-AutoloopImpactReportHash -ImpactReportPath $n164_3Imp -CodeTasksSha256 $n165CurHash)
    Assert-FileUtf8NoBomLf -LiteralPath $n164_3Imp -Context "NEW-165-003(PS1 ml-general stamped)"
    $n165MlAfter = [System.IO.File]::ReadAllText($n164_3Imp, $Utf8NoBom)
    Assert-True ($n165MlAfter.Contains($n165MlGenComment)) "NEW-165-003(PS1 ml-general): multiline comment preserved untouched"
    $n165MlOutside = [regex]::Replace($n165MlAfter, '(?s)<!--.*?-->', '')
    Assert-True ($n165MlOutside.Contains("- **Code + Tasks SHA-256**: $n165CurHash")) "NEW-165-003(PS1 ml-general): real hash stamped OUTSIDE HTML comment"
    $n165MlDec2 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-m/tasks.md' -RepoRoot $n164_3Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ((-not $n165MlDec2.should_run) -and $n165MlDec2.action -eq 'reuse' -and $n165MlDec2.recorded_hash -eq $n165CurHash) "NEW-165-003(PS1 ml-general): dec2 returns action=reuse"

    # (b) Unclosed <!-- comment with no # heading
    $n165Unclosed = "<!--`n- **Code + Tasks SHA-256**: $n164Fake"
    [System.IO.File]::WriteAllText($n164_3Imp, $n165Unclosed + "`n", $Utf8NoBom)
    $n165UncDec1 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-m/tasks.md' -RepoRoot $n164_3Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ($null -eq $n165UncDec1.recorded_hash -and $n165UncDec1.should_run -and $n165UncDec1.action -eq 'run_impact') "NEW-165-003(PS1 unclosed): unclosed HTML comment hash ignored"
    [void](Set-AutoloopImpactReportHash -ImpactReportPath $n164_3Imp -CodeTasksSha256 $n165CurHash)
    Assert-FileUtf8NoBomLf -LiteralPath $n164_3Imp -Context "NEW-165-003(PS1 unclosed stamped)"
    $n165UncAfter = [System.IO.File]::ReadAllText($n164_3Imp, $Utf8NoBom)
    $uncSnapPos = $n165UncAfter.IndexOf('## Snapshot & Scope Metadata')
    $uncRealPos = $n165UncAfter.IndexOf("- **Code + Tasks SHA-256**: $n165CurHash")
    $uncOpenPos = $n165UncAfter.IndexOf('<!--')
    Assert-True ($uncSnapPos -ge 0 -and $uncRealPos -gt $uncSnapPos -and $uncOpenPos -gt $uncRealPos) "NEW-165-003(PS1 unclosed): Snapshot & Scope Metadata + real hash inserted strictly BEFORE <!--"
    Assert-True ($n165UncAfter.Contains($n165Unclosed)) "NEW-165-003(PS1 unclosed): unclosed comment preserved untouched"
    $n165UncDec2 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-m/tasks.md' -RepoRoot $n164_3Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ((-not $n165UncDec2.should_run) -and $n165UncDec2.action -eq 'reuse' -and $n165UncDec2.recorded_hash -eq $n165CurHash) "NEW-165-003(PS1 unclosed): dec2 returns action=reuse"

    # (c) Multiline legacy stamp <!-- \n  speckit-graph-impact-sha256: <fake>\n-->
    $n165MlLegacy = "# Impact Report`n`n<!--`n  speckit-graph-impact-sha256: $n164Fake`n-->`n"
    [System.IO.File]::WriteAllText($n164_3Imp, $n165MlLegacy, $Utf8NoBom)
    $n165LegDec1 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-m/tasks.md' -RepoRoot $n164_3Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-Equal $n165LegDec1.recorded_hash $n164Fake "NEW-165-003(PS1 ml-legacy): decision reads multiline legacy recorded_hash"
    Assert-True ($n165LegDec1.should_run -and $n165LegDec1.action -eq 'run_impact') "NEW-165-003(PS1 ml-legacy): stale legacy hash yields run_impact"
    [void](Set-AutoloopImpactReportHash -ImpactReportPath $n164_3Imp -CodeTasksSha256 $n165CurHash)
    Assert-FileUtf8NoBomLf -LiteralPath $n164_3Imp -Context "NEW-165-003(PS1 ml-legacy stamped)"
    $n165LegAfter = [System.IO.File]::ReadAllText($n164_3Imp, $Utf8NoBom)
    Assert-True (-not $n165LegAfter.Contains('speckit-graph-impact-sha256') -and -not $n165LegAfter.Contains($n164Fake)) "NEW-165-003(PS1 ml-legacy): multiline legacy comment cleanly stripped"
    Assert-True ($n165LegAfter.Contains("- **Code + Tasks SHA-256**: $n165CurHash")) "NEW-165-003(PS1 ml-legacy): real hash stamped"
    $n165LegDec2 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-m/tasks.md' -RepoRoot $n164_3Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ((-not $n165LegDec2.should_run) -and $n165LegDec2.action -eq 'reuse' -and $n165LegDec2.recorded_hash -eq $n165CurHash) "NEW-165-003(PS1 ml-legacy): dec2 returns action=reuse"

    # NEW-165-006: List-item 4-space indented fence in autoloop-protocol.md (PS1)
    $n165ListBlock = (@('- Example:', "    ${bt3}bash", "- **Code + Tasks SHA-256**: $n164Fake", "    ${bt3}") -join "`n")
    [System.IO.File]::WriteAllText($n164_3Imp, "# Impact Report`n`n$n165ListBlock`n", $Utf8NoBom)
    $n165ListDec1 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-m/tasks.md' -RepoRoot $n164_3Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ($null -eq $n165ListDec1.recorded_hash -and $n165ListDec1.should_run -and $n165ListDec1.action -eq 'run_impact') "NEW-165-006(PS1 list-item fence): fake hash ignored (recorded_hash=null, action=run_impact)"
    [void](Set-AutoloopImpactReportHash -ImpactReportPath $n164_3Imp -CodeTasksSha256 $n165CurHash)
    Assert-FileUtf8NoBomLf -LiteralPath $n164_3Imp -Context "NEW-165-006(PS1 list-item fence stamped)"
    $n165ListAfter = [System.IO.File]::ReadAllText($n164_3Imp, $Utf8NoBom)
    Assert-True ($n165ListAfter.Contains($n165ListBlock)) "NEW-165-006(PS1 list-item fence): entire - Example: block preserved untouched"
    Assert-True ($n165ListAfter.Contains("- **Code + Tasks SHA-256**: $n165CurHash")) "NEW-165-006(PS1 list-item fence): real hash stamped outside list-item fence"
    $n165ListDec2 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-m/tasks.md' -RepoRoot $n164_3Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ((-not $n165ListDec2.should_run) -and $n165ListDec2.action -eq 'reuse' -and $n165ListDec2.recorded_hash -eq $n165CurHash) "NEW-165-006(PS1 list-item fence): dec2 returns action=reuse"

    # Initialize-AutoloopState -Graph & Step-AutoloopState preservation
    $stGraphPath = Join-Path $TempRoot 'autoloop_graph_state.json'
    $stGInit = Initialize-AutoloopState -StatePath $stGraphPath -FeatureDir 'specs/001-r2' -TasksFile 'specs/001-r2/tasks.md' -ImplMode 'team' -MaxIterations 5 -Graph
    Assert-Equal $stGInit.version '1.7.2' "v1.7.2(R2-State): Initialize-AutoloopState -Graph version=1.7.2"
    Assert-True ([bool]$stGInit.graph_enabled) "v1.6.8(R2-State): Initialize-AutoloopState -Graph sets graph_enabled=true"
    Assert-Equal (Step-AutoloopState -StatePath $stGraphPath -ConvergeOutcome 'tasks_appended' -OpenBefore @('T001') -OpenAfterImplement @() -OpenAfterConverge @('T002') -CodeFingerprintBefore 'fp1' -CodeFingerprintAfter 'fp2' -FindingSignatures @('missing|HIGH|FR-1|k1')) 'continue' "v1.6.8(R2-State): Step-AutoloopState continues"
    $stGResumed = Initialize-AutoloopState -StatePath $stGraphPath -FeatureDir 'specs/001-r2' -TasksFile 'specs/001-r2/tasks.md' -ImplMode 'team' -MaxIterations 5
    Assert-True ([bool]$stGResumed.graph_enabled) "v1.6.8(R2-State): resume without -Graph preserves graph_enabled=true"
    $stNoGraphPath = Join-Path $TempRoot 'autoloop_nograph_state.json'
    $stNGInit = Initialize-AutoloopState -StatePath $stNoGraphPath -FeatureDir 'specs/001-r2' -TasksFile 'specs/001-r2/tasks.md'
    Assert-True ($stNGInit.version -eq '1.7.2' -and (-not [bool]$stNGInit.graph_enabled)) "v1.7.2(R2-State): default Initialize-AutoloopState sets graph_enabled=false"

    # R2 PS1 vs Bash (Python 3 + Node.js) parity for workspace_status + graph_impact_decision + stamp_impact_hash
    if ($useBash) {
        $allAutoBashBlocks = @($autoBashBlocks | Where-Object { $_ -match 'autoloop_workspace_status\(\)' -or $_ -match 'autoloop_init_state\(\)' -or $_ -match 'autoloop_step_state\(\)' -or $_ -match 'autoloop_graph_impact_decision\(\)' -or $_ -match 'autoloop_stamp_impact_hash\(\)' })
        $r2ParBashScript = Join-Path $TempRoot 'run_r2_parity.sh'
        $r2ParBody = @'
#!/usr/bin/env bash
set -euo pipefail
'@ + "`n" + ($allAutoBashBlocks -join "`n") + @'

R2_DIR="$1"
RT_MODE="$2"
if [ "$RT_MODE" = "node" ]; then
  python3() { return 127; }
  python() { return 127; }
fi
WS="$(autoloop_workspace_status "specs/001-par/tasks.md" "$R2_DIR" | tr -d '\r')"
D1="$(autoloop_graph_impact_decision "specs/001-par/tasks.md" "$R2_DIR" "team" 1 "running" | tr -d '\r')"
HASH="$(node -e 'console.log(JSON.parse(process.argv[1]).current_hash);' "$D1" | tr -d '\r')"
autoloop_stamp_impact_hash "$R2_DIR/specs/001-par/impact-report.md" "$HASH" >/dev/null
D2="$(autoloop_graph_impact_decision "specs/001-par/tasks.md" "$R2_DIR" "team" 2 "running" | tr -d '\r')"
IMP_PATH="$(cygpath -w "$R2_DIR/specs/001-par/impact-report.md" 2>/dev/null || printf '%s' "$R2_DIR/specs/001-par/impact-report.md")"
node -e 'const fs=require("fs"); console.log(JSON.stringify({ws:JSON.parse(process.argv[1]),d1:JSON.parse(process.argv[2]),d2:JSON.parse(process.argv[3]),impTxt:fs.readFileSync(process.argv[4],"utf8")}));' "$WS" "$D1" "$D2" "$IMP_PATH"
'@
        [System.IO.File]::WriteAllText($r2ParBashScript, ($r2ParBody -replace "`r`n", "`n"), $Utf8NoBom)
        $r2ParBashUnix = ConvertTo-BashPath -HostPath $r2ParBashScript -BashExe $gitBash

        $r2ParFixDir = Join-Path $TempRoot 'r2_par_fix[v1.6.3]'
        foreach ($sub in @('src', 'specs\001-par', 'graphify-out')) {
            [void][System.IO.Directory]::CreateDirectory((Join-Path $r2ParFixDir $sub))
        }
        [System.IO.File]::WriteAllText((Join-Path $r2ParFixDir 'src\app.py'), "def p(): return 1`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r2ParFixDir 'graphify-out\graph.json'), "{}`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r2ParFixDir 'specs\001-par\tasks.md'), "## Phase 1`n- [ ] T001 [P] One`n- [ ] T002 [P] Two`n", $Utf8NoBom)
        $parImpInit = "# Change Impact Report (001-par)`n`n## Snapshot & Scope Metadata`n`n- **Target Files**: src/app.py`n"
        $r2ParImpPath = Join-Path $r2ParFixDir 'specs\001-par\impact-report.md'
        [System.IO.File]::WriteAllText($r2ParImpPath, $parImpInit, $Utf8NoBom)
        $psR2Ws = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001-par/tasks.md' -RepoRoot $r2ParFixDir
        $psR2D1 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-par/tasks.md' -RepoRoot $r2ParFixDir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
        Set-AutoloopImpactReportHash -ImpactReportPath $r2ParImpPath -CodeTasksSha256 $psR2D1.current_hash | Out-Null
        $psR2D2 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-par/tasks.md' -RepoRoot $r2ParFixDir -ImplMode 'team' -CurrentIteration 2 -Status 'running'
        $psR2ImpTxt = [System.IO.File]::ReadAllText($r2ParImpPath, $Utf8NoBom)
        $psR2PayloadFile = Join-Path $TempRoot 'ps_r2_par.json'
        [System.IO.File]::WriteAllText($psR2PayloadFile, (([ordered]@{ ws = $psR2Ws; d1 = $psR2D1; d2 = $psR2D2; impTxt = $psR2ImpTxt } | ConvertTo-Json -Depth 10) -replace "`r`n", "`n"), $Utf8NoBom)

        $r2CmpJs = Join-Path $TempRoot 'cmp_r2_par.js'
        [System.IO.File]::WriteAllText($r2CmpJs, @'
const assert = require("assert");
const fs = require("fs");
const a = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
const b = JSON.parse(fs.readFileSync(process.argv[3], "utf8"));
assert.strictEqual(a.ws.code_fingerprint, b.ws.code_fingerprint);
assert.strictEqual(a.ws.tasks_sha256, b.ws.tasks_sha256);
assert.strictEqual(a.ws.impact_report_sha256, b.ws.impact_report_sha256);
assert.strictEqual(a.ws.code_tasks_sha256, b.ws.code_tasks_sha256);
assert.strictEqual(a.d1.should_run, b.d1.should_run);
assert.strictEqual(a.d1.action, b.d1.action);
assert.strictEqual(a.d1.current_hash, b.d1.current_hash);
assert.strictEqual(a.d1.recorded_hash, b.d1.recorded_hash);
assert.strictEqual(a.d1.open_count, b.d1.open_count);
assert.strictEqual(a.d1.open_parallel_count, b.d1.open_parallel_count);
assert.strictEqual(a.d2.should_run, b.d2.should_run);
assert.strictEqual(a.d2.action, b.d2.action);
assert.strictEqual(a.d2.current_hash, b.d2.current_hash);
assert.strictEqual(a.d2.recorded_hash, b.d2.recorded_hash);
assert.strictEqual(a.impTxt, b.impTxt);
'@ + "`n", $Utf8NoBom)
        foreach ($r2Rt in @('python', 'node')) {
            [System.IO.File]::WriteAllText($r2ParImpPath, $parImpInit, $Utf8NoBom)
            $r2ParUnixDir = ConvertTo-BashPath -HostPath $r2ParFixDir -BashExe $gitBash
            $bashR2Out = ((& $gitBash -lc "'$r2ParBashUnix' '$r2ParUnixDir' '$r2Rt'") -join "`n")
            $bashR2PayloadFile = Join-Path $TempRoot "bash_r2_par_$r2Rt.json"
            [System.IO.File]::WriteAllText($bashR2PayloadFile, ($bashR2Out -replace "`r`n", "`n"), $Utf8NoBom)
            & node $r2CmpJs $psR2PayloadFile $bashR2PayloadFile
            Assert-True ($LASTEXITCODE -eq 0) "v1.6.3(R2-Parity-$r2Rt): PS1 and Bash workspace_status, graph_impact_decision, and stamped impact-report.md match 100%"
        }
    }

    # ------------------------------------------------------------------
    # v1.6.8: Dedicated Regression & Contract Verification Suite (NEW-167-001..NEW-167-009)
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] v1.6.8: NEW-167-001..NEW-167-009 Regression & Contract Verification ==="

    # --- NEW-167-001: CR-only (\r) & mixed-EOL + BOM tasks.md & plan.md across autoloop & graph helpers ---
    $v168EolDir = Join-Path $TempRoot 'v168_new167_001_eol[v1.6.8]'
    foreach ($sub in @('src', 'specs\001-eol', 'graphify-out')) {
        [void][System.IO.Directory]::CreateDirectory((Join-Path $v168EolDir $sub))
    }
    [System.IO.File]::WriteAllText((Join-Path $v168EolDir 'src\auth.py'), "def verify_token(): return True`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $v168EolDir 'src\api.py'), "def handle_login(): return verify_token()`n", $Utf8NoBom)
    $eolGraphObj = [ordered]@{
        nodes = @(
            [ordered]@{ id = 'n_auth'; label = 'verify_token()'; source_file = 'src/auth.py'; source_location = 'L1'; file_type = 'code' }
            [ordered]@{ id = 'n_api';  label = 'handle_login()'; source_file = 'src/api.py';  source_location = 'L1'; file_type = 'code' }
        )
        links = @(
            [ordered]@{ source = 'n_api'; target = 'n_auth'; relation = 'calls'; source_location = 'L1' }
        )
    }
    $eolGraphPath = Join-Path $v168EolDir 'graphify-out\graph.json'
    [System.IO.File]::WriteAllText($eolGraphPath, (($eolGraphObj | ConvertTo-Json -Depth 8) -replace "`r`n", "`n") + "`n", $Utf8NoBom)

    $eolPlanPath = Join-Path $v168EolDir 'specs\001-eol\plan.md'
    $eolTasksPath = Join-Path $v168EolDir 'specs\001-eol\tasks.md'
    $crPlanBytes = [byte[]]@(0xEF, 0xBB, 0xBF) + $Utf8NoBom.GetBytes("# Plan`rTouchpoints: ``src/api.py```r")
    [System.IO.File]::WriteAllBytes($eolPlanPath, $crPlanBytes)
    $shaCrPlanBefore = Get-FileSha256Lower -LiteralPath $eolPlanPath

    # (a) CR-only (\r) + BOM tasks.md
    $crTasksText = "## Phase 1: Setup`r- [X] T001 Init`r## Phase 2: Core`r- [ ] T002 [P] Update ``src/auth.py```r- [ ] T003 [P] Update ``src/api.py```r"
    [System.IO.File]::WriteAllBytes($eolTasksPath, ([byte[]]@(0xEF, 0xBB, 0xBF) + $Utf8NoBom.GetBytes($crTasksText)))
    $shaCrTasksBefore = Get-FileSha256Lower -LiteralPath $eolTasksPath

    $wsCr = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001-eol/tasks.md' -RepoRoot $v168EolDir
    Assert-Equal ($wsCr.open_task_ids -join ',') 'T002,T003' "NEW-167-001(PS1 CR-only): open_task_ids"
    Assert-Equal ($wsCr.checked_task_ids -join ',') 'T001' "NEW-167-001(PS1 CR-only): checked_task_ids"
    Assert-Equal $wsCr.open_count 2 "NEW-167-001(PS1 CR-only): open_count=2"
    Assert-Equal $wsCr.max_phase_num 2 "NEW-167-001(PS1 CR-only): max_phase_num=2"

    $decCr = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-eol/tasks.md' -RepoRoot $v168EolDir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-Equal $decCr.open_count 2 "NEW-167-001(PS1 CR-only decision): open_count=2"
    Assert-Equal $decCr.open_parallel_count 2 "NEW-167-001(PS1 CR-only decision): open_parallel_count=2"
    Assert-Equal $decCr.action 'run_impact' "NEW-167-001(PS1 CR-only decision): action=run_impact"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $eolTasksPath) $shaCrTasksBefore "NEW-167-001(PS1 CR-only): autoloop leaves tasks.md 0-byte unchanged"

    Assert-Equal (Resolve-SpecKitGraphMode -FeatureDir (Join-Path $v168EolDir 'specs\001-eol')) 'impact' "NEW-167-001(PS1 CR-only): Resolve-SpecKitGraphMode returns impact"
    $impCr = Invoke-SpecKitGraphLocalImpact -GraphPath $eolGraphPath -TasksPath $eolTasksPath -PlanPath $eolPlanPath -RepoRoot $v168EolDir
    Assert-Equal ($impCr.target_files -join ',') 'src/api.py,src/auth.py' "NEW-167-001(PS1 CR-only impact): target_files"
    Assert-Equal (($impCr.parallel_collisions | ForEach-Object { "$($_.task_a)<->$($_.task_b):$($_.relation)" }) -join ',') 'T002<->T003:calls' "NEW-167-001(PS1 CR-only impact): parallel_collisions"
    Assert-Equal (($impCr.missing_tests | ForEach-Object { $_.target_file }) -join ',') 'src/api.py,src/auth.py' "NEW-167-001(PS1 CR-only impact): missing_tests"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $eolTasksPath) $shaCrTasksBefore "NEW-167-001(PS1 CR-only impact): tasks.md 0-byte unchanged"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $eolPlanPath) $shaCrPlanBefore "NEW-167-001(PS1 CR-only impact): plan.md 0-byte unchanged"

    # (b) Mixed-EOL (\r\n, \r, \n) + BOM tasks.md
    $mixTasksText = "## Phase 1: Setup`r`n- [X] T001 Init`r## Phase 2: Core`n- [ ] T002 [P] Update ``src/auth.py```r- [ ] T003 [P] Update ``src/api.py```r`n"
    [System.IO.File]::WriteAllBytes($eolTasksPath, ([byte[]]@(0xEF, 0xBB, 0xBF) + $Utf8NoBom.GetBytes($mixTasksText)))
    $shaMixTasksBefore = Get-FileSha256Lower -LiteralPath $eolTasksPath

    $wsMix = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001-eol/tasks.md' -RepoRoot $v168EolDir
    Assert-Equal ($wsMix.open_task_ids -join ',') 'T002,T003' "NEW-167-001(PS1 mixed-EOL): open_task_ids"
    Assert-Equal ($wsMix.checked_task_ids -join ',') 'T001' "NEW-167-001(PS1 mixed-EOL): checked_task_ids"
    Assert-Equal $wsMix.open_count 2 "NEW-167-001(PS1 mixed-EOL): open_count=2"
    Assert-Equal $wsMix.max_phase_num 2 "NEW-167-001(PS1 mixed-EOL): max_phase_num=2"
    $decMix = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-eol/tasks.md' -RepoRoot $v168EolDir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-Equal $decMix.open_count 2 "NEW-167-001(PS1 mixed-EOL decision): open_count=2"
    Assert-Equal $decMix.open_parallel_count 2 "NEW-167-001(PS1 mixed-EOL decision): open_parallel_count=2"
    Assert-Equal $decMix.action 'run_impact' "NEW-167-001(PS1 mixed-EOL decision): action=run_impact"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $eolTasksPath) $shaMixTasksBefore "NEW-167-001(PS1 mixed-EOL): tasks.md 0-byte unchanged"

    # (c) CR-only all-done tasks.md -> Resolve-SpecKitGraphMode returns sync
    $crDoneText = "## Phase 1: Done`r- [X] T001 Finished`r- [x] T002 Also done`r"
    [System.IO.File]::WriteAllBytes($eolTasksPath, ([byte[]]@(0xEF, 0xBB, 0xBF) + $Utf8NoBom.GetBytes($crDoneText)))
    $shaCrDoneBefore = Get-FileSha256Lower -LiteralPath $eolTasksPath
    Assert-Equal (Resolve-SpecKitGraphMode -FeatureDir (Join-Path $v168EolDir 'specs\001-eol')) 'sync' "NEW-167-001(PS1 CR-only done): Resolve-SpecKitGraphMode returns sync"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $eolTasksPath) $shaCrDoneBefore "NEW-167-001(PS1 CR-only done): tasks.md 0-byte unchanged"

    # (d) CR-only tasks.md with Update-SpecKitGraphTasks returning open_tasks_pending in preview mode (raw CR untouched)
    $crPendingTasksPath = Join-Path $v168EolDir 'specs\001-eol\tasks_cr_pending.md'
    $crPendingText = "## Phase 1: Core`r- [ ] T001 Update src/auth.py and add unit tests for src/auth.py`r"
    [System.IO.File]::WriteAllBytes($crPendingTasksPath, $Utf8NoBom.GetBytes($crPendingText))
    $shaCrPendBefore = Get-FileSha256Lower -LiteralPath $crPendingTasksPath
    $crAuthFinding = @([pscustomobject]@{ source_ref = 'impact:test:src/auth.py'; category = 'missing_test'; target_file = 'src/auth.py'; caller_file = ''; summary = "Add tests for 'src/auth.py'" })
    $crUpdRes = Update-SpecKitGraphTasks -TasksPath $crPendingTasksPath -Findings $crAuthFinding
    Assert-Equal $crUpdRes.outcome 'open_tasks_pending' "NEW-167-001(PS1 CR-only UpdateTasks): preview returns open_tasks_pending"
    Assert-True (-not $crUpdRes.tasks_modified) "NEW-167-001(PS1 CR-only UpdateTasks): tasks_modified=false"
    Assert-Equal ($crUpdRes.covering_open_tasks -join ',') 'T001' "NEW-167-001(PS1 CR-only UpdateTasks): covering_open_tasks=T001"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $crPendingTasksPath) $shaCrPendBefore "NEW-167-001(PS1 CR-only UpdateTasks): raw CR bytes untouched on disk"
    Assert-True ([Array]::IndexOf([System.IO.File]::ReadAllBytes($crPendingTasksPath), [byte]13) -ge 0) "NEW-167-001(PS1 CR-only UpdateTasks): raw CR byte still present on disk"

    # --- NEW-167-002..005: Rule 1 On /speckit-constitution Structural Assertions, C-01..C-08 Evaluator & 6-Target Bridge Parity ---
    $constSecMatch = [regex]::Match($agentsMd, '(?s)- \*\*On `/speckit-constitution`\*\*:(.*?)(?=- \*\*On `/speckit-specify`\*\*:)')
    Assert-True $constSecMatch.Success "NEW-167-002..005: rules/AGENTS.md contains Rule 1 On /speckit-constitution section"
    $constSecTxt = $constSecMatch.Groups[1].Value
    $idxStep1 = $constSecTxt.IndexOf('1. **Resolve `CANDIDATE_BRIEF`**:')
    $idxStep2 = $constSecTxt.IndexOf('2. **Uniform `Constitution Action` Evaluation & Non-Injection Guard**')
    $idxStep3 = $constSecTxt.IndexOf('3. **Governance-Only Extraction, Non-Binding Invariant & Context-Aware `Post-Constitution Handoff`**:')
    Assert-True ($idxStep1 -ge 0 -and $idxStep2 -gt $idxStep1 -and $idxStep3 -gt $idxStep2) "NEW-167-002: Rule 1 On /speckit-constitution orders Step 1 -> Step 2 (Uniform Guard) -> Step 3 (Non-Binding & Handoff)"
    Assert-True ($constSecTxt -match '\(a\) Explicit brief path' -and $constSecTxt -match 'report the missing file clearly and stop rather than silently substituting' -and $constSecTxt -match '\(b\) Else, latest unbound brief') "NEW-167-002: Step 1 defines (a) explicit path with no-fallback error and (b) latest unbound brief"
    Assert-True ($constSecTxt -match 'applies uniformly to ANY `CANDIDATE_BRIEF` resolved via Step 1a or Step 1b' -and $constSecTxt -match 'Legacy brief fallback' -and $constSecTxt -match '- \*\*Constitution Alignment\*\*:' -and $constSecTxt -match 'regardless of whether `CANDIDATE_BRIEF` came from Step 1a or Step 1b') "NEW-167-002/004: Step 2 enforces uniform None rejection across 1a & 1b plus legacy Constitution Alignment fallback"
    Assert-True ($constSecTxt -match 'Never bind `CANDIDATE_BRIEF` to a `feature_directory`' -and $constSecTxt -match 'never modify `\.specify/feature\.json` during `/speckit-constitution`' -and $constSecTxt -match 'include `/speckit-specify`' -and $constSecTxt -match 'recommend `/speckit-plan`') "NEW-167-005: Step 3 enforces non-binding invariant and unbound (/speckit-specify) vs bound (<FEATURE_DIR>/spec.md -> /speckit-plan) handoff"

    # Executable reference contract evaluator for Rule 1 On /speckit-constitution (C-01..C-08)
    function Invoke-Rule1ConstitutionSim {
        param(
            [Parameter(Mandatory = $true)][string]$RepoRoot,
            [AllowEmptyString()][string]$Arguments = ''
        )
        function Norm-RelPath([string]$p) {
            if ([string]::IsNullOrWhiteSpace($p)) { return '' }
            $n = $p.Trim().Replace('\', '/')
            while ($n.StartsWith('./')) { $n = $n.Substring(2) }
            return $n.TrimEnd('/')
        }
        $idxPath = Join-Path $RepoRoot '.specify\discussions\index.json'
        $latestPath = Join-Path $RepoRoot '.specify\discussions\latest.md'
        $constPath = Join-Path $RepoRoot '.specify\memory\constitution.md'
        $idxObj = $null
        if (Test-Path -LiteralPath $idxPath -PathType Leaf) {
            $idxObj = [System.IO.File]::ReadAllText($idxPath, $Utf8NoBom) | ConvertFrom-Json
        }

        $candidateBrief = $null
        $resolutionSource = 'none'
        $owningFeatureDir = $null
        $inlineText = $Arguments.Trim()

        # Step 1(a): Scan $Arguments for explicit brief path
        $expMatch = [regex]::Match($Arguments, '(?:(?:\.?[\\/])?\.specify[\\/]discussions[\\/][^\s"''`()+;,]+\.md|(?:\.?[\\/])?[^\s"''`()+;,]+[\\/]discussion\.md)\b')
        if ($expMatch.Success) {
            $normExp = Norm-RelPath $expMatch.Value
            $fullExp = Join-Path $RepoRoot ($normExp.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
            if (-not (Test-Path -LiteralPath $fullExp -PathType Leaf)) {
                return [pscustomobject]@{
                    status                    = 'error_missing_explicit'
                    candidate_brief           = $normExp
                    resolution_source         = 'explicit_arg'
                    constitution_action       = $null
                    owning_feature_dir        = $null
                    post_constitution_handoff = 'none'
                    one_line_notice           = "ERROR: Explicit discussion brief not found: $normExp"
                    brief_loaded              = $false
                    constitution_mutated      = $false
                    index_mutated             = $false
                    feature_json_mutated      = $false
                }
            }
            $candidateBrief = $normExp
            $resolutionSource = 'explicit_arg'
            if ($normExp -match '^(.+)/discussion\.md$') {
                $owningFeatureDir = $Matches[1]
            } elseif ($null -ne $idxObj -and $null -ne $idxObj.entries) {
                foreach ($ent in @($idxObj.entries)) {
                    if ((Norm-RelPath ([string]$ent.file)) -ceq $normExp -and -not [string]::IsNullOrWhiteSpace([string]$ent.feature_directory)) {
                        $owningFeatureDir = Norm-RelPath ([string]$ent.feature_directory)
                        break
                    }
                }
            }
            $strippedArgs = ($Arguments.Replace($expMatch.Value, '') -replace '(?i)\b(read|and|update|constitution|from|sections?|1-5|2-3)\b', '').Trim(' ,.:;()')
            $inlineText = $strippedArgs
        } else {
            # Step 1(b): Latest unbound brief in index.json -> unbound latest.md
            if ($null -ne $idxObj -and $null -ne $idxObj.entries) {
                $entriesArr = @($idxObj.entries)
                for ($ei = $entriesArr.Count - 1; $ei -ge 0; $ei--) {
                    $ent = $entriesArr[$ei]
                    if ([string]::IsNullOrWhiteSpace([string]$ent.feature_directory)) {
                        $nf = Norm-RelPath ([string]$ent.file)
                        $ff = Join-Path $RepoRoot ($nf.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
                        if (Test-Path -LiteralPath $ff -PathType Leaf) {
                            $candidateBrief = $nf
                            $resolutionSource = 'unbound_index'
                            $owningFeatureDir = $null
                            break
                        }
                    }
                }
            }
            if ($null -eq $candidateBrief -and (Test-Path -LiteralPath $latestPath -PathType Leaf)) {
                $latTxt = [System.IO.File]::ReadAllText($latestPath, $Utf8NoBom)
                $isBoundLatest = $false
                if ($latTxt -match '(?m)^-\s*\*\*Related Feature\*\*:\s*(.+)$') {
                    $rfVal = $Matches[1].Trim()
                    if ($rfVal -and $rfVal -notmatch '^(?i)(unbound|none|n/a|tbd|null)$') { $isBoundLatest = $true }
                }
                if (-not $isBoundLatest) {
                    $candidateBrief = '.specify/discussions/latest.md'
                    $resolutionSource = 'unbound_latest'
                    $owningFeatureDir = $null
                }
            }
        }

        if ($null -eq $candidateBrief) {
            $hasInlineNoBrief = -not [string]::IsNullOrWhiteSpace($inlineText)
            if ($hasInlineNoBrief) {
                $curConst0 = if (Test-Path -LiteralPath $constPath -PathType Leaf) { [System.IO.File]::ReadAllText($constPath, $Utf8NoBom) } else { "# Constitution`n" }
                [System.IO.File]::WriteAllText($constPath, ($curConst0.TrimEnd("`n") + "`n- Inline Principle: $inlineText`n"), $Utf8NoBom)
            }
            return [pscustomobject]@{
                status                    = 'inline_only'
                candidate_brief           = $null
                resolution_source         = 'none'
                constitution_action       = $null
                owning_feature_dir        = $null
                post_constitution_handoff = 'none'
                one_line_notice           = ''
                brief_loaded              = $false
                constitution_mutated      = $hasInlineNoBrief
                index_mutated             = $false
                feature_json_mutated      = $false
            }
        }

        # Step 2: Uniform Constitution Action Evaluation (applies identically to Step 1a and Step 1b)
        $briefFull = Join-Path $RepoRoot ($candidateBrief.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
        $briefTxt = [System.IO.File]::ReadAllText($briefFull, $Utf8NoBom)
        if ($null -eq $owningFeatureDir -and $briefTxt -match '(?m)^-\s*\*\*Related Feature\*\*:\s*(.+)$') {
            $rf = $Matches[1].Trim()
            if ($rf -and $rf -notmatch '^(?i)(unbound|none|n/a|tbd|null)$') { $owningFeatureDir = Norm-RelPath $rf }
        }
        $effAction = 'None'
        if ($briefTxt -match '(?mi)^-\s*\*\*Constitution Action\*\*:\s*(Create|Amend|None)\b') {
            $rawAct = $Matches[1].ToLowerInvariant()
            $effAction = if ($rawAct -eq 'create') { 'Create' } elseif ($rawAct -eq 'amend') { 'Amend' } else { 'None' }
        } else {
            # Legacy pre-v1.6.7 fallback: inspect Constitution Alignment & Section 3 for governance proposals
            $hasLegacyProposal = $false
            if ($briefTxt -match '(?mi)^-\s*\*\*Constitution Alignment\*\*:\s*(.*)$') {
                $alignVal = $Matches[1].Trim()
                if ($alignVal -match '(?i)\b(create|amend|new principle|constitution update)\b') {
                    $hasLegacyProposal = $true
                    $effAction = if ($alignVal -match '(?i)\bcreate\b') { 'Create' } else { 'Amend' }
                }
            }
            if ((-not $hasLegacyProposal) -and ($briefTxt -match '(?i)\[GOVERNANCE / CONSTITUTION UPDATE\]')) {
                $effAction = 'Amend'
            }
        }

        if ($effAction -ceq 'None') {
            $hasInlineGov = -not [string]::IsNullOrWhiteSpace($inlineText)
            if ($hasInlineGov) {
                $curConst = if (Test-Path -LiteralPath $constPath -PathType Leaf) { [System.IO.File]::ReadAllText($constPath, $Utf8NoBom) } else { "# Constitution`n" }
                [System.IO.File]::WriteAllText($constPath, ($curConst.TrimEnd("`n") + "`n- Inline Principle: $inlineText`n"), $Utf8NoBom)
                $noneInlineNotice = if ($resolutionSource -ceq 'explicit_arg') {
                    "Brief $candidateBrief has Constitution Action: None; skipping brief feature requirements and applying inline governance only."
                } else {
                    ''
                }
                return [pscustomobject]@{
                    status                    = 'inline_only'
                    candidate_brief           = $candidateBrief
                    resolution_source         = $resolutionSource
                    constitution_action       = 'None'
                    owning_feature_dir        = $owningFeatureDir
                    post_constitution_handoff = 'none'
                    one_line_notice           = $noneInlineNotice
                    brief_loaded              = $false
                    constitution_mutated      = $true
                    index_mutated             = $false
                    feature_json_mutated      = $false
                }
            }
            return [pscustomobject]@{
                status                    = 'rejected_none'
                candidate_brief           = $candidateBrief
                resolution_source         = $resolutionSource
                constitution_action       = 'None'
                owning_feature_dir        = $owningFeatureDir
                post_constitution_handoff = 'none'
                one_line_notice           = "Brief $candidateBrief has Constitution Action: None; specify project-wide principles or run /speckit-specify."
                brief_loaded              = $false
                constitution_mutated      = $false
                index_mutated             = $false
                feature_json_mutated      = $false
            }
        }

        # Step 3: Governance-only extraction, non-binding invariant & context-aware Post-Constitution Handoff
        $govLine = ''
        if ($briefTxt -match '(?mi)^-\s*\*\*Proposed Constitution Principles / Amendments\*\*:\s*(.+)$') {
            $govLine = $Matches[1].Trim()
        }
        $curConst2 = if (Test-Path -LiteralPath $constPath -PathType Leaf) { [System.IO.File]::ReadAllText($constPath, $Utf8NoBom) } else { "# Constitution`n" }
        [System.IO.File]::WriteAllText($constPath, ($curConst2.TrimEnd("`n") + "`n- [$effAction] $govLine`n"), $Utf8NoBom)

        $hasFeatureScope = $false
        $sec4Match = [regex]::Match($briefTxt, '(?s)##\s+4\.\s+Scope Boundaries(.*?)(?=##\s+5\.|\z)')
        if ($sec4Match.Success) {
            $sec4Txt = $sec4Match.Groups[1].Value
            if ($sec4Txt -match '(?mi)^-\s*\*\*In Scope\*\*:\s*(.+)$') {
                $inScopeVal = $Matches[1].Trim()
                if ($inScopeVal -and $inScopeVal -notmatch '^(?i)(none|governance-only|n/a)') {
                    $hasFeatureScope = $true
                }
            }
        }
        $handoff = 'none'
        if ($null -eq $owningFeatureDir) {
            if ($hasFeatureScope) { $handoff = '/speckit-specify' }
        } else {
            $boundSpecPath = Join-Path $RepoRoot (($owningFeatureDir + '/spec.md').Replace('/', [System.IO.Path]::DirectorySeparatorChar))
            $handoff = if (Test-Path -LiteralPath $boundSpecPath -PathType Leaf) { '/speckit-plan' } else { '/speckit-specify' }
        }
        return [pscustomobject]@{
            status                    = 'loaded_governance'
            candidate_brief           = $candidateBrief
            resolution_source         = $resolutionSource
            constitution_action       = $effAction
            owning_feature_dir        = $owningFeatureDir
            post_constitution_handoff = $handoff
            one_line_notice           = "Loading governance principles from $candidateBrief ($effAction)"
            brief_loaded              = $true
            constitution_mutated      = $true
            index_mutated             = $false
            feature_json_mutated      = $false
        }
    }

    # Execute all behavioral scenarios C-01..C-08 + C-02b against real temp workspace files
    $simDir = Join-Path $TempRoot 'v168_rule1_constitution_sim'
    foreach ($sub in @('.specify\discussions', '.specify\memory', 'specs\002-auth')) {
        [void][System.IO.Directory]::CreateDirectory((Join-Path $simDir $sub))
    }
    $simConstPath = Join-Path $simDir '.specify\memory\constitution.md'
    $simFeatJsonPath = Join-Path $simDir '.specify\feature.json'
    $simIdxPath = Join-Path $simDir '.specify\discussions\index.json'
    $simLatestPath = Join-Path $simDir '.specify\discussions\latest.md'
    $simBoundDiscPath = Join-Path $simDir 'specs\002-auth\discussion.md'
    $simBoundSpecPath = Join-Path $simDir 'specs\002-auth\spec.md'

    $briefNoneRel = '.specify/discussions/20261227-010000-feat-none.md'
    $briefLegacyRel = '.specify/discussions/20261101-010000-legacy.md'
    $briefAmendRel = '.specify/discussions/20261227-020000-amend-feat.md'
    $briefCreateGovRel = '.specify/discussions/20261227-030000-gov-only.md'
    $briefBoundArchRel = '.specify/discussions/20261227-040000-auth-bound.md'
    $simBoundArchPath = Join-Path $simDir ($briefBoundArchRel.Replace('/', '\'))

    $briefNoneTxt = (@(
        '# Discussion Brief: Feature Only'
        '- **Related Feature**: Unbound'
        '## 1. Problem Statement & Core Goal'
        'Build feature X.'
        '## 2. Codebase & Constitution Context'
        '- **Constitution Action**: None'
        '- **Proposed Constitution Principles / Amendments**: None'
        '## 4. Scope Boundaries'
        '- **In Scope**: FEATURE_ONLY_SCOPE_SECRET'
    ) -join "`n") + "`n"
    $briefLegacyTxt = (@(
        '# Discussion Brief: Legacy Pre-1.6.7'
        '- **Related Feature**: Unbound'
        '## 1. Problem Statement & Core Goal'
        'Legacy feature Y.'
        '## 2. Codebase & Constitution Context'
        '- **Constitution Alignment**: Compliant with v1.0'
        '## 4. Scope Boundaries'
        '- **In Scope**: Legacy feature story'
    ) -join "`n") + "`n"
    $briefAmendTxt = (@(
        '# Discussion Brief: Strict Encoding & Feature Z'
        '- **Related Feature**: Unbound'
        '## 1. Problem Statement & Core Goal'
        'Add feature Z with new encoding rule.'
        '## 2. Codebase & Constitution Context'
        '- **Constitution Action**: Amend'
        '- **Proposed Constitution Principles / Amendments**: Principle X: Pure LF UTF-8 everywhere.'
        '## 4. Scope Boundaries'
        '- **In Scope**: FEATURE_Z_USER_STORY'
    ) -join "`n") + "`n"
    $briefCreateGovTxt = (@(
        '# Discussion Brief: Governance Only'
        '- **Related Feature**: Unbound'
        '## 1. Problem Statement & Core Goal'
        'Define initial constitution.'
        '## 2. Codebase & Constitution Context'
        '- **Constitution Action**: Create'
        '- **Proposed Constitution Principles / Amendments**: Principle I: Strict isolation.'
        '## 4. Scope Boundaries'
        '- **In Scope**: None (governance-only)'
    ) -join "`n") + "`n"
    $briefBoundTxt = (@(
        '# Discussion Brief: Auth Hardening'
        '- **Related Feature**: specs/002-auth'
        '## 1. Problem Statement & Core Goal'
        'Harden auth and amend security principle.'
        '## 2. Codebase & Constitution Context'
        '- **Constitution Action**: Amend'
        '- **Proposed Constitution Principles / Amendments**: Principle IX: Mandatory token rotation.'
        '## 4. Scope Boundaries'
        '- **In Scope**: Token rotation endpoints'
    ) -join "`n") + "`n"

    [System.IO.File]::WriteAllText((Join-Path $simDir ($briefNoneRel.Replace('/', '\'))), $briefNoneTxt, $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $simDir ($briefLegacyRel.Replace('/', '\'))), $briefLegacyTxt, $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $simDir ($briefAmendRel.Replace('/', '\'))), $briefAmendTxt, $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $simDir ($briefCreateGovRel.Replace('/', '\'))), $briefCreateGovTxt, $Utf8NoBom)
    [System.IO.File]::WriteAllText($simBoundArchPath, $briefBoundTxt, $Utf8NoBom)
    [System.IO.File]::WriteAllText($simBoundDiscPath, $briefBoundTxt, $Utf8NoBom)
    [System.IO.File]::WriteAllText($simBoundSpecPath, "# Auth Spec`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText($simFeatJsonPath, '{"feature_directory":"specs/002-auth"}' + "`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText($simConstPath, "# Project Constitution`n", $Utf8NoBom)

    function Set-SimIndex([object[]]$Entries, [string]$LatestFile, [string]$LatestContent) {
        $obj = [ordered]@{ latest = $LatestFile; entries = @($Entries) }
        [System.IO.File]::WriteAllText($simIdxPath, (($obj | ConvertTo-Json -Depth 6) -replace "`r`n", "`n") + "`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText($simLatestPath, $LatestContent, $Utf8NoBom)
    }

    # C-01: Missing explicit path -> error, no fallback to existing unbound Amend brief
    Set-SimIndex @([ordered]@{ slug = 'amend'; file = $briefAmendRel; feature_directory = $null }) $briefAmendRel $briefAmendTxt
    $c01ConstSha = Get-FileSha256Lower -LiteralPath $simConstPath
    $c01IdxSha = Get-FileSha256Lower -LiteralPath $simIdxPath
    $c01FeatSha = Get-FileSha256Lower -LiteralPath $simFeatJsonPath
    $resC01 = Invoke-Rule1ConstitutionSim -RepoRoot $simDir -Arguments 'Read .specify/discussions/missing.md'
    Assert-Equal $resC01.status 'error_missing_explicit' "Contract C-01: missing explicit path errors without fallback"
    Assert-Equal $resC01.resolution_source 'explicit_arg' "Contract C-01: resolution_source=explicit_arg"
    Assert-True (-not $resC01.brief_loaded) "Contract C-01: brief_loaded=false"
    Assert-Equal $resC01.post_constitution_handoff 'none' "Contract C-01: no handoff"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $simConstPath) $c01ConstSha "Contract C-01: constitution.md untouched"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $simIdxPath) $c01IdxSha "Contract C-01: index.json untouched"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $simFeatJsonPath) $c01FeatSha "Contract C-01: feature.json untouched"

    # C-02 (NEW-167-002): Explicit path to Constitution Action: None -> rejected, 1-line None message, 0 mutations
    Set-SimIndex @([ordered]@{ slug = 'feat-none'; file = $briefNoneRel; feature_directory = $null }) $briefNoneRel $briefNoneTxt
    $c02ConstSha = Get-FileSha256Lower -LiteralPath $simConstPath
    $c02IdxSha = Get-FileSha256Lower -LiteralPath $simIdxPath
    $c02FeatSha = Get-FileSha256Lower -LiteralPath $simFeatJsonPath
    $resC02 = Invoke-Rule1ConstitutionSim -RepoRoot $simDir -Arguments "Read $briefNoneRel"
    Assert-Equal $resC02.status 'rejected_none' "Contract C-02(NEW-167-002): explicit None brief rejected"
    Assert-Equal $resC02.resolution_source 'explicit_arg' "Contract C-02: resolution_source=explicit_arg"
    Assert-Equal $resC02.constitution_action 'None' "Contract C-02: constitution_action=None"
    Assert-True (-not $resC02.brief_loaded) "Contract C-02: brief_loaded=false"
    Assert-True (-not $resC02.constitution_mutated) "Contract C-02: constitution_mutated=false"
    Assert-True ($resC02.one_line_notice -match 'Constitution Action: None') "Contract C-02: 1-line None notice emitted"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $simConstPath) $c02ConstSha "Contract C-02: constitution.md untouched"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $simIdxPath) $c02IdxSha "Contract C-02: index.json untouched"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $simFeatJsonPath) $c02FeatSha "Contract C-02: feature.json untouched"

    # C-02b (Rule 1 Step 2 L20): Explicit path to Constitution Action: None + separate inline governance -> 1-line None notice, skip brief feature reqs, apply inline governance only, 0 binding mutations
    [System.IO.File]::WriteAllText($simConstPath, "# Project Constitution`n", $Utf8NoBom)
    $c02bConstSha = Get-FileSha256Lower -LiteralPath $simConstPath
    $c02bDiscSha = Get-FileSha256Lower -LiteralPath $simBoundDiscPath
    $resC02b = Invoke-Rule1ConstitutionSim -RepoRoot $simDir -Arguments "Read $briefNoneRel and add principle: All scripts MUST use strict mode"
    Assert-Equal $resC02b.status 'inline_only' "Contract C-02b: explicit None brief + inline governance applies inline_only"
    Assert-Equal $resC02b.resolution_source 'explicit_arg' "Contract C-02b: resolution_source=explicit_arg"
    Assert-Equal $resC02b.constitution_action 'None' "Contract C-02b: constitution_action=None"
    Assert-True (-not $resC02b.brief_loaded) "Contract C-02b: brief_loaded=false"
    Assert-True $resC02b.constitution_mutated "Contract C-02b: constitution_mutated=true"
    Assert-Equal $resC02b.post_constitution_handoff 'none' "Contract C-02b: post_constitution_handoff=none"
    Assert-True ($resC02b.one_line_notice -match 'Constitution Action: None') "Contract C-02b: 1-line Constitution Action: None notice emitted"
    $c02bConstTxt = [System.IO.File]::ReadAllText($simConstPath, $Utf8NoBom)
    Assert-True ((Get-FileSha256Lower -LiteralPath $simConstPath) -ne $c02bConstSha) "Contract C-02b: constitution.md updated with inline governance"
    Assert-True ($c02bConstTxt.Contains('All scripts MUST use strict mode') -and (-not $c02bConstTxt.Contains('FEATURE_ONLY_SCOPE_SECRET'))) "Contract C-02b: constitution.md contains inline text and excludes brief feature scope"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $simIdxPath) $c02IdxSha "Contract C-02b: index.json untouched"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $simFeatJsonPath) $c02FeatSha "Contract C-02b: feature.json untouched"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $simBoundDiscPath) $c02bDiscSha "Contract C-02b: discussion.md untouched"

    # C-03: Empty $ARGUMENTS + unbound None brief -> rejected, 0 mutations
    [System.IO.File]::WriteAllText($simConstPath, "# Project Constitution`n", $Utf8NoBom)
    $c03ConstSha = Get-FileSha256Lower -LiteralPath $simConstPath
    $resC03 = Invoke-Rule1ConstitutionSim -RepoRoot $simDir -Arguments ''
    Assert-Equal $resC03.status 'rejected_none' "Contract C-03: empty args + unbound None brief rejected"
    Assert-Equal $resC03.resolution_source 'unbound_index' "Contract C-03: resolution_source=unbound_index"
    Assert-Equal $resC03.constitution_action 'None' "Contract C-03: constitution_action=None"
    Assert-True (-not $resC03.brief_loaded) "Contract C-03: brief_loaded=false"
    Assert-True (-not $resC03.constitution_mutated) "Contract C-03: constitution_mutated=false"
    Assert-True ($resC03.one_line_notice -match 'Constitution Action: None') "Contract C-03: 1-line None notice emitted"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $simConstPath) $c03ConstSha "Contract C-03: constitution.md untouched"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $simIdxPath) $c02IdxSha "Contract C-03: index.json untouched"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $simFeatJsonPath) $c02FeatSha "Contract C-03: feature.json untouched"

    # C-04 (NEW-167-004): Legacy pre-v1.6.7 brief (only Constitution Alignment: Compliant) -> fallback None, rejected, 0 mutations
    Set-SimIndex @([ordered]@{ slug = 'legacy'; file = $briefLegacyRel; feature_directory = $null }) $briefLegacyRel $briefLegacyTxt
    $c04IdxSha = Get-FileSha256Lower -LiteralPath $simIdxPath
    foreach ($c04Arg in @('', "Read $briefLegacyRel")) {
        $resC04 = Invoke-Rule1ConstitutionSim -RepoRoot $simDir -Arguments $c04Arg
        Assert-Equal $resC04.status 'rejected_none' "Contract C-04(NEW-167-004 arg='$c04Arg'): legacy brief rejected as None"
        Assert-Equal $resC04.constitution_action 'None' "Contract C-04(arg='$c04Arg'): legacy fallback yields None"
        Assert-True (-not $resC04.brief_loaded) "Contract C-04(arg='$c04Arg'): brief_loaded=false"
        Assert-True (-not $resC04.constitution_mutated) "Contract C-04(arg='$c04Arg'): constitution_mutated=false"
        Assert-True ($resC04.one_line_notice -match 'Constitution Action: None') "Contract C-04(arg='$c04Arg'): 1-line None notice emitted"
        Assert-Equal (Get-FileSha256Lower -LiteralPath $simConstPath) $c03ConstSha "Contract C-04(arg='$c04Arg'): constitution.md untouched"
        Assert-Equal (Get-FileSha256Lower -LiteralPath $simIdxPath) $c04IdxSha "Contract C-04(arg='$c04Arg'): index.json untouched"
        Assert-Equal (Get-FileSha256Lower -LiteralPath $simFeatJsonPath) $c02FeatSha "Contract C-04(arg='$c04Arg'): feature.json untouched"
    }

    # C-05: Inline governance text + unbound None brief -> silent skip of brief, inline proceeds, 0 binding mutations
    Set-SimIndex @([ordered]@{ slug = 'feat-none'; file = $briefNoneRel; feature_directory = $null }) $briefNoneRel $briefNoneTxt
    [System.IO.File]::WriteAllText($simConstPath, "# Project Constitution`n", $Utf8NoBom)
    $c05IdxSha = Get-FileSha256Lower -LiteralPath $simIdxPath
    $resC05 = Invoke-Rule1ConstitutionSim -RepoRoot $simDir -Arguments 'All scripts MUST use strict mode'
    Assert-Equal $resC05.status 'inline_only' "Contract C-05: unbound None brief skipped silently when inline governance supplied"
    Assert-Equal $resC05.resolution_source 'unbound_index' "Contract C-05: resolution_source=unbound_index"
    Assert-Equal $resC05.constitution_action 'None' "Contract C-05: constitution_action=None"
    Assert-True (-not $resC05.brief_loaded) "Contract C-05: brief_loaded=false"
    Assert-Equal $resC05.one_line_notice '' "Contract C-05: silent skip produces empty notice"
    Assert-Equal $resC05.post_constitution_handoff 'none' "Contract C-05: post_constitution_handoff=none"
    Assert-True $resC05.constitution_mutated "Contract C-05: inline governance applied to constitution.md"
    $c05ConstTxt = [System.IO.File]::ReadAllText($simConstPath, $Utf8NoBom)
    Assert-True ($c05ConstTxt.Contains('All scripts MUST use strict mode') -and (-not $c05ConstTxt.Contains('FEATURE_ONLY_SCOPE_SECRET'))) "Contract C-05: constitution.md contains inline text and excludes brief feature scope"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $simIdxPath) $c05IdxSha "Contract C-05: index.json untouched (feature_directory still null)"
    Assert-Equal (Get-FileSha256Lower -LiteralPath $simFeatJsonPath) $c02FeatSha "Contract C-05: feature.json untouched"

    # C-06: Unbound Amend brief with feature scope (empty args AND explicit path) -> governance loaded, non-binding preserved, handoff=/speckit-specify
    Set-SimIndex @([ordered]@{ slug = 'amend-feat'; file = $briefAmendRel; feature_directory = $null }) $briefAmendRel $briefAmendTxt
    $c06IdxSha = Get-FileSha256Lower -LiteralPath $simIdxPath
    foreach ($c06Case in @(
        @{ arg = ''; expSrc = 'unbound_index' },
        @{ arg = "Read $briefAmendRel"; expSrc = 'explicit_arg' }
    )) {
        [System.IO.File]::WriteAllText($simConstPath, "# Project Constitution`n", $Utf8NoBom)
        $resC06 = Invoke-Rule1ConstitutionSim -RepoRoot $simDir -Arguments $c06Case.arg
        Assert-Equal $resC06.status 'loaded_governance' "Contract C-06(arg='$($c06Case.arg)'): unbound Amend brief loaded"
        Assert-Equal $resC06.resolution_source $c06Case.expSrc "Contract C-06(arg='$($c06Case.arg)'): resolution_source=$($c06Case.expSrc)"
        Assert-True $resC06.brief_loaded "Contract C-06(arg='$($c06Case.arg)'): brief_loaded=true"
        Assert-True $resC06.constitution_mutated "Contract C-06(arg='$($c06Case.arg)'): constitution_mutated=true"
        Assert-Equal $resC06.constitution_action 'Amend' "Contract C-06(arg='$($c06Case.arg)'): constitution_action=Amend"
        Assert-True ($null -eq $resC06.owning_feature_dir) "Contract C-06(arg='$($c06Case.arg)'): owning_feature_dir remains null"
        Assert-Equal $resC06.post_constitution_handoff '/speckit-specify' "Contract C-06(arg='$($c06Case.arg)'): post_constitution_handoff=/speckit-specify"
        $c06ConstTxt = [System.IO.File]::ReadAllText($simConstPath, $Utf8NoBom)
        Assert-True ($c06ConstTxt.Contains('Principle X: Pure LF UTF-8 everywhere.') -and (-not $c06ConstTxt.Contains('FEATURE_Z_USER_STORY'))) "Contract C-06(arg='$($c06Case.arg)'): governance-only extraction excludes feature story"
        Assert-Equal (Get-FileSha256Lower -LiteralPath $simIdxPath) $c06IdxSha "Contract C-06(arg='$($c06Case.arg)'): index.json untouched (feature_directory: null)"
        Assert-Equal (Get-FileSha256Lower -LiteralPath $simFeatJsonPath) $c02FeatSha "Contract C-06(arg='$($c06Case.arg)'): feature.json untouched"
    }

    # C-07: Unbound governance-only Create brief (empty args AND explicit path) -> governance loaded, handoff=none
    Set-SimIndex @([ordered]@{ slug = 'gov-only'; file = $briefCreateGovRel; feature_directory = $null }) $briefCreateGovRel $briefCreateGovTxt
    $c07IdxSha = Get-FileSha256Lower -LiteralPath $simIdxPath
    foreach ($c07Case in @(
        @{ arg = ''; expSrc = 'unbound_index' },
        @{ arg = "Read $briefCreateGovRel"; expSrc = 'explicit_arg' }
    )) {
        [System.IO.File]::WriteAllText($simConstPath, "# Project Constitution`n", $Utf8NoBom)
        $resC07 = Invoke-Rule1ConstitutionSim -RepoRoot $simDir -Arguments $c07Case.arg
        Assert-Equal $resC07.status 'loaded_governance' "Contract C-07(arg='$($c07Case.arg)'): governance-only Create brief loaded"
        Assert-Equal $resC07.resolution_source $c07Case.expSrc "Contract C-07(arg='$($c07Case.arg)'): resolution_source=$($c07Case.expSrc)"
        Assert-True $resC07.brief_loaded "Contract C-07(arg='$($c07Case.arg)'): brief_loaded=true"
        Assert-True $resC07.constitution_mutated "Contract C-07(arg='$($c07Case.arg)'): constitution_mutated=true"
        Assert-Equal $resC07.constitution_action 'Create' "Contract C-07(arg='$($c07Case.arg)'): constitution_action=Create"
        Assert-True ($null -eq $resC07.owning_feature_dir) "Contract C-07(arg='$($c07Case.arg)'): owning_feature_dir remains null"
        Assert-Equal $resC07.post_constitution_handoff 'none' "Contract C-07(arg='$($c07Case.arg)'): governance-only brief omits /speckit-specify (handoff=none)"
        $c07ConstTxt = [System.IO.File]::ReadAllText($simConstPath, $Utf8NoBom)
        Assert-True $c07ConstTxt.Contains('Principle I: Strict isolation.') "Contract C-07(arg='$($c07Case.arg)'): governance principle written to constitution.md"
        Assert-Equal (Get-FileSha256Lower -LiteralPath $simIdxPath) $c07IdxSha "Contract C-07(arg='$($c07Case.arg)'): index.json untouched"
        Assert-Equal (Get-FileSha256Lower -LiteralPath $simFeatJsonPath) $c02FeatSha "Contract C-07(arg='$($c07Case.arg)'): feature.json untouched"
    }

    # C-08 (NEW-167-005): Already-bound Amend brief (specs/002-auth/discussion.md AND bound archive path + specs/002-auth/spec.md exists) -> binding preserved, handoff=/speckit-plan
    Set-SimIndex @([ordered]@{ slug = '002-auth'; file = $briefBoundArchRel; feature_directory = 'specs/002-auth' }) $briefBoundArchRel $briefBoundTxt
    $c08IdxSha = Get-FileSha256Lower -LiteralPath $simIdxPath
    $c08DiscSha = Get-FileSha256Lower -LiteralPath $simBoundDiscPath
    $c08ArchSha = Get-FileSha256Lower -LiteralPath $simBoundArchPath
    foreach ($c08Arg in @('Read specs/002-auth/discussion.md', "Read $briefBoundArchRel")) {
        [System.IO.File]::WriteAllText($simConstPath, "# Project Constitution`n", $Utf8NoBom)
        $resC08 = Invoke-Rule1ConstitutionSim -RepoRoot $simDir -Arguments $c08Arg
        Assert-Equal $resC08.status 'loaded_governance' "Contract C-08(NEW-167-005 arg='$c08Arg'): already-bound Amend brief loaded"
        Assert-Equal $resC08.resolution_source 'explicit_arg' "Contract C-08(arg='$c08Arg'): resolution_source=explicit_arg"
        Assert-True $resC08.brief_loaded "Contract C-08(arg='$c08Arg'): brief_loaded=true"
        Assert-True $resC08.constitution_mutated "Contract C-08(arg='$c08Arg'): constitution_mutated=true"
        Assert-Equal $resC08.constitution_action 'Amend' "Contract C-08(arg='$c08Arg'): constitution_action=Amend"
        Assert-Equal $resC08.owning_feature_dir 'specs/002-auth' "Contract C-08(arg='$c08Arg'): owning_feature_dir=specs/002-auth"
        Assert-Equal $resC08.post_constitution_handoff '/speckit-plan' "Contract C-08(NEW-167-005 arg='$c08Arg'): post_constitution_handoff=/speckit-plan"
        $c08ConstTxt = [System.IO.File]::ReadAllText($simConstPath, $Utf8NoBom)
        Assert-True $c08ConstTxt.Contains('Principle IX: Mandatory token rotation.') "Contract C-08(arg='$c08Arg'): bound governance principle written to constitution.md"
        Assert-Equal (Get-FileSha256Lower -LiteralPath $simIdxPath) $c08IdxSha "Contract C-08(arg='$c08Arg'): index.json binding preserved untouched"
        Assert-Equal (Get-FileSha256Lower -LiteralPath $simBoundDiscPath) $c08DiscSha "Contract C-08(arg='$c08Arg'): discussion.md preserved untouched"
        Assert-Equal (Get-FileSha256Lower -LiteralPath $simBoundArchPath) $c08ArchSha "Contract C-08(arg='$c08Arg'): bound archive brief preserved untouched"
        Assert-Equal (Get-FileSha256Lower -LiteralPath $simFeatJsonPath) $c02FeatSha "Contract C-08(arg='$c08Arg'): feature.json untouched"
    }

    # 6-Target Installed Bridge Body Equivalence (Contract 1 Section 2, NEW-167-003)
    $getStrSha256 = {
        param([string]$Text)
        $sha = [System.Security.Cryptography.SHA256]::Create()
        try {
            return ([System.BitConverter]::ToString($sha.ComputeHash($Utf8NoBom.GetBytes($Text)))).Replace('-', '').ToLowerInvariant()
        } finally { $sha.Dispose() }
    }
    $canonBridgeBody = (([System.IO.File]::ReadAllText((Join-Path $RepoRoot 'rules\AGENTS.md'), $Utf8NoBom) -replace "`r`n", "`n") -replace "`r", "`n").Trim()
    $canonBridgeSha = & $getStrSha256 $canonBridgeBody
    $bridge6Base = Join-Path $TempRoot 'v168_bridge_parity_6t'
    [void][System.IO.Directory]::CreateDirectory($bridge6Base)

    foreach ($bTgt in @('antigravity', 'agy', 'claude', 'cursor', 'codex', 'workspace')) {
        $bOut = Join-Path $bridge6Base $bTgt
        if ($bTgt -eq 'workspace') {
            [void][System.IO.Directory]::CreateDirectory($bOut)
            & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target workspace -WorkspacePath $bOut | Out-Null
        } else {
            & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target $bTgt -ConfigRoot $bOut | Out-Null
        }
        $extractedBody = ''
        if ($bTgt -in @('antigravity', 'agy')) {
            $bf = Join-Path $bOut 'plugins\speckit-bridge\rules\AGENTS.md'
            Assert-FileUtf8NoBomLf -LiteralPath $bf -Context "Contract1-6T($bTgt)"
            $extractedBody = ([System.IO.File]::ReadAllText($bf, $Utf8NoBom)).Trim()
        } elseif ($bTgt -eq 'claude') {
            $bf = Join-Path $bOut 'rules\speckit-bridge.md'
            Assert-FileUtf8NoBomLf -LiteralPath $bf -Context "Contract1-6T(claude)"
            $extractedBody = ([System.IO.File]::ReadAllText($bf, $Utf8NoBom)).Trim()
        } elseif ($bTgt -eq 'cursor') {
            $bf = Join-Path $bOut 'rules\speckit-bridge.mdc'
            Assert-FileUtf8NoBomLf -LiteralPath $bf -Context "Contract1-6T(cursor)"
            $rawMdc = [System.IO.File]::ReadAllText($bf, $Utf8NoBom)
            $expFm = "---`ndescription: SpecKit Plus Workflow Bridge Rules`nalwaysApply: true`n---"
            Assert-True ($rawMdc.StartsWith($expFm + "`n")) "Contract1-6T(cursor): exact MDC frontmatter verified"
            $extractedBody = ($rawMdc.Substring($expFm.Length)).Trim()
        } else {
            $bf = Join-Path $bOut 'AGENTS.md'
            Assert-FileUtf8NoBomLf -LiteralPath $bf -Context "Contract1-6T($bTgt)"
            $rawAg = [System.IO.File]::ReadAllText($bf, $Utf8NoBom)
            Assert-Equal ([regex]::Matches($rawAg, '<!-- SPECKIT-PLUS-BRIDGE:START -->').Count) 1 "Contract1-6T($bTgt): exact 1 START marker"
            Assert-Equal ([regex]::Matches($rawAg, '<!-- SPECKIT-PLUS-BRIDGE:END -->').Count) 1 "Contract1-6T($bTgt): exact 1 END marker"
            $innerM = [regex]::Match($rawAg, '(?s)<!-- SPECKIT-PLUS-BRIDGE:START -->\n(.*?)\n<!-- SPECKIT-PLUS-BRIDGE:END -->')
            Assert-True $innerM.Success "Contract1-6T($bTgt): extracted inner bridge block"
            $extractedBody = $innerM.Groups[1].Value.Trim()
        }
        Assert-Equal $extractedBody $canonBridgeBody "Contract1-6T($bTgt): normalized installed bridge body matches canonical rules/AGENTS.md 100%"
        Assert-Equal (& $getStrSha256 $extractedBody) $canonBridgeSha "Contract1-6T($bTgt): canonical_body_sha256 matches rules/AGENTS.md"
    }

    # --- NEW-167-006: Passive Test Negation with Intervening Target Phrase ---
    $n167_6Dir = Join-Path $TempRoot 'v168_new167_006_neg'
    foreach ($sub in @('src', 'specs\001-neg', 'graphify-out')) {
        [void][System.IO.Directory]::CreateDirectory((Join-Path $n167_6Dir $sub))
    }
    [System.IO.File]::WriteAllText((Join-Path $n167_6Dir 'src\auth.py'), "def verify(): return True`n", $Utf8NoBom)
    $n167_6GraphPath = Join-Path $n167_6Dir 'graphify-out\graph.json'
    [System.IO.File]::WriteAllText($n167_6GraphPath, '{"nodes":[{"id":"n_auth","label":"verify()","source_file":"src/auth.py","source_location":"L1","file_type":"code"}],"links":[]}' + "`n", $Utf8NoBom)
    $n167_6Finding = @([pscustomobject]@{ source_ref = 'impact:test:src/auth.py'; category = 'missing_test'; target_file = 'src/auth.py'; caller_file = ''; summary = "Add tests for 'src/auth.py'" })

    $t111Path = Join-Path $n167_6Dir 'specs\001-neg\tasks_t111.md'
    [System.IO.File]::WriteAllText($t111Path, "## Phase 1: Core`n- [ ] T111 Update src/auth.py (tests for src/auth.py are not needed)`n", $Utf8NoBom)
    $resT111Upd = Update-SpecKitGraphTasks -TasksPath $t111Path -Findings $n167_6Finding
    Assert-Equal $resT111Upd.outcome 'preview_ready' "NEW-167-006(T111 UpdateTasks): passive negation with target phrase -> preview_ready"
    Assert-Equal $resT111Upd.net_new_count 1 "NEW-167-006(T111 UpdateTasks): net_new_count=1"
    $resT111Imp = Invoke-SpecKitGraphLocalImpact -GraphPath $n167_6GraphPath -TasksPath $t111Path -RepoRoot $n167_6Dir
    Assert-True ((@($resT111Imp.missing_tests | ForEach-Object { $_.target_file })) -contains 'src/auth.py') "NEW-167-006(T111 LocalImpact): src/auth.py reported in missing_tests"

    $t112Path = Join-Path $n167_6Dir 'specs\001-neg\tasks_t112.md'
    [System.IO.File]::WriteAllText($t112Path, "## Phase 1: Core`n- [ ] T112 Update src/auth.py and add unit tests for src/auth.py (e2e tests for legacy UI are not needed)`n", $Utf8NoBom)
    $resT112Upd = Update-SpecKitGraphTasks -TasksPath $t112Path -Findings $n167_6Finding
    Assert-Equal $resT112Upd.outcome 'open_tasks_pending' "NEW-167-006(T112 UpdateTasks): positive clause preserved -> open_tasks_pending"
    Assert-Equal ($resT112Upd.covering_open_tasks -join ',') 'T112' "NEW-167-006(T112 UpdateTasks): covering_open_tasks=T112"
    $resT112Imp = Invoke-SpecKitGraphLocalImpact -GraphPath $n167_6GraphPath -TasksPath $t112Path -RepoRoot $n167_6Dir
    Assert-Equal @($resT112Imp.missing_tests).Count 0 "NEW-167-006(T112 LocalImpact): src/auth.py covered (0 missing_tests)"

    $t113Path = Join-Path $n167_6Dir 'specs\001-neg\tasks_t113.md'
    [System.IO.File]::WriteAllText($t113Path, "## Phase 1: Core`n- [ ] T113 Add tests for src/auth.py, manual tests are not needed`n", $Utf8NoBom)
    $resT113Upd = Update-SpecKitGraphTasks -TasksPath $t113Path -Findings $n167_6Finding
    Assert-Equal $resT113Upd.outcome 'open_tasks_pending' "NEW-167-006(T113 UpdateTasks): comma boundary isolates positive clause -> open_tasks_pending"
    Assert-Equal ($resT113Upd.covering_open_tasks -join ',') 'T113' "NEW-167-006(T113 UpdateTasks): covering_open_tasks=T113"
    $resT113Imp = Invoke-SpecKitGraphLocalImpact -GraphPath $n167_6GraphPath -TasksPath $t113Path -RepoRoot $n167_6Dir
    Assert-Equal @($resT113Imp.missing_tests).Count 0 "NEW-167-006(T113 LocalImpact): src/auth.py covered (0 missing_tests)"

    $t111bStripped = Remove-SpecKitGraphNegatedTests -NormText 'update src/tests/auth.py (tests for src/tests/auth.py are not needed)'
    Assert-True ($t111bStripped.Contains('update src/tests/auth.py') -and ($t111bStripped -notmatch 'are not needed') -and ($t111bStripped -notmatch 'tests for')) "NEW-167-006(T111b RemoveNegated): path segment src/tests/auth.py inside passive negation stripped cleanly"
    $t111bPath = Join-Path $n167_6Dir 'specs\001-neg\tasks_t111b.md'
    [System.IO.File]::WriteAllText($t111bPath, "## Phase 1: Core`n- [ ] T111 Update src/auth.py (tests for src/tests/auth.py are not needed)`n", $Utf8NoBom)
    $resT111bUpd = Update-SpecKitGraphTasks -TasksPath $t111bPath -Findings $n167_6Finding
    Assert-Equal $resT111bUpd.outcome 'preview_ready' "NEW-167-006(T111b UpdateTasks): passive negation referencing src/tests/auth.py does not suppress missing_test -> preview_ready"
    Assert-Equal $resT111bUpd.net_new_count 1 "NEW-167-006(T111b UpdateTasks): net_new_count=1"
    $resT111bImp = Invoke-SpecKitGraphLocalImpact -GraphPath $n167_6GraphPath -TasksPath $t111bPath -RepoRoot $n167_6Dir
    Assert-True ((@($resT111bImp.missing_tests | ForEach-Object { $_.target_file })) -contains 'src/auth.py') "NEW-167-006(T111b LocalImpact): src/auth.py reported in missing_tests"

    $t114Path = Join-Path $n167_6Dir 'specs\001-neg\tasks_t114.md'
    [System.IO.File]::WriteAllText($t114Path, "## Phase 1: Core`n- [ ] T114 Add unit tests for src/auth.py -- e2e tests for legacy UI are not needed`n", $Utf8NoBom)
    $resT114Upd = Update-SpecKitGraphTasks -TasksPath $t114Path -Findings $n167_6Finding
    Assert-Equal $resT114Upd.outcome 'open_tasks_pending' "NEW-167-006(T114 UpdateTasks): '--' boundary preserves positive unit tests clause -> open_tasks_pending"
    Assert-Equal ($resT114Upd.covering_open_tasks -join ',') 'T114' "NEW-167-006(T114 UpdateTasks): covering_open_tasks=T114"
    $resT114Imp = Invoke-SpecKitGraphLocalImpact -GraphPath $n167_6GraphPath -TasksPath $t114Path -RepoRoot $n167_6Dir
    Assert-Equal @($resT114Imp.missing_tests).Count 0 "NEW-167-006(T114 LocalImpact): src/auth.py covered (0 missing_tests)"

    $t115Path = Join-Path $n167_6Dir 'specs\001-neg\tasks_t115.md'
    [System.IO.File]::WriteAllText($t115Path, "## Phase 1: Core`n- [ ] T115 Add unit tests for src/auth.py $([char]0x2014) e2e tests for legacy UI are not needed`n", $Utf8NoBom)
    $resT115Upd = Update-SpecKitGraphTasks -TasksPath $t115Path -Findings $n167_6Finding
    Assert-Equal $resT115Upd.outcome 'open_tasks_pending' "NEW-167-006(T115 UpdateTasks): em-dash boundary preserves positive unit tests clause -> open_tasks_pending"
    Assert-Equal ($resT115Upd.covering_open_tasks -join ',') 'T115' "NEW-167-006(T115 UpdateTasks): covering_open_tasks=T115"
    $resT115Imp = Invoke-SpecKitGraphLocalImpact -GraphPath $n167_6GraphPath -TasksPath $t115Path -RepoRoot $n167_6Dir
    Assert-Equal @($resT115Imp.missing_tests).Count 0 "NEW-167-006(T115 LocalImpact): src/auth.py covered (0 missing_tests)"

    $t116Path = Join-Path $n167_6Dir 'specs\001-neg\tasks_t116.md'
    [System.IO.File]::WriteAllText($t116Path, "## Phase 1: Core`n- [ ] T116 Add unit tests for src/auth.py and e2e tests for legacy UI are not needed`n", $Utf8NoBom)
    $resT116Upd = Update-SpecKitGraphTasks -TasksPath $t116Path -Findings $n167_6Finding
    Assert-Equal $resT116Upd.outcome 'open_tasks_pending' "NEW-167-006(T116 UpdateTasks): standalone tests token boundary preserves positive 'and' clause -> open_tasks_pending"
    Assert-Equal ($resT116Upd.covering_open_tasks -join ',') 'T116' "NEW-167-006(T116 UpdateTasks): covering_open_tasks=T116"
    $resT116Imp = Invoke-SpecKitGraphLocalImpact -GraphPath $n167_6GraphPath -TasksPath $t116Path -RepoRoot $n167_6Dir
    Assert-Equal @($resT116Imp.missing_tests).Count 0 "NEW-167-006(T116 LocalImpact): src/auth.py covered (0 missing_tests)"

    # --- NEW-167-007: 8-Space & 12-Space Nested Sub-List Fenced Code Blocks + 08_4space_indented Preservation ---
    $n167_7Dir = Join-Path $TempRoot 'v168_new167_007_fences'
    [void][System.IO.Directory]::CreateDirectory((Join-Path $n167_7Dir 'specs\001-f'))
    $n167_7Tasks = Join-Path $n167_7Dir 'specs\001-f\tasks.md'
    $n167_7Imp = Join-Path $n167_7Dir 'specs\001-f\impact-report.md'
    [System.IO.File]::WriteAllText($n167_7Tasks, "## Phase 1`n- [ ] T001 [P] A`n- [ ] T002 [P] B`n", $Utf8NoBom)
    $n167_7Fake = ('d' * 64)
    $n167_7Cases = @(
        @{
            name = '8sp_closed_backtick'
            preserve = (@('1. Level 1:', '   1. Level 2:', "        ${bt3}bash", "        - **Code + Tasks SHA-256**: $n167_7Fake", "        <!-- speckit-graph-impact-sha256: $n167_7Fake -->", "        ${bt3}") -join "`n")
            body = (@('# Impact Report', '', '1. Level 1:', '   1. Level 2:', "        ${bt3}bash", "        - **Code + Tasks SHA-256**: $n167_7Fake", "        <!-- speckit-graph-impact-sha256: $n167_7Fake -->", "        ${bt3}", '', 'Footer.') -join "`n") + "`n"
            beforeToken = ''
        },
        @{
            name = '8sp_unclosed_tilde'
            preserve = (@('        ~~~bash', "        - **Code + Tasks SHA-256**: $n167_7Fake", "        <!-- speckit-graph-impact-sha256: $n167_7Fake -->", '        echo unclosed8') -join "`n")
            body = (@('- Level 1:', '    - Level 2:', '        ~~~bash', "        - **Code + Tasks SHA-256**: $n167_7Fake", "        <!-- speckit-graph-impact-sha256: $n167_7Fake -->", '        echo unclosed8') -join "`n") + "`n"
            beforeToken = '        ~~~bash'
        },
        @{
            name = '12sp_closed_tilde'
            preserve = (@('1. L1:', '   1. L2:', '      1. L3:', '            ~~~markdown', "            - **Code + Tasks SHA-256**: $n167_7Fake", "            <!-- speckit-graph-impact-sha256: $n167_7Fake -->", '            ~~~') -join "`n")
            body = (@('# Impact Report', '', '1. L1:', '   1. L2:', '      1. L3:', '            ~~~markdown', "            - **Code + Tasks SHA-256**: $n167_7Fake", "            <!-- speckit-graph-impact-sha256: $n167_7Fake -->", '            ~~~', '', 'After 12-space.') -join "`n") + "`n"
            beforeToken = ''
        },
        @{
            name = '12sp_unclosed_backtick'
            preserve = (@("            ${bt3}bash", "            - **Code + Tasks SHA-256**: $n167_7Fake", "            <!-- speckit-graph-impact-sha256: $n167_7Fake -->", '            echo unclosed12') -join "`n")
            body = (@('- L1:', '    - L2:', '        - L3:', "            ${bt3}bash", "            - **Code + Tasks SHA-256**: $n167_7Fake", "            <!-- speckit-graph-impact-sha256: $n167_7Fake -->", '            echo unclosed12') -join "`n") + "`n"
            beforeToken = "            ${bt3}bash"
        }
    )
    foreach ($fc in $n167_7Cases) {
        [System.IO.File]::WriteAllText($n167_7Imp, $fc.body, $Utf8NoBom)
        $fDec1 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-f/tasks.md' -RepoRoot $n167_7Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
        Assert-True ($null -eq $fDec1.recorded_hash -and $fDec1.should_run -and $fDec1.action -eq 'run_impact') "NEW-167-007(PS1 $($fc.name)): nested fence masks fake hash (recorded_hash=null, run_impact)"
        $fRealHex = $fDec1.current_hash
        [void](Set-AutoloopImpactReportHash -ImpactReportPath $n167_7Imp -CodeTasksSha256 $fRealHex)
        Assert-FileUtf8NoBomLf -LiteralPath $n167_7Imp -Context "NEW-167-007(PS1 $($fc.name))"
        $fAfter = [System.IO.File]::ReadAllText($n167_7Imp, $Utf8NoBom)
        Assert-True ($fAfter.Contains($fc.preserve)) "NEW-167-007(PS1 $($fc.name)): nested fenced block preserved untouched"
        Assert-True ($fAfter.Contains("- **Code + Tasks SHA-256**: $fRealHex")) "NEW-167-007(PS1 $($fc.name)): real SHA-256 stamped"
        if (-not [string]::IsNullOrEmpty($fc.beforeToken)) {
            $spPos = $fAfter.IndexOf('## Snapshot & Scope Metadata')
            $tkPos = $fAfter.IndexOf($fc.beforeToken)
            Assert-True ($spPos -ge 0 -and $tkPos -gt $spPos) "NEW-167-007(PS1 $($fc.name)): metadata inserted strictly BEFORE unclosed nested fence"
        }
        $fDec2 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-f/tasks.md' -RepoRoot $n167_7Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
        Assert-True ((-not $fDec2.should_run) -and $fDec2.action -eq 'reuse' -and $fDec2.recorded_hash -eq $fRealHex) "NEW-167-007(PS1 $($fc.name)): round-trip returns action=reuse"
    }

    # Nested list returning to top-level followed by 4-space indented code block (08_4space_indented preservation)
    $pop4Block = (@("    ${bt3}bash", "    - **Code + Tasks SHA-256**: $n167_7Fake", "    <!-- speckit-graph-impact-sha256: $n167_7Fake -->") -join "`n")
    $pop4Body = (@('- L1:', '    - L2:', '        Nested item.', '', 'Top-level paragraph after list pop:', '', $pop4Block, '', 'Trailing real paragraph.') -join "`n") + "`n"
    [System.IO.File]::WriteAllText($n167_7Imp, $pop4Body, $Utf8NoBom)
    $pop4Dec1 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-f/tasks.md' -RepoRoot $n167_7Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ($null -eq $pop4Dec1.recorded_hash -and $pop4Dec1.action -eq 'run_impact') "NEW-167-007(PS1 list-pop+08_4space): 4-space indented block after list pop masks fake hash"
    [void](Set-AutoloopImpactReportHash -ImpactReportPath $n167_7Imp -CodeTasksSha256 $pop4Dec1.current_hash)
    $pop4After = [System.IO.File]::ReadAllText($n167_7Imp, $Utf8NoBom)
    Assert-True ($pop4After.Contains($pop4Block)) "NEW-167-007(PS1 list-pop+08_4space): 4-space block preserved untouched"
    Assert-True ($pop4After.IndexOf('## Snapshot & Scope Metadata') -gt $pop4After.IndexOf('Trailing real paragraph.')) "NEW-167-007(PS1 list-pop+08_4space): 4-space indented line did NOT open an unclosed fence after list stack popped"
    $pop4Dec2 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-f/tasks.md' -RepoRoot $n167_7Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ((-not $pop4Dec2.should_run) -and $pop4Dec2.action -eq 'reuse' -and $pop4Dec2.recorded_hash -eq $pop4Dec1.current_hash) "NEW-167-007(PS1 list-pop+08_4space): round-trip returns action=reuse"

    # --- NEW-167-008: Duplicate SPECKIT-PLUS-BRIDGE Block Collapse (2 & 3 blocks, CRLF+BOM, codex & workspace) ---
    $dupBase = Join-Path $TempRoot 'v168_new167_008_dup'
    [void][System.IO.Directory]::CreateDirectory($dupBase)
    foreach ($dupTgt in @('codex', 'workspace')) {
        foreach ($dupCnt in @(2, 3)) {
            $dupDir = Join-Path $dupBase "${dupTgt}_dup${dupCnt}"
            [void][System.IO.Directory]::CreateDirectory($dupDir)
            $dupAgents = Join-Path $dupDir 'AGENTS.md'
            $dupLines = @(
                '# Header User Rules'
                ''
                '<!-- SPECKIT-PLUS-BRIDGE:START -->'
                'STALE_BLOCK_1'
                '<!-- SPECKIT-PLUS-BRIDGE:END -->'
                ''
                '## Middle User Rules A'
                ''
                '<!-- SPECKIT-PLUS-BRIDGE:START -->'
                'STALE_BLOCK_2'
                '<!-- SPECKIT-PLUS-BRIDGE:END -->'
            )
            if ($dupCnt -eq 3) {
                $dupLines += @(
                    ''
                    '## Middle User Rules B'
                    ''
                    '<!-- SPECKIT-PLUS-BRIDGE:START -->'
                    'STALE_BLOCK_3'
                    '<!-- SPECKIT-PLUS-BRIDGE:END -->'
                )
            }
            $dupLines += @('', '## Footer User Rules')
            [System.IO.File]::WriteAllText($dupAgents, (($dupLines -join "`r`n") + "`r`n"), $Utf8WithBom)

            if ($dupTgt -eq 'workspace') {
                & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target workspace -WorkspacePath $dupDir | Out-Null
            } else {
                & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target codex -ConfigRoot $dupDir | Out-Null
            }
            Assert-FileUtf8NoBomLf -LiteralPath $dupAgents -Context "NEW-167-008($dupTgt dup$dupCnt)"
            $dupTxt1 = [System.IO.File]::ReadAllText($dupAgents, $Utf8NoBom)
            Assert-Equal ([regex]::Matches($dupTxt1, '<!-- SPECKIT-PLUS-BRIDGE:START -->').Count) 1 "NEW-167-008($dupTgt dup$dupCnt): managed_block_count START == 1"
            Assert-Equal ([regex]::Matches($dupTxt1, '<!-- SPECKIT-PLUS-BRIDGE:END -->').Count) 1 "NEW-167-008($dupTgt dup$dupCnt): managed_block_count END == 1"
            Assert-True (($dupTxt1 -notmatch 'STALE_BLOCK_1') -and ($dupTxt1 -notmatch 'STALE_BLOCK_2') -and ($dupTxt1 -notmatch 'STALE_BLOCK_3')) "NEW-167-008($dupTgt dup$dupCnt): all stale blocks removed"
            Assert-True (-not $dupTxt1.Contains("`n`n`n")) "NEW-167-008($dupTgt dup$dupCnt): zero triple-newline gaps"
            $pHdr = $dupTxt1.IndexOf('# Header User Rules')
            $pBlk = $dupTxt1.IndexOf('<!-- SPECKIT-PLUS-BRIDGE:START -->')
            $pMidA = $dupTxt1.IndexOf('## Middle User Rules A')
            $pFtr = $dupTxt1.IndexOf('## Footer User Rules')
            Assert-True ($pHdr -ge 0 -and $pBlk -gt $pHdr -and $pMidA -gt $pBlk -and $pFtr -gt $pMidA) "NEW-167-008($dupTgt dup$dupCnt): header, managed block, middle A, and footer preserved in order"
            if ($dupCnt -eq 3) {
                $pMidB = $dupTxt1.IndexOf('## Middle User Rules B')
                Assert-True ($pMidB -gt $pMidA -and $pFtr -gt $pMidB) "NEW-167-008($dupTgt dup3): middle B preserved verbatim between middle A and footer"
            }
            $dupInnerM = [regex]::Match($dupTxt1, '(?s)<!-- SPECKIT-PLUS-BRIDGE:START -->\n(.*?)\n<!-- SPECKIT-PLUS-BRIDGE:END -->')
            Assert-True $dupInnerM.Success "NEW-167-008($dupTgt dup$dupCnt): extracted canonical inner block"
            Assert-Equal (& $getStrSha256 ($dupInnerM.Groups[1].Value.Trim())) $canonBridgeSha "NEW-167-008($dupTgt dup$dupCnt): canonical bridge SHA-256 matches rules/AGENTS.md"

            $shaDupRun1 = Get-FileSha256Lower -LiteralPath $dupAgents
            if ($dupTgt -eq 'workspace') {
                & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target workspace -WorkspacePath $dupDir | Out-Null
            } else {
                & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target codex -ConfigRoot $dupDir | Out-Null
            }
            Assert-Equal (Get-FileSha256Lower -LiteralPath $dupAgents) $shaDupRun1 "NEW-167-008($dupTgt dup$dupCnt): second install.ps1 run is 100% byte-for-byte idempotent"
        }
    }

    # --- NEW-167-009: Strict UTF-8 Negative Tests + Hidden/ReadOnly install.ps1 Resilience ---
    $utf8NegDir = Join-Path $TempRoot 'v168_new167_009_utf8'
    [void][System.IO.Directory]::CreateDirectory($utf8NegDir)
    $badFfPath = Join-Path $utf8NegDir 'bad_ff.txt'
    $badC328Path = Join-Path $utf8NegDir 'bad_c328.txt'
    $goodUtf8Path = Join-Path $utf8NegDir 'good_utf8.txt'
    [System.IO.File]::WriteAllBytes($badFfPath, [byte[]]@(0x61, 0x62, 0xFF, 0x0A))
    [System.IO.File]::WriteAllBytes($badC328Path, [byte[]]@(0x61, 0xC3, 0x28, 0x0A))
    [System.IO.File]::WriteAllBytes($goodUtf8Path, $Utf8NoBom.GetBytes("Valid UTF-8 caf$([char]0x00E9)`n"))
    Assert-FileUtf8NoBomLf -LiteralPath $goodUtf8Path -Context "NEW-167-009(valid UTF-8)"
    foreach ($badPair in @(
        @{ Label = 'lone 0xFF'; Path = $badFfPath },
        @{ Label = 'truncated 0xC3 0x28'; Path = $badC328Path }
    )) {
        $threwInvalidUtf8 = $false
        $utf8ErrMsg = ''
        try {
            Assert-FileUtf8NoBomLf -LiteralPath $badPair.Path -Context "NEW-167-009($($badPair.Label))"
        } catch {
            $threwInvalidUtf8 = $true
            $utf8ErrMsg = $_.Exception.Message
        }
        Assert-True ($threwInvalidUtf8 -and $utf8ErrMsg -match 'Invalid UTF-8 byte sequence') "NEW-167-009: Assert-FileUtf8NoBomLf rejects $($badPair.Label) (err=$utf8ErrMsg)"
    }

    # (a) Fresh ReadOnly workspace root (no .agents/ child yet)
    $roWsFresh = Join-Path $TempRoot 'v168_new167_009_ro_ws_fresh'
    $hidTargetCfg = Join-Path $TempRoot 'v168_new167_009_hid_ro_cfg'
    $hidSrcRepo = Join-Path $TempRoot 'v168_new167_009_hid_src'
    $hidDestCfg = Join-Path $TempRoot 'v168_new167_009_hid_dest'
    try {
        [void][System.IO.Directory]::CreateDirectory($roWsFresh)
        $roWsItem = Get-Item -LiteralPath $roWsFresh -Force
        $roWsItem.Attributes = $roWsItem.Attributes -bor [System.IO.FileAttributes]::ReadOnly
        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target workspace -WorkspacePath $roWsFresh | Out-Null
        Assert-True (((Get-Item -LiteralPath $roWsFresh -Force).Attributes -band [System.IO.FileAttributes]::ReadOnly) -eq 0) "NEW-167-009(fresh RO ws): ReadOnly cleared on workspace root"
        Assert-True (Test-Path -LiteralPath (Join-Path $roWsFresh 'AGENTS.md') -PathType Leaf) "NEW-167-009(fresh RO ws): AGENTS.md created"
        Assert-True (Test-Path -LiteralPath (Join-Path $roWsFresh '.agents\skills\speckit-discuss\SKILL.md') -PathType Leaf) "NEW-167-009(fresh RO ws): .agents/skills installed"
        Assert-DirTextFilesUtf8NoBomLf -LiteralPath $roWsFresh -Context "NEW-167-009(fresh RO ws)"

        # (b) Hidden + ReadOnly .md file inside managed directory (antigravity plugins/speckit-bridge)
        $hidRulesDir = Join-Path $hidTargetCfg 'plugins\speckit-bridge\rules'
        [void][System.IO.Directory]::CreateDirectory($hidRulesDir)
        $hidMdPath = Join-Path $hidRulesDir 'hidden-note.md'
        [System.IO.File]::WriteAllText($hidMdPath, "# Hidden Note`r`nLine 2`r`n", $Utf8WithBom)
        $hidMdItem = Get-Item -LiteralPath $hidMdPath -Force
        $hidMdItem.Attributes = $hidMdItem.Attributes -bor [System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::ReadOnly
        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target antigravity -ConfigRoot $hidTargetCfg | Out-Null
        $hidMdAfterItem = Get-Item -LiteralPath $hidMdPath -Force
        Assert-True (($hidMdAfterItem.Attributes -band [System.IO.FileAttributes]::ReadOnly) -eq 0) "NEW-167-009(Hidden+RO .md): ReadOnly attribute cleared"
        Assert-FileUtf8NoBomLf -LiteralPath $hidMdPath -Context "NEW-167-009(Hidden+RO .md)"
        Assert-Equal ([System.IO.File]::ReadAllText($hidMdPath, $Utf8NoBom)) "# Hidden Note`nLine 2`n" "NEW-167-009(Hidden+RO .md): normalized to strict UTF-8 No-BOM LF without throwing"

        # (c) Temp repo copy with hidden skills/.hidden-dummy and non-speckit skills/other-dir -> must NOT be installed
        foreach ($dSub in @('assets', 'rules', 'skills\.hidden-dummy', 'skills\other-dir')) {
            [void][System.IO.Directory]::CreateDirectory((Join-Path $hidSrcRepo $dSub))
        }
        Copy-Item -LiteralPath (Join-Path $RepoRoot 'install.ps1') -Destination (Join-Path $hidSrcRepo 'install.ps1') -Force
        Copy-Item -LiteralPath (Join-Path $RepoRoot 'assets\logo.svg') -Destination (Join-Path $hidSrcRepo 'assets\logo.svg') -Force
        Copy-Item -LiteralPath (Join-Path $RepoRoot 'rules\AGENTS.md') -Destination (Join-Path $hidSrcRepo 'rules\AGENTS.md') -Force
        Copy-Item -LiteralPath (Join-Path $RepoRoot 'skills\speckit-discuss') -Destination (Join-Path $hidSrcRepo 'skills\speckit-discuss') -Recurse -Force
        [System.IO.File]::WriteAllText((Join-Path $hidSrcRepo 'skills\.hidden-dummy\SKILL.md'), "# Dummy`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $hidSrcRepo 'skills\other-dir\SKILL.md'), "# Other`n", $Utf8NoBom)
        $hidDummyItem = Get-Item -LiteralPath (Join-Path $hidSrcRepo 'skills\.hidden-dummy') -Force
        $hidDummyItem.Attributes = $hidDummyItem.Attributes -bor [System.IO.FileAttributes]::Hidden

        & (Join-Path $hidSrcRepo 'install.ps1') -Target antigravity -ConfigRoot $hidDestCfg | Out-Null
        Assert-True (Test-Path -LiteralPath (Join-Path $hidDestCfg 'skills\speckit-discuss\SKILL.md') -PathType Leaf) "NEW-167-009(hidden src): speckit-discuss installed"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $hidDestCfg 'skills\.hidden-dummy'))) "NEW-167-009(hidden src): hidden skills/.hidden-dummy NOT installed"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $hidDestCfg 'skills\other-dir'))) "NEW-167-009(hidden src): non-speckit skills/other-dir NOT installed"
    } finally {
        foreach ($cleanD in @($roWsFresh, $hidTargetCfg, $hidSrcRepo, $hidDestCfg)) {
            if (Test-Path -LiteralPath $cleanD) {
                try {
                    $di = Get-Item -LiteralPath $cleanD -Force
                    $di.Attributes = $di.Attributes -band (-bnot ([System.IO.FileAttributes]::ReadOnly -bor [System.IO.FileAttributes]::Hidden))
                } catch {}
                Get-ChildItem -LiteralPath $cleanD -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
                    try {
                        $_.Attributes = $_.Attributes -band (-bnot ([System.IO.FileAttributes]::ReadOnly -bor [System.IO.FileAttributes]::Hidden))
                    } catch {}
                }
            }
        }
    }

    # ------------------------------------------------------------------
    # v1.6.9: Dedicated QA Audit Remediation & Cross-Suite Symmetry Suite (NEW-168-001..NEW-168-005)
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] v1.6.9: NEW-168-001..NEW-168-005 Regression, Hidden Hygiene, Tab Masking, Negation & ReDoS ==="

    # --- NEW-168-004: Assert-DirTextFilesUtf8NoBomLf -Force hidden-file negative detection (CR, BOM, invalid UTF-8) ---
    $hidHygieneBase = Join-Path $TempRoot 'v169_new168_004_hid_hygiene'
    try {
        foreach ($hCase in @(
            @{ Name = 'hidden_cr';      Bytes = $Utf8NoBom.GetBytes("# Hidden CR`r`n"); ExpectRe = 'CR/CRLF' },
            @{ Name = 'hidden_bom';     Bytes = ([byte[]]@(0xEF, 0xBB, 0xBF) + $Utf8NoBom.GetBytes("# Hidden BOM`n")); ExpectRe = 'BOM' },
            @{ Name = 'hidden_badutf8'; Bytes = ([byte[]]@(0x23, 0x20, 0xFF, 0x0A)); ExpectRe = 'Invalid UTF-8' }
        )) {
            $hDir = Join-Path $hidHygieneBase $hCase.Name
            [void][System.IO.Directory]::CreateDirectory($hDir)
            $hFile = Join-Path $hDir 'secret_hidden.md'
            [System.IO.File]::WriteAllBytes($hFile, $hCase.Bytes)
            $hItem = Get-Item -LiteralPath $hFile -Force
            $hItem.Attributes = $hItem.Attributes -bor [System.IO.FileAttributes]::Hidden
            $hThrew = $false
            $hErr = ''
            try {
                Assert-DirTextFilesUtf8NoBomLf -LiteralPath $hDir -Context "NEW-168-004($($hCase.Name))"
            } catch {
                $hThrew = $true
                $hErr = $_.Exception.Message
            }
            Assert-True ($hThrew -and ($hErr -match $hCase.ExpectRe)) "NEW-168-004($($hCase.Name)): Assert-DirTextFilesUtf8NoBomLf MUST catch hidden file violation (err=$hErr)"
        }
    } finally {
        if (Test-Path -LiteralPath $hidHygieneBase) {
            Get-ChildItem -LiteralPath $hidHygieneBase -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
                try { $_.Attributes = $_.Attributes -band (-bnot ([System.IO.FileAttributes]::ReadOnly -bor [System.IO.FileAttributes]::Hidden)) } catch {}
            }
        }
    }

    # --- NEW-168-001 + FR-006: Hidden / Hidden+ReadOnly AGENTS.md in install.ps1 (codex & workspace, 2 runs) + least-privilege parent boundary ---
    $n168_1Base = Join-Path $TempRoot 'v169_new168_001_hid_agents'
    try {
        foreach ($hTgt in @('codex', 'workspace')) {
            $hOut = Join-Path $n168_1Base $hTgt
            [void][System.IO.Directory]::CreateDirectory($hOut)
            $hAgents = Join-Path $hOut 'AGENTS.md'
            $hSeed = "# User Header 168`r`n`r`n<!-- SPECKIT-PLUS-BRIDGE:START -->`r`nOLD_1`r`n<!-- SPECKIT-PLUS-BRIDGE:END -->`r`n`r`n<!-- SPECKIT-PLUS-BRIDGE:START -->`r`nOLD_2`r`n<!-- SPECKIT-PLUS-BRIDGE:END -->`r`n`r`n# User Footer 168`r`n"
            [System.IO.File]::WriteAllText($hAgents, $hSeed, $Utf8WithBom)
            $hAItem = Get-Item -LiteralPath $hAgents -Force
            $hAItem.Attributes = [System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::ReadOnly
            for ($hRun = 1; $hRun -le 2; $hRun++) {
                if ($hRun -eq 2) {
                    $hAItem2 = Get-Item -LiteralPath $hAgents -Force
                    $hAItem2.Attributes = $hAItem2.Attributes -bor [System.IO.FileAttributes]::ReadOnly
                }
                if ($hTgt -eq 'workspace') {
                    & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target workspace -WorkspacePath $hOut | Out-Null
                } else {
                    & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target codex -ConfigRoot $hOut | Out-Null
                }
            }
            Assert-DirTextFilesUtf8NoBomLf -LiteralPath $hOut -Context "NEW-168-001(PS1 $hTgt)"
            $hPostAttr = (Get-Item -LiteralPath $hAgents -Force).Attributes
            Assert-True (($hPostAttr -band [System.IO.FileAttributes]::Hidden) -ne 0) "NEW-168-001(PS1 $hTgt): Hidden attribute preserved ($hPostAttr)"
            Assert-True (($hPostAttr -band [System.IO.FileAttributes]::ReadOnly) -eq 0) "NEW-168-001(PS1 $hTgt): ReadOnly attribute cleared ($hPostAttr)"
            $hTxt = [System.IO.File]::ReadAllText($hAgents, $Utf8NoBom)
            Assert-Equal ([regex]::Matches($hTxt, '<!-- SPECKIT-PLUS-BRIDGE:START -->').Count) 1 "NEW-168-001(PS1 $hTgt): exact 1 START tag"
            Assert-Equal ([regex]::Matches($hTxt, '<!-- SPECKIT-PLUS-BRIDGE:END -->').Count) 1 "NEW-168-001(PS1 $hTgt): exact 1 END tag"
            Assert-True ($hTxt.Contains('# User Header 168') -and $hTxt.Contains('# User Footer 168') -and ($hTxt -match 'v1\.7\.2') -and (-not $hTxt.Contains('OLD_1')) -and (-not $hTxt.Contains('OLD_2'))) "NEW-168-001(PS1 $hTgt): surrounding user text preserved and v1.7.2 bridge written"
        }
        # FR-006: Least-privilege parent directory above WorkspacePath is NOT mutated & no -SkipRules/-Force CLI flags added
        $lpParent = Join-Path $n168_1Base 'lp_parent_ro'
        $lpChild = Join-Path $lpParent 'ws_child'
        [void][System.IO.Directory]::CreateDirectory($lpChild)
        $lpParentItem = Get-Item -LiteralPath $lpParent -Force
        $lpParentItem.Attributes = $lpParentItem.Attributes -bor [System.IO.FileAttributes]::ReadOnly
        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target workspace -WorkspacePath $lpChild | Out-Null
        Assert-True (((Get-Item -LiteralPath $lpParent -Force).Attributes -band [System.IO.FileAttributes]::ReadOnly) -ne 0) "FR-006(PS1): parent directory above -WorkspacePath ReadOnly attribute MUST NOT be mutated"
        $instPs1Txt = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'install.ps1'), $Utf8NoBom)
        Assert-True (($instPs1Txt -notmatch '\[switch\]\$SkipRules') -and ($instPs1Txt -notmatch '\[switch\]\$Force')) "FR-006(PS1): install.ps1 MUST NOT add -SkipRules or -Force CLI flags"
    } finally {
        if (Test-Path -LiteralPath $n168_1Base) {
            Get-ChildItem -LiteralPath $n168_1Base -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
                try { $_.Attributes = $_.Attributes -band (-bnot ([System.IO.FileAttributes]::ReadOnly -bor [System.IO.FileAttributes]::Hidden)) } catch {}
            }
        }
    }

    # --- NEW-168-002 + NEW-168-005 (bare '-'): CommonMark 4-Column Tab-Stop & Bare-Marker Code Masking ---
    $n168_2Dir = Join-Path $TempRoot 'v169_new168_002_tabs'
    [void][System.IO.Directory]::CreateDirectory((Join-Path $n168_2Dir 'specs\001-t'))
    $n168_2Tasks = Join-Path $n168_2Dir 'specs\001-t\tasks.md'
    $n168_2Imp = Join-Path $n168_2Dir 'specs\001-t\impact-report.md'
    [System.IO.File]::WriteAllText($n168_2Tasks, "## Phase 1`n- [ ] T001 [P] A`n- [ ] T002 [P] B`n", $Utf8NoBom)
    $n168_2BaseDec = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-t/tasks.md' -RepoRoot $n168_2Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    $n168_2Real = $n168_2BaseDec.current_hash
    $n168_2H1 = ('1' * 64)
    $n168_2Fake = ('e' * 64)

    # TAB-01: Tab-indented list metadata recognized as real metadata & updated in place with 0 duplicate Snapshot headers
    $tab01Body = "- top`n`t- **Code + Tasks SHA-256**: $n168_2H1`n"
    [System.IO.File]::WriteAllText($n168_2Imp, $tab01Body, $Utf8NoBom)
    $t01Dec1 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-t/tasks.md' -RepoRoot $n168_2Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-Equal $t01Dec1.recorded_hash $n168_2H1 "NEW-168-002(PS1 TAB-01): tab-indented list metadata parsed (recorded_hash=h1)"
    [void](Set-AutoloopImpactReportHash -ImpactReportPath $n168_2Imp -CodeTasksSha256 $n168_2Real)
    Assert-FileUtf8NoBomLf -LiteralPath $n168_2Imp -Context "NEW-168-002(PS1 TAB-01)"
    $t01After = [System.IO.File]::ReadAllText($n168_2Imp, $Utf8NoBom)
    Assert-True ($t01After.Contains("`t- **Code + Tasks SHA-256**: $n168_2Real")) "NEW-168-002(PS1 TAB-01): stamped in place preserving tab list indent"
    Assert-Equal ([regex]::Matches($t01After, '(?m)^## Snapshot & Scope Metadata$').Count) 0 "NEW-168-002(PS1 TAB-01): 0 duplicate Snapshot & Scope Metadata sections inserted"
    $t01Dec2 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-t/tasks.md' -RepoRoot $n168_2Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ((-not $t01Dec2.should_run) -and $t01Dec2.action -eq 'reuse' -and $t01Dec2.recorded_hash -eq $n168_2Real) "NEW-168-002(PS1 TAB-01): round-trip action=reuse"

    # TAB-02: Tab-indented nested opening & closing fence masks fake hash and exposes real hash after closing fence
    $tab02Fence = "`t  ${bt3}bash`n- **Code + Tasks SHA-256**: $n168_2Fake`n`t  ${bt3}"
    $tab02Body = "- item1`n`t- sub`n$tab02Fence`n- **Code + Tasks SHA-256**: $n168_2H1`n"
    [System.IO.File]::WriteAllText($n168_2Imp, $tab02Body, $Utf8NoBom)
    $t02Dec1 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-t/tasks.md' -RepoRoot $n168_2Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-Equal $t02Dec1.recorded_hash $n168_2H1 "NEW-168-002(PS1 TAB-02): tab-indented nested fence masked fake and closed cleanly before real hash"
    [void](Set-AutoloopImpactReportHash -ImpactReportPath $n168_2Imp -CodeTasksSha256 $n168_2Real)
    $t02After = [System.IO.File]::ReadAllText($n168_2Imp, $Utf8NoBom)
    Assert-True ($t02After.Contains($tab02Fence) -and $t02After.Contains("- **Code + Tasks SHA-256**: $n168_2Real")) "NEW-168-002(PS1 TAB-02): fenced fake preserved and outer hash updated"
    $t02Dec2 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-t/tasks.md' -RepoRoot $n168_2Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ((-not $t02Dec2.should_run) -and $t02Dec2.action -eq 'reuse' -and $t02Dec2.recorded_hash -eq $n168_2Real) "NEW-168-002(PS1 TAB-02): round-trip action=reuse"

    # TAB-03: Mixed space+tab ("  \t```bash") expands to column 4 (top-level indented code, unclosedFenceIdx=-1), exposing real hash
    $tab03Block = "  `t${bt3}bash`n  `t- **Code + Tasks SHA-256**: $n168_2Fake`n  `t${bt3}"
    $tab03Body = "$tab03Block`n`n## Snapshot & Scope Metadata`n- **Code + Tasks SHA-256**: $n168_2Real`n"
    [System.IO.File]::WriteAllText($n168_2Imp, $tab03Body, $Utf8NoBom)
    $t03Dec1 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-t/tasks.md' -RepoRoot $n168_2Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ((-not $t03Dec1.should_run) -and $t03Dec1.action -eq 'reuse' -and $t03Dec1.recorded_hash -eq $n168_2Real) "NEW-168-002(PS1 TAB-03): mixed space+tab at col 4 masked as indented code, real hash reused"

    # TAB-04: Top-level tab line ("\t- **Code + Tasks SHA-256**: <fake>") stays masked as indented code
    $tab04Body = "`t- **Code + Tasks SHA-256**: $n168_2Fake`n"
    [System.IO.File]::WriteAllText($n168_2Imp, $tab04Body, $Utf8NoBom)
    $t04Dec1 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-t/tasks.md' -RepoRoot $n168_2Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ($null -eq $t04Dec1.recorded_hash -and $t04Dec1.should_run -and $t04Dec1.action -eq 'run_impact') "NEW-168-002(PS1 TAB-04): top-level tab line masked as indented code"
    [void](Set-AutoloopImpactReportHash -ImpactReportPath $n168_2Imp -CodeTasksSha256 $n168_2Real)
    $t04After = [System.IO.File]::ReadAllText($n168_2Imp, $Utf8NoBom)
    Assert-True ($t04After.Contains("`t- **Code + Tasks SHA-256**: $n168_2Fake") -and $t04After.Contains("- **Code + Tasks SHA-256**: $n168_2Real")) "NEW-168-002(PS1 TAB-04): top-level tab line preserved and real hash stamped"
    $t04Dec2 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-t/tasks.md' -RepoRoot $n168_2Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
    Assert-True ((-not $t04Dec2.should_run) -and $t04Dec2.action -eq 'reuse' -and $t04Dec2.recorded_hash -eq $n168_2Real) "NEW-168-002(PS1 TAB-04): round-trip action=reuse"

    # BARE-01: Bare empty list item markers ('-' and '1.') establish nested list indent for 8-space nested fences
    foreach ($bareCase in @(
        @{ Name = 'bare_dash'; Body = "-`n    - sub`n        ${bt3}bash`n- **Code + Tasks SHA-256**: $n168_2Fake`n        ${bt3}`n"; Preserve = "        ${bt3}bash`n- **Code + Tasks SHA-256**: $n168_2Fake`n        ${bt3}" },
        @{ Name = 'bare_ord';  Body = "1.`n    - sub`n        ~~~bash`n- **Code + Tasks SHA-256**: $n168_2Fake`n        ~~~`n"; Preserve = "        ~~~bash`n- **Code + Tasks SHA-256**: $n168_2Fake`n        ~~~" }
    )) {
        [System.IO.File]::WriteAllText($n168_2Imp, $bareCase.Body, $Utf8NoBom)
        $bDec1 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-t/tasks.md' -RepoRoot $n168_2Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
        Assert-True ($null -eq $bDec1.recorded_hash -and $bDec1.should_run -and $bDec1.action -eq 'run_impact') "NEW-168-005(PS1 $($bareCase.Name)): bare list marker opens nested 8-space fence masking fake hash"
        [void](Set-AutoloopImpactReportHash -ImpactReportPath $n168_2Imp -CodeTasksSha256 $n168_2Real)
        $bAfter = [System.IO.File]::ReadAllText($n168_2Imp, $Utf8NoBom)
        Assert-True ($bAfter.Contains($bareCase.Preserve) -and $bAfter.Contains("- **Code + Tasks SHA-256**: $n168_2Real")) "NEW-168-005(PS1 $($bareCase.Name)): nested fence preserved and real hash stamped"
        $bDec2 = Get-AutoloopGraphImpactDecision -TasksPath 'specs/001-t/tasks.md' -RepoRoot $n168_2Dir -ImplMode 'team' -CurrentIteration 1 -Status 'running'
        Assert-True ((-not $bDec2.should_run) -and $bDec2.action -eq 'reuse' -and $bDec2.recorded_hash -eq $n168_2Real) "NEW-168-005(PS1 $($bareCase.Name)): round-trip action=reuse"
    }

    # --- NEW-168-003 + NEW-168-005 (T117 + CR-only -Apply): Passive Test Negation 3-Pattern Contract, ReDoS < 50ms & Symmetry ---
    $n168_3Dir = Join-Path $TempRoot 'v169_new168_003_neg'
    foreach ($sub in @('src', 'specs\001-neg', 'graphify-out')) {
        [void][System.IO.Directory]::CreateDirectory((Join-Path $n168_3Dir $sub))
    }
    [System.IO.File]::WriteAllText((Join-Path $n168_3Dir 'src\auth.py'), "def verify(): return True`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $n168_3Dir 'src\app_tests_cfg.py'), "CFG = 1`n", $Utf8NoBom)
    $n168_3GraphPath = Join-Path $n168_3Dir 'graphify-out\graph.json'
    [System.IO.File]::WriteAllText($n168_3GraphPath, '{"nodes":[{"id":"n_auth","label":"verify()","source_file":"src/auth.py","source_location":"L1","file_type":"code"},{"id":"n_cfg","label":"CFG","source_file":"src/app_tests_cfg.py","source_location":"L1","file_type":"code"}],"links":[]}' + "`n", $Utf8NoBom)
    $n168_3AuthFinding = @([pscustomobject]@{ source_ref = 'impact:test:src/auth.py'; category = 'missing_test'; target_file = 'src/auth.py'; caller_file = ''; summary = "Add tests for 'src/auth.py'" })
    $n168_3CfgFinding = @([pscustomobject]@{ source_ref = 'impact:test:src/app_tests_cfg.py'; category = 'missing_test'; target_file = 'src/app_tests_cfg.py'; caller_file = ''; summary = "Add tests for 'src/app_tests_cfg.py'" })

    # Symmetry NEW-168-005: T117 in PS1
    $t117Path = Join-Path $n168_3Dir 'specs\001-neg\tasks_t117.md'
    [System.IO.File]::WriteAllText($t117Path, "## Phase 1: Core`n- [ ] T117 Update src/app_tests_cfg.py (tests for src/tests/auth.py are not needed)`n", $Utf8NoBom)
    $r117Auth = Update-SpecKitGraphTasks -TasksPath $t117Path -Findings $n168_3AuthFinding
    $r117Cfg = Update-SpecKitGraphTasks -TasksPath $t117Path -Findings $n168_3CfgFinding
    $r117Imp = Invoke-SpecKitGraphLocalImpact -GraphPath $n168_3GraphPath -TasksPath $t117Path -RepoRoot $n168_3Dir
    Assert-True ($r117Auth.outcome -eq 'preview_ready' -and $r117Auth.net_new_count -eq 1) "NEW-168-005(PS1 T117 auth): preview_ready net_new_count=1"
    Assert-True ($r117Cfg.outcome -eq 'preview_ready' -and $r117Cfg.net_new_count -eq 1) "NEW-168-005(PS1 T117 cfg): preview_ready net_new_count=1"
    Assert-True ((@($r117Imp.missing_tests | ForEach-Object { $_.target_file })) -contains 'src/app_tests_cfg.py') "NEW-168-005(PS1 T117 impact): src/app_tests_cfg.py in missing_tests"

    # Symmetry NEW-168-005: CR-only Update-SpecKitGraphTasks -Apply disk write verification
    $crApplyPath = Join-Path $n168_3Dir 'specs\001-neg\tasks_cr_apply.md'
    [System.IO.File]::WriteAllBytes($crApplyPath, ([byte[]]@(0xEF, 0xBB, 0xBF) + $Utf8NoBom.GetBytes("## Phase 1: Core`r- [ ] T001 Update src/auth.py`r")))
    $crApplyRes = Update-SpecKitGraphTasks -TasksPath $crApplyPath -Findings $n168_3AuthFinding -Apply
    Assert-True ($crApplyRes.outcome -eq 'tasks_appended' -and $crApplyRes.tasks_modified -and $crApplyRes.net_new_count -eq 1) "NEW-168-005(PS1 CR-only -Apply): outcome=tasks_appended, tasks_modified=true, net_new_count=1"
    Assert-FileUtf8NoBomLf -LiteralPath $crApplyPath -Context "NEW-168-005(PS1 CR-only -Apply)"
    $crApplyTxt = [System.IO.File]::ReadAllText($crApplyPath, $Utf8NoBom)
    Assert-True ($crApplyTxt.Contains('impact:test:src/auth.py') -and $crApplyTxt.Contains('T002')) "NEW-168-005(PS1 CR-only -Apply): appended T002 task with impact:test:src/auth.py written cleanly to disk"

    # NEW-168-003 Negative fixtures (must NOT suppress missing_test -> preview_ready & in missing_tests)
    foreach ($negCase in @(
        @{ Id = 'NEG-PAREN-1'; Line = '- [ ] T111 Update src/auth.py (tests for src/auth.py (legacy module) are not needed)' },
        @{ Id = 'NEG-NOTYET-1'; Line = '- [ ] T111 Update src/auth.py (tests for src/auth.py are not yet planned)' },
        @{ Id = 'NEG-SUBJ-1';  Line = '- [ ] T902 Update src/auth.py (tests/test_auth.py is not needed)' },
        @{ Id = 'NEG-SUBJ-2';  Line = '- [ ] T902b Update src/auth.py (`tests/test_auth.py` is not yet required)' },
        @{ Id = 'NEG-QUAL-1';  Line = '- [ ] T905 Update src/auth.py (tests/test_auth.py (legacy) is not needed)' }
    )) {
        $ncPath = Join-Path $n168_3Dir ("specs\001-neg\tasks_$($negCase.Id).md")
        [System.IO.File]::WriteAllText($ncPath, "## Phase 1: Core`n$($negCase.Line)`n", $Utf8NoBom)
        $ncUpd = Update-SpecKitGraphTasks -TasksPath $ncPath -Findings $n168_3AuthFinding
        Assert-True ($ncUpd.outcome -eq 'preview_ready' -and $ncUpd.net_new_count -eq 1) "NEW-168-003(PS1 $($negCase.Id) UpdateTasks): outcome=preview_ready net_new_count=1"
        $ncImp = Invoke-SpecKitGraphLocalImpact -GraphPath $n168_3GraphPath -TasksPath $ncPath -RepoRoot $n168_3Dir
        Assert-True ((@($ncImp.missing_tests | ForEach-Object { $_.target_file })) -contains 'src/auth.py') "NEW-168-003(PS1 $($negCase.Id) LocalImpact): src/auth.py in missing_tests"
    }

    # NEW-168-003 Positive preservation fixtures (must cover missing_test -> open_tasks_pending & 0 missing_tests)
    foreach ($posCase in @(
        @{ Id = 'POS-SUBJ-1';  TaskId = 'T903'; Line = '- [ ] T903 Add tests/test_auth.py (tests/legacy_test.py is not needed)' },
        @{ Id = 'POS-PAREN-1'; TaskId = 'T904'; Line = '- [ ] T904 Add tests for src/auth.py (unit tests for src/auth.py) and manual tests are not needed' },
        @{ Id = 'POS-SEP-1';   TaskId = 'T906'; Line = '- [ ] T906 Add tests for src/auth.py (unit -- core) and e2e tests are not needed' }
    )) {
        $pcPath = Join-Path $n168_3Dir ("specs\001-neg\tasks_$($posCase.Id).md")
        [System.IO.File]::WriteAllText($pcPath, "## Phase 1: Core`n$($posCase.Line)`n", $Utf8NoBom)
        $pcUpd = Update-SpecKitGraphTasks -TasksPath $pcPath -Findings $n168_3AuthFinding
        Assert-True ($pcUpd.outcome -eq 'open_tasks_pending' -and (($pcUpd.covering_open_tasks -join ',') -eq $posCase.TaskId)) "NEW-168-003(PS1 $($posCase.Id) UpdateTasks): open_tasks_pending covering=$($posCase.TaskId)"
        $pcImp = Invoke-SpecKitGraphLocalImpact -GraphPath $n168_3GraphPath -TasksPath $pcPath -RepoRoot $n168_3Dir
        Assert-Equal @($pcImp.missing_tests).Count 0 "NEW-168-003(PS1 $($posCase.Id) LocalImpact): 0 missing_tests"
    }

    # NEW-168-003 REDOS-5K: Strictly < 50 ms linear-time guarantee across 5,000+ char adversarial inputs
    foreach ($advCase in @(
        @{ Name = 'spaces5k';  Payload = ('tests for ' + (' ' * 5000) + 'x') },
        @{ Name = 'parens600'; Payload = ('tests for ' + ('(legacy) ' * 600) + 'x') },
        @{ Name = 'dots1k';    Payload = (('a.b.c.' * 1000) + ' is not needed') },
        @{ Name = 'slashes1k'; Payload = (('a/b/c/' * 1000) + ' is not needed') }
    )) {
        $swAdv = [System.Diagnostics.Stopwatch]::StartNew()
        $advOut = Remove-SpecKitGraphNegatedTests -NormText $advCase.Payload
        $swAdv.Stop()
        Assert-Equal $advOut $advCase.Payload "NEW-168-003(PS1 REDOS-5K $($advCase.Name)): non-matching payload unchanged"
        Assert-True ($swAdv.Elapsed.TotalMilliseconds -lt 50) "NEW-168-003(PS1 REDOS-5K $($advCase.Name)): eval time ($($swAdv.Elapsed.TotalMilliseconds) ms) MUST be < 50 ms"
    }

    # Section C.1 7-bit ASCII invariant check on graph-protocol.md
    $c1Match = [regex]::Match($graphProtoText, '(?s)### C\.1[^\n]*\n+```powershell\n(.*?)\n```')
    Assert-True $c1Match.Success "NEW-168-003: graph-protocol.md Section C.1 PowerShell block found"
    Assert-True ($c1Match.Groups[1].Value -notmatch '[^\x00-\x7F]') "NEW-168-003: graph-protocol.md Section C.1 PowerShell block MUST contain 0 non-ASCII characters"

    # ------------------------------------------------------------------
    # v1.6.10: NEW-169-INFO-01 Stacked-BOM (3+ BOMs) Regression Symmetry & Preserved Boundaries (NEW-169-INFO-02..03)
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] v1.6.10: NEW-169-INFO-01 3+ Stacked-BOM Symmetry & Preserved v1.6.9 Boundaries ==="
    $n169Base = Join-Path $TempRoot 'v1610_new169_info01_3bom'
    $bom3 = [byte[]]@(0xEF, 0xBB, 0xBF, 0xEF, 0xBB, 0xBF, 0xEF, 0xBB, 0xBF)
    $agents3BomSeedStr = "# Header`r`n`r`n<!-- SPECKIT-PLUS-BRIDGE:START -->`r`nOLD1`r`n<!-- SPECKIT-PLUS-BRIDGE:END -->`r`n`r`n<!-- SPECKIT-PLUS-BRIDGE:START -->`r`nOLD2`r`n<!-- SPECKIT-PLUS-BRIDGE:END -->`r`n`r`n# Footer`r"
    $agents3BomSeedBytes = [byte[]]($bom3 + $Utf8NoBom.GetBytes($agents3BomSeedStr))
    $ps3BomAgentsBytes = @{}
    try {
        # 3BOM-AGENTS-PS1: single-pass 3-BOM + CRLF/CR + duplicate bridge blocks + Hidden|ReadOnly (codex & workspace)
        foreach ($bTgt in @('codex', 'workspace')) {
            $bOut = Join-Path $n169Base ("ps1_agents_" + $bTgt)
            [void][System.IO.Directory]::CreateDirectory($bOut)
            $bAg = Join-Path $bOut 'AGENTS.md'
            [System.IO.File]::WriteAllBytes($bAg, $agents3BomSeedBytes)
            $bAgItem = Get-Item -LiteralPath $bAg -Force
            if ($IsWinHost) {
                $bAgItem.Attributes = [System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::ReadOnly
            } else {
                $bAgItem.Attributes = $bAgItem.Attributes -bor [System.IO.FileAttributes]::ReadOnly
            }
            if ($bTgt -eq 'workspace') {
                & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target workspace -WorkspacePath $bOut | Out-Null
            } else {
                & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target codex -ConfigRoot $bOut | Out-Null
            }
            Assert-DirTextFilesUtf8NoBomLf -LiteralPath $bOut -Context "NEW-169-INFO-01(3BOM-AGENTS-PS1 $bTgt)"
            $bPostAttr = (Get-Item -LiteralPath $bAg -Force).Attributes
            if ($IsWinHost) {
                Assert-True (($bPostAttr -band [System.IO.FileAttributes]::Hidden) -ne 0) "NEW-169-INFO-01(3BOM-AGENTS-PS1 $bTgt): Hidden attribute preserved ($bPostAttr)"
            }
            Assert-True (($bPostAttr -band [System.IO.FileAttributes]::ReadOnly) -eq 0) "NEW-169-INFO-01(3BOM-AGENTS-PS1 $bTgt): ReadOnly attribute cleared ($bPostAttr)"
            $bRaw = [System.IO.File]::ReadAllBytes($bAg)
            $ps3BomAgentsBytes[$bTgt] = $bRaw
            $bTxt = $Utf8NoBom.GetString($bRaw)
            Assert-Equal ([regex]::Matches($bTxt, '<!-- SPECKIT-PLUS-BRIDGE:START -->').Count) 1 "NEW-169-INFO-01(3BOM-AGENTS-PS1 $bTgt): exact 1 START tag"
            Assert-Equal ([regex]::Matches($bTxt, '<!-- SPECKIT-PLUS-BRIDGE:END -->').Count) 1 "NEW-169-INFO-01(3BOM-AGENTS-PS1 $bTgt): exact 1 END tag"
            Assert-True ($bTxt.Contains('# Header') -and $bTxt.Contains('# Footer') -and ($bTxt -match 'v1\.7\.2') -and (-not $bTxt.Contains('OLD1')) -and (-not $bTxt.Contains('OLD2'))) "NEW-169-INFO-01(3BOM-AGENTS-PS1 $bTgt): header/footer preserved, stale blocks collapsed, v1.7.2 bridge written"
        }

        # Managed .md 3-BOM + Hidden|ReadOnly, no-trailing-NL, 3BOM-POSIX-ONLY-NONL, and 3BOM-POSIX-ONLY-CRLF under install.ps1
        $psManagedOut = Join-Path $n169Base 'ps1_managed_3bom'
        $psManagedRules = [System.IO.Path]::Combine($psManagedOut, 'plugins', 'speckit-bridge', 'rules')
        [void][System.IO.Directory]::CreateDirectory($psManagedRules)
        $ps3NlPath = Join-Path $psManagedRules 'managed_3bom_nl.md'
        $ps3NoNlPath = Join-Path $psManagedRules 'managed_3bom_nonl.md'
        $ps3OnlyNoNlPath = Join-Path $psManagedRules 'bom_only_nonl.md'
        $ps3OnlyCrlfPath = Join-Path $psManagedRules 'bom_only_crlf.md'
        [System.IO.File]::WriteAllBytes($ps3NlPath, [byte[]]($bom3 + $Utf8NoBom.GetBytes("# Posix Note`r`nLine 2`rLine 3`r`n")))
        $ps3NlItem = Get-Item -LiteralPath $ps3NlPath -Force
        if ($IsWinHost) {
            $ps3NlItem.Attributes = [System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::ReadOnly
        } else {
            $ps3NlItem.Attributes = $ps3NlItem.Attributes -bor [System.IO.FileAttributes]::ReadOnly
        }
        [System.IO.File]::WriteAllBytes($ps3NoNlPath, [byte[]]($bom3 + $Utf8NoBom.GetBytes("# No Trailing NL`r`nLine 2")))
        [System.IO.File]::WriteAllBytes($ps3OnlyNoNlPath, $bom3)
        [System.IO.File]::WriteAllBytes($ps3OnlyCrlfPath, [byte[]]($bom3 + [byte[]]@(0x0D, 0x0A)))
        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target antigravity -ConfigRoot $psManagedOut | Out-Null
        Assert-DirTextFilesUtf8NoBomLf -LiteralPath $psManagedOut -Context "NEW-169-INFO-01(PS1 managed 3-BOM)"
        Assert-Equal ([System.BitConverter]::ToString([System.IO.File]::ReadAllBytes($ps3NlPath))) ([System.BitConverter]::ToString($Utf8NoBom.GetBytes("# Posix Note`nLine 2`nLine 3`n"))) "NEW-169-INFO-01(PS1 3BOM-NL): exact LF output"
        $ps3NlAttr = (Get-Item -LiteralPath $ps3NlPath -Force).Attributes
        if ($IsWinHost) {
            Assert-True (($ps3NlAttr -band [System.IO.FileAttributes]::Hidden) -ne 0) "NEW-169-INFO-01(PS1 3BOM-NL): Hidden attribute preserved ($ps3NlAttr)"
        }
        Assert-True (($ps3NlAttr -band [System.IO.FileAttributes]::ReadOnly) -eq 0) "NEW-169-INFO-01(PS1 3BOM-NL): ReadOnly attribute cleared ($ps3NlAttr)"
        Assert-Equal ([System.BitConverter]::ToString([System.IO.File]::ReadAllBytes($ps3NoNlPath))) ([System.BitConverter]::ToString($Utf8NoBom.GetBytes("# No Trailing NL`nLine 2"))) "NEW-169-INFO-01(PS1 3BOM-NONL): exact LF without spurious trailing newline"
        Assert-Equal ([System.IO.File]::ReadAllBytes($ps3OnlyNoNlPath)).Length 0 "NEW-169-INFO-01(PS1 3BOM-POSIX-ONLY-NONL): 3-BOM-only without newline -> 0 bytes"
        Assert-Equal ([System.BitConverter]::ToString([System.IO.File]::ReadAllBytes($ps3OnlyCrlfPath))) '0A' "NEW-169-INFO-01(PS1 3BOM-POSIX-ONLY-CRLF): 3-BOM + CRLF -> single 0x0A byte"

        # 3BOM-INTERIOR-FEFF: Isolated direct raw-byte verification (never pass interior-U+FEFF fixture to whole-file Assert-FileUtf8NoBomLf)
        $psIntOut = Join-Path $n169Base 'ps1_interior_feff'
        $psIntRules = [System.IO.Path]::Combine($psIntOut, 'plugins', 'speckit-bridge', 'rules')
        [void][System.IO.Directory]::CreateDirectory($psIntRules)
        $psIntFile = Join-Path $psIntRules 'interior_feff.md'
        $intSeedBytes = [byte[]]($bom3 + $Utf8NoBom.GetBytes("# Header " + [char]0xFEFF + " Mid`r`nLine 2`r`n"))
        $intExpBytes = $Utf8NoBom.GetBytes("# Header " + [char]0xFEFF + " Mid`nLine 2`n")
        [System.IO.File]::WriteAllBytes($psIntFile, $intSeedBytes)
        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target antigravity -ConfigRoot $psIntOut | Out-Null
        $psIntAct = [System.IO.File]::ReadAllBytes($psIntFile)
        Assert-Equal ([System.BitConverter]::ToString($psIntAct)) ([System.BitConverter]::ToString($intExpBytes)) "NEW-169-INFO-01(PS1 3BOM-INTERIOR-FEFF): leading 3 BOMs stripped, interior U+FEFF preserved verbatim, 0 CR bytes"

        # Cross-runtime Git Bash 3BOM-AGENTS-NODE & 3BOM-POSIX-NL symmetry check when $useBash is active
        if ($useBash) {
            $repoUnix169 = ConvertTo-BashPath -HostPath $RepoRoot -BashExe $gitBash
            $hasNodeHost = ($null -ne (Get-Command node -ErrorAction SilentlyContinue))
            if ($hasNodeHost) {
                $noPyShimDir = Join-Path $n169Base 'no_py_shim_169'
                [void][System.IO.Directory]::CreateDirectory($noPyShimDir)
                [System.IO.File]::WriteAllText((Join-Path $noPyShimDir 'python3'), "#!/usr/bin/env bash`nexit 127`n", $Utf8NoBom)
                [System.IO.File]::WriteAllText((Join-Path $noPyShimDir 'python'), "#!/usr/bin/env bash`nexit 127`n", $Utf8NoBom)
                $noPyShimUnix = ConvertTo-BashPath -HostPath $noPyShimDir -BashExe $gitBash
                foreach ($bTgt in @('codex', 'workspace')) {
                    $nbOut = Join-Path $n169Base ("bash_node_agents_" + $bTgt)
                    [void][System.IO.Directory]::CreateDirectory($nbOut)
                    $nbAg = Join-Path $nbOut 'AGENTS.md'
                    [System.IO.File]::WriteAllBytes($nbAg, $agents3BomSeedBytes)
                    $nbAgItem = Get-Item -LiteralPath $nbAg -Force
                    if ($IsWinHost) {
                        $nbAgItem.Attributes = [System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::ReadOnly
                    } else {
                        $nbAgItem.Attributes = $nbAgItem.Attributes -bor [System.IO.FileAttributes]::ReadOnly
                    }
                    $nbOutUnix = ConvertTo-BashPath -HostPath $nbOut -BashExe $gitBash
                    $nbFlag = if ($bTgt -eq 'workspace') { '--workspace-path' } else { '--config-root' }
                    $nbSh = Join-Path $n169Base ("run_node_" + $bTgt + ".sh")
                    $nbScript = "#!/usr/bin/env bash`nset -euo pipefail`nchmod +x `"$noPyShimUnix/python3`" `"$noPyShimUnix/python`"`nexport PATH=`"${noPyShimUnix}:`$PATH`"`nhash -r`n`"$repoUnix169/install.sh`" --addon-only --target $bTgt $nbFlag `"$nbOutUnix`" >/dev/null`n"
                    [System.IO.File]::WriteAllText($nbSh, $nbScript, $Utf8NoBom)
                    & $gitBash (ConvertTo-BashPath -HostPath $nbSh -BashExe $gitBash)
                    Assert-Equal $LASTEXITCODE 0 "NEW-169-INFO-01(PS1->Bash 3BOM-AGENTS-NODE $bTgt): install.sh Node-only exit 0"
                    Assert-DirTextFilesUtf8NoBomLf -LiteralPath $nbOut -Context "NEW-169-INFO-01(PS1->Bash 3BOM-AGENTS-NODE $bTgt)"
                    $nbAttr = (Get-Item -LiteralPath $nbAg -Force).Attributes
                    if ($IsWinHost) {
                        Assert-True (($nbAttr -band [System.IO.FileAttributes]::Hidden) -ne 0) "NEW-169-INFO-01(PS1->Bash 3BOM-AGENTS-NODE $bTgt): Hidden attribute preserved ($nbAttr)"
                    }
                    Assert-True (($nbAttr -band [System.IO.FileAttributes]::ReadOnly) -eq 0) "NEW-169-INFO-01(PS1->Bash 3BOM-AGENTS-NODE $bTgt): ReadOnly attribute cleared ($nbAttr)"
                    Assert-Equal ([System.BitConverter]::ToString([System.IO.File]::ReadAllBytes($nbAg))) ([System.BitConverter]::ToString($ps3BomAgentsBytes[$bTgt])) "NEW-169-INFO-01(PS1->Bash 3BOM-AGENTS-NODE $bTgt): byte-for-byte identical to 3BOM-AGENTS-PS1"
                }
            }

            # Pure-POSIX PATH (_norm_one_posix) 3BOM-POSIX-NL + Hidden|ReadOnly, 3BOM-POSIX-NONL, 3BOM-POSIX-ONLY-*, and isolated 3BOM-INTERIOR-FEFF
            $pxOut = Join-Path $n169Base 'bash_posix_3bom'
            $pxRules = [System.IO.Path]::Combine($pxOut, 'plugins', 'speckit-bridge', 'rules')
            [void][System.IO.Directory]::CreateDirectory($pxRules)
            $pxNlPath = Join-Path $pxRules 'posix_3bom_nl.md'
            $pxNoNlPath = Join-Path $pxRules 'posix_3bom_nonl.md'
            $pxOnlyNoNlPath = Join-Path $pxRules 'posix_bom_only_nonl.md'
            $pxOnlyCrlfPath = Join-Path $pxRules 'posix_bom_only_crlf.md'
            [System.IO.File]::WriteAllBytes($pxNlPath, [byte[]]($bom3 + $Utf8NoBom.GetBytes("# Posix Note`r`nLine 2`rLine 3`r`n")))
            $pxNlItem = Get-Item -LiteralPath $pxNlPath -Force
            if ($IsWinHost) {
                $pxNlItem.Attributes = [System.IO.FileAttributes]::Hidden -bor [System.IO.FileAttributes]::ReadOnly
            } else {
                $pxNlItem.Attributes = $pxNlItem.Attributes -bor [System.IO.FileAttributes]::ReadOnly
            }
            [System.IO.File]::WriteAllBytes($pxNoNlPath, [byte[]]($bom3 + $Utf8NoBom.GetBytes("# No Trailing NL`r`nLine 2")))
            [System.IO.File]::WriteAllBytes($pxOnlyNoNlPath, $bom3)
            [System.IO.File]::WriteAllBytes($pxOnlyCrlfPath, [byte[]]($bom3 + [byte[]]@(0x0D, 0x0A)))

            $pxIntOut = Join-Path $n169Base 'bash_posix_interior_feff'
            $pxIntRules = [System.IO.Path]::Combine($pxIntOut, 'plugins', 'speckit-bridge', 'rules')
            [void][System.IO.Directory]::CreateDirectory($pxIntRules)
            $pxIntFile = Join-Path $pxIntRules 'interior_feff.md'
            [System.IO.File]::WriteAllBytes($pxIntFile, $intSeedBytes)

            $pxOutUnix = ConvertTo-BashPath -HostPath $pxOut -BashExe $gitBash
            $pxIntOutUnix = ConvertTo-BashPath -HostPath $pxIntOut -BashExe $gitBash
            $pxMirRootUnix = ConvertTo-BashPath -HostPath (Join-Path $n169Base 'pure_posix_mirror_169') -BashExe $gitBash
            $pxSh = Join-Path $n169Base 'run_posix_169.sh'
            $pxTemplate = @'
#!/usr/bin/env bash
set -euo pipefail
_px_orig_path="${PATH}"
_px_mir_root='__PX_MIR_ROOT__'
trap 'PATH="${_px_orig_path}" rm -rf "${_px_mir_root}"' EXIT
PURE_POSIX_PATH_169=""
_px_idx=0
for _px_dir in /usr/bin /bin; do
  [ -d "$_px_dir" ] || continue
  if [ -x "${_px_dir}/python3" ] || [ -x "${_px_dir}/python" ] || [ -x "${_px_dir}/node" ] || [ -x "${_px_dir}/python3.exe" ] || [ -x "${_px_dir}/python.exe" ] || [ -x "${_px_dir}/node.exe" ] || [ -x "${_px_dir}/node.cmd" ] || [ -f "${_px_dir}/node.cmd" ]; then
    _px_idx=$((_px_idx + 1))
    _px_mir="${_px_mir_root}/m_${_px_idx}"
    mkdir -p "$_px_mir"
    for _ent in "${_px_dir}/"*; do
      [ -e "$_ent" ] || [ -L "$_ent" ] || continue
      _bn="${_ent##*/}"
      case "$_bn" in
        python|python3|python.exe|python3.exe|node|node.exe|node.cmd) continue ;;
      esac
      ln -sf "$_ent" "${_px_mir}/${_bn}" 2>/dev/null || true
    done
    PURE_POSIX_PATH_169="${PURE_POSIX_PATH_169:+${PURE_POSIX_PATH_169}:}${_px_mir}"
  else
    PURE_POSIX_PATH_169="${PURE_POSIX_PATH_169:+${PURE_POSIX_PATH_169}:}${_px_dir}"
  fi
done
[ -n "${PURE_POSIX_PATH_169}" ] || { echo 'ASSERT FAILED: pure-POSIX PATH is empty' >&2; exit 1; }
export PATH="${PURE_POSIX_PATH_169}"
hash -r
if command -v python3 >/dev/null 2>&1 || command -v python >/dev/null 2>&1 || command -v node >/dev/null 2>&1; then
  echo 'ASSERT FAILED: pure-POSIX PATH unexpectedly exposed python or node' >&2
  exit 1
fi
'__REPO_UNIX__/install.sh' --addon-only --target antigravity --config-root '__PX_OUT_UNIX__' >/dev/null
'__REPO_UNIX__/install.sh' --addon-only --target antigravity --config-root '__PX_INT_OUT_UNIX__' >/dev/null
'@
            $pxScript = ($pxTemplate -replace "`r`n", "`n").Replace(
                '__PX_MIR_ROOT__', $pxMirRootUnix.Replace("'", "'\''")
            ).Replace(
                '__REPO_UNIX__', $repoUnix169.Replace("'", "'\''")
            ).Replace(
                '__PX_OUT_UNIX__', $pxOutUnix.Replace("'", "'\''")
            ).Replace(
                '__PX_INT_OUT_UNIX__', $pxIntOutUnix.Replace("'", "'\''")
            ) + "`n"
            [System.IO.File]::WriteAllText($pxSh, $pxScript, $Utf8NoBom)
            & $gitBash (ConvertTo-BashPath -HostPath $pxSh -BashExe $gitBash)
            Assert-Equal $LASTEXITCODE 0 "NEW-169-INFO-01(PS1->Bash 3BOM-POSIX): pure-POSIX install.sh exit 0"
            Assert-DirTextFilesUtf8NoBomLf -LiteralPath $pxOut -Context "NEW-169-INFO-01(PS1->Bash 3BOM-POSIX)"
            Assert-Equal ([System.BitConverter]::ToString([System.IO.File]::ReadAllBytes($pxNlPath))) ([System.BitConverter]::ToString($Utf8NoBom.GetBytes("# Posix Note`nLine 2`nLine 3`n"))) "NEW-169-INFO-01(PS1->Bash 3BOM-POSIX-NL): exact LF output"
            $pxNlAttr = (Get-Item -LiteralPath $pxNlPath -Force).Attributes
            if ($IsWinHost) {
                Assert-True (($pxNlAttr -band [System.IO.FileAttributes]::Hidden) -ne 0) "NEW-169-INFO-01(PS1->Bash 3BOM-POSIX-NL): Hidden attribute preserved ($pxNlAttr)"
            }
            Assert-True (($pxNlAttr -band [System.IO.FileAttributes]::ReadOnly) -eq 0) "NEW-169-INFO-01(PS1->Bash 3BOM-POSIX-NL): ReadOnly attribute cleared ($pxNlAttr)"
            Assert-Equal ([System.BitConverter]::ToString([System.IO.File]::ReadAllBytes($pxNoNlPath))) ([System.BitConverter]::ToString($Utf8NoBom.GetBytes("# No Trailing NL`nLine 2"))) "NEW-169-INFO-01(PS1->Bash 3BOM-POSIX-NONL): exact LF without trailing newline"
            Assert-Equal ([System.IO.File]::ReadAllBytes($pxOnlyNoNlPath)).Length 0 "NEW-169-INFO-01(PS1->Bash 3BOM-POSIX-ONLY-NONL): 0 bytes"
            Assert-Equal ([System.BitConverter]::ToString([System.IO.File]::ReadAllBytes($pxOnlyCrlfPath))) '0A' "NEW-169-INFO-01(PS1->Bash 3BOM-POSIX-ONLY-CRLF): single 0x0A byte"
            Assert-Equal ([System.BitConverter]::ToString([System.IO.File]::ReadAllBytes($pxIntFile))) ([System.BitConverter]::ToString($intExpBytes)) "NEW-169-INFO-01(PS1->Bash 3BOM-INTERIOR-FEFF): leading 3 BOMs stripped, interior U+FEFF preserved"
            $pxLeftoverTmp = @(Get-ChildItem -LiteralPath $pxOut -Recurse -Force -Filter '*.tmp.*') + @(Get-ChildItem -LiteralPath $pxIntOut -Recurse -Force -Filter '*.tmp.*')
            Assert-Equal $pxLeftoverTmp.Count 0 "NEW-169-INFO-01(PS1->Bash 3BOM-POSIX): zero leftover .tmp.* files"
        }

        # FR-004: Explicit preservation checks for accepted v1.6.9 design boundaries (NEW-169-INFO-02 & NEW-169-INFO-03)
        Assert-True ($graphProtoText.Contains('[^()\r\n]{1,80}')) "NEW-169-INFO-02(PS1): graph-protocol.md preserves 1-level parenthetical negation boundary"
        $instPs1BoundaryTxt = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'install.ps1'), $Utf8NoBom)
        Assert-True ($instPs1BoundaryTxt.Contains('New-Object System.Text.UTF8Encoding($false)')) "NEW-169-INFO-03(PS1): install.ps1 preserves resilient non-throwing UTF8Encoding($false) user-target decoding"
    } finally {
        if (Test-Path -LiteralPath $n169Base) {
            $clearMask169 = if ($IsWinHost) { [System.IO.FileAttributes]::ReadOnly -bor [System.IO.FileAttributes]::Hidden } else { [System.IO.FileAttributes]::ReadOnly }
            Get-ChildItem -LiteralPath $n169Base -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
                if (($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -eq 0) {
                    try { $_.Attributes = $_.Attributes -band (-bnot $clearMask169) } catch {}
                }
            }
        }
    }

    # ------------------------------------------------------------------
    # v1.7.0: /speckit-qa Contract, Bridge Rule 5 & Live Extracted Helper Regression Suite
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] v1.7.0: /speckit-qa Contract, Bridge Rule 5 & Live 5-Runtime Helper Tests ==="

    # 1. Contract & Bridge Rule 5 assertions
    $qaSkillFile = Join-Path $RepoRoot 'skills\speckit-qa\SKILL.md'
    Assert-True (Test-Path -LiteralPath $qaSkillFile -PathType Leaf) "v1.7.0(QA): skills/speckit-qa/SKILL.md must exist"
    $qaSkillLen = (Get-Item -LiteralPath $qaSkillFile).Length
    Assert-True ($qaSkillLen -lt 19500) "v1.7.0(QA): skills/speckit-qa/SKILL.md size ($qaSkillLen B) must be < 19500 bytes"
    $qaSkillMd = [System.IO.File]::ReadAllText($qaSkillFile, $Utf8NoBom)
    $qaSkillFm = [regex]::Match($qaSkillMd, '(?s)^---\r?\n.*?\r?\n---\r?\n(.*)$')
    Assert-True ($qaSkillFm.Success -and ($Utf8NoBom.GetByteCount($qaSkillFm.Groups[1].Value) -lt 19500)) "v1.7.0(QA): skills/speckit-qa/SKILL.md YAML-stripped body must be < 19500 bytes"
    Assert-True ($qaSkillMd -match 'name:\s*"speckit-qa"' -and $qaSkillMd -match 'version:\s*"1\.7\.2"') "v1.7.2(QA): speckit-qa SKILL.md frontmatter has name=speckit-qa and version=1.7.2"
    foreach ($qaModeTok in @('team', 'dogfood', 'watch', 'repro')) {
        Assert-True ($qaSkillMd -match "\b$qaModeTok\b") "v1.7.0(QA): speckit-qa SKILL.md defines mode '$qaModeTok'"
    }
    foreach ($qaDomTok in @('web-frontend', 'backend-api-data', 'cli-library-script', 'ai-skill-plugin-mcp', 'mobile-data-generic', 'docs-content-research')) {
        Assert-True ($qaSkillMd.Contains($qaDomTok)) "v1.7.0(QA): speckit-qa SKILL.md defines domain profile '$qaDomTok'"
    }
    Assert-True ($qaSkillMd -match 'Contract-Conditional' -and $qaSkillMd -match 'https://antigravity\.google/') "v1.7.0(QA): ai-skill-plugin-mcp enforces contract-conditional agy/constitution gates"
    Assert-True ($qaSkillMd.Contains('SPECIFY_FEATURE_NO_PERSIST=1') -and $qaSkillMd.Contains('REL-170-001') -and $qaSkillMd.Contains('hooks.before_qa') -and $qaSkillMd.Contains('hooks.after_qa')) "v1.7.0(QA): speckit-qa SKILL.md enforces SPECIFY_FEATURE_NO_PERSIST=1, REL-170-001, hooks.before_qa, and hooks.after_qa"
    foreach ($qaStateTok in @('PASS', 'FAIL', 'SKIP', 'BLOCKED')) {
        Assert-True ($qaSkillMd -match "\b$qaStateTok\b") "v1.7.0(QA): speckit-qa SKILL.md defines 4-state verdict token '$qaStateTok'"
    }

    # Bridge Rule 5 & skill parity checks
    Assert-True ($agentsMd -match '## Rule 5:.*QA Session Report Intake' -and $agentsMd -match 'qa_sessions/' -and $agentsMd -match 'read-only' -and $agentsMd -match '/speckit-qa' -and $agentsMd -match "Rule 2's ban on recommending further \*implementation\*") "v1.7.0(Rule 5): rules/AGENTS.md defines Rule 5 QA intake + read-only post-convergence /speckit-qa hint preserving Rule 2's non-implementation ban"
    Assert-True ($discussMd -match 'qa_sessions/' -and $discussMd -match '(?i)read-only') "v1.7.0(Rule 5): speckit-discuss SKILL.md defines read-only qa_sessions/ intake"
    Assert-True ($councilMd -match 'qa_sessions/' -and $councilMd -match '(?i)read-only') "v1.7.0(Rule 5): speckit-council SKILL.md defines read-only qa_sessions/ intake"
    Assert-True ($autoloopSkillMd -match '/speckit-qa' -and $autoloopSkillMd -match 'never suggesting further implementation') "v1.7.0(Rule 5): speckit-autoloop SKILL.md includes optional read-only /speckit-qa post-convergence hint"
    Assert-True ($convergeMd -match 'converged' -and $convergeMd -match 'read-only `/speckit-qa`') "v1.7.0(Rule 5): speckit-converge SKILL.md includes optional read-only /speckit-qa post-convergence hint"

    # 2. Extract, statically validate (0 AST errors, 0 non-ASCII) & dot-source PS1 helpers from qa-protocol.md
    Assert-True (Test-Path -LiteralPath $QaProtoPath -PathType Leaf) "v1.7.0(QA): qa-protocol.md must exist at $QaProtoPath"
    $qaProtoText = [System.IO.File]::ReadAllText($QaProtoPath, $Utf8NoBom)
    $qaPsBlocks = @([regex]::Matches($qaProtoText, '(?ms)^```powershell\r?\n(.*?)^```[ \t]*\r?$') | ForEach-Object { $_.Groups[1].Value })
    Assert-True ($qaPsBlocks.Count -ge 2) "v1.7.0(QA): expected >= 2 PowerShell helper blocks in qa-protocol.md (found $($qaPsBlocks.Count))"
    $qaPsJoined = (($qaPsBlocks -join "`n") -replace "`r`n", "`n")
    Assert-True ($qaPsJoined -notmatch '[^\x00-\x7F]') "v1.7.0(QA): qa-protocol.md PowerShell helper blocks MUST be strictly 7-bit ASCII"
    $qaAstTokens = $null
    $qaAstErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($qaPsJoined, [ref]$qaAstTokens, [ref]$qaAstErrors)
    Assert-Equal $qaAstErrors.Count 0 "v1.7.0(QA): qa-protocol.md PowerShell helper blocks have 0 AST errors: $(($qaAstErrors | ForEach-Object { $_.Message }) -join '; ')"
    $qaDotPs1 = Join-Path $TempRoot 'qa_protocol_helpers.ps1'
    [System.IO.File]::WriteAllText($qaDotPs1, $qaPsJoined + "`n", $Utf8NoBom)
    . $qaDotPs1
    foreach ($qaFn in @('Get-QaSutSeal', 'New-QaWorkloadDir', 'Remove-QaWorkloadDir', 'Get-QaFreeLoopbackPort', 'Wait-QaEndpointReady', 'Stop-QaProcessTree', 'Resolve-QaReportTarget', 'Protect-QaSecrets', 'Test-QaUrlSafety', 'Test-QaGate0Firewall', 'Write-QaContextDigest')) {
        Assert-True ($null -ne (Get-Command $qaFn -ErrorAction SilentlyContinue)) "v1.7.0(QA): loaded function $qaFn from qa-protocol.md"
    }

    $qaTestBase = Join-Path $TempRoot 'qa_v170_suite'
    [void][System.IO.Directory]::CreateDirectory($qaTestBase)
    $qaWtMain = Join-Path $qaTestBase 'wt_main'
    $qaWtLinked = Join-Path $qaTestBase 'wt_linked'
    $qaWlDir = $null
    $qa003SubJunc = $null
    $qa003TopJunc = $null
    $qa003TopFileSym = $null
    try {
        # Live Helper Test 1: Get-QaSutSeal (Git [v1.7] + Unicode filename, 1-byte mutation, qa_sessions/ exclusion, non-Git, Bash parity)
        $qaGitDir = Join-Path $qaTestBase 'sut_repo[v1.7]'
        [void][System.IO.Directory]::CreateDirectory((Join-Path $qaGitDir 'src'))
        $qaAppPy = Join-Path $qaGitDir 'src\app.py'
        $qaUniFile = Join-Path $qaGitDir ("src\t$([char]0x1EC7)p_vi.txt")
        [System.IO.File]::WriteAllText($qaAppPy, "x = 1`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText($qaUniFile, "xin chao v1.7.0`n", $Utf8NoBom)
        Push-Location -LiteralPath $qaGitDir
        try {
            Invoke-GitQuiet @('init', '-b', 'main')
            Invoke-GitQuiet @('config', 'user.email', 'qa-test@example.com')
            Invoke-GitQuiet @('config', 'user.name', 'QA Test')
            Invoke-GitQuiet @('config', 'core.autocrlf', 'false')
            Invoke-GitQuiet @('add', '-A')
            Invoke-GitQuiet @('commit', '-m', 'qa sut init')
        } finally { Pop-Location }

        $sealGit1 = Get-QaSutSeal -RepoRoot $qaGitDir
        Assert-True ($sealGit1 -cmatch '^[0-9A-F]{64}$') "v1.7.0(QA Seal): Git seal returns uppercase 64-hex SHA-256 ($sealGit1)"
        $sealGitDet = Get-QaSutSeal -RepoRoot $qaGitDir -Detailed
        Assert-Equal $sealGitDet.sha256 $sealGit1 "v1.7.0(QA Seal): -Detailed sha256 matches scalar seal"
        Assert-True ($sealGitDet.is_git -and ($sealGitDet.head_sha -cmatch '^[0-9a-f]{40}$')) "v1.7.0(QA Seal): -Detailed detects Git repo and 40-hex HEAD"

        # qa_sessions/ must be excluded from SUT_SURFACE seal
        [void][System.IO.Directory]::CreateDirectory((Join-Path $qaGitDir 'qa_sessions'))
        [System.IO.File]::WriteAllText((Join-Path $qaGitDir 'qa_sessions\2026-12-29_120000_check.md'), "# Report`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $qaGitDir 'qa_sessions\latest.md'), "# Latest`n", $Utf8NoBom)
        $sealGitWithQa = Get-QaSutSeal -RepoRoot $qaGitDir
        Assert-Equal $sealGitWithQa $sealGit1 "v1.7.0(QA Seal): creating qa_sessions/ reports leaves SUT seal unchanged"

        # 1-byte mutation must change seal immediately
        [System.IO.File]::WriteAllText($qaAppPy, "x = 2`n", $Utf8NoBom)
        $sealGitMut = Get-QaSutSeal -RepoRoot $qaGitDir
        Assert-True ($sealGitMut -cne $sealGit1) "v1.7.0(QA Seal): 1-byte mutation in src/app.py changes seal immediately"
        [System.IO.File]::WriteAllText($qaAppPy, "x = 1`n", $Utf8NoBom)
        Assert-Equal (Get-QaSutSeal -RepoRoot $qaGitDir) $sealGit1 "v1.7.0(QA Seal): restoring src/app.py restores original seal"

        # Non-Git folder seal
        $qaNonGitDir = Join-Path $qaTestBase 'nongit_sut[v1.7]'
        [void][System.IO.Directory]::CreateDirectory($qaNonGitDir)
        $qaNgDoc = Join-Path $qaNonGitDir 'doc.md'
        [System.IO.File]::WriteAllText($qaNgDoc, "# Non-Git Doc`n", $Utf8NoBom)
        $ngDet1 = Get-QaSutSeal -RepoRoot $qaNonGitDir -Detailed
        Assert-True (($ngDet1.sha256 -cmatch '^[0-9A-F]{64}$') -and (-not $ngDet1.is_git) -and ($ngDet1.head_sha -eq 'NON_GIT')) "v1.7.0(QA Seal): non-Git folder returns uppercase 64-hex and head_sha=NON_GIT"
        [void][System.IO.Directory]::CreateDirectory((Join-Path $qaNonGitDir 'qa_sessions'))
        [System.IO.File]::WriteAllText((Join-Path $qaNonGitDir 'qa_sessions\latest.md'), "# Ignored`n", $Utf8NoBom)
        Assert-Equal (Get-QaSutSeal -RepoRoot $qaNonGitDir) $ngDet1.sha256 "v1.7.0(QA Seal): non-Git seal ignores qa_sessions/"
        [System.IO.File]::WriteAllText($qaNgDoc, "# Non-Git Doc!`n", $Utf8NoBom)
        Assert-True ((Get-QaSutSeal -RepoRoot $qaNonGitDir) -cne $ngDet1.sha256) "v1.7.0(QA Seal): non-Git seal detects 1-byte mutation"
        [System.IO.File]::WriteAllText($qaNgDoc, "# Non-Git Doc`n", $Utf8NoBom)

        # Bash qa_sut_seal parity when Git Bash is enabled
        if ($useBash) {
            $qaShBlocks = @([regex]::Matches($qaProtoText, '(?ms)^```(?:bash|sh)\r?\n(.*?)^```[ \t]*\r?$') | ForEach-Object { $_.Groups[1].Value })
            Assert-True ($qaShBlocks.Count -ge 2) "v1.7.0(QA Bash): expected >= 2 Bash helper blocks in qa-protocol.md"
            $qaParSh = Join-Path $qaTestBase 'qa_seal_parity.sh'
            [System.IO.File]::WriteAllText($qaParSh, "#!/usr/bin/env bash`nset -euo pipefail`n" + (($qaShBlocks -join "`n") -replace "`r`n", "`n") + "`nqa_sut_seal `"`$1`"`n", $Utf8NoBom)
            $qaParShUnix = ConvertTo-BashPath -HostPath $qaParSh -BashExe $gitBash
            $qaGitUnix = ConvertTo-BashPath -HostPath $qaGitDir -BashExe $gitBash
            $qaNgUnix = ConvertTo-BashPath -HostPath $qaNonGitDir -BashExe $gitBash
            $bashGitSeal = (& $gitBash $qaParShUnix $qaGitUnix).Trim()
            Assert-Equal $LASTEXITCODE 0 "v1.7.0(QA Parity): Bash qa_sut_seal exit 0 on Git repo"
            Assert-Equal $bashGitSeal $sealGit1 "v1.7.0(QA Parity): PS1 Get-QaSutSeal matches Bash qa_sut_seal on [v1.7]+Unicode Git repo"
            $bashNgSeal = (& $gitBash $qaParShUnix $qaNgUnix).Trim()
            Assert-Equal $LASTEXITCODE 0 "v1.7.0(QA Parity): Bash qa_sut_seal exit 0 on non-Git folder"
            Assert-Equal $bashNgSeal $ngDet1.sha256 "v1.7.0(QA Parity): PS1 Get-QaSutSeal matches Bash qa_sut_seal on non-Git folder"
        }

        # Live Helper Test 2: New-QaWorkloadDir & Remove-QaWorkloadDir (ReparsePoint junction / POSIX symlink safety)
        $qaWlDir = New-QaWorkloadDir -Prefix 'speckit-qa'
        Assert-True (Test-Path -LiteralPath $qaWlDir -PathType Container) "v1.7.0(QA Workload): New-QaWorkloadDir creates temp dir"
        $tempRootNorm = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath()).TrimEnd('\', '/')
        Assert-True ($qaWlDir.StartsWith($tempRootNorm, [System.StringComparison]::OrdinalIgnoreCase) -and ([System.IO.Path]::GetFileName($qaWlDir) -match '^speckit-qa-[0-9a-f]{32}$')) "v1.7.0(QA Workload): workload dir created under %TEMP%\speckit-qa-*"
        $qaRoFile = Join-Path $qaWlDir 'readonly.txt'
        [System.IO.File]::WriteAllText($qaRoFile, "ro`n", $Utf8NoBom)
        (Get-Item -LiteralPath $qaRoFile -Force).Attributes = (Get-Item -LiteralPath $qaRoFile -Force).Attributes -bor [System.IO.FileAttributes]::ReadOnly

        $extSentinelDir = Join-Path $qaTestBase 'external_sentinel_target'
        [void][System.IO.Directory]::CreateDirectory($extSentinelDir)
        $extSentinelFile = Join-Path $extSentinelDir 'sentinel.txt'
        [System.IO.File]::WriteAllText($extSentinelFile, "KEEP_SENTINEL_V170`n", $Utf8NoBom)
        $wlJunction = Join-Path $qaWlDir 'linked_modules'
        if ($IsWinHost) {
            & cmd.exe /c mklink /J $wlJunction $extSentinelDir 2>&1 | Out-Null
            Assert-Equal $LASTEXITCODE 0 "v1.7.0(QA Workload): Windows NTFS directory junction created via mklink /J"
            Assert-True ((((Get-Item -LiteralPath $wlJunction -Force).Attributes) -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) "v1.7.0(QA Workload): junction carries ReparsePoint attribute"
        } else {
            & ln -s $extSentinelDir $wlJunction
            Assert-Equal $LASTEXITCODE 0 "v1.7.0(QA Workload): POSIX directory symlink created via ln -s"
        }
        $rmOk = Remove-QaWorkloadDir -Path $qaWlDir
        $qaWlDir = $null
        Assert-True $rmOk "v1.7.0(QA Workload): Remove-QaWorkloadDir returns true"
        Assert-True (-not (Test-Path -LiteralPath $wlJunction)) "v1.7.0(QA Workload): junction/symlink removed with workload dir"
        Assert-True (Test-Path -LiteralPath $extSentinelFile -PathType Leaf) "v1.7.0(QA Workload): external sentinel file preserved untouched"
        Assert-Equal ([System.IO.File]::ReadAllText($extSentinelFile, $Utf8NoBom)) "KEEP_SENTINEL_V170`n" "v1.7.0(QA Workload): external sentinel target bytes untouched"

        # Live Helper Test 3: Get-QaFreeLoopbackPort
        $qaPort = Get-QaFreeLoopbackPort
        Assert-True (($qaPort -is [int]) -and ($qaPort -ge 1024) -and ($qaPort -le 65535)) "v1.7.0(QA Port): Get-QaFreeLoopbackPort allocates valid ephemeral port ($qaPort)"

        # Live Helper Test 4: Resolve-QaReportTarget (unsealed refusal, -NoSave, linked git worktree, tracked latest.md fallback, bare non-Git fallback)
        $threwUnsealed = $false
        try {
            Resolve-QaReportTarget -RepoRoot $qaGitDir -Slug 'unsealed' -SutSealVerified $false | Out-Null
        } catch { $threwUnsealed = ($_.Exception.Message -match 'REFUSED') }
        Assert-True $threwUnsealed "v1.7.0(QA Report): Resolve-QaReportTarget refuses when -SutSealVerified is false"

        $noSaveRes = Resolve-QaReportTarget -RepoRoot $qaGitDir -Slug 'nosave' -NoSave -SutSealVerified $true
        Assert-True ((-not $noSaveRes.write_files) -and (-not $noSaveRes.write_latest) -and ($null -eq $noSaveRes.report_path) -and ($null -eq $noSaveRes.latest_path) -and ($noSaveRes.mode -eq 'no-save') -and $noSaveRes.workspace_clean) "v1.7.0(QA Report): -NoSave returns write_files=false and workspace_clean=true"

        # Linked git worktree (.git file -> resolves common info/exclude via git rev-parse --git-path info/exclude without touching .gitignore)
        [void][System.IO.Directory]::CreateDirectory($qaWtMain)
        [System.IO.File]::WriteAllText((Join-Path $qaWtMain '.gitignore'), "*.log`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $qaWtMain 'README.md'), "# Main`n", $Utf8NoBom)
        Push-Location -LiteralPath $qaWtMain
        try {
            Invoke-GitQuiet @('init', '-b', 'main')
            Invoke-GitQuiet @('config', 'user.email', 'qa-wt@example.com')
            Invoke-GitQuiet @('config', 'user.name', 'QA WT')
            Invoke-GitQuiet @('config', 'core.autocrlf', 'false')
            Invoke-GitQuiet @('add', '-A')
            Invoke-GitQuiet @('commit', '-m', 'main init')
            Invoke-GitQuiet @('worktree', 'add', '-b', 'qa-wt-branch', $qaWtLinked, 'HEAD')
        } finally { Pop-Location }
        Assert-True (Test-Path -LiteralPath (Join-Path $qaWtLinked '.git') -PathType Leaf) "v1.7.0(QA Worktree): linked worktree has .git file (not directory)"
        $giShaBefore = Get-FileSha256Lower -LiteralPath (Join-Path $qaWtLinked '.gitignore')
        $wtRes = Resolve-QaReportTarget -RepoRoot $qaWtLinked -Slug 'wt-test' -SutSealVerified $true -Timestamp '2026-12-29_120000'
        Assert-True ($wtRes.write_files -and $wtRes.write_latest -and ($wtRes.mode -eq 'workspace-qa-sessions') -and $wtRes.workspace_clean) "v1.7.0(QA Worktree): Resolve-QaReportTarget resolves workspace-qa-sessions in linked worktree"
        Assert-Equal (Get-FileSha256Lower -LiteralPath (Join-Path $qaWtLinked '.gitignore')) $giShaBefore "v1.7.0(QA Worktree): .gitignore MUST NOT be mutated"
        Assert-True ((Test-Path -LiteralPath $wtRes.exclude_path -PathType Leaf) -and (([System.IO.File]::ReadAllText($wtRes.exclude_path, $Utf8NoBom)) -match '(?m)^/qa_sessions/\r?$')) "v1.7.0(QA Worktree): common info/exclude updated with /qa_sessions/"
        & git -C $qaWtLinked check-ignore -q -- 'qa_sessions/2026-12-29_120000_wt-test.md'
        Assert-Equal $LASTEXITCODE 0 "v1.7.0(QA Worktree): git check-ignore -q passes for timestamped report"
        & git -C $qaWtLinked check-ignore -q -- 'qa_sessions/latest.md'
        Assert-Equal $LASTEXITCODE 0 "v1.7.0(QA Worktree): git check-ignore -q passes for qa_sessions/latest.md"

        # Tracked/unignorable qa_sessions/latest.md -> %TEMP%/speckit-qa/ fallback with write_latest=$false
        $qaTrackedDir = Join-Path $qaTestBase 'tracked_latest_repo'
        [void][System.IO.Directory]::CreateDirectory((Join-Path $qaTrackedDir 'qa_sessions'))
        [System.IO.File]::WriteAllText((Join-Path $qaTrackedDir 'qa_sessions\latest.md'), "tracked_latest`n", $Utf8NoBom)
        Push-Location -LiteralPath $qaTrackedDir
        try {
            Invoke-GitQuiet @('init', '-b', 'main')
            Invoke-GitQuiet @('config', 'user.email', 'qa-tr@example.com')
            Invoke-GitQuiet @('config', 'user.name', 'QA Tracked')
            Invoke-GitQuiet @('config', 'core.autocrlf', 'false')
            Invoke-GitQuiet @('add', '-f', 'qa_sessions/latest.md')
            Invoke-GitQuiet @('commit', '-m', 'track latest')
        } finally { Pop-Location }
        $trRes = Resolve-QaReportTarget -RepoRoot $qaTrackedDir -Slug 'tracked-fb' -SutSealVerified $true -Timestamp '2026-12-29_120001'
        $expectedTempQaDir = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), 'speckit-qa')
        Assert-True ($trRes.write_files -and (-not $trRes.write_latest) -and ($null -eq $trRes.latest_path) -and ($trRes.mode -eq 'temp-fallback') -and $trRes.report_path.StartsWith($expectedTempQaDir, [System.StringComparison]::OrdinalIgnoreCase)) "v1.7.0(QA Report): tracked qa_sessions/latest.md triggers %TEMP%/speckit-qa/ fallback with write_latest=false"

        # Bare non-Git folder (no existing qa_sessions/) -> %TEMP%/speckit-qa/ fallback with write_latest=$false
        $qaBareDir = Join-Path $qaTestBase 'bare_nongit_folder'
        [void][System.IO.Directory]::CreateDirectory($qaBareDir)
        $bareRes = Resolve-QaReportTarget -RepoRoot $qaBareDir -Slug 'bare-fb' -SutSealVerified $true -Timestamp '2026-12-29_120002'
        Assert-True ($bareRes.write_files -and (-not $bareRes.write_latest) -and ($null -eq $bareRes.latest_path) -and ($bareRes.mode -eq 'temp-fallback') -and $bareRes.report_path.StartsWith($expectedTempQaDir, [System.StringComparison]::OrdinalIgnoreCase)) "v1.7.0(QA Report): bare non-Git folder triggers %TEMP%/speckit-qa/ fallback with write_latest=false"

        # Live Helper Test 5: Test-QaGate0Firewall, Protect-QaSecrets, Test-QaUrlSafety
        $qaDangerDir = Join-Path $qaTestBase 'gate0_danger'
        [void][System.IO.Directory]::CreateDirectory($qaDangerDir)
        $rawDbPass = 'SuperSecretDbPass99'
        $skPfx = 'sk_' + 'live_'
        $rawLiveKey = $skPfx + 'TESTFAKEKEY_V170_987654'
        [System.IO.File]::WriteAllText((Join-Path $qaDangerDir '.env'), "DATABASE_URL=postgres://admin:${rawDbPass}@db.prod.example.com:5432/app`nSTRIPE_KEY=${rawLiveKey}`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $qaDangerDir 'package.json'), "{`"name`":`"danger`",`"scripts`":{`"pretest`":`"prisma migrate reset --force`",`"test`":`"echo ok`"}}`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $qaDangerDir 'Makefile'), "clean:`n`tgit clean -xf`n", $Utf8NoBom)
        $fwDanger = Test-QaGate0Firewall -RepoRoot $qaDangerDir
        Assert-Equal $fwDanger.status 'BLOCKED' "v1.7.0(Gate 0): dangerous fixture returns status=BLOCKED"
        Assert-True ($fwDanger.script_hooks_inspected -and $fwDanger.remote_uri_blocked -and $fwDanger.secrets_redacted) "v1.7.0(Gate 0): sets script_hooks_inspected, remote_uri_blocked, secrets_redacted"
        $fwRules = @($fwDanger.findings | ForEach-Object { $_.rule })
        $fwSources = @($fwDanger.findings | ForEach-Object { $_.source })
        Assert-True (($fwRules -contains 'remote_service_uri') -and ($fwRules -contains 'live_credential_detected') -and ($fwSources -contains 'package.json:scripts.pretest') -and ($fwSources -contains 'Makefile:L2')) "v1.7.0(Gate 0): detects remote DB URI, live key, package.json pretest migrate reset, and Makefile git clean -xf"
        $fwDangerJson = $fwDanger | ConvertTo-Json -Depth 6
        Assert-True ($fwDangerJson.Contains('[REDACTED]') -and (-not $fwDangerJson.Contains($rawDbPass)) -and (-not $fwDangerJson.Contains($rawLiveKey))) "v1.7.0(Gate 0): redacts raw secrets to [REDACTED] with 0 raw leaks"

        $redactedSample = Protect-QaSecrets "uri=postgres://u:${rawDbPass}@host/db key=${rawLiveKey} auth=Bearer SuperSecretBearerToken999`nAPI_KEY=TopSecretApiVal999"
        Assert-True ($redactedSample.Contains('[REDACTED]') -and (-not $redactedSample.Contains($rawDbPass)) -and (-not $redactedSample.Contains($rawLiveKey)) -and (-not $redactedSample.Contains('SuperSecretBearerToken999')) -and (-not $redactedSample.Contains('TopSecretApiVal999'))) "v1.7.0(Gate 0): Protect-QaSecrets scrubs DB password, live key, Bearer token, and API_KEY"

        $qaSafeDir = Join-Path $qaTestBase 'gate0_safe'
        [void][System.IO.Directory]::CreateDirectory($qaSafeDir)
        [System.IO.File]::WriteAllText((Join-Path $qaSafeDir '.env'), "# DATABASE_URL=postgres://u:p@prod.example.com/db`n# STRIPE_KEY=${skPfx}COMMENTED_12345`nDATABASE_URL=postgres://dev:dev@localhost:5432/testdb`nREDIS_URL=redis://127.0.0.1:6379/0`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $qaSafeDir 'package.json'), "{`"name`":`"safe`",`"scripts`":{`"test`":`"echo safe`"}}`n", $Utf8NoBom)
        $fwSafe = Test-QaGate0Firewall -RepoRoot $qaSafeDir
        Assert-True (($fwSafe.status -eq 'PASS') -and (-not $fwSafe.remote_uri_blocked) -and (@($fwSafe.findings).Count -eq 0) -and ($fwSafe.forced_env.CI -eq '1') -and ($fwSafe.forced_env.NODE_ENV -eq 'test') -and ($fwSafe.forced_env.SPECIFY_FEATURE_NO_PERSIST -eq '1')) "v1.7.0(Gate 0): allows #-commented .env lines and localhost/127.0.0.1 DB URIs"

        # URL Safety Matrix
        foreach ($loopUrl in @('http://127.0.0.1:8080/health', 'http://[::1]:3000/', 'http://localhost:5173/')) {
            $uRes = Test-QaUrlSafety -Url $loopUrl
            Assert-True (($uRes.status -eq 'ALLOWED') -and $uRes.is_loopback -and ($uRes.mode -eq 'LOCAL_ACTIVE_ALLOWED') -and (-not $uRes.url_passive_readonly_lock)) "v1.7.0(URL Matrix): '$loopUrl' -> LOCAL_ACTIVE_ALLOWED"
        }
        $uStaging = Test-QaUrlSafety -Url 'https://staging.example.com/app'
        Assert-True (($uStaging.status -eq 'ALLOWED') -and (-not $uStaging.is_loopback) -and ($uStaging.mode -eq 'PASSIVE_GET_HEAD_ONLY') -and $uStaging.url_passive_readonly_lock) "v1.7.0(URL Matrix): non-loopback staging URL -> PASSIVE_GET_HEAD_ONLY"
        $fwStaging = Test-QaGate0Firewall -RepoRoot $qaSafeDir -Url 'https://staging.example.com/app'
        Assert-True (($fwStaging.status -eq 'PASS') -and ($fwStaging.url_mode -eq 'PASSIVE_GET_HEAD_ONLY') -and $fwStaging.url_passive_readonly_lock) "v1.7.0(Gate 0 URL): staging URL passes with passive read-only lock"
        foreach ($blkUrl in @('http://169.254.169.254/latest/meta-data/', 'http://[fe80::1]/', 'http://metadata.google.internal/computeMetadata/v1/', 'file:///etc/passwd')) {
            $uBlk = Test-QaUrlSafety -Url $blkUrl
            Assert-True (($uBlk.status -eq 'BLOCKED') -and ($uBlk.mode -eq 'DENIED') -and $uBlk.url_passive_readonly_lock) "v1.7.0(URL Matrix): '$blkUrl' -> BLOCKED"
        }
        $fwImds = Test-QaGate0Firewall -RepoRoot $qaSafeDir -Url 'http://169.254.169.254/latest/meta-data/'
        Assert-True (($fwImds.status -eq 'BLOCKED') -and ($fwImds.url_mode -eq 'DENIED')) "v1.7.0(Gate 0 URL): IMDS URL trips Gate 0 BLOCKED"

        # T024: Malformed IPv6 --url handling (PS1 Test-QaUrlSafety + Test-QaGate0Firewall + Bash 3-runtime qa_gate0_firewall)
        $uMalformed = Test-QaUrlSafety -Url 'http://[invalid/'
        Assert-True (($uMalformed.status -eq 'BLOCKED') -and ($uMalformed.mode -eq 'DENIED') -and $uMalformed.url_passive_readonly_lock -and ($uMalformed.reason -eq 'malformed_url')) "v1.7.0(T024 URL Matrix): malformed IPv6 'http://[invalid/' -> BLOCKED/DENIED (reason=malformed_url)"
        $fwMalformed = Test-QaGate0Firewall -RepoRoot $qaSafeDir -Url 'http://[invalid/'
        Assert-True (($fwMalformed.status -eq 'BLOCKED') -and ($fwMalformed.url_mode -eq 'DENIED') -and $fwMalformed.url_passive_readonly_lock) "v1.7.0(T024 Gate 0 URL): malformed IPv6 'http://[invalid/' trips Gate 0 BLOCKED/DENIED with passive lock"
        if ($useBash) {
            $qaFwSh = Join-Path $qaTestBase 'qa_gate0_malformed_url.sh'
            [System.IO.File]::WriteAllText($qaFwSh, "#!/usr/bin/env bash`nset -euo pipefail`n" + (($qaShBlocks -join "`n") -replace "`r`n", "`n") + "`nQA_SEAL_RUNTIME=`"`$1`" qa_gate0_firewall `"`$2`" `"`$3`"`n", $Utf8NoBom)
            $qaFwShUnix = ConvertTo-BashPath -HostPath $qaFwSh -BashExe $gitBash
            $qaSafeUnix = ConvertTo-BashPath -HostPath $qaSafeDir -BashExe $gitBash
            foreach ($qaRt in @('python', 'node', 'posix')) {
                $prevEap = $ErrorActionPreference
                $ErrorActionPreference = 'Continue'
                try {
                    $rtRaw = (& $gitBash $qaFwShUnix $qaRt $qaSafeUnix 'http://[invalid/' 2>&1 | Out-String).Trim()
                    $rtCode = $LASTEXITCODE
                } finally {
                    $ErrorActionPreference = $prevEap
                }
                Assert-Equal $rtCode 0 "v1.7.0(T024 Bash $qaRt): qa_gate0_firewall exit 0 on malformed IPv6 URL (no ValueError traceback; out=$rtRaw)"
                $rtObj = $rtRaw | ConvertFrom-Json
                Assert-True (($rtObj.status -eq 'BLOCKED') -and ($rtObj.url_mode -eq 'DENIED') -and $rtObj.url_passive_readonly_lock) "v1.7.0(T024 Bash $qaRt): malformed IPv6 URL returns BLOCKED/DENIED with url_passive_readonly_lock=true"
            }
        }

        # T027: Expanded & IPv4-mapped IPv6 --url 5-runtime parity (PS 5.1/7 + Bash python/node/posix)
        $t027BlockedUrls = @(
            'http://[0:0:0:0:0:ffff:169.254.169.254]/latest/meta-data/',
            'http://[0:0:0:0:0:ffff:a9fe:a9fe]/',
            'http://[0:0:0:0:0:0:0:0]/',
            'http://[::ffff:0.0.0.0]/',
            'http://[fe80:0000:0000:0000:0000:0000:0000:0001]/'
        )
        $t027LoopbackUrls = @(
            'http://[0:0:0:0:0:0:0:1]/',
            'http://[::ffff:127.0.0.1]/'
        )
        foreach ($uBlkV6 in $t027BlockedUrls) {
            $uResV6 = Test-QaUrlSafety -Url $uBlkV6
            Assert-True (($uResV6.status -eq 'BLOCKED') -and ($uResV6.mode -eq 'DENIED') -and ($uResV6.url_passive_readonly_lock -eq $true)) "v1.7.0(T027 URL Matrix): '$uBlkV6' -> BLOCKED/DENIED with url_passive_readonly_lock=true"
            $fwResV6 = Test-QaGate0Firewall -RepoRoot $qaSafeDir -Url $uBlkV6
            Assert-True (($fwResV6.status -eq 'BLOCKED') -and ($fwResV6.url_mode -eq 'DENIED') -and ($fwResV6.url_passive_readonly_lock -eq $true)) "v1.7.0(T027 Gate 0 URL): '$uBlkV6' -> BLOCKED/DENIED with url_passive_readonly_lock=true"
        }
        foreach ($uLoopV6 in $t027LoopbackUrls) {
            $uResV6 = Test-QaUrlSafety -Url $uLoopV6
            Assert-True (($uResV6.status -eq 'ALLOWED') -and ($uResV6.mode -eq 'LOCAL_ACTIVE_ALLOWED') -and ($uResV6.is_loopback -eq $true) -and ($uResV6.url_passive_readonly_lock -eq $false)) "v1.7.0(T027 URL Matrix): '$uLoopV6' -> ALLOWED/LOCAL_ACTIVE_ALLOWED (is_loopback=true, url_passive_readonly_lock=false)"
            $fwResV6 = Test-QaGate0Firewall -RepoRoot $qaSafeDir -Url $uLoopV6
            Assert-True (($fwResV6.status -eq 'PASS') -and ($fwResV6.url_mode -eq 'LOCAL_ACTIVE_ALLOWED') -and ($fwResV6.url_passive_readonly_lock -eq $false)) "v1.7.0(T027 Gate 0 URL): '$uLoopV6' -> PASS/LOCAL_ACTIVE_ALLOWED (url_passive_readonly_lock=false)"
        }
        if ($useBash) {
            foreach ($qaRt in @('python', 'node', 'posix')) {
                foreach ($uBlkV6 in $t027BlockedUrls) {
                    $prevEap = $ErrorActionPreference
                    $ErrorActionPreference = 'Continue'
                    try {
                        $rtRaw = (& $gitBash $qaFwShUnix $qaRt $qaSafeUnix $uBlkV6 2>&1 | Out-String).Trim()
                        $rtCode = $LASTEXITCODE
                    } finally {
                        $ErrorActionPreference = $prevEap
                    }
                    Assert-Equal $rtCode 0 "v1.7.0(T027 Bash $qaRt): qa_gate0_firewall exit 0 on blocked IPv6 '$uBlkV6' (out=$rtRaw)"
                    $rtObj = $rtRaw | ConvertFrom-Json
                    Assert-True (($rtObj.status -eq 'BLOCKED') -and ($rtObj.url_mode -eq 'DENIED') -and ($rtObj.url_passive_readonly_lock -eq $true)) "v1.7.0(T027 Bash $qaRt): '$uBlkV6' -> BLOCKED/DENIED with url_passive_readonly_lock=true"
                }
                foreach ($uLoopV6 in $t027LoopbackUrls) {
                    $prevEap = $ErrorActionPreference
                    $ErrorActionPreference = 'Continue'
                    try {
                        $rtRaw = (& $gitBash $qaFwShUnix $qaRt $qaSafeUnix $uLoopV6 2>&1 | Out-String).Trim()
                        $rtCode = $LASTEXITCODE
                    } finally {
                        $ErrorActionPreference = $prevEap
                    }
                    Assert-Equal $rtCode 0 "v1.7.0(T027 Bash $qaRt): qa_gate0_firewall exit 0 on loopback IPv6 '$uLoopV6' (out=$rtRaw)"
                    $rtObj = $rtRaw | ConvertFrom-Json
                    Assert-True (($rtObj.status -eq 'PASS') -and ($rtObj.url_mode -eq 'LOCAL_ACTIVE_ALLOWED') -and ($rtObj.url_passive_readonly_lock -eq $false)) "v1.7.0(T027 Bash $qaRt): '$uLoopV6' -> PASS/LOCAL_ACTIVE_ALLOWED with url_passive_readonly_lock=false"
                }
            }
        }

        # T026: pyproject.toml Gate 0 destructive command scanning + secret redaction (and clean pass)
        $qaPyProjBadDir = Join-Path $qaTestBase 'gate0_pyproj_danger'
        [void][System.IO.Directory]::CreateDirectory($qaPyProjBadDir)
        $rawPyProjKey = $skPfx + 'PyProjTestSecret123'
        [System.IO.File]::WriteAllText((Join-Path $qaPyProjBadDir 'pyproject.toml'), "[tool.poe.tasks]`nreset = `"STRIPE=${rawPyProjKey} prisma migrate reset --force`"`n", $Utf8NoBom)
        $fwPyProjBad = Test-QaGate0Firewall -RepoRoot $qaPyProjBadDir
        Assert-Equal $fwPyProjBad.status 'BLOCKED' "v1.7.0(T026 Gate 0 pyproject.toml): destructive pyproject.toml returns status=BLOCKED"
        $pyProjHookHit = @($fwPyProjBad.findings | Where-Object { $_.rule -eq 'destructive_script_hook' -and $_.source -like 'pyproject.toml*' })
        Assert-True ($pyProjHookHit.Count -ge 1) "v1.7.0(T026 Gate 0 pyproject.toml): findings include rule=destructive_script_hook with source referencing pyproject.toml"
        $fwPyProjBadJson = $fwPyProjBad | ConvertTo-Json -Depth 6
        Assert-True ($fwPyProjBadJson.Contains('[REDACTED]') -and (-not $fwPyProjBadJson.Contains($rawPyProjKey))) "v1.7.0(T026 Gate 0 pyproject.toml): redacted JSON contains [REDACTED] and leaks 0 raw secrets"

        $qaPyProjSafeDir = Join-Path $qaTestBase 'gate0_pyproj_safe'
        [void][System.IO.Directory]::CreateDirectory($qaPyProjSafeDir)
        [System.IO.File]::WriteAllText((Join-Path $qaPyProjSafeDir 'pyproject.toml'), "[project]`nname = `"safe`"`n", $Utf8NoBom)
        $fwPyProjSafe = Test-QaGate0Firewall -RepoRoot $qaPyProjSafeDir
        Assert-True (($fwPyProjSafe.status -eq 'PASS') -and (@($fwPyProjSafe.findings).Count -eq 0)) "v1.7.0(T026 Gate 0 pyproject.toml): clean pyproject.toml returns status=PASS with 0 findings"

        # ------------------------------------------------------------------
        # v1.7.1: QA-001..QA-005 Hardening & REL-170-001 Affirmation Suite
        # ------------------------------------------------------------------
        Write-Host "=== [PS1] v1.7.1: QA-001..QA-005 5-Runtime Hardening & REL-170-001 Regression Tests ==="

        # REL-170-001 affirmation: Phantom/Mismatched Release Gate preserved in SKILL.md & qa-protocol.md
        Assert-True ($qaSkillMd.Contains('REL-170-001') -and $qaSkillMd.Contains('BLOCKED') -and $qaProtoText.Contains('REL-170-001') -and $qaProtoText.Contains('Phantom / Mismatched Release Gate')) "v1.7.1(REL-170-001): Phantom/Mismatched Release Gate BLOCKED contract preserved"

        # QA-005 Contract assertions in SKILL.md & qa-protocol.md (§ 2.4, § 5.1, § 5.4 Prompt Templates 1-4)
        Assert-True ($qaProtoText -match 'SpecKit QA Protocol Reference \(`v1\.7\.2`\)') "v1.7.2(QA-005): qa-protocol.md header version is v1.7.2"
        foreach ($q5Tok in @('qa-context-digest.md', 'CONTEXT_DIGEST_PATH', '24,000', '250', '40,000', 'EnableWriteTools=false', 'Model="inherit"', 'flash_lite', 'Write-QaContextDigest', 'qa_write_context_digest')) {
            Assert-True ($qaSkillMd.Contains($q5Tok)) "v1.7.1(QA-005): skills/speckit-qa/SKILL.md contains required read-budget/digest token '$q5Tok'"
            Assert-True ($qaProtoText.Contains($q5Tok)) "v1.7.1(QA-005): qa-protocol.md contains required read-budget/digest token '$q5Tok'"
        }
        $promptTplSections = [regex]::Matches($qaProtoText, '(?ms)^#### Prompt Template [1-4].*?(?=^#### Prompt Template |\z|^---)')
        Assert-Equal $promptTplSections.Count 4 "v1.7.1(QA-005): qa-protocol.md defines all 4 Specialist Prompt Templates"
        foreach ($ptm in $promptTplSections) {
            $ptTxt = $ptm.Value
            Assert-True ($ptTxt.Contains('250') -and $ptTxt.Contains('40,000') -and $ptTxt.Contains('Model="inherit"')) "v1.7.1(QA-005): Prompt Template enforces <= 250-line window, > 40,000 B ban, and Model=inherit"
        }
        Assert-True ($promptTplSections[0].Value.Contains('CONTEXT_DIGEST_PATH') -and $promptTplSections[1].Value.Contains('CONTEXT_DIGEST_PATH')) "v1.7.1(QA-005): Prompt Templates 1 & 2 pass CONTEXT_DIGEST_PATH"
        Assert-True ($promptTplSections[1].Value.Contains('EnableWriteTools=false') -and $promptTplSections[3].Value.Contains('EnableWriteTools=false')) "v1.7.1(QA-005): Prompt Templates 2 & 4 preserve EnableWriteTools=false"

        # QA-001: Mandatory 19-row (20-URL) adversarial 5-runtime truth table (Contract § 1.2)
        $qa001Cases = @(
            @{ url = 'http://metadata.google.internal./computeMetadata/v1/'; st = 'BLOCKED'; mode = 'DENIED';                loop = $false; lock = $true;  reason = 'blocked_imds_or_link_local' },
            @{ url = 'http://0.0.0.0./';                                     st = 'BLOCKED'; mode = 'DENIED';                loop = $false; lock = $true;  reason = 'blocked_imds_or_link_local' },
            @{ url = 'http://0.1.2.3/';                                      st = 'BLOCKED'; mode = 'DENIED';                loop = $false; lock = $true;  reason = 'blocked_imds_or_link_local' },
            @{ url = 'http://0x00a9fea9fe/latest/meta-data/';                st = 'BLOCKED'; mode = 'DENIED';                loop = $false; lock = $true;  reason = 'blocked_imds_or_link_local' },
            @{ url = 'http://2852039167/';                                   st = 'BLOCKED'; mode = 'DENIED';                loop = $false; lock = $true;  reason = 'blocked_imds_or_link_local' },
            @{ url = 'http://0251.0376.0251.0376/';                          st = 'BLOCKED'; mode = 'DENIED';                loop = $false; lock = $true;  reason = 'blocked_imds_or_link_local' },
            @{ url = 'http://169.254.43518/';                                st = 'BLOCKED'; mode = 'DENIED';                loop = $false; lock = $true;  reason = 'blocked_imds_or_link_local' },
            @{ url = 'http://[::ffff:0.1.2.3]/';                             st = 'BLOCKED'; mode = 'DENIED';                loop = $false; lock = $true;  reason = 'blocked_imds_or_link_local' },
            @{ url = 'http://127.0.0.1.:8080/';                              st = 'ALLOWED'; mode = 'LOCAL_ACTIVE_ALLOWED';  loop = $true;  lock = $false; reason = 'loopback_allowed' },
            @{ url = 'http://localhost.:3000/';                              st = 'ALLOWED'; mode = 'LOCAL_ACTIVE_ALLOWED';  loop = $true;  lock = $false; reason = 'loopback_allowed' },
            @{ url = 'http://0x7f000001/';                                   st = 'ALLOWED'; mode = 'LOCAL_ACTIVE_ALLOWED';  loop = $true;  lock = $false; reason = 'loopback_allowed' },
            @{ url = 'http://2130706433/';                                   st = 'ALLOWED'; mode = 'LOCAL_ACTIVE_ALLOWED';  loop = $true;  lock = $false; reason = 'loopback_allowed' },
            @{ url = 'http://08.0.0.1/';                                     st = 'BLOCKED'; mode = 'DENIED';                loop = $false; lock = $true;  reason = 'malformed_url' },
            @{ url = 'http://256.0.0.1/';                                    st = 'BLOCKED'; mode = 'DENIED';                loop = $false; lock = $true;  reason = 'malformed_url' },
            @{ url = 'http://0x100000000/';                                  st = 'BLOCKED'; mode = 'DENIED';                loop = $false; lock = $true;  reason = 'malformed_url' },
            @{ url = 'http://169.254.65536/';                                st = 'BLOCKED'; mode = 'DENIED';                loop = $false; lock = $true;  reason = 'malformed_url' },
            @{ url = 'http://./';                                            st = 'BLOCKED'; mode = 'DENIED';                loop = $false; lock = $true;  reason = 'malformed_url' },
            @{ url = 'http://.../';                                          st = 'BLOCKED'; mode = 'DENIED';                loop = $false; lock = $true;  reason = 'malformed_url' },
            @{ url = 'http://.localhost/';                                   st = 'BLOCKED'; mode = 'DENIED';                loop = $false; lock = $true;  reason = 'malformed_url' },
            @{ url = 'http://127..0.0.1/';                                   st = 'BLOCKED'; mode = 'DENIED';                loop = $false; lock = $true;  reason = 'malformed_url' }
        )
        foreach ($tc in $qa001Cases) {
            $u1 = Test-QaUrlSafety -Url $tc.url
            Assert-True (($u1.status -eq $tc.st) -and ($u1.mode -eq $tc.mode) -and ([bool]$u1.is_loopback -eq $tc.loop) -and ([bool]$u1.url_passive_readonly_lock -eq $tc.lock) -and ($u1.reason -eq $tc.reason)) "v1.7.1(QA-001 PS Test-QaUrlSafety): '$($tc.url)' expected $($tc.st)/$($tc.mode)/$($tc.reason), got $($u1.status)/$($u1.mode)/$($u1.reason)"
            $fw1 = Test-QaGate0Firewall -RepoRoot $qaSafeDir -Url $tc.url
            $expFwSt = if ($tc.st -eq 'BLOCKED') { 'BLOCKED' } else { 'PASS' }
            Assert-True (($fw1.status -eq $expFwSt) -and ($fw1.url_mode -eq $tc.mode) -and ([bool]$fw1.url_passive_readonly_lock -eq $tc.lock)) "v1.7.1(QA-001 PS Test-QaGate0Firewall): '$($tc.url)' expected $expFwSt/$($tc.mode), got $($fw1.status)/$($fw1.url_mode)"
            if ($tc.st -eq 'BLOCKED') {
                Assert-True (@($fw1.findings).Count -ge 1 -and $fw1.findings[0].detail.Contains("($($tc.reason))")) "v1.7.1(QA-001 PS Test-QaGate0Firewall): '$($tc.url)' finding reason matches ($($tc.reason))"
            }
        }

        # QA-002: 1-BOM and 3-BOM stacked UTF-8 BOM .env* tolerance (commented PASS + active BLOCKED/redacted)
        $qa002Bom1Cmt = Join-Path $qaTestBase 'qa002_bom1_cmt'
        $qa002Bom3Cmt = Join-Path $qaTestBase 'qa002_bom3_cmt'
        $qa002Bom3ActDb = Join-Path $qaTestBase 'qa002_bom3_act_db'
        $qa002Bom3ActKey = Join-Path $qaTestBase 'qa002_bom3_act_key'
        foreach ($d002 in @($qa002Bom1Cmt, $qa002Bom3Cmt, $qa002Bom3ActDb, $qa002Bom3ActKey)) {
            [void][System.IO.Directory]::CreateDirectory($d002)
        }
        $bom1 = [byte[]]@(0xEF, 0xBB, 0xBF)
        $bom3 = [byte[]]@(0xEF, 0xBB, 0xBF, 0xEF, 0xBB, 0xBF, 0xEF, 0xBB, 0xBF)
        $qa002CmtBody = $Utf8NoBom.GetBytes("# DATABASE_URL=postgres://u:p@prod.example.com/db`nDATABASE_URL=postgres://dev:dev@localhost:5432/testdb`n")
        $qa002ActDbBody = $Utf8NoBom.GetBytes("export DATABASE_URL=postgres://admin:Pass99@db.prod.example.com:5432/prod`n")
        $qa002LiveKey = $skPfx + 'Qa002BomActiveKey777'
        $qa002ActKeyBody = $Utf8NoBom.GetBytes("export STRIPE_KEY=${qa002LiveKey}`n")
        [System.IO.File]::WriteAllBytes((Join-Path $qa002Bom1Cmt '.env'), ($bom1 + $qa002CmtBody))
        [System.IO.File]::WriteAllBytes((Join-Path $qa002Bom3Cmt '.env'), ($bom3 + $qa002CmtBody))
        [System.IO.File]::WriteAllBytes((Join-Path $qa002Bom3ActDb '.env'), ($bom3 + $qa002ActDbBody))
        [System.IO.File]::WriteAllBytes((Join-Path $qa002Bom3ActKey '.env'), ($bom3 + $qa002ActKeyBody))

        foreach ($cDir in @($qa002Bom1Cmt, $qa002Bom3Cmt)) {
            $fwBomCmt = Test-QaGate0Firewall -RepoRoot $cDir
            Assert-True (($fwBomCmt.status -eq 'PASS') -and (-not $fwBomCmt.remote_uri_blocked) -and (@($fwBomCmt.findings).Count -eq 0)) "v1.7.1(QA-002 PS): BOM-prefixed commented .env in $cDir returns PASS with 0 findings"
        }
        $fwBomDb = Test-QaGate0Firewall -RepoRoot $qa002Bom3ActDb
        $fwBomDbJson = $fwBomDb | ConvertTo-Json -Depth 6
        Assert-True (($fwBomDb.status -eq 'BLOCKED') -and $fwBomDb.remote_uri_blocked -and $fwBomDb.findings[0].detail.Contains('DATABASE_URL') -and (-not $fwBomDb.findings[0].detail.Contains([char]0xFEFF)) -and $fwBomDbJson.Contains('[REDACTED]') -and (-not $fwBomDbJson.Contains('Pass99'))) "v1.7.1(QA-002 PS): 3-BOM active export DATABASE_URL returns BLOCKED, clean key, redacted"
        $fwBomKey = Test-QaGate0Firewall -RepoRoot $qa002Bom3ActKey
        $fwBomKeyJson = $fwBomKey | ConvertTo-Json -Depth 6
        Assert-True (($fwBomKey.status -eq 'BLOCKED') -and $fwBomKey.remote_uri_blocked -and $fwBomKey.findings[0].detail.Contains('STRIPE_KEY') -and (-not $fwBomKey.findings[0].detail.Contains([char]0xFEFF)) -and $fwBomKeyJson.Contains('[REDACTED]') -and (-not $fwBomKeyJson.Contains($qa002LiveKey))) "v1.7.1(QA-002 PS): 3-BOM active export STRIPE_KEY returns BLOCKED, clean key, redacted"

        # QA-003: GlobalConfigPaths unified exclusions (.specify/.worktrees, Node_Modules, .Venv, *.pyc, junctions/symlinks, config.json) 5-runtime parity (T019)
        $qa003Glob = Join-Path $qaTestBase 'qa003_global_cfg'
        $qa003ExtTarget = Join-Path $qaTestBase 'qa003_ext_target'
        [void][System.IO.Directory]::CreateDirectory((Join-Path $qa003Glob 'rules'))
        [void][System.IO.Directory]::CreateDirectory((Join-Path $qa003Glob '.specify\.worktrees\wt1'))
        [void][System.IO.Directory]::CreateDirectory((Join-Path $qa003Glob '__pycache__'))
        [void][System.IO.Directory]::CreateDirectory((Join-Path $qa003Glob 'Node_Modules'))
        [void][System.IO.Directory]::CreateDirectory((Join-Path $qa003Glob '.Venv'))
        [void][System.IO.Directory]::CreateDirectory($qa003ExtTarget)
        [System.IO.File]::WriteAllText((Join-Path $qa003Glob 'skill.md'), "# Skill`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $qa003Glob 'rules\AGENTS.md'), "# Rules`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $qa003Glob 'config.json'), '{"secret":"never-read"}' + "`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $qa003Glob '.specify\.worktrees\wt1\state.txt'), "wt-temp`n", $Utf8NoBom)
        [System.IO.File]::WriteAllBytes((Join-Path $qa003Glob 'helper.pyc'), [byte[]]@(0, 1, 2, 3))
        [System.IO.File]::WriteAllBytes((Join-Path $qa003Glob '__pycache__\mod.pyc'), [byte[]]@(4, 5, 6, 7))
        [System.IO.File]::WriteAllText((Join-Path $qa003Glob 'Node_Modules\junk.txt'), "mixed-case-nm-junk`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $qa003Glob '.Venv\env.txt'), "mixed-case-venv-junk`n", $Utf8NoBom)
        $qa003ExtFile = Join-Path $qa003ExtTarget 'linked_secret.txt'
        [System.IO.File]::WriteAllText($qa003ExtFile, "linked-ext-secret`n", $Utf8NoBom)
        $qa003SubJunc = Join-Path $qa003Glob 'linked_sub'
        $qa003TopJunc = Join-Path $qaTestBase 'qa003_top_junc'
        $qa003TopFileSym = Join-Path $qaTestBase 'qa003_top_file_sym.txt'
        $qa003HasFileSym = $false
        if ($IsWinHost) {
            & cmd.exe /c mklink /J $qa003SubJunc $qa003ExtTarget 2>&1 | Out-Null
            Assert-Equal $LASTEXITCODE 0 "v1.7.1(QA-003/T019): nested directory junction created via mklink /J"
            & cmd.exe /c mklink /J $qa003TopJunc $qa003ExtTarget 2>&1 | Out-Null
            Assert-Equal $LASTEXITCODE 0 "v1.7.1(QA-003/T019): top-level directory junction created via mklink /J"
            try {
                New-Item -ItemType SymbolicLink -Path $qa003TopFileSym -Target $qa003ExtFile -ErrorAction Stop | Out-Null
                $qa003HasFileSym = $true
            } catch {
                $qa003TopFileSym = $null
            }
        } else {
            & ln -s $qa003ExtTarget $qa003SubJunc
            Assert-Equal $LASTEXITCODE 0 "v1.7.1(QA-003/T019): nested directory symlink created via ln -s"
            & ln -s $qa003ExtTarget $qa003TopJunc
            Assert-Equal $LASTEXITCODE 0 "v1.7.1(QA-003/T019): top-level directory symlink created via ln -s"
            & ln -s $qa003ExtFile $qa003TopFileSym
            Assert-Equal $LASTEXITCODE 0 "v1.7.1(QA-003/T019): top-level file symlink created via ln -s"
            $qa003HasFileSym = $true
        }
        $qa003GlobalList = @($qa003Glob, $qa003TopJunc)
        $qa003GlobalMissingList = @($qa003Glob, (Join-Path $qaTestBase 'qa003_nonexistent_slot1'))
        if ($qa003HasFileSym) {
            $qa003GlobalList += $qa003TopFileSym
            $qa003GlobalMissingList += (Join-Path $qaTestBase 'qa003_nonexistent_slot2')
        }
        # Static contract check (T019): PowerShell Get-QaSutSeal checks ReparsePoint BEFORE normal [System.IO.File]::Exists($gpFull) branch
        $gpBlockIdx = $qaPsJoined.IndexOf('$gpFull = [System.IO.Path]::GetFullPath', [System.StringComparison]::Ordinal)
        Assert-True ($gpBlockIdx -ge 0) "v1.7.1(QA-003/T019): Get-QaSutSeal GlobalConfigPaths block located"
        $gpBlockSlice = $qaPsJoined.Substring($gpBlockIdx, [Math]::Min(1600, $qaPsJoined.Length - $gpBlockIdx))
        $gpReparseIdx = $gpBlockSlice.IndexOf('[System.IO.FileAttributes]::ReparsePoint', [System.StringComparison]::Ordinal)
        $gpFileExistsIdx = $gpBlockSlice.LastIndexOf('[System.IO.File]::Exists($gpFull)', [System.StringComparison]::Ordinal)
        Assert-True (($gpReparseIdx -ge 0) -and ($gpFileExistsIdx -gt $gpReparseIdx)) "v1.7.1(QA-003/T019): Get-QaSutSeal checks ReparsePoint ($gpReparseIdx) strictly before normal [System.IO.File]::Exists(`$gpFull) branch ($gpFileExistsIdx)"

        $qa003SealPs = Get-QaSutSeal -RepoRoot $qaNonGitDir -GlobalConfigPaths $qa003GlobalList
        Assert-True ($qa003SealPs -cmatch '^[0-9A-F]{64}$') "v1.7.1(QA-003/T019 PS): GlobalConfigPaths seal returns 64-hex uppercase SHA-256"
        $qa003SealPsMiss = Get-QaSutSeal -RepoRoot $qaNonGitDir -GlobalConfigPaths $qa003GlobalMissingList
        Assert-Equal $qa003SealPs $qa003SealPsMiss "v1.7.1(QA-003/T019 PS): top-level junction/symlink emits GLOBAL|MISSING identically to missing path"

        # QA-005: Write-QaContextDigest normal (with addons/*/plugin.json, tests/ assertion delta, 3-BOM VERSION — T017), oversized Unicode diff truncation, secret redaction & SUT refusal (T018)
        $qa005Repo = Join-Path $qaTestBase 'qa005_dig_repo'
        $qa005BigRepo = Join-Path $qaTestBase 'qa005_dig_big_repo'
        $qa005WlSmall = Join-Path $qaTestBase 'qa005_wl_small'
        $qa005WlBig = Join-Path $qaTestBase 'qa005_wl_big'
        [void][System.IO.Directory]::CreateDirectory((Join-Path $qa005Repo 'addons\speckit-graph'))
        [void][System.IO.Directory]::CreateDirectory((Join-Path $qa005Repo 'tests'))
        [void][System.IO.Directory]::CreateDirectory((Join-Path $qa005BigRepo 'src'))
        [System.IO.File]::WriteAllText((Join-Path $qa005Repo 'plugin.json'), '{"name":"demo","version":"1.7.0"}' + "`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $qa005Repo 'addons\speckit-graph\plugin.json'), '{"name":"speckit-graph","version":"1.7.0"}' + "`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $qa005Repo 'tests\sample.sh'), "echo setup`nassert x == 1`n", $Utf8NoBom)
        Push-Location -LiteralPath $qa005Repo
        try {
            Invoke-GitQuiet @('init', '-b', 'main')
            Invoke-GitQuiet @('config', 'user.email', 'qa@example.com')
            Invoke-GitQuiet @('config', 'user.name', 'QA')
            Invoke-GitQuiet @('config', 'core.autocrlf', 'false')
            Invoke-GitQuiet @('add', 'plugin.json', 'addons/speckit-graph/plugin.json', 'tests/sample.sh')
            Invoke-GitQuiet @('commit', '-m', 'init')
            Invoke-GitQuiet @('tag', 'v1.7.0')
            [System.IO.File]::WriteAllText((Join-Path $qa005Repo 'plugin.json'), '{"name":"demo","version":"1.7.1"}' + "`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $qa005Repo 'addons\speckit-graph\plugin.json'), '{"name":"speckit-graph","version":"1.7.1"}' + "`n", $Utf8NoBom)
            [System.IO.File]::WriteAllBytes((Join-Path $qa005Repo 'VERSION'), ($bom3 + $Utf8NoBom.GetBytes("1.7.1`n")))
            [System.IO.File]::WriteAllText((Join-Path $qa005Repo 'tests\sample.sh'), "echo setup`nAssert-True 1`nexpect(2).toBe(2)`n", $Utf8NoBom)
            Invoke-GitQuiet @('add', 'plugin.json', 'addons/speckit-graph/plugin.json', 'VERSION', 'tests/sample.sh')
            Invoke-GitQuiet @('commit', '-m', 'bump v1.7.1')
        } finally { Pop-Location }
        [System.IO.File]::WriteAllText((Join-Path $qa005BigRepo 'plugin.json'), '{"name":"demo","version":"1.7.1"}' + "`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $qa005BigRepo 'src\base.txt'), "base`n", $Utf8NoBom)
        Push-Location -LiteralPath $qa005BigRepo
        try {
            Invoke-GitQuiet @('init', '-b', 'main')
            Invoke-GitQuiet @('config', 'user.email', 'qa@example.com')
            Invoke-GitQuiet @('config', 'user.name', 'QA')
            Invoke-GitQuiet @('config', 'core.autocrlf', 'false')
            Invoke-GitQuiet @('add', 'plugin.json', 'src/base.txt')
            Invoke-GitQuiet @('commit', '-m', 'init')
            Invoke-GitQuiet @('tag', 'v1.7.0')
        } finally { Pop-Location }
        for ($fi5 = 0; $fi5 -lt 450; $fi5++) {
            $uName5 = "module_{0:D3}_t{1}p_vi{2}t_long_artifact_name_for_budget_truncation.txt" -f $fi5, ([char]0x1EC7), ([char]0x1EC7)
            [System.IO.File]::WriteAllText((Join-Path $qa005BigRepo ('src\' + $uName5)), "data`n", $Utf8NoBom)
        }
        $qa005Secret = $skPfx + 'DigestProbeSecret999'
        $qa005GateSummary = "Gate 0 PASS | key=${qa005Secret} | db=postgres://u:DigestDbPass88@prod.db/app"
        Push-Location -LiteralPath $qaTestBase
        try {
            $digSm = Write-QaContextDigest -RepoRoot $qa005Repo -WorkloadDir $qa005WlSmall -Scope 'release' -TargetRef 'v1.7.1' -GateSummary $qa005GateSummary
        } finally { Pop-Location }
        $digSmBytes = [System.IO.File]::ReadAllBytes($digSm.digest_path)
        Assert-FileUtf8NoBomLf -LiteralPath $digSm.digest_path -Context 'v1.7.1(QA-005 PS small)'
        $digSmTxt = $Utf8NoBom.GetString($digSmBytes)
        Assert-True (-not $digSmTxt.Contains([char]0xFEFF)) "v1.7.1(QA-005/T017 PS small): 0 UTF-8 BOM chars anywhere in digest (incl. after BOM-prefixed VERSION)"
        Assert-True (($digSm.byte_length -eq $digSmBytes.Length) -and ($digSmBytes.Length -gt 0) -and ($digSmBytes.Length -le 24000) -and (-not $digSm.is_truncated) -and ($null -eq $digSm.truncation_marker) -and $digSm.secrets_redacted) "v1.7.1(QA-005 PS small): bounded non-truncated digest metadata valid"
        Assert-True ($digSmTxt.Contains('[REDACTED]') -and (-not $digSmTxt.Contains($qa005Secret)) -and (-not $digSmTxt.Contains('DigestDbPass88'))) "v1.7.1(QA-005 PS small): secrets scrubbed to [REDACTED] with 0 raw leaks"
        Assert-True ($digSmTxt.Contains('- plugin.json: 1.7.1') -and $digSmTxt.Contains('- addons/speckit-graph/plugin.json: 1.7.1') -and $digSmTxt.Contains('- VERSION: 1.7.1') -and $digSmTxt.Contains('- Test Assertion Delta: +2 / -1 assertion lines in tests/ (v1.7.0..HEAD)')) "v1.7.1(QA-005/T017 PS small): digest captures addons/*/plugin.json, BOM-stripped VERSION, and tests/ assertion delta"
        foreach ($hdr5 in @('## Session Identity', '## Git Tags & Manifests', '## Gate 0 & Gate 1 Summary', '## Working Tree & Diff Summary')) {
            Assert-True ($digSmTxt.Contains($hdr5)) "v1.7.1(QA-005 PS small): digest contains required heading '$hdr5'"
        }
        $digBg = Write-QaContextDigest -RepoRoot $qa005BigRepo -WorkloadDir $qa005WlBig -Scope 'release' -TargetRef 'v1.7.1' -GateSummary $qa005GateSummary
        $digBgBytes = [System.IO.File]::ReadAllBytes($digBg.digest_path)
        Assert-FileUtf8NoBomLf -LiteralPath $digBg.digest_path -Context 'v1.7.1(QA-005 PS big)'
        $digBgTxt = $Utf8NoBom.GetString($digBgBytes)
        Assert-True (($digBg.byte_length -eq $digBgBytes.Length) -and ($digBgBytes.Length -le 24000) -and $digBg.is_truncated -and ($digBg.truncation_marker -eq '[TRUNCATED_TO_24KB_BUDGET]') -and $digBgTxt.EndsWith("`n[TRUNCATED_TO_24KB_BUDGET]`n")) "v1.7.1(QA-005 PS big): oversized Unicode diff truncates cleanly <= 24000 B with marker"
        foreach ($hdr5 in @('## Session Identity', '## Git Tags & Manifests', '## Gate 0 & Gate 1 Summary', '## Working Tree & Diff Summary')) {
            Assert-True ($digBgTxt.Contains($hdr5)) "v1.7.1(QA-005 PS big): truncated digest preserves heading '$hdr5'"
        }
        # T018: Refuse absolute, relative (PWD == repo_root), and ..-traversal WorkloadDir inside SUT_SURFACE with 0 dirs created
        $psAbsSut = Join-Path $qa005Repo 'inside_sut_abs'
        $refusedSutDig = $false
        try { Write-QaContextDigest -RepoRoot $qa005Repo -WorkloadDir $psAbsSut | Out-Null } catch { $refusedSutDig = $true }
        Assert-True ($refusedSutDig -and (-not (Test-Path -LiteralPath $psAbsSut))) "v1.7.1(QA-005/T018 PS): Write-QaContextDigest refuses absolute WorkloadDir inside SUT_SURFACE without creating dir"
        $psRelSut = Join-Path $qa005Repo 'inside_sut_rel'
        $refusedSutRel = $false
        Push-Location -LiteralPath $qa005Repo
        try {
            try { Write-QaContextDigest -RepoRoot $qa005Repo -WorkloadDir 'inside_sut_rel' | Out-Null } catch { $refusedSutRel = $true }
        } finally { Pop-Location }
        Assert-True ($refusedSutRel -and (-not (Test-Path -LiteralPath $psRelSut))) "v1.7.1(QA-005/T018 PS): Write-QaContextDigest refuses relative WorkloadDir inside SUT_SURFACE without creating dir"
        $psTravSut = Join-Path $qa005Repo 'inside_sut_trav'
        $refusedSutTrav = $false
        try { Write-QaContextDigest -RepoRoot $qa005Repo -WorkloadDir (Join-Path $qa005WlSmall '..\qa005_dig_repo\inside_sut_trav') | Out-Null } catch { $refusedSutTrav = $true }
        Assert-True ($refusedSutTrav -and (-not (Test-Path -LiteralPath $psTravSut))) "v1.7.1(QA-005/T018 PS): Write-QaContextDigest refuses ..-traversal WorkloadDir inside SUT_SURFACE without creating dir"

        # 5-Runtime Bash Parity for QA-001, QA-002, QA-003, QA-004, QA-005 (when Git Bash is enabled)
        if ($useBash) {
            $qaV171Sh = Join-Path $qaTestBase 'qa_v171_parity.sh'
            $qaV171ShBody = @'
#!/usr/bin/env bash
set -euo pipefail
QA_LIB="$1"
SAFE_DIR="$2"
BOM1_DIR="$3"
BOM3_DIR="$4"
BOM3_DB_DIR="$5"
BOM3_KEY_DIR="$6"
NG_DIR="$7"
GLOB_DIR="$8"
BARE_DIR="$9"
DIG_SM_REPO="${10}"
DIG_BG_REPO="${11}"
OUT_BASE="${12}"
GATE_SUM="${13}"
GLOB_TOP_JUNC="${14}"
GLOB_TOP_FSYM="${15}"
# shellcheck source=/dev/null
source "$QA_LIB"

# QA-003 GlobalConfigPaths parity (incl. Node_Modules, .Venv, nested/top-level junctions & file symlinks — T019)
_g_args=("$GLOB_DIR" "$GLOB_TOP_JUNC")
if [ "$GLOB_TOP_FSYM" != "__NONE__" ]; then
  _g_args+=("$GLOB_TOP_FSYM")
fi
for rt in python node posix; do
  printf 'QA003\t%s\t%s\n' "$rt" "$(QA_SEAL_RUNTIME="$rt" qa_sut_seal "$NG_DIR" "${_g_args[@]}" | tr -d '\r')"
done

# QA-004 unset TMPDIR temp-fallback host path
fb_out="$(unset TMPDIR; qa_resolve_report_target "$BARE_DIR" "qa004-ps-par" 0 1 "2026-12-30_120000" | tr -d '\r')"
printf 'QA004\t%s\n' "$fb_out"

# QA-002 BOM .env parity
for rt in python node posix; do
  printf 'QA002\t%s\tbom1\t%s\n' "$rt" "$(QA_SEAL_RUNTIME="$rt" qa_gate0_firewall "$BOM1_DIR" | tr -d '\r')"
  printf 'QA002\t%s\tbom3\t%s\n' "$rt" "$(QA_SEAL_RUNTIME="$rt" qa_gate0_firewall "$BOM3_DIR" | tr -d '\r')"
  printf 'QA002\t%s\tdb\t%s\n' "$rt" "$(QA_SEAL_RUNTIME="$rt" qa_gate0_firewall "$BOM3_DB_DIR" | tr -d '\r')"
  printf 'QA002\t%s\tkey\t%s\n' "$rt" "$(QA_SEAL_RUNTIME="$rt" qa_gate0_firewall "$BOM3_KEY_DIR" | tr -d '\r')"
done

# QA-005 qa_write_context_digest parity (T017: PWD != repo_root + T018: pre-mkdir SUT refusal)
for rt in python node posix; do
  j_sm="$( ( cd "$OUT_BASE" && QA_SEAL_RUNTIME="$rt" qa_write_context_digest "$DIG_SM_REPO" "${OUT_BASE}/wl_${rt}_sm" "release" "v1.7.1" "" "$GATE_SUM" 24000 ) | tr -d '\r')"
  j_bg="$( ( cd "$OUT_BASE" && QA_SEAL_RUNTIME="$rt" qa_write_context_digest "$DIG_BG_REPO" "${OUT_BASE}/wl_${rt}_bg" "release" "v1.7.1" "" "$GATE_SUM" 24000 ) | tr -d '\r')"
  printf 'QA005\t%s\tsm\t%s\n' "$rt" "$j_sm"
  printf 'QA005\t%s\tbg\t%s\n' "$rt" "$j_bg"
  if QA_SEAL_RUNTIME="$rt" qa_write_context_digest "$DIG_SM_REPO" "${DIG_SM_REPO}/inside_b_abs_${rt}" >/dev/null 2>&1; then
    echo "ASSERT FAILED: QA-005(${rt}) absolute SUT path was not refused" >&2; exit 1
  fi
  [ ! -e "${DIG_SM_REPO}/inside_b_abs_${rt}" ] || { echo "ASSERT FAILED: T018(${rt}) absolute refusal created dir" >&2; exit 1; }
  if ( cd "$DIG_SM_REPO" && QA_SEAL_RUNTIME="$rt" qa_write_context_digest "$DIG_SM_REPO" "inside_b_rel_${rt}" >/dev/null 2>&1 ); then
    echo "ASSERT FAILED: T018(${rt}) relative SUT path was not refused" >&2; exit 1
  fi
  [ ! -e "${DIG_SM_REPO}/inside_b_rel_${rt}" ] || { echo "ASSERT FAILED: T018(${rt}) relative refusal created dir" >&2; exit 1; }
  if QA_SEAL_RUNTIME="$rt" qa_write_context_digest "$DIG_SM_REPO" "${OUT_BASE}/../qa005_dig_repo/inside_b_trav_${rt}" >/dev/null 2>&1; then
    echo "ASSERT FAILED: T018(${rt}) ..-traversal SUT path was not refused" >&2; exit 1
  fi
  [ ! -e "${DIG_SM_REPO}/inside_b_trav_${rt}" ] || { echo "ASSERT FAILED: T018(${rt}) ..-traversal refusal created dir" >&2; exit 1; }
  printf 'QA005_REFUSE\t%s\tOK\n' "$rt"
done

# QA-001 20-URL matrix across qa_check_url_safety & python/node/posix qa_gate0_firewall
while IFS= read -r u; do
  u="${u%$'\r'}"
  [ -n "$u" ] || continue
  printf 'QA001\t%s\t%s\t%s\t%s\t%s\n' \
    "$u" \
    "$(qa_check_url_safety "$u" | tr -d '\r')" \
    "$(QA_SEAL_RUNTIME=python qa_gate0_firewall "$SAFE_DIR" "$u" | tr -d '\r')" \
    "$(QA_SEAL_RUNTIME=node qa_gate0_firewall "$SAFE_DIR" "$u" | tr -d '\r')" \
    "$(QA_SEAL_RUNTIME=posix qa_gate0_firewall "$SAFE_DIR" "$u" | tr -d '\r')"
done
'@
            $qaLibFullSh = Join-Path $qaTestBase 'qa_v171_lib.sh'
            [System.IO.File]::WriteAllText($qaLibFullSh, (($qaShBlocks -join "`n") -replace "`r`n", "`n") + "`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText($qaV171Sh, ($qaV171ShBody -replace "`r`n", "`n") + "`n", $Utf8NoBom)
            $qa001UrlFile = Join-Path $qaTestBase 'qa001_urls.txt'
            [System.IO.File]::WriteAllText($qa001UrlFile, (($qa001Cases | ForEach-Object { $_.url }) -join "`n") + "`n", $Utf8NoBom)
            $qa005BashOut = Join-Path $qaTestBase 'qa005_bash_wl'
            [void][System.IO.Directory]::CreateDirectory($qa005BashOut)
            $qa003FileSymArg = if ($qa003HasFileSym) { ConvertTo-BashPath -HostPath $qa003TopFileSym -BashExe $gitBash } else { '__NONE__' }

            $bOutLines = Get-Content -LiteralPath $qa001UrlFile | & $gitBash (ConvertTo-BashPath -HostPath $qaV171Sh -BashExe $gitBash) `
                (ConvertTo-BashPath -HostPath $qaLibFullSh -BashExe $gitBash) `
                (ConvertTo-BashPath -HostPath $qaSafeDir -BashExe $gitBash) `
                (ConvertTo-BashPath -HostPath $qa002Bom1Cmt -BashExe $gitBash) `
                (ConvertTo-BashPath -HostPath $qa002Bom3Cmt -BashExe $gitBash) `
                (ConvertTo-BashPath -HostPath $qa002Bom3ActDb -BashExe $gitBash) `
                (ConvertTo-BashPath -HostPath $qa002Bom3ActKey -BashExe $gitBash) `
                (ConvertTo-BashPath -HostPath $qaNonGitDir -BashExe $gitBash) `
                (ConvertTo-BashPath -HostPath $qa003Glob -BashExe $gitBash) `
                (ConvertTo-BashPath -HostPath $qaBareDir -BashExe $gitBash) `
                (ConvertTo-BashPath -HostPath $qa005Repo -BashExe $gitBash) `
                (ConvertTo-BashPath -HostPath $qa005BigRepo -BashExe $gitBash) `
                (ConvertTo-BashPath -HostPath $qa005BashOut -BashExe $gitBash) `
                $qa005GateSummary `
                (ConvertTo-BashPath -HostPath $qa003TopJunc -BashExe $gitBash) `
                $qa003FileSymArg
            Assert-Equal $LASTEXITCODE 0 "v1.7.1(QA 5-Runtime Bash Parity): batch probe exited 0"

            $qa001Lookup = @{}
            foreach ($tc in $qa001Cases) { $qa001Lookup[$tc.url] = $tc }
            $qa001Seen = 0
            $qa002Seen = 0
            $qa003Seen = 0
            $qa004Seen = 0
            $qa005Seen = 0
            $qa005RefuseSeen = 0
            foreach ($bl in @($bOutLines)) {
                $cols = $bl -split "`t"
                if ($cols[0] -eq 'QA003') {
                    $qa003Seen++
                    Assert-Equal $cols[2] $qa003SealPs "v1.7.1(QA-003/T019 Parity $($cols[1])): Bash qa_sut_seal GlobalConfigPaths matches PS Get-QaSutSeal ($qa003SealPs)"
                } elseif ($cols[0] -eq 'QA004') {
                    $qa004Seen++
                    $fbJ = $cols[1] | ConvertFrom-Json
                    Assert-True (($fbJ.mode -eq 'temp-fallback') -and $fbJ.write_files -and (-not $fbJ.write_latest) -and ($null -eq $fbJ.latest_path) -and $fbJ.workspace_clean) "v1.7.1(QA-004 Bash): unset TMPDIR returns temp-fallback"
                    if ($IsWinHost) {
                        Assert-True ($fbJ.report_path -match '^[A-Za-z]:/.+/speckit-qa/2026-12-30_120000_qa004-ps-par\.md$') "v1.7.1(QA-004 Bash): Windows host-accessible temp path emitted (got $($fbJ.report_path))"
                    }
                } elseif ($cols[0] -eq 'QA002') {
                    $qa002Seen++
                    $rtLbl = $cols[1]; $kind = $cols[2]; $jObj = $cols[3] | ConvertFrom-Json
                    if ($kind -eq 'bom1' -or $kind -eq 'bom3') {
                        Assert-True (($jObj.status -eq 'PASS') -and (-not $jObj.remote_uri_blocked) -and (@($jObj.findings).Count -eq 0)) "v1.7.1(QA-002 Bash $rtLbl/$kind): BOM commented .env passes"
                    } elseif ($kind -eq 'db') {
                        Assert-True (($jObj.status -eq 'BLOCKED') -and $jObj.remote_uri_blocked -and $jObj.findings[0].detail.Contains('DATABASE_URL') -and (-not $jObj.findings[0].detail.Contains([char]0xFEFF)) -and $cols[3].Contains('[REDACTED]') -and (-not $cols[3].Contains('Pass99'))) "v1.7.1(QA-002 Bash $rtLbl/db): 3-BOM active DB URI blocked & redacted"
                    } else {
                        Assert-True (($jObj.status -eq 'BLOCKED') -and $jObj.remote_uri_blocked -and $jObj.findings[0].detail.Contains('STRIPE_KEY') -and (-not $jObj.findings[0].detail.Contains([char]0xFEFF)) -and $cols[3].Contains('[REDACTED]') -and (-not $cols[3].Contains($qa002LiveKey))) "v1.7.1(QA-002 Bash $rtLbl/key): 3-BOM active key blocked & redacted"
                    }
                } elseif ($cols[0] -eq 'QA005') {
                    $qa005Seen++
                    $rtLbl = $cols[1]; $kind = $cols[2]; $dObj = $cols[3] | ConvertFrom-Json
                    $dPath = $dObj.digest_path
                    Assert-FileUtf8NoBomLf -LiteralPath $dPath -Context "v1.7.1(QA-005 Bash $rtLbl/$kind)"
                    $dBytes = [System.IO.File]::ReadAllBytes($dPath)
                    $dTxt = $Utf8NoBom.GetString($dBytes)
                    Assert-True (-not $dTxt.Contains([char]0xFEFF)) "v1.7.1(QA-005/T017 Bash $rtLbl/$kind): 0 UTF-8 BOM chars anywhere in digest"
                    Assert-True (($dObj.byte_length -eq $dBytes.Length) -and ($dBytes.Length -gt 0) -and ($dBytes.Length -le 24000) -and $dObj.secrets_redacted) "v1.7.1(QA-005 Bash $rtLbl/$kind): digest size <= 24000 B"
                    Assert-True ($dTxt.Contains('[REDACTED]') -and (-not $dTxt.Contains($qa005Secret)) -and (-not $dTxt.Contains('DigestDbPass88'))) "v1.7.1(QA-005 Bash $rtLbl/$kind): secrets redacted"
                    if ($kind -eq 'bg') {
                        Assert-True ($dObj.is_truncated -and ($dObj.truncation_marker -eq '[TRUNCATED_TO_24KB_BUDGET]') -and $dTxt.EndsWith("`n[TRUNCATED_TO_24KB_BUDGET]`n")) "v1.7.1(QA-005 Bash $rtLbl/bg): truncated digest ends with marker"
                    } else {
                        Assert-True ((-not $dObj.is_truncated) -and ($null -eq $dObj.truncation_marker)) "v1.7.1(QA-005 Bash $rtLbl/sm): normal digest not truncated"
                        Assert-True ($dTxt.Contains('- plugin.json: 1.7.1') -and $dTxt.Contains('- addons/speckit-graph/plugin.json: 1.7.1') -and $dTxt.Contains('- VERSION: 1.7.1') -and $dTxt.Contains('- Test Assertion Delta: +2 / -1 assertion lines in tests/ (v1.7.0..HEAD)')) "v1.7.1(QA-005/T017 Bash $rtLbl/sm): captures addons/*/plugin.json, BOM-stripped VERSION, and tests/ assertion delta"
                        Assert-Equal ([System.BitConverter]::ToString($dBytes)) ([System.BitConverter]::ToString($digSmBytes)) "v1.7.1(QA-005/T017 Parity $rtLbl): Bash qa-context-digest.md matches PS Write-QaContextDigest byte-for-byte"
                    }
                } elseif ($cols[0] -eq 'QA005_REFUSE') {
                    $qa005RefuseSeen++
                    Assert-Equal $cols[2] 'OK' "v1.7.1(T018 Bash $($cols[1])): SUT refusals clean"
                } elseif ($cols[0] -eq 'QA001') {
                    $qa001Seen++
                    $uStr = $cols[1]; $tc = $qa001Lookup[$uStr]
                    $sObj = $cols[2] | ConvertFrom-Json
                    Assert-True (($sObj.status -eq $tc.st) -and ($sObj.mode -eq $tc.mode) -and ([bool]$sObj.is_loopback -eq $tc.loop) -and ([bool]$sObj.url_passive_readonly_lock -eq $tc.lock) -and ($sObj.reason -eq $tc.reason)) "v1.7.1(QA-001 qa_check_url_safety): '$uStr' mismatch"
                    $expFwSt = if ($tc.st -eq 'BLOCKED') { 'BLOCKED' } else { 'PASS' }
                    $rtNames = @('python', 'node', 'posix')
                    for ($ri = 0; $ri -lt 3; $ri++) {
                        $fwJ = $cols[3 + $ri] | ConvertFrom-Json
                        Assert-True (($fwJ.status -eq $expFwSt) -and ($fwJ.url_mode -eq $tc.mode) -and ([bool]$fwJ.url_passive_readonly_lock -eq $tc.lock)) "v1.7.1(QA-001 Bash $($rtNames[$ri]) fw): '$uStr' mismatch"
                        if ($tc.st -eq 'BLOCKED') {
                            Assert-True (@($fwJ.findings).Count -ge 1 -and $fwJ.findings[0].detail.Contains("($($tc.reason))")) "v1.7.1(QA-001 Bash $($rtNames[$ri]) fw): '$uStr' reason mismatch"
                        }
                    }
                }
            }
            Assert-Equal $qa003Seen 3 "v1.7.1(QA-003 Bash): verified 3 runtimes (python/node/posix)"
            Assert-Equal $qa004Seen 1 "v1.7.1(QA-004 Bash): verified unset TMPDIR temp-fallback"
            Assert-Equal $qa002Seen 12 "v1.7.1(QA-002 Bash): verified 4 BOM fixtures x 3 runtimes"
            Assert-Equal $qa005Seen 6 "v1.7.1(QA-005 Bash): verified 2 digest fixtures x 3 runtimes"
            Assert-Equal $qa005RefuseSeen 3 "v1.7.1(T018 Bash): verified SUT refusals across 3 runtimes"
            Assert-Equal $qa001Seen $qa001Cases.Count "v1.7.1(QA-001 Bash): verified all $($qa001Cases.Count) URL rows across all 5 runtimes"
        }

        # Mutate excluded files/dirs/junction targets inside GlobalConfigPaths and confirm PS seal stays identical (QA-003/T019)
        [System.IO.File]::WriteAllText((Join-Path $qa003Glob 'config.json'), '{"secret":"mutated"}' + "`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $qa003Glob '.specify\.worktrees\wt1\state.txt'), "mutated`n", $Utf8NoBom)
        [System.IO.File]::WriteAllBytes((Join-Path $qa003Glob 'helper.pyc'), [byte[]]@(9, 9, 9))
        [System.IO.File]::WriteAllText((Join-Path $qa003Glob 'Node_Modules\junk.txt'), "mutated-nm`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $qa003Glob '.Venv\env.txt'), "mutated-venv`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText($qa003ExtFile, "mutated-linked-ext`n", $Utf8NoBom)
        Assert-Equal (Get-QaSutSeal -RepoRoot $qaNonGitDir -GlobalConfigPaths $qa003GlobalList) $qa003SealPs "v1.7.1(QA-003/T019 PS): mutating config.json, .specify/.worktrees, Node_Modules, .Venv, *.pyc, and junction targets leaves GlobalConfigPaths seal unchanged"

        # ------------------------------------------------------------------
        # v1.7.2: QA-001..QA-005 Lock Fault-Tolerance, Scoped Global Targets,
        #         Redact-Before-Truncate, ASCII Secret Boundaries, FR-006 & Hygiene
        # ------------------------------------------------------------------
        Write-Host "=== [PS1] v1.7.2: QA-001..QA-005, FR-006 & QA-REV-004/005 Regression Suite ==="

        # 1. QA-003: Scoped 9 installer-managed GlobalConfigPaths targets (SKILL.md L59 & qa-protocol.md L22)
        $qa172SkillLines = $qaSkillMd -split "\r?\n"
        $qa172ProtoLines = $qaProtoText -split "\r?\n"
        $qa172SkillL59 = $qa172SkillLines[58]
        $qa172ProtoL22 = $qa172ProtoLines[21]
        $qa172GlobalTargets = @(
            '~/.gemini/config/skills',
            '~/.gemini/config/plugins',
            '~/.agents/skills',
            '~/.codex/AGENTS.md',
            '~/.codex/skills',
            '~/.claude/skills',
            '~/.claude/rules',
            '~/.cursor/skills',
            '~/.cursor/rules'
        )
        foreach ($gt in $qa172GlobalTargets) {
            Assert-True ($qa172SkillL59.Contains($gt)) "v1.7.2(QA-003): skills/speckit-qa/SKILL.md L59 contains scoped target '$gt'"
            Assert-True ($qa172ProtoL22.Contains($gt)) "v1.7.2(QA-003): qa-protocol.md L22 contains scoped target '$gt'"
        }
        $qa172BareHostRe = '~/\.(?:gemini|codex|claude|cursor)(?!/)'
        Assert-Equal ([regex]::Matches($qa172SkillL59, $qa172BareHostRe).Count) 0 "v1.7.2(QA-003): skills/speckit-qa/SKILL.md L59 has 0 bare host root paths"
        Assert-Equal ([regex]::Matches($qa172ProtoL22, $qa172BareHostRe).Count) 0 "v1.7.2(QA-003): qa-protocol.md L22 has 0 bare host root paths"

        # 2. FR-006: qa-challenger incremental write-and-execute batching guard + preserved read-budget/isolation tokens
        $qa172Sec51Match = [regex]::Match($qaProtoText, '(?ms)^### 5\.1\b.*?(?=^### 5\.2\b)')
        Assert-True $qa172Sec51Match.Success "v1.7.2(FR-006): qa-protocol.md section 5.1 located"
        $qa172Sec51 = $qa172Sec51Match.Value
        $qa172Tpl1 = $promptTplSections[0].Value
        foreach ($fr6Tok in @('small incremental batches', 'staged-but-unexecuted probe scripts', '250', '40,000', 'Model="inherit"')) {
            Assert-True ($qaSkillMd.Contains($fr6Tok)) "v1.7.2(FR-006): skills/speckit-qa/SKILL.md contains '$fr6Tok'"
            Assert-True ($qa172Sec51.Contains($fr6Tok)) "v1.7.2(FR-006): qa-protocol.md 5.1 contains '$fr6Tok'"
            Assert-True ($qa172Tpl1.Contains($fr6Tok)) "v1.7.2(FR-006): Prompt Template 1 contains '$fr6Tok'"
        }
        Assert-True ($qaSkillMd.Contains('EnableWriteTools=false') -and $qa172Sec51.Contains('EnableWriteTools=false')) "v1.7.2(FR-006): EnableWriteTools=false preserved in SKILL.md and qa-protocol.md 5.1"

        # 3. QA-REV-004 & QA-REV-005 protocol hygiene checks
        Assert-True ($qaProtoText.Contains("find . -prune -iname '*' -ipath '*'")) "v1.7.2(QA-REV-004): qa-protocol.md probes case-insensitive find with -prune -iname/-ipath"
        Assert-True ($qaProtoText.Contains('-name') -and $qaProtoText.Contains('-path')) "v1.7.2(QA-REV-004): qa-protocol.md retains POSIX -name/-path fallback"
        $qa172Sec61Match = [regex]::Match($qaProtoText, '(?ms)^### 6\.1\b.*?(?=^### 6\.2\b)')
        Assert-True ($qa172Sec61Match.Success -and $qa172Sec61Match.Value.Contains('specs/001-example-feature')) "v1.7.2(QA-REV-005): qa-protocol.md 6.1 uses generic specs/001-example-feature"
        Assert-True (-not $qaProtoText.Contains('urllib.parse')) "v1.7.2(QA-REV-005): qa-protocol.md has 0 unused urllib.parse imports"
        Assert-True (-not $qaProtoText.Contains('004-v170-speckit-qa')) "v1.7.2(QA-REV-005): qa-protocol.md has 0 stale 004-v170-speckit-qa references"

        # 4. QA-001, QA-002, QA-004 & QA-005 live 5-runtime hardening probes (isolated in $qaTestBase)
        $qa172Base = Join-Path $qaTestBase 'qa_v172_hardening'
        [void][System.IO.Directory]::CreateDirectory($qa172Base)
        $qa172Streams = New-Object System.Collections.Generic.List[object]
        $qa172AclDirs = New-Object System.Collections.Generic.List[string]
        $qa172ChmodFiles = New-Object System.Collections.Generic.List[string]
        $qa172Juncs = New-Object System.Collections.Generic.List[string]
        $qa172AclUser = if (-not [string]::IsNullOrWhiteSpace($env:USERDOMAIN)) { "$($env:USERDOMAIN)\$($env:USERNAME)" } else { $env:USERNAME }

        try {
            Assert-True ($null -ne (Get-Command 'Get-QaFileSha256OrMissing' -ErrorAction SilentlyContinue)) "v1.7.2(QA-001): loaded function Get-QaFileSha256OrMissing from qa-protocol.md"

            # 4a. Direct Get-QaFileSha256OrMissing contract tests
            $qa172SmallFile = Join-Path $qa172Base 'small_regular.txt'
            $qa172LargeFile = Join-Path $qa172Base 'large_70010.bin'
            $qa172MissingFile = Join-Path $qa172Base 'does_not_exist.txt'
            $qa172PlainDir = Join-Path $qa172Base 'plain_dir'
            $qa172JuncTarget = Join-Path $qa172Base 'junc_target'
            $qa172JuncPath = Join-Path $qa172Base 'dir_junction'
            $qa172LockedFile = Join-Path $qa172Base 'exclusively_locked.dat'
            $qa172SharedFile = Join-Path $qa172Base 'shared_rw_del.dat'
            [void][System.IO.Directory]::CreateDirectory($qa172PlainDir)
            [void][System.IO.Directory]::CreateDirectory($qa172JuncTarget)
            [System.IO.File]::WriteAllText($qa172SmallFile, "qa-001 small payload`n", $Utf8NoBom)
            $largePayload = New-Object byte[] 70010
            for ($li7 = 0; $li7 -lt $largePayload.Length; $li7++) { $largePayload[$li7] = [byte](($li7 * 31 + 7) % 256) }
            [System.IO.File]::WriteAllBytes($qa172LargeFile, $largePayload)
            [System.IO.File]::WriteAllText($qa172LockedFile, "locked-content-v172`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText($qa172SharedFile, "shared-rw-delete-content-v172`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $qa172JuncTarget 'inside.txt'), "junc-inside`n", $Utf8NoBom)

            if ($IsWinHost) {
                & cmd.exe /c mklink /J $qa172JuncPath $qa172JuncTarget 2>&1 | Out-Null
                Assert-Equal $LASTEXITCODE 0 "v1.7.2(QA-001): mklink /J created test directory junction"
            } else {
                & ln -s $qa172JuncTarget $qa172JuncPath
                Assert-Equal $LASTEXITCODE 0 "v1.7.2(QA-001): ln -s created test directory symlink"
            }
            $qa172Juncs.Add($qa172JuncPath)

            $expSmallHash = (Get-FileSha256Lower -LiteralPath $qa172SmallFile).ToUpperInvariant()
            $expLargeHash = (Get-FileSha256Lower -LiteralPath $qa172LargeFile).ToUpperInvariant()
            $expSharedHash = (Get-FileSha256Lower -LiteralPath $qa172SharedFile).ToUpperInvariant()

            Assert-Equal (Get-QaFileSha256OrMissing $qa172SmallFile) $expSmallHash "v1.7.2(QA-001): Get-QaFileSha256OrMissing hashes readable regular file"
            Assert-Equal (Get-QaFileSha256OrMissing $qa172LargeFile) $expLargeHash "v1.7.2(QA-001): Get-QaFileSha256OrMissing streams >64KB (70,010 B) file cleanly"
            Assert-Equal (Get-QaFileSha256OrMissing $qa172MissingFile) 'MISSING' "v1.7.2(QA-001): nonexistent path returns MISSING"
            Assert-Equal (Get-QaFileSha256OrMissing $qa172PlainDir) 'MISSING' "v1.7.2(QA-001): directory returns MISSING"
            Assert-Equal (Get-QaFileSha256OrMissing $qa172JuncPath) 'MISSING' "v1.7.2(QA-001): directory junction/symlink returns MISSING"

            if ($IsWinHost) {
                $fsLocked = [System.IO.File]::Open($qa172LockedFile, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
                $qa172Streams.Add($fsLocked)
            } else {
                & chmod 000 $qa172LockedFile
                $qa172ChmodFiles.Add($qa172LockedFile)
            }
            $fsShared = [System.IO.File]::Open($qa172SharedFile, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, ([System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete))
            $qa172Streams.Add($fsShared)

            Assert-Equal (Get-QaFileSha256OrMissing $qa172LockedFile) 'UNREADABLE' "v1.7.2(QA-001): exclusively locked file returns UNREADABLE"
            Assert-Equal (Get-QaFileSha256OrMissing $qa172SharedFile) $expSharedHash "v1.7.2(QA-001): ReadWrite|Delete shared open file returns exact 64-hex SHA-256"

            # 4b. Lock -> unlock -> delete seal transitions via Get-QaSutSeal with GlobalConfigPaths
            $qa172TransRepo = Join-Path $qa172Base 'trans_nongit'
            [void][System.IO.Directory]::CreateDirectory($qa172TransRepo)
            [System.IO.File]::WriteAllText((Join-Path $qa172TransRepo 'base.txt'), "base-v172`n", $Utf8NoBom)
            $qa172TransFile = Join-Path $qa172Base 'trans_global.dat'
            [System.IO.File]::WriteAllText($qa172TransFile, "transition-payload`n", $Utf8NoBom)
            $fsTrans = $null
            if ($IsWinHost) {
                $fsTrans = [System.IO.File]::Open($qa172TransFile, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
                $qa172Streams.Add($fsTrans)
            } else {
                & chmod 000 $qa172TransFile
                $qa172ChmodFiles.Add($qa172TransFile)
            }
            $sealLocked = Get-QaSutSeal -RepoRoot $qa172TransRepo -GlobalConfigPaths @($qa172TransFile)
            Assert-True ($sealLocked -cmatch '^[0-9A-F]{64}$') "v1.7.2(QA-001): locked GlobalConfigPaths seal is 64-hex uppercase"
            if ($IsWinHost) {
                $fsTrans.Dispose()
                [void]$qa172Streams.Remove($fsTrans)
            } else {
                & chmod 644 $qa172TransFile
            }
            $sealUnlocked = Get-QaSutSeal -RepoRoot $qa172TransRepo -GlobalConfigPaths @($qa172TransFile)
            Assert-True ($sealUnlocked -cmatch '^[0-9A-F]{64}$') "v1.7.2(QA-001): unlocked GlobalConfigPaths seal is 64-hex uppercase"
            Remove-Item -LiteralPath $qa172TransFile -Force
            $sealDeleted = Get-QaSutSeal -RepoRoot $qa172TransRepo -GlobalConfigPaths @($qa172TransFile)
            Assert-True ($sealDeleted -cmatch '^[0-9A-F]{64}$') "v1.7.2(QA-001): deleted GlobalConfigPaths seal is 64-hex uppercase"
            Assert-True (($sealLocked -cne $sealUnlocked) -and ($sealUnlocked -cne $sealDeleted) -and ($sealLocked -cne $sealDeleted)) "v1.7.2(QA-001): lock -> unlock -> delete produces 3 distinct seals"

            # 4c. Git tracked file replaced by directory -> same seal as deleted entry
            $qa172DirRepRepo = Join-Path $qa172Base 'git_dir_replace'
            [void][System.IO.Directory]::CreateDirectory($qa172DirRepRepo)
            [System.IO.File]::WriteAllText((Join-Path $qa172DirRepRepo 'tracked.txt'), "tracked-body`n", $Utf8NoBom)
            Push-Location -LiteralPath $qa172DirRepRepo
            try {
                Invoke-GitQuiet @('init', '-b', 'main')
                Invoke-GitQuiet @('config', 'user.email', 'qa@example.com')
                Invoke-GitQuiet @('config', 'user.name', 'QA')
                Invoke-GitQuiet @('config', 'core.autocrlf', 'false')
                Invoke-GitQuiet @('add', 'tracked.txt')
                Invoke-GitQuiet @('commit', '-m', 'init tracked')
            } finally { Pop-Location }
            Remove-Item -LiteralPath (Join-Path $qa172DirRepRepo 'tracked.txt') -Force
            $sealTrackDeleted = Get-QaSutSeal -RepoRoot $qa172DirRepRepo
            [void][System.IO.Directory]::CreateDirectory((Join-Path $qa172DirRepRepo 'tracked.txt'))
            $sealTrackAsDir = Get-QaSutSeal -RepoRoot $qa172DirRepRepo
            Assert-Equal $sealTrackAsDir $sealTrackDeleted "v1.7.2(QA-001): git tracked file replaced by directory produces identical seal to deleted entry"

            # 4d. Fault-tolerant Get-QaSutSeal traversal across all 3 PowerShell walks (Git SDD, NONGIT, GlobalConfigPaths)
            # Walk (a): Git repo with unreadable specs/001/restricted_sdd + mixed-case excluded dirs
            $qa172FtGit = Join-Path $qa172Base 'ft_git_repo'
            [void][System.IO.Directory]::CreateDirectory((Join-Path $qa172FtGit 'src'))
            [void][System.IO.Directory]::CreateDirectory((Join-Path $qa172FtGit 'specs\001\restricted_sdd'))
            [void][System.IO.Directory]::CreateDirectory((Join-Path $qa172FtGit 'specs\001\Node_Modules'))
            [void][System.IO.Directory]::CreateDirectory((Join-Path $qa172FtGit 'specs\001\.Venv'))
            [void][System.IO.Directory]::CreateDirectory((Join-Path $qa172FtGit '.specify\.Worktrees\wt1'))
            [System.IO.File]::WriteAllText((Join-Path $qa172FtGit 'src\ok.txt'), "git-ok`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $qa172FtGit 'specs\001\spec.md'), "# Spec 001`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $qa172FtGit 'specs\001\restricted_sdd\secret.txt'), "sdd-hidden`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $qa172FtGit 'specs\001\Node_Modules\nm.txt'), "nm`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $qa172FtGit 'specs\001\.Venv\v.txt'), "venv`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $qa172FtGit '.specify\.Worktrees\wt1\w.txt'), "wt`n", $Utf8NoBom)
            Push-Location -LiteralPath $qa172FtGit
            try {
                Invoke-GitQuiet @('init', '-b', 'main')
                Invoke-GitQuiet @('config', 'user.email', 'qa@example.com')
                Invoke-GitQuiet @('config', 'user.name', 'QA')
                Invoke-GitQuiet @('config', 'core.autocrlf', 'false')
                Invoke-GitQuiet @('add', 'src/ok.txt')
                Invoke-GitQuiet @('commit', '-m', 'ft git init')
            } finally { Pop-Location }
            [System.IO.File]::WriteAllText((Join-Path $qa172FtGit '.git\info\exclude'), "/specs/`n/.specify/`n", $Utf8NoBom)

            # Walk (b): NONGIT dir with unreadable subdir + locked regular file + mixed-case excluded dirs
            $qa172FtNg = Join-Path $qa172Base 'ft_nongit'
            [void][System.IO.Directory]::CreateDirectory((Join-Path $qa172FtNg 'restricted_ng'))
            [void][System.IO.Directory]::CreateDirectory((Join-Path $qa172FtNg 'Node_Modules'))
            [void][System.IO.Directory]::CreateDirectory((Join-Path $qa172FtNg '.Venv'))
            [void][System.IO.Directory]::CreateDirectory((Join-Path $qa172FtNg '.Specify\.Worktrees\wt1'))
            [System.IO.File]::WriteAllText((Join-Path $qa172FtNg 'ok_ng.txt'), "ng-ok`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $qa172FtNg 'restricted_ng\hidden.txt'), "ng-hidden`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $qa172FtNg 'Node_Modules\nm.txt'), "ng-nm`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $qa172FtNg '.Venv\v.txt'), "ng-venv`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $qa172FtNg '.Specify\.Worktrees\wt1\w.txt'), "ng-wt`n", $Utf8NoBom)
            $qa172FtNgLocked = Join-Path $qa172FtNg 'locked_ng.dat'
            [System.IO.File]::WriteAllText($qa172FtNgLocked, "ng-locked`n", $Utf8NoBom)

            # Walk (c): GlobalConfigPaths dir with unreadable subdir + locked regular file + mixed-case excluded dirs
            $qa172FtGlob = Join-Path $qa172Base 'ft_global'
            [void][System.IO.Directory]::CreateDirectory((Join-Path $qa172FtGlob 'restricted_glob'))
            [void][System.IO.Directory]::CreateDirectory((Join-Path $qa172FtGlob 'Node_Modules'))
            [void][System.IO.Directory]::CreateDirectory((Join-Path $qa172FtGlob '.Venv'))
            [void][System.IO.Directory]::CreateDirectory((Join-Path $qa172FtGlob '.Specify\.Worktrees\wt1'))
            [System.IO.File]::WriteAllText((Join-Path $qa172FtGlob 'ok_glob.md'), "# ok glob`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $qa172FtGlob 'restricted_glob\hidden.txt'), "glob-hidden`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $qa172FtGlob 'Node_Modules\nm.txt'), "glob-nm`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $qa172FtGlob '.Venv\v.txt'), "glob-venv`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $qa172FtGlob '.Specify\.Worktrees\wt1\w.txt'), "glob-wt`n", $Utf8NoBom)
            $qa172FtGlobLocked = Join-Path $qa172FtGlob 'locked_glob.dat'
            [System.IO.File]::WriteAllText($qa172FtGlobLocked, "glob-locked`n", $Utf8NoBom)

            if ($IsWinHost) {
                $qa172Streams.Add([System.IO.File]::Open($qa172FtNgLocked, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None))
                $qa172Streams.Add([System.IO.File]::Open($qa172FtGlobLocked, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None))
            } else {
                & chmod 000 $qa172FtNgLocked
                $qa172ChmodFiles.Add($qa172FtNgLocked)
                & chmod 000 $qa172FtGlobLocked
                $qa172ChmodFiles.Add($qa172FtGlobLocked)
            }
            foreach ($rDir in @(
                (Join-Path $qa172FtGit 'specs\001\restricted_sdd'),
                (Join-Path $qa172FtNg 'restricted_ng'),
                (Join-Path $qa172FtGlob 'restricted_glob')
            )) {
                $prevAclEap = $ErrorActionPreference
                $ErrorActionPreference = 'Continue'
                try {
                    if ($IsWinHost) {
                        & icacls $rDir /deny "${qa172AclUser}:(OI)(CI)(R,RX)" 2>&1 | Out-Null
                        $aclRc = $LASTEXITCODE
                    } else {
                        & chmod 000 $rDir 2>&1 | Out-Null
                        $aclRc = $LASTEXITCODE
                    }
                } finally { $ErrorActionPreference = $prevAclEap }
                Assert-Equal $aclRc 0 "v1.7.2(QA-002): restricted read ACL applied to $rDir"
                $qa172AclDirs.Add($rDir)
            }

            $psSealLockedStandalone = Get-QaSutSeal -RepoRoot $qa172TransRepo -GlobalConfigPaths @($qa172LockedFile)
            $psSealSharedStandalone = Get-QaSutSeal -RepoRoot $qa172TransRepo -GlobalConfigPaths @($qa172SharedFile)
            $psSealFtGitOnly = Get-QaSutSeal -RepoRoot $qa172FtGit
            $psSealFtGitGlob = Get-QaSutSeal -RepoRoot $qa172FtGit -GlobalConfigPaths @($qa172FtGlob)
            $psSealFtNg = Get-QaSutSeal -RepoRoot $qa172FtNg
            Assert-True ($psSealLockedStandalone -cmatch '^[0-9A-F]{64}$') "v1.7.2(QA-001 PS): locked standalone GlobalConfigPaths seal succeeds"
            Assert-True ($psSealSharedStandalone -cmatch '^[0-9A-F]{64}$') "v1.7.2(QA-001 PS): ReadWrite|Delete shared standalone GlobalConfigPaths seal succeeds"
            Assert-True ($psSealFtGitOnly -cmatch '^[0-9A-F]{64}$') "v1.7.2(QA-002 PS): Git walk with unreadable specs/001/restricted_sdd succeeds with 0 errors"
            Assert-True ($psSealFtGitGlob -cmatch '^[0-9A-F]{64}$') "v1.7.2(QA-002 PS): Git+Global walk with unreadable subdirs & locked file succeeds with 0 errors"
            Assert-True ($psSealFtNg -cmatch '^[0-9A-F]{64}$') "v1.7.2(QA-002 PS): NONGIT walk with unreadable subdir & locked file succeeds with 0 errors"

            # 4e. F001 attribute-lookup access-denied parity (attr_deny_parent/inside.txt, config.json, no_such.txt)
            $qa172AttrDenyParent = Join-Path $qa172Base 'attr_deny_parent'
            $qa172UnlockedCfgDir = Join-Path $qa172Base 'unlocked_cfg'
            [void][System.IO.Directory]::CreateDirectory($qa172AttrDenyParent)
            [void][System.IO.Directory]::CreateDirectory($qa172UnlockedCfgDir)
            $qa172AttrInside = Join-Path $qa172AttrDenyParent 'inside.txt'
            $qa172AttrCfg = Join-Path $qa172AttrDenyParent 'config.json'
            $qa172AttrNoSuch = Join-Path $qa172AttrDenyParent 'no_such.txt'
            $qa172UnlockedCfg = Join-Path $qa172UnlockedCfgDir 'config.json'
            [System.IO.File]::WriteAllText($qa172AttrInside, "attr-deny-inside-v172`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText($qa172AttrCfg, '{"secret":"attr-denied"}' + "`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText($qa172UnlockedCfg, '{"secret":"unlocked"}' + "`n", $Utf8NoBom)
            $prevF1Eap = $ErrorActionPreference
            $ErrorActionPreference = 'Continue'
            try {
                if ($IsWinHost) {
                    & icacls $qa172AttrDenyParent /deny "${qa172AclUser}:(OI)(CI)(F)" 2>&1 | Out-Null
                    $f1AclRc = $LASTEXITCODE
                } else {
                    & chmod 000 $qa172AttrDenyParent 2>&1 | Out-Null
                    $f1AclRc = $LASTEXITCODE
                }
            } finally { $ErrorActionPreference = $prevF1Eap }
            Assert-Equal $f1AclRc 0 "v1.7.2(F001): attribute-deny ACL applied to $qa172AttrDenyParent"
            $qa172AclDirs.Add($qa172AttrDenyParent)

            Assert-Equal (Get-QaFileSha256OrMissing $qa172AttrInside) 'UNREADABLE' "v1.7.2(F001 PS): Get-QaFileSha256OrMissing returns UNREADABLE for attribute-denied inside.txt"
            if ($IsWinHost) {
                Assert-Equal (Get-QaFileSha256OrMissing $qa172AttrNoSuch) 'MISSING' "v1.7.2(F001 PS): Get-QaFileSha256OrMissing returns MISSING for attr_deny_parent/no_such.txt"
            }
            $psSealAttrAll = Get-QaSutSeal -RepoRoot $qa172TransRepo -GlobalConfigPaths @($qa172AttrInside, $qa172AttrCfg, $qa172AttrNoSuch)
            $psSealAttrIn = Get-QaSutSeal -RepoRoot $qa172TransRepo -GlobalConfigPaths @($qa172AttrInside)
            $psSealAttrNo = Get-QaSutSeal -RepoRoot $qa172TransRepo -GlobalConfigPaths @($qa172AttrNoSuch)
            $psSealAttrCfgDeny = Get-QaSutSeal -RepoRoot $qa172TransRepo -GlobalConfigPaths @($qa172AttrCfg)
            $psSealAttrCfgOk = Get-QaSutSeal -RepoRoot $qa172TransRepo -GlobalConfigPaths @($qa172UnlockedCfg)
            Assert-True ($psSealAttrAll -cmatch '^[0-9A-F]{64}$') "v1.7.2(F001 PS): attribute-denied GlobalConfigPaths seal succeeds with 64-hex uppercase"
            if ($IsWinHost) {
                Assert-True ($psSealAttrIn -cne $psSealAttrNo) "v1.7.2(F001 PS): seal(attr_deny_parent/inside.txt) != seal(attr_deny_parent/no_such.txt) (UNREADABLE != MISSING)"
            }
            Assert-Equal $psSealAttrCfgDeny $psSealAttrCfgOk "v1.7.2(F001 PS): seal(attr_deny_parent/config.json) == seal(unlocked_cfg/config.json) (SKIP_CONFIG_JSON)"

            # 5. QA-005 + F003: Explicit ASCII identifier boundaries (all 7 Contract 4.2 cases + empty + multiline trailing LF + Gate 0 .env* checks)
            $dCh = [string][char]0x0111
            $aCh = [string][char]0x0103
            $eCh = [string][char]0x00EA
            $ghp1 = 'gh' + 'p_' + 'A1b2C3d4E5f6G7h8I9j0K1l2'
            $ghp2 = 'gh' + 'p_' + 'Z9y8X7w6V5u4T3s2R1q0P9o8'
            $sk172 = 'sk' + '_live_' + 'AlphaBetaGamma123456'
            $akia172 = 'AK' + 'IA' + '1234567890ABCDEF'

            $qa172RedCases = @(
                @{ id = 'c1_vi_prefix';      inp = ($dCh + $ghp1);                    exp = ($dCh + '[REDACTED]') },
                @{ id = 'c2_vi_suffix';      inp = ($ghp1 + $aCh);                    exp = ('[REDACTED]' + $aCh) },
                @{ id = 'c3_vi_wrap_sk';     inp = ($eCh + $sk172 + $dCh);            exp = ($eCh + '[REDACTED]' + $dCh) },
                @{ id = 'c4_pair_ghp';       inp = ($ghp1 + ' ' + $ghp2);             exp = '[REDACTED] [REDACTED]' },
                @{ id = 'c5_pair_sk_akia';   inp = ($sk172 + ' ' + $akia172);         exp = '[REDACTED] [REDACTED]' },
                @{ id = 'c6_benign_ghp_id';  inp = ('my_' + $ghp1 + '_id');           exp = ('my_' + $ghp1 + '_id') },
                @{ id = 'c7_benign_akia_id'; inp = ('prefix' + $akia172 + 'suffix');  exp = ('prefix' + $akia172 + 'suffix') },
                @{ id = 'c8_empty';          inp = '';                                exp = '' },
                @{ id = 'c9_multiline_nl';   inp = ("line1 " + $ghp1 + "`nline2`n");  exp = "line1 [REDACTED]`nline2`n" }
            )
            foreach ($rc in $qa172RedCases) {
                $actualRed = Protect-QaSecrets $rc.inp
                Assert-Equal $actualRed $rc.exp "v1.7.2(QA-005 PS Protect-QaSecrets $($rc.id)): ASCII boundary parity mismatch"
            }

            $qa172EnvUniDir = Join-Path $qa172Base 'env_uni_live'
            $qa172EnvSafeDir = Join-Path $qa172Base 'env_benign_id'
            [void][System.IO.Directory]::CreateDirectory($qa172EnvUniDir)
            [void][System.IO.Directory]::CreateDirectory($qa172EnvSafeDir)
            [System.IO.File]::WriteAllText((Join-Path $qa172EnvUniDir '.env'), "NOTE=${dCh}${sk172}${dCh}`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $qa172EnvSafeDir '.env'), "SAFE_KEY=my_${ghp1}_id`nSAFE_URI=my_postgres://u:p@db.example.com/app`n", $Utf8NoBom)

            $fw172Uni = Test-QaGate0Firewall -RepoRoot $qa172EnvUniDir
            $fw172UniJson = $fw172Uni | ConvertTo-Json -Depth 6
            Assert-True (($fw172Uni.status -eq 'BLOCKED') -and $fw172Uni.remote_uri_blocked -and (@($fw172Uni.findings | Where-Object { $_.rule -eq 'live_credential_detected' }).Count -ge 1) -and $fw172UniJson.Contains('[REDACTED]') -and (-not $fw172UniJson.Contains($sk172))) "v1.7.2(QA-005 PS Gate 0): Vietnamese-adjacent live key in .env is BLOCKED, redacted, 0 leak"
            $fw172Safe = Test-QaGate0Firewall -RepoRoot $qa172EnvSafeDir
            Assert-True (($fw172Safe.status -eq 'PASS') -and (-not $fw172Safe.remote_uri_blocked) -and (@($fw172Safe.findings).Count -eq 0)) "v1.7.2(QA-005 PS Gate 0): benign ASCII-embedded identifiers in .env return PASS with 0 findings"

            # 6. QA-004 + F002: Redact-before-truncate 3,000 UTF-8-byte GateSummary (incl. exact 3,000-byte boundary) + byte-for-byte 5-runtime parity
            $gateLong = ($dCh * 1491) + ' postgres://u:StraddlePass99@db.example.com/app ' + $ghp1 + (' tail' * 10)
            $gateShort = ($dCh * 1470) + ' ' + $ghp1 + ' tail'
            $gateExact3000 = ($dCh * 1494) + ' ' + $ghp1 + '!'
            $qa172WlLong = Join-Path $qa172Base 'wl_ps_long'
            $qa172WlShort = Join-Path $qa172Base 'wl_ps_short'
            $qa172WlExact3000 = Join-Path $qa172Base 'wl_ps_exact3000'
            $digLongPs = Write-QaContextDigest -RepoRoot $qa005Repo -WorkloadDir $qa172WlLong -Scope 'release' -TargetRef 'v1.7.2' -GateSummary $gateLong
            $digShortPs = Write-QaContextDigest -RepoRoot $qa005Repo -WorkloadDir $qa172WlShort -Scope 'release' -TargetRef 'v1.7.2' -GateSummary $gateShort
            $digExact3000Ps = Write-QaContextDigest -RepoRoot $qa005Repo -WorkloadDir $qa172WlExact3000 -Scope 'release' -TargetRef 'v1.7.2' -GateSummary $gateExact3000
            Assert-FileUtf8NoBomLf -LiteralPath $digLongPs.digest_path -Context 'v1.7.2(QA-004 PS long)'
            Assert-FileUtf8NoBomLf -LiteralPath $digShortPs.digest_path -Context 'v1.7.2(QA-004 PS short)'
            Assert-FileUtf8NoBomLf -LiteralPath $digExact3000Ps.digest_path -Context 'v1.7.2(F002 PS exact3000)'
            $digLongPsBytes = [System.IO.File]::ReadAllBytes($digLongPs.digest_path)
            $digShortPsBytes = [System.IO.File]::ReadAllBytes($digShortPs.digest_path)
            $digExact3000PsBytes = [System.IO.File]::ReadAllBytes($digExact3000Ps.digest_path)
            $digLongPsTxt = $Utf8NoBom.GetString($digLongPsBytes)
            $digShortPsTxt = $Utf8NoBom.GetString($digShortPsBytes)
            $digExact3000PsTxt = $Utf8NoBom.GetString($digExact3000PsBytes)

            Assert-True (($digLongPsBytes.Length -gt 0) -and ($digLongPsBytes.Length -le 24000) -and (-not $digLongPsTxt.Contains('StraddlePass99')) -and (-not $digLongPsTxt.Contains('postgres://u:')) -and (-not $digLongPsTxt.Contains('A1b2C3d4')) -and (-not $digLongPsTxt.Contains($ghp1))) "v1.7.2(QA-004 PS long): <= 24000 B with 0 leaked StraddlePass99 or A1b2C3d4"
            $mLongSec = [regex]::Match($digLongPsTxt, '(?s)## Gate 0 & Gate 1 Summary\n(.*?)\n\n## Working Tree & Diff Summary')
            Assert-True $mLongSec.Success "v1.7.2(QA-004 PS long): Gate 0 & Gate 1 Summary section located"
            $longSecBody = $mLongSec.Groups[1].Value
            $truncNotice = "`n... [gate_summary_truncated]"
            Assert-True ($longSecBody.EndsWith($truncNotice, [System.StringComparison]::Ordinal)) "v1.7.2(QA-004 PS long): summary ends with truncation notice"
            $longPreNotice = $longSecBody.Substring(0, $longSecBody.Length - $truncNotice.Length)
            Assert-True ($Utf8NoBom.GetByteCount($longPreNotice) -le 3000) "v1.7.2(QA-004 PS long): pre-notice summary body ($($Utf8NoBom.GetByteCount($longPreNotice)) B) <= 3000 UTF-8 bytes"

            Assert-True (($digShortPsBytes.Length -gt 0) -and ($digShortPsBytes.Length -le 24000) -and (-not $digShortPsTxt.Contains('A1b2C3d4')) -and (-not $digShortPsTxt.Contains($ghp1))) "v1.7.2(QA-004 PS short): <= 24000 B with 0 leaked A1b2C3d4"
            $mShortSec = [regex]::Match($digShortPsTxt, '(?s)## Gate 0 & Gate 1 Summary\n(.*?)\n\n## Working Tree & Diff Summary')
            Assert-True $mShortSec.Success "v1.7.2(QA-004 PS short): Gate 0 & Gate 1 Summary section located"
            $shortSecBody = $mShortSec.Groups[1].Value
            Assert-True ($shortSecBody.Contains('[REDACTED]') -and (-not $shortSecBody.Contains('... [gate_summary_truncated]')) -and ($Utf8NoBom.GetByteCount($shortSecBody) -le 3000)) "v1.7.2(QA-004 PS short): contains [REDACTED], no truncation notice, and <= 3000 UTF-8 bytes"

            Assert-True (($digExact3000PsBytes.Length -gt 0) -and ($digExact3000PsBytes.Length -le 24000) -and (-not $digExact3000PsTxt.Contains('A1b2C3d4')) -and (-not $digExact3000PsTxt.Contains($ghp1))) "v1.7.2(F002 PS exact3000): <= 24000 B with 0 leaked A1b2C3d4"
            $mExactSec = [regex]::Match($digExact3000PsTxt, '(?s)## Gate 0 & Gate 1 Summary\n(.*?)\n\n## Working Tree & Diff Summary')
            Assert-True $mExactSec.Success "v1.7.2(F002 PS exact3000): Gate 0 & Gate 1 Summary section located"
            $exactSecBody = $mExactSec.Groups[1].Value
            Assert-True ($exactSecBody.Contains('[REDACTED]!') -and (-not $exactSecBody.Contains('... [gate_summary_truncated]')) -and ($Utf8NoBom.GetByteCount($exactSecBody) -eq 3000)) "v1.7.2(F002 PS exact3000): contains [REDACTED]!, no truncation notice, and exact 3000 UTF-8 bytes (got $($Utf8NoBom.GetByteCount($exactSecBody)))"

            # 7. Batched 5-runtime Bash parity for QA-001, QA-002, QA-004, QA-005 & F001..F003 (UTF-8 temp files for PS 5.1 safety)
            if ($useBash) {
                $qa172InDir = Join-Path $qa172Base 'bash_in'
                $qa172OutDir = Join-Path $qa172Base 'bash_out'
                [void][System.IO.Directory]::CreateDirectory($qa172InDir)
                [void][System.IO.Directory]::CreateDirectory($qa172OutDir)
                for ($ri7 = 0; $ri7 -lt $qa172RedCases.Count; $ri7++) {
                    [System.IO.File]::WriteAllText((Join-Path $qa172InDir ("red_${ri7}.txt")), $qa172RedCases[$ri7].inp, $Utf8NoBom)
                }
                [System.IO.File]::WriteAllText((Join-Path $qa172InDir 'gate_long.txt'), $gateLong, $Utf8NoBom)
                [System.IO.File]::WriteAllText((Join-Path $qa172InDir 'gate_short.txt'), $gateShort, $Utf8NoBom)
                [System.IO.File]::WriteAllText((Join-Path $qa172InDir 'gate_exact3000.txt'), $gateExact3000, $Utf8NoBom)

                $qa172Sh = Join-Path $qa172Base 'qa_v172_parity.sh'
                $qa172ShBody = @'
#!/usr/bin/env bash
set -euo pipefail
QA_LIB="$1"
TRANS_REPO="$2"
LOCKED_FILE="$3"
SHARED_FILE="$4"
FT_GIT="$5"
FT_GLOB="$6"
FT_NG="$7"
ENV_UNI="$8"
ENV_SAFE="$9"
DIG_REPO="${10}"
IN_DIR="${11}"
OUT_DIR="${12}"
ATTR_INSIDE="${13}"
ATTR_CFG="${14}"
ATTR_NOSUCH="${15}"
UNLOCKED_CFG="${16}"
# shellcheck source=/dev/null
source "$QA_LIB"

g_long="$(cat "${IN_DIR}/gate_long.txt")"
g_short="$(cat "${IN_DIR}/gate_short.txt")"
g_exact3000="$(cat "${IN_DIR}/gate_exact3000.txt")"

# F001 direct POSIX hashing on attribute-denied file & nonexistent sibling
QA_SEAL_RUNTIME=posix _qa_sha256_file_posix "$ATTR_INSIDE" > "${OUT_DIR}/posix_hash_attr_inside.out" 2> "${OUT_DIR}/posix_hash_attr_inside.err"
QA_SEAL_RUNTIME=posix _qa_sha256_file_posix "$ATTR_NOSUCH" > "${OUT_DIR}/posix_hash_attr_nosuch.out" 2> "${OUT_DIR}/posix_hash_attr_nosuch.err"

for rt in python node posix; do
  QA_SEAL_RUNTIME="$rt" qa_sut_seal "$TRANS_REPO" "$LOCKED_FILE" > "${OUT_DIR}/seal_${rt}_locked.out" 2> "${OUT_DIR}/seal_${rt}_locked.err"
  QA_SEAL_RUNTIME="$rt" qa_sut_seal "$TRANS_REPO" "$SHARED_FILE" > "${OUT_DIR}/seal_${rt}_shared.out" 2> "${OUT_DIR}/seal_${rt}_shared.err"
  QA_SEAL_RUNTIME="$rt" qa_sut_seal "$FT_GIT" "$FT_GLOB" > "${OUT_DIR}/seal_${rt}_ft_git_glob.out" 2> "${OUT_DIR}/seal_${rt}_ft_git_glob.err"
  QA_SEAL_RUNTIME="$rt" qa_sut_seal "$FT_NG" > "${OUT_DIR}/seal_${rt}_ft_ng.out" 2> "${OUT_DIR}/seal_${rt}_ft_ng.err"
  QA_SEAL_RUNTIME="$rt" qa_sut_seal "$TRANS_REPO" "$ATTR_INSIDE" "$ATTR_CFG" "$ATTR_NOSUCH" > "${OUT_DIR}/seal_${rt}_attr_all.out" 2> "${OUT_DIR}/seal_${rt}_attr_all.err"
  QA_SEAL_RUNTIME="$rt" qa_sut_seal "$TRANS_REPO" "$ATTR_INSIDE" > "${OUT_DIR}/seal_${rt}_attr_in.out" 2> "${OUT_DIR}/seal_${rt}_attr_in.err"
  QA_SEAL_RUNTIME="$rt" qa_sut_seal "$TRANS_REPO" "$ATTR_NOSUCH" > "${OUT_DIR}/seal_${rt}_attr_no.out" 2> "${OUT_DIR}/seal_${rt}_attr_no.err"
  QA_SEAL_RUNTIME="$rt" qa_sut_seal "$TRANS_REPO" "$ATTR_CFG" > "${OUT_DIR}/seal_${rt}_attr_cfg_deny.out" 2> "${OUT_DIR}/seal_${rt}_attr_cfg_deny.err"
  QA_SEAL_RUNTIME="$rt" qa_sut_seal "$TRANS_REPO" "$UNLOCKED_CFG" > "${OUT_DIR}/seal_${rt}_attr_cfg_ok.out" 2> "${OUT_DIR}/seal_${rt}_attr_cfg_ok.err"

  for idx in 0 1 2 3 4 5 6 7 8; do
    val="$(cat "${IN_DIR}/red_${idx}.txt"; printf 'x')"
    val="${val%x}"
    QA_SEAL_RUNTIME="$rt" qa_redact_secrets "$val" > "${OUT_DIR}/red_${rt}_${idx}.out" 2> "${OUT_DIR}/red_${rt}_${idx}.err"
  done

  QA_SEAL_RUNTIME="$rt" qa_gate0_firewall "$ENV_UNI" > "${OUT_DIR}/fw_${rt}_uni.out" 2> "${OUT_DIR}/fw_${rt}_uni.err"
  QA_SEAL_RUNTIME="$rt" qa_gate0_firewall "$ENV_SAFE" > "${OUT_DIR}/fw_${rt}_safe.out" 2> "${OUT_DIR}/fw_${rt}_safe.err"

  ( cd "$OUT_DIR" && QA_SEAL_RUNTIME="$rt" qa_write_context_digest "$DIG_REPO" "${OUT_DIR}/wl_${rt}_long" "release" "v1.7.2" "" "$g_long" 24000 ) > "${OUT_DIR}/dig_${rt}_long.out" 2> "${OUT_DIR}/dig_${rt}_long.err"
  ( cd "$OUT_DIR" && QA_SEAL_RUNTIME="$rt" qa_write_context_digest "$DIG_REPO" "${OUT_DIR}/wl_${rt}_short" "release" "v1.7.2" "" "$g_short" 24000 ) > "${OUT_DIR}/dig_${rt}_short.out" 2> "${OUT_DIR}/dig_${rt}_short.err"
  ( cd "$OUT_DIR" && QA_SEAL_RUNTIME="$rt" qa_write_context_digest "$DIG_REPO" "${OUT_DIR}/wl_${rt}_exact3000" "release" "v1.7.2" "" "$g_exact3000" 24000 ) > "${OUT_DIR}/dig_${rt}_exact3000.out" 2> "${OUT_DIR}/dig_${rt}_exact3000.err"
done

# F002 & F003 Pure-POSIX BSD-sed trailing-newline simulator subshell
(
  sed() {
    local _in
    _in="$(mktemp "${TMPDIR:-/tmp}/bsd-sed-XXXXXX")"
    cat > "$_in"
    if [ -s "$_in" ] && [ -n "$(tail -c 1 "$_in")" ]; then
      printf '\n' >> "$_in"
    fi
    command sed "$@" < "$_in"
    local _rc=$?
    rm -f "$_in"
    return $_rc
  }
  ( cd "$OUT_DIR" && QA_SEAL_RUNTIME=posix qa_write_context_digest "$DIG_REPO" "${OUT_DIR}/wl_bsdsed_short" "release" "v1.7.2" "" "$g_short" 24000 ) > "${OUT_DIR}/dig_bsdsed_short.out" 2> "${OUT_DIR}/dig_bsdsed_short.err"
  ( cd "$OUT_DIR" && QA_SEAL_RUNTIME=posix qa_write_context_digest "$DIG_REPO" "${OUT_DIR}/wl_bsdsed_exact3000" "release" "v1.7.2" "" "$g_exact3000" 24000 ) > "${OUT_DIR}/dig_bsdsed_exact3000.out" 2> "${OUT_DIR}/dig_bsdsed_exact3000.err"
  ( cd "$OUT_DIR" && QA_SEAL_RUNTIME=posix qa_write_context_digest "$DIG_REPO" "${OUT_DIR}/wl_bsdsed_long" "release" "v1.7.2" "" "$g_long" 24000 ) > "${OUT_DIR}/dig_bsdsed_long.out" 2> "${OUT_DIR}/dig_bsdsed_long.err"
  for idx in 0 1 2 3 4 5 6 7 8; do
    val="$(cat "${IN_DIR}/red_${idx}.txt"; printf 'x')"
    val="${val%x}"
    QA_SEAL_RUNTIME=posix qa_redact_secrets "$val" > "${OUT_DIR}/red_bsdsed_${idx}.out" 2> "${OUT_DIR}/red_bsdsed_${idx}.err"
  done
)
'@
                [System.IO.File]::WriteAllText($qa172Sh, ($qa172ShBody -replace "`r`n", "`n") + "`n", $Utf8NoBom)
                & $gitBash (ConvertTo-BashPath -HostPath $qa172Sh -BashExe $gitBash) `
                    (ConvertTo-BashPath -HostPath $qaLibFullSh -BashExe $gitBash) `
                    (ConvertTo-BashPath -HostPath $qa172TransRepo -BashExe $gitBash) `
                    (ConvertTo-BashPath -HostPath $qa172LockedFile -BashExe $gitBash) `
                    (ConvertTo-BashPath -HostPath $qa172SharedFile -BashExe $gitBash) `
                    (ConvertTo-BashPath -HostPath $qa172FtGit -BashExe $gitBash) `
                    (ConvertTo-BashPath -HostPath $qa172FtGlob -BashExe $gitBash) `
                    (ConvertTo-BashPath -HostPath $qa172FtNg -BashExe $gitBash) `
                    (ConvertTo-BashPath -HostPath $qa172EnvUniDir -BashExe $gitBash) `
                    (ConvertTo-BashPath -HostPath $qa172EnvSafeDir -BashExe $gitBash) `
                    (ConvertTo-BashPath -HostPath $qa005Repo -BashExe $gitBash) `
                    (ConvertTo-BashPath -HostPath $qa172InDir -BashExe $gitBash) `
                    (ConvertTo-BashPath -HostPath $qa172OutDir -BashExe $gitBash) `
                    (ConvertTo-BashPath -HostPath $qa172AttrInside -BashExe $gitBash) `
                    (ConvertTo-BashPath -HostPath $qa172AttrCfg -BashExe $gitBash) `
                    (ConvertTo-BashPath -HostPath $qa172AttrNoSuch -BashExe $gitBash) `
                    (ConvertTo-BashPath -HostPath $qa172UnlockedCfg -BashExe $gitBash)
                Assert-Equal $LASTEXITCODE 0 "v1.7.2(QA 5-Runtime Bash Parity): batch probe exited 0"

                foreach ($errF in @(Get-ChildItem -LiteralPath $qa172OutDir -Filter '*.err' -File)) {
                    $errLen = $errF.Length
                    $errPreview = if ($errLen -gt 0) { [System.IO.File]::ReadAllText($errF.FullName, $Utf8NoBom) } else { '' }
                    Assert-Equal $errLen 0 "v1.7.2(QA Parity Zero-Stderr): $($errF.Name) must be 0 bytes (got $errLen B: $errPreview)"
                }

                Assert-Equal ([System.IO.File]::ReadAllText((Join-Path $qa172OutDir 'posix_hash_attr_inside.out'), $Utf8NoBom)) 'UNREADABLE' "v1.7.2(F001 POSIX): _qa_sha256_file_posix returns UNREADABLE for attribute-denied inside.txt"
                if ($IsWinHost) {
                    Assert-Equal ([System.IO.File]::ReadAllText((Join-Path $qa172OutDir 'posix_hash_attr_nosuch.out'), $Utf8NoBom)) 'MISSING' "v1.7.2(F001 POSIX): _qa_sha256_file_posix returns MISSING for attr_deny_parent/no_such.txt"
                }

                $sealParityMap = [ordered]@{
                    'locked'        = $psSealLockedStandalone
                    'shared'        = $psSealSharedStandalone
                    'ft_git_glob'   = $psSealFtGitGlob
                    'ft_ng'         = $psSealFtNg
                    'attr_all'      = $psSealAttrAll
                    'attr_in'       = $psSealAttrIn
                    'attr_no'       = $psSealAttrNo
                    'attr_cfg_deny' = $psSealAttrCfgDeny
                    'attr_cfg_ok'   = $psSealAttrCfgOk
                }
                foreach ($rt in @('python', 'node', 'posix')) {
                    foreach ($skKey in $sealParityMap.Keys) {
                        $bSeal = ([System.IO.File]::ReadAllText((Join-Path $qa172OutDir "seal_${rt}_${skKey}.out"), $Utf8NoBom)).Trim()
                        Assert-Equal $bSeal $sealParityMap[$skKey] "v1.7.2(QA-001/002/F001 Parity $rt/$skKey): Bash qa_sut_seal matches PS Get-QaSutSeal ($($sealParityMap[$skKey]))"
                    }
                    for ($ri7 = 0; $ri7 -lt $qa172RedCases.Count; $ri7++) {
                        $bRed = [System.IO.File]::ReadAllText((Join-Path $qa172OutDir "red_${rt}_${ri7}.out"), $Utf8NoBom)
                        Assert-Equal $bRed $qa172RedCases[$ri7].exp "v1.7.2(QA-005/F003 Parity $rt/$($qa172RedCases[$ri7].id)): qa_redact_secrets matches Protect-QaSecrets"
                    }
                    $bFwUniRaw = ([System.IO.File]::ReadAllText((Join-Path $qa172OutDir "fw_${rt}_uni.out"), $Utf8NoBom)).Trim()
                    $bFwUniObj = $bFwUniRaw | ConvertFrom-Json
                    Assert-True (($bFwUniObj.status -eq 'BLOCKED') -and $bFwUniObj.remote_uri_blocked -and (@($bFwUniObj.findings | Where-Object { $_.rule -eq 'live_credential_detected' }).Count -ge 1) -and $bFwUniRaw.Contains('[REDACTED]') -and (-not $bFwUniRaw.Contains($sk172))) "v1.7.2(QA-005 Parity $rt/env_uni): qa_gate0_firewall BLOCKED & redacted with 0 leak"
                    $bFwSafeRaw = ([System.IO.File]::ReadAllText((Join-Path $qa172OutDir "fw_${rt}_safe.out"), $Utf8NoBom)).Trim()
                    $bFwSafeObj = $bFwSafeRaw | ConvertFrom-Json
                    Assert-True (($bFwSafeObj.status -eq 'PASS') -and (-not $bFwSafeObj.remote_uri_blocked) -and (@($bFwSafeObj.findings).Count -eq 0)) "v1.7.2(QA-005 Parity $rt/env_safe): qa_gate0_firewall PASS with 0 findings"

                    $bDigLongObj = ([System.IO.File]::ReadAllText((Join-Path $qa172OutDir "dig_${rt}_long.out"), $Utf8NoBom)).Trim() | ConvertFrom-Json
                    $bDigShortObj = ([System.IO.File]::ReadAllText((Join-Path $qa172OutDir "dig_${rt}_short.out"), $Utf8NoBom)).Trim() | ConvertFrom-Json
                    $bDigExactObj = ([System.IO.File]::ReadAllText((Join-Path $qa172OutDir "dig_${rt}_exact3000.out"), $Utf8NoBom)).Trim() | ConvertFrom-Json
                    Assert-FileUtf8NoBomLf -LiteralPath $bDigLongObj.digest_path -Context "v1.7.2(QA-004 Bash $rt/long)"
                    Assert-FileUtf8NoBomLf -LiteralPath $bDigShortObj.digest_path -Context "v1.7.2(QA-004 Bash $rt/short)"
                    Assert-FileUtf8NoBomLf -LiteralPath $bDigExactObj.digest_path -Context "v1.7.2(F002 Bash $rt/exact3000)"
                    Assert-Equal ([System.BitConverter]::ToString([System.IO.File]::ReadAllBytes($bDigLongObj.digest_path))) ([System.BitConverter]::ToString($digLongPsBytes)) "v1.7.2(QA-004 Parity $rt/long): Bash qa-context-digest.md matches PS byte-for-byte"
                    Assert-Equal ([System.BitConverter]::ToString([System.IO.File]::ReadAllBytes($bDigShortObj.digest_path))) ([System.BitConverter]::ToString($digShortPsBytes)) "v1.7.2(QA-004 Parity $rt/short): Bash qa-context-digest.md matches PS byte-for-byte"
                    Assert-Equal ([System.BitConverter]::ToString([System.IO.File]::ReadAllBytes($bDigExactObj.digest_path))) ([System.BitConverter]::ToString($digExact3000PsBytes)) "v1.7.2(F002 Parity $rt/exact3000): Bash qa-context-digest.md matches PS byte-for-byte"
                }

                # F002 & F003 BSD-sed shim parity assertions
                $bsdDigMap = [ordered]@{
                    'short'     = $digShortPsBytes
                    'exact3000' = $digExact3000PsBytes
                    'long'      = $digLongPsBytes
                }
                foreach ($bk in $bsdDigMap.Keys) {
                    $bBsdDigObj = ([System.IO.File]::ReadAllText((Join-Path $qa172OutDir "dig_bsdsed_${bk}.out"), $Utf8NoBom)).Trim() | ConvertFrom-Json
                    Assert-FileUtf8NoBomLf -LiteralPath $bBsdDigObj.digest_path -Context "v1.7.2(F002 BSD-sed/$bk)"
                    Assert-Equal ([System.BitConverter]::ToString([System.IO.File]::ReadAllBytes($bBsdDigObj.digest_path))) ([System.BitConverter]::ToString($bsdDigMap[$bk])) "v1.7.2(F002 BSD-sed/$bk): Pure-POSIX BSD-sed qa-context-digest.md matches PS byte-for-byte"
                }
                for ($ri7 = 0; $ri7 -lt $qa172RedCases.Count; $ri7++) {
                    $bBsdRed = [System.IO.File]::ReadAllText((Join-Path $qa172OutDir "red_bsdsed_${ri7}.out"), $Utf8NoBom)
                    Assert-Equal $bBsdRed $qa172RedCases[$ri7].exp "v1.7.2(F003 BSD-sed/$($qa172RedCases[$ri7].id)): Pure-POSIX BSD-sed qa_redact_secrets matches Protect-QaSecrets byte-for-byte"
                }
            }
        } finally {
            foreach ($fsH in $qa172Streams) {
                if ($null -ne $fsH) {
                    try { $fsH.Dispose() } catch {}
                }
            }
            foreach ($cf in $qa172ChmodFiles) {
                if (-not [string]::IsNullOrWhiteSpace($cf) -and (Test-Path -LiteralPath $cf)) {
                    try { & chmod 644 $cf 2>$null } catch {}
                }
            }
            foreach ($dDenied in $qa172AclDirs) {
                if (-not [string]::IsNullOrWhiteSpace($dDenied) -and (Test-Path -LiteralPath $dDenied)) {
                    $prevClEap = $ErrorActionPreference
                    $ErrorActionPreference = 'Continue'
                    try {
                        if ($IsWinHost) {
                            & icacls $dDenied /remove:d $qa172AclUser 2>&1 | Out-Null
                        } else {
                            & chmod 755 $dDenied 2>&1 | Out-Null
                        }
                    } finally { $ErrorActionPreference = $prevClEap }
                }
            }
            foreach ($jp7 in $qa172Juncs) {
                if (-not [string]::IsNullOrWhiteSpace($jp7) -and (Test-Path -LiteralPath $jp7)) {
                    try { [System.IO.Directory]::Delete($jp7, $false) } catch { try { [System.IO.File]::Delete($jp7) } catch {} }
                }
            }
        }

    } finally {
        foreach ($jPath in @($qa003SubJunc, $qa003TopJunc)) {
            if (-not [string]::IsNullOrWhiteSpace($jPath) -and (Test-Path -LiteralPath $jPath)) {
                try { [System.IO.Directory]::Delete($jPath, $false) } catch { try { [System.IO.File]::Delete($jPath) } catch {} }
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($qa003TopFileSym) -and (Test-Path -LiteralPath $qa003TopFileSym)) {
            try { [System.IO.File]::Delete($qa003TopFileSym) } catch {}
        }
        if (-not [string]::IsNullOrWhiteSpace($qaWlDir) -and (Test-Path -LiteralPath $qaWlDir)) {
            try { [void](Remove-QaWorkloadDir -Path $qaWlDir) } catch {}
        }
        if (Test-Path -LiteralPath $qaWtLinked) {
            try { Invoke-GitQuiet @('-C', $qaWtMain, 'worktree', 'remove', '--force', $qaWtLinked) } catch {}
        }
    }

    # ------------------------------------------------------------------
    # AUD-031 + NEW-006: Static AST / Syntax Validation of Markdown Fenced PowerShell & Bash/Sh Blocks across ALL 15 SKILL.md + references/*.md
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] AUD-031+NEW-006: Static AST/syntax validation of fenced PowerShell & Bash/Sh blocks in all 15 SKILL.md + references/*.md ==="
    $refMdFiles = @(
        Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'skills') -Recurse -Filter 'SKILL.md' -File
        Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'addons') -Recurse -Filter 'SKILL.md' -File
        Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'skills') -Recurse -Filter '*.md' -File | Where-Object { $_.Directory.Name -eq 'references' }
        Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'addons') -Recurse -Filter '*.md' -File | Where-Object { $_.Directory.Name -eq 'references' }
    ) | Sort-Object FullName -Unique
    Assert-True ($refMdFiles.Count -ge 22) "NEW-006(AST): expected >= 22 SKILL.md + references/*.md files (found $($refMdFiles.Count))"
    $psBlockCount = 0
    $bashBlockCount = 0
    $shAstBatchDir = Join-Path $TempRoot 'ast_sh_batch_ps'
    [void][System.IO.Directory]::CreateDirectory($shAstBatchDir)
    foreach ($rmf in $refMdFiles) {
        $rmfTxt = [System.IO.File]::ReadAllText($rmf.FullName, $Utf8NoBom)
        $psMatches = [regex]::Matches($rmfTxt, '(?ms)^([ \t]*)```powershell\r?\n(.*?)^\1```[ \t]*\r?$')
        $pIdx = 0
        foreach ($pm in $psMatches) {
            $pIdx++
            $psBlockCount++
            $indent = $pm.Groups[1].Value
            $code = $pm.Groups[2].Value
            if ($indent.Length -gt 0) {
                $code = [regex]::Replace($code, "(?m)^$([regex]::Escape($indent))", '')
            }
            $astTokens = $null
            $astErrors = $null
            [void][System.Management.Automation.Language.Parser]::ParseInput($code, [ref]$astTokens, [ref]$astErrors)
            Assert-Equal $astErrors.Count 0 "AUD-031(AST): $($rmf.Name) PowerShell block #$pIdx has parse errors: $(($astErrors | ForEach-Object { $_.Message }) -join '; ')"
        }
        if ($useBash) {
            $shMatches = [regex]::Matches($rmfTxt, '(?ms)^([ \t]*)```(?:bash|sh)\r?\n(.*?)^\1```[ \t]*\r?$')
            $sIdx = 0
            foreach ($sm in $shMatches) {
                $sIdx++
                $bashBlockCount++
                $indent = $sm.Groups[1].Value
                $code = $sm.Groups[2].Value
                if ($indent.Length -gt 0) {
                    $code = [regex]::Replace($code, "(?m)^$([regex]::Escape($indent))", '')
                }
                $tmpSh = Join-Path $shAstBatchDir ("ast_${bashBlockCount}_${sIdx}_" + [System.IO.Path]::GetFileNameWithoutExtension($rmf.Name) + '.sh')
                [System.IO.File]::WriteAllText($tmpSh, ($code -replace "`r`n", "`n"), $Utf8NoBom)
            }
        }
    }
    if ($useBash -and $bashBlockCount -gt 0) {
        $shAstBatchUnix = ConvertTo-BashPath -HostPath $shAstBatchDir -BashExe $gitBash
        $shAstRunner = Join-Path $TempRoot 'run_ast_sh_batch.sh'
        [System.IO.File]::WriteAllText($shAstRunner, "#!/usr/bin/env bash`nset -euo pipefail`nfor f in `"`$1`"/*.sh; do bash -n `"`$f`"; done`n", $Utf8NoBom)
        $shAstRunnerUnix = ConvertTo-BashPath -HostPath $shAstRunner -BashExe $gitBash
        & $gitBash $shAstRunnerUnix $shAstBatchUnix
        Assert-True ($LASTEXITCODE -eq 0) "NEW-006(bash -n): batch syntax check failed across SKILL.md + references/*.md fenced bash/sh blocks"
    }
    Assert-True ($psBlockCount -ge 20) "NEW-006(AST): expected >= 20 fenced PowerShell blocks across SKILL.md + references/*.md (checked $psBlockCount)"
    if ($useBash) {
        Assert-True ($bashBlockCount -ge 30) "NEW-006(bash -n): expected >= 30 fenced Bash/Sh blocks across SKILL.md + references/*.md (checked $bashBlockCount)"
    }

    # ------------------------------------------------------------------
    # AUD-031: Optional Live graphify CLI Smoke Test (graceful skip when absent)
    # ------------------------------------------------------------------
    $graphifyCmd = Get-Command graphify -ErrorAction SilentlyContinue
    if ($null -ne $graphifyCmd) {
        Write-Host "=== [PS1] AUD-031: Optional live graphify CLI smoke test ($($graphifyCmd.Source)) ==="
        $gLiveDir = Join-Path $TempRoot 'graphify_live_smoke'
        [void][System.IO.Directory]::CreateDirectory((Join-Path $gLiveDir 'src'))
        [void][System.IO.Directory]::CreateDirectory((Join-Path $gLiveDir 'specs\001-live'))
        [System.IO.File]::WriteAllText((Join-Path $gLiveDir 'src\math_util.py'), "def add(a, b):`n    return a + b`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $gLiveDir 'src\app.py'), "from math_util import add`ndef run():`n    return add(1, 2)`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $gLiveDir 'specs\001-live\tasks.md'), "## Phase 1`n- [ ] T001 Update ``src/math_util.py```n", $Utf8NoBom)
        Push-Location -LiteralPath $gLiveDir
        try {
            & $graphifyCmd.Source extract . --code-only | Out-Null
            Assert-True ($LASTEXITCODE -eq 0) "AUD-031(graphify live): graphify extract . --code-only succeeded"
            $liveGraphJson = Join-Path $gLiveDir 'graphify-out\graph.json'
            Assert-True (Test-Path -LiteralPath $liveGraphJson -PathType Leaf) "AUD-031(graphify live): graphify-out/graph.json generated"
            $liveScout = Invoke-SpecKitGraphLocalScout -GraphPath $liveGraphJson -RepoRoot $gLiveDir -Query 'add math'
            Assert-True ($liveScout.backend -eq 'local_graph_json' -and $liveScout.code_node_count -ge 2) "AUD-031(graphify live): local_scout parsed live graphify AST (code_node_count=$($liveScout.code_node_count))"
            $liveImpact = Invoke-SpecKitGraphLocalImpact -GraphPath $liveGraphJson -TasksPath 'specs/001-live/tasks.md' -RepoRoot $gLiveDir
            Assert-True ($liveImpact.target_files -contains 'src/math_util.py') "AUD-031(graphify live): local_impact resolved target src/math_util.py against live graph.json"
        } finally { Pop-Location }
    } else {
        Write-Host "[INFO] Skipping live graphify CLI smoke test (graphify not on PATH)."
    }

    # Run Git Bash suite (honoring -SkipBash and dynamic Git Bash discovery, AUD-009)
    if ($useBash) {
        Write-Host "=== Running Git Bash test suite (tests/verify_bash.sh) ==="
        $bashTestUnix = ConvertTo-BashPath -HostPath (Join-Path $RepoRoot 'tests\verify_bash.sh') -BashExe $gitBash
        & $gitBash -lc "'$bashTestUnix'"
        Assert-True ($LASTEXITCODE -eq 0) "Bash verification suite failed with exit code $LASTEXITCODE"
    }

    # Validate repo root, addons/speckit-graph, temp speckit-bridge, and temp speckit-graph via dynamic agy CLI (AUD-009)
    $agyExe = Resolve-AgyCliPath -ExplicitPath $AgyPath
    if (-not [string]::IsNullOrWhiteSpace($agyExe)) {
        Write-Host "=== Running agy plugin validate --strict ($agyExe) ==="
        & $agyExe plugin validate --strict $RepoRoot
        Assert-True ($LASTEXITCODE -eq 0) "agy plugin validate --strict failed on repo root"
        & $agyExe plugin validate --strict (Join-Path $RepoRoot 'addons\speckit-graph')
        Assert-True ($LASTEXITCODE -eq 0) "agy plugin validate --strict failed on addons\speckit-graph"
        & $agyExe plugin validate --strict (Join-Path $psInstAddon 'plugins\speckit-bridge')
        Assert-True ($LASTEXITCODE -eq 0) "agy plugin validate --strict failed on temp speckit-bridge"
        & $agyExe plugin validate --strict (Join-Path $gInstBase 'cfg[v1.6]\plugins\speckit-graph')
        Assert-True ($LASTEXITCODE -eq 0) "agy plugin validate --strict failed on temp speckit-graph"
        & $agyExe plugin validate --strict (Join-Path $spBrDir 'my cfg[v1.6]\plugins\speckit-graph')
        Assert-True ($LASTEXITCODE -eq 0) "agy plugin validate --strict failed on space+bracket speckit-graph"
        & $agyExe plugin validate --strict (Join-Path $tempHomeCfg 'plugins\speckit-graph')
        Assert-True ($LASTEXITCODE -eq 0) "agy plugin validate --strict failed on temp HOME speckit-graph"
    } else {
        Write-Host "[WARN] Skipping agy validate (agy CLI not found)"
    }

    Write-Host "`nALL SPECKIT PLUS v1.7.2 VERIFICATION CHECKS PASSED!"
} finally {
    if (Test-Path -LiteralPath $TempRoot) {
        Get-ChildItem -LiteralPath $TempRoot -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
            try {
                if (($_.Attributes -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
                    $_.Attributes = $_.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly)
                }
            } catch {}
        }
    }
    Remove-Item -LiteralPath $TempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
