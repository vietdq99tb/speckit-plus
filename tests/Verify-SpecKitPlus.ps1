[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSVersion.Major -eq 5 -and -not (Get-Command Get-FileHash -ErrorAction SilentlyContinue)) {
    Import-Module (Join-Path $PSHOME 'Modules\Microsoft.PowerShell.Utility\Microsoft.PowerShell.Utility.psd1') -ErrorAction SilentlyContinue
}
$RepoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$OrchPath = Join-Path $RepoRoot 'skills\speckit-team-implement\references\teamwork-orchestration.md'
$AutoProtoPath = Join-Path $RepoRoot 'skills\speckit-autoloop\references\autoloop-protocol.md'
$GraphProtoPath = Join-Path $RepoRoot 'addons\speckit-graph\skills\speckit-graph\references\graph-protocol.md'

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
foreach ($fnName in @('Resolve-SpecKitGraphMode', 'Invoke-SpecKitGraphLocalScout', 'Invoke-SpecKitGraphLocalImpact', 'Update-SpecKitGraphTasks', 'Invoke-SpecKitGraphHooks')) {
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
    Assert-True ($convergeMd -match 'Mandatory Pre-Write Open `- \[ \]` Deduplication' -and $convergeMd -match 'open_tasks_pending') "R4: speckit-converge SKILL.md defines pre-write deduplication and open_tasks_pending"
    Assert-True ($convergeMd -match 'Do \*\*NOT\*\* report `converged`') "R4: speckit-converge forbids reporting converged on open_tasks_pending"
    Assert-True ($convergeMd -match '/speckit-implement.*`/speckit-team-implement`') "R4: speckit-converge recommends both /speckit-implement and /speckit-team-implement"
    Assert-True ($convergeMd -match 'completing the appended tasks is the\r?\n\s*job of `/speckit-implement` or `/speckit-team-implement`') "R4: speckit-converge Operating Constraints align with dual implementation commands"

    # v1.3.2 R5 assertions: preserve Feature A's feature_directory & append Feature B's entry on brief reuse
    Assert-True ($agentsMd -match 'strict precedence order' -and $agentsMd -match 'never overwrite Feature A') "v1.3.2 R5: AGENTS.md prioritizes exact path/feature matches and forbids overwriting Feature A's feature_directory"
    Assert-True ($agentsMd -match 'append a new dedicated entry' -and $agentsMd -match '"file": "<SPECIFY_FEATURE_DIRECTORY>/discussion\.md"') "v1.3.2 R5: AGENTS.md appends dedicated index.json entry for Feature B"
    Assert-True ($discussMd -match 'preserves the original feature' -and $discussMd -match '<SPECIFY_FEATURE_DIRECTORY>/discussion\.md') "v1.3.2 R5: speckit-discuss SKILL.md documents brief reuse preservation"
    Assert-True ($councilMd -match 'preserves any original feature' -and $councilMd -match '<SPECIFY_FEATURE_DIRECTORY>/discussion\.md') "v1.3.2 R5: speckit-council SKILL.md documents brief reuse preservation"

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
    # R5: GIT|NONE full-file SHA-256, cache exclusion, PS1 vs Bash parity
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] R5: GIT|NONE snapshot, exclusions, PS1/Bash parity, reviewer env ==="
    $gitBash = 'C:\Program Files\Git\bin\bash.exe'
    Assert-True (Test-Path -LiteralPath $gitBash) "Git Bash must exist at $gitBash"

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

        # Add excluded cache/runtime dirs and files -> snapshot MUST NOT change
        foreach ($sub in @('__pycache__', 'src\__pycache__', '.pytest_cache\v\cache', '.mypy_cache\3.14', '.ruff_cache\0.1', 'node_modules\pkg', '.venv', 'venv', '.specify\.worktrees\w1')) {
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

        $psSnap3 = Get-WaveReviewSnapshot -TasksPath 'specs/001/tasks.md' -WaveFiles @('src/app.py')
        Assert-Equal $psSnap3 $psSnap2 "R5(PS1): excluded cache/runtime files do not alter GIT|NONE snapshot"

        # Compare PS1 output vs Bash output on the exact same directory!
        $bashBlockMatch = [regex]::Matches($orchText, '(?s)```bash\r?\n(.*?)```') | Where-Object { $_.Groups[1].Value -match 'wave_review_snapshot\(\)' } | Select-Object -First 1
        Assert-True ($null -ne $bashBlockMatch) "R5: could not find wave_review_snapshot bash block in teamwork-orchestration.md"
        $bashBlock = $bashBlockMatch.Groups[1].Value
        $bashSnapScript = Join-Path $TempRoot 'run_snap.sh'
        $bashScriptBody = (($bashBlock + "`nwave_review_snapshot `"`$`@`"`n") -replace "`r`n", "`n")
        [System.IO.File]::WriteAllText($bashSnapScript, $bashScriptBody, $Utf8NoBom)
        $bashSnapScriptUnix = (& $gitBash -lc "cygpath -u '$($bashSnapScript -replace "'", "'\''")'").Trim()
        $bashSnapOut = ((& $gitBash -lc "'$bashSnapScriptUnix' '' 'specs/001/tasks.md' 'src/app.py'") -join "`n")
        Assert-Equal $bashSnapOut $psSnap3 "R5: PS1 and Bash GIT|NONE snapshots match 100%"

        $psExcl = Get-WaveReviewSnapshot -TasksPath 'specs/001/tasks.md' -WaveFiles @('src/app.py') -ExcludeTasks
        $bashExcl = ((& $gitBash -lc "'$bashSnapScriptUnix' --exclude-tasks '' 'specs/001/tasks.md' 'src/app.py'") -join "`n")
        Assert-Equal $bashExcl $psExcl "R5: PS1 and Bash --exclude-tasks GIT|NONE snapshots match 100%"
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
    $autoWsScript = Join-Path $TempRoot 'run_autoloop_ws.sh'
    [System.IO.File]::WriteAllText($autoWsScript, (($autoWsBash + "`nautoloop_workspace_status `"`$`@`"`n") -replace "`r`n", "`n"), $Utf8NoBom)
    $autoWsScriptUnix = (& $gitBash -lc "cygpath -u '$($autoWsScript -replace "'", "'\''")'").Trim()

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
        $autoGitUnix = (& $gitBash -lc "cygpath -u '$($autoGitDir -replace "'", "'\''")'").Trim()
        $bashWsJson = ((& $gitBash -lc "'$autoWsScriptUnix' 'specs/001/tasks.md' '$autoGitUnix'") -join "`n") | ConvertFrom-Json
        Assert-Equal $bashWsJson.code_fingerprint $ws3.code_fingerprint "v1.4.0(Git): PS1 and Bash code_fingerprint match 100%"
        Assert-Equal $bashWsJson.tasks_sha256 $ws3.tasks_sha256 "v1.5.1(Git): PS1 and Bash tasks_sha256 match 100%"
        Assert-Equal $bashWsJson.checklists_sha256 $ws3.checklists_sha256 "v1.5.1(Git): PS1 and Bash checklists_sha256 match 100%"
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
    $autoNgUnix = (& $gitBash -lc "cygpath -u '$($autoNgDir -replace "'", "'\''")'").Trim()
    $bashNgJson = ((& $gitBash -lc "'$autoWsScriptUnix' 'specs/001/tasks.md' '$autoNgUnix'") -join "`n") | ConvertFrom-Json
    Assert-Equal $bashNgJson.code_fingerprint $ng3.code_fingerprint "v1.4.0(Non-Git): PS1 and Bash code_fingerprint match 100%"
    Assert-Equal $ng3.checklists_sha256 'NONE' "v1.5.1(Non-Git): absent checklists dir yields checklists_sha256=NONE"
    Assert-Equal $bashNgJson.checklists_sha256 'NONE' "v1.5.1(Non-Git): PS1 and Bash checklists_sha256 match (NONE)"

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

    # 7. Circuit Breaker 3: repeated_findings_oscillation (identical finding_signatures across 2 consecutive passes)
    $stCb3 = Join-Path $TempRoot 'autoloop_cb3.json'
    Initialize-AutoloopState -StatePath $stCb3 -FeatureDir 'specs/005-cb3' -TasksFile 'specs/005-cb3/tasks.md' -MaxIterations 5 | Out-Null
    $decCb3a = Step-AutoloopState -StatePath $stCb3 -ConvergeOutcome 'tasks_appended' -OpenBefore @('T001') -OpenAfterImplement @() -OpenAfterConverge @('T002') -CodeFingerprintBefore 'fp1' -CodeFingerprintAfter 'fp2' -FindingSignatures @('missing|HIGH|FR-009')
    Assert-Equal $decCb3a 'continue' "v1.4.0: CB3 pass 1 continues"
    $decCb3b = Step-AutoloopState -StatePath $stCb3 -ConvergeOutcome 'tasks_appended' -OpenBefore @('T002') -OpenAfterImplement @() -OpenAfterConverge @('T003') -CodeFingerprintBefore 'fp2' -CodeFingerprintAfter 'fp3' -FindingSignatures @('missing|HIGH|FR-009')
    Assert-Equal $decCb3b 'halt:repeated_findings_oscillation' "v1.4.0: CB3 halts on repeated identical finding_signatures"

    # 8. Circuit Breaker 4: max_iterations_reached + resume with higher MaxIterations
    $stCb4 = Join-Path $TempRoot 'autoloop_cb4.json'
    Initialize-AutoloopState -StatePath $stCb4 -FeatureDir 'specs/006-cb4' -TasksFile 'specs/006-cb4/tasks.md' -MaxIterations 2 | Out-Null
    Assert-Equal (Step-AutoloopState -StatePath $stCb4 -ConvergeOutcome 'tasks_appended' -OpenBefore @('T001') -OpenAfterImplement @() -OpenAfterConverge @('T002') -CodeFingerprintBefore 'fp1' -CodeFingerprintAfter 'fp2' -FindingSignatures @('missing|HIGH|FR-001')) 'continue' "v1.4.0: CB4 iter 1 continues"
    Assert-Equal (Step-AutoloopState -StatePath $stCb4 -ConvergeOutcome 'tasks_appended' -OpenBefore @('T002') -OpenAfterImplement @() -OpenAfterConverge @('T003') -CodeFingerprintBefore 'fp2' -CodeFingerprintAfter 'fp3' -FindingSignatures @('partial|MEDIUM|FR-002')) 'halt:max_iterations_reached' "v1.4.0: CB4 halts when current_iteration == max_iterations"
    $resumedCb4 = Initialize-AutoloopState -StatePath $stCb4 -FeatureDir 'specs/006-cb4' -TasksFile 'specs/006-cb4/tasks.md' -MaxIterations 4
    Assert-Equal $resumedCb4.current_iteration 3 "v1.4.0: resuming from max_iterations_reached with higher limit advances to iteration 3"

    # 9. Cross-feature active-state protection
    $threwOther = $false
    try {
        Initialize-AutoloopState -StatePath $stCb4 -FeatureDir 'specs/999-other' -TasksFile 'specs/999-other/tasks.md' | Out-Null
    } catch { $threwOther = ($_.Exception.Message -match 'ACTIVE_OTHER_FEATURE') }
    Assert-True $threwOther "v1.4.0: active running state for another feature throws unless -Reset is passed"

    # ------------------------------------------------------------------
    # v1.5.0: Upstream Spec Kit v1.5.0 sync, BOM tolerance & bracketed paths
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] v1.5.0: Core skills sync, BOM tolerance & bracketed-path tests ==="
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
        Assert-True ($csText -match 'author:\s*"github-spec-kit"' -and $csText -match ([regex]::Escape($cs.Source)) -and $csText -match 'version:\s*"1\.5\.0"') "v1.5.0(#5456): $($cs.Name) has metadata.version 1.5.0 provenance"
        Assert-True ($csText -match '--script py' -and $csText -match ([regex]::Escape(".specify/scripts/python/$($cs.PyScript)"))) "v1.5.0: $($cs.Name) supports --script py ($($cs.PyScript))"
        Assert-True ($csText -match 'Windows PowerShell 5\.1') "v1.5.0(#5788): $($cs.Name) documents PowerShell 5.1 deprecation / pwsh guidance"
    }

    $checklistMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-checklist\SKILL.md'), $Utf8NoBom)
    Assert-True ($checklistMd -match 'check-prerequisites\.ps1 -Json -RequireSpec -Template checklist-template') "v1.5.0(#5785): speckit-checklist PS requires spec"
    Assert-True ($checklistMd -match 'check-prerequisites\.sh --json --require-spec --template checklist-template') "v1.5.0(#5785): speckit-checklist Bash requires spec"
    Assert-True ($checklistMd -match 'check_prerequisites\.py --json --require-spec --template checklist-template') "v1.5.0(#5785): speckit-checklist Python requires spec"
    Assert-True ($checklistMd -match '(?m)^   - plan\.md: Technical details, dependencies$' -and $checklistMd -notmatch 'plan\.md \(if exists\)') "v1.5.0(#5785): speckit-checklist loads plan.md unconditionally"

    $tasksMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-tasks\SKILL.md'), $Utf8NoBom)
    Assert-True ($tasksMd -match 'Extract entities and constrained fields, including constraints encoded in field types') "v1.5.0(#5458): speckit-tasks extracts constrained fields"
    Assert-True ($tasksMd -match 'Verify every constrained field has an explicit, resolving citation to `data-model\.md` and its `Entity\.field`') "v1.5.0(#5458): speckit-tasks validates resolving citations"
    Assert-True ($tasksMd -match 'Use citations instead of duplicated constraint prose' -and $tasksMd -notmatch 'quote the constraint verbatim') "v1.5.0(#5458): speckit-tasks uses citation-first constraint rules"

    $analyzeMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-analyze\SKILL.md'), $Utf8NoBom)
    Assert-True ($analyzeMd -match 'DATA_MODEL = FEATURE_DIR/data-model\.md \(optional\)') "v1.5.0(#5458): speckit-analyze declares optional DATA_MODEL"
    Assert-True ($analyzeMd -match 'Constrained-field inventory' -and $analyzeMd -match 'Field citation mapping') "v1.5.0(#5458): speckit-analyze builds constrained-field models"
    Assert-True ($analyzeMd -match 'Constrained-Field Coverage \(when applicable\):') "v1.5.0(#5458): speckit-analyze includes Constrained-Field Coverage report table"
    Assert-True ($analyzeMd -match 'missing/unresolved constrained-field citations \(Coverage\), or contradictory task constraints \(Inconsistency\)') "v1.5.0(#5458): speckit-analyze classifies field drift as HIGH"

    $autoloopSkillMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-autoloop\SKILL.md'), $Utf8NoBom)
    Assert-True ($teamSkillMd -match 'check_prerequisites\.py --json --require-tasks --include-tasks' -and $teamSkillMd -match 'Entity\.field') "v1.5.0: speckit-team-implement supports --script py and data-model.md Entity.field citations"
    Assert-True ($autoloopSkillMd -match 'check_prerequisites\.py --json --require-spec --require-tasks --include-tasks' -and $autoloopSkillMd -match 'Entity\.field' -and $autoloopSkillMd -match 'integration_settings\.<integration>\.script' -and $autoloopSkillMd -match 'DATA_MODEL = FEATURE_DIR/data-model\.md') "v1.5.0: speckit-autoloop supports --script py, integration_settings schema, and data-model.md Entity.field citations"
    Assert-True ($autoloopSkillMd -match 'speckit-implementer' -and $autoloopSkillMd -match 'speckit-converge-auditor' -and $autoloopSkillMd -match 'confirm_required' -and $autoloopSkillMd -match '--fast' -and $autoloopSkillMd -match 'tasks_sha256' -and $autoloopSkillMd -match 'checklists_sha256' -and $autoloopSkillMd -match 'Edge Cases' -and $autoloopSkillMd -match 'contracts/' -and $autoloopSkillMd -match '<gap-type>\|<severity>\|<source-ref>\|<gap-key>' -and $autoloopSkillMd -match 'Non-Dismissal') "v1.5.1: speckit-autoloop defines 3-agent separation, blind confirmation gate, SHA-256 audit guard, full converge coverage, and 4-field finding signatures"

    # Explicit 24,000-byte skill body cap check across all 14 skills (skills/* and addons/*/skills/*)
    $skillMdDirs = @(
        Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'skills') -Directory
        Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'addons') -Directory | ForEach-Object {
            $subSkillsDir = Join-Path $_.FullName 'skills'
            if (Test-Path -LiteralPath $subSkillsDir -PathType Container) {
                Get-ChildItem -LiteralPath $subSkillsDir -Directory
            }
        }
    )
    Assert-Equal $skillMdDirs.Count 14 "v1.6.1: Expected 14 skill directories across skills/ (13) and addons/*/skills/ (1)"
    foreach ($skillDir in $skillMdDirs) {
        $skPath = Join-Path $skillDir.FullName 'SKILL.md'
        $skBytes = [System.IO.File]::ReadAllBytes($skPath)
        Assert-True ($skBytes.Length -lt 24000) "v1.6.1: $($skillDir.Name) total size ($($skBytes.Length) B) must be < 24000 B"
        $skText = $Utf8NoBom.GetString($skBytes)
        $fmMatch = [regex]::Match($skText, '(?s)^---\n.*?\n---\n(.*)$')
        Assert-True $fmMatch.Success "v1.6.1: $($skillDir.Name)/SKILL.md has valid YAML frontmatter"
        $bodyBytes = $Utf8NoBom.GetByteCount($fmMatch.Groups[1].Value)
        Assert-True ($bodyBytes -lt 24000) "v1.6.1: $($skillDir.Name) body size ($bodyBytes B) must be < 24000 B"
    }

    # Functional UTF-8 BOM tolerance + bracketed path [v1.5] + relative path after Push-Location tests
    $utf8WithBom = New-Object System.Text.UTF8Encoding($true)
    $bomBracketDir = Join-Path $TempRoot 'proj[v1.5]'
    [void][System.IO.Directory]::CreateDirectory((Join-Path $bomBracketDir 'specs\001'))
    [void][System.IO.Directory]::CreateDirectory((Join-Path $bomBracketDir 'src'))
    [System.IO.File]::WriteAllText((Join-Path $bomBracketDir 'src\app.py'), "x = 1`n", $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $bomBracketDir 'specs\001\tasks.md'), "## Phase 1: Setup`n- [ ] T001 Init`n", $utf8WithBom)
    $wsBom = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001/tasks.md' -RepoRoot $bomBracketDir
    Assert-Equal $wsBom.max_phase_num 1 "v1.5.0(BOM+Bracket): Get-AutoloopWorkspaceStatus parses Phase 1 after UTF-8 BOM"
    Assert-Equal ($wsBom.open_task_ids -join ',') 'T001' "v1.5.0(BOM+Bracket): Get-AutoloopWorkspaceStatus parses T001 in bracketed repo"

    # Upstream PR #5417: -AsJson escapes non-ASCII characters as ASCII \uXXXX
    $nonAsciiTasks = Join-Path $bomBracketDir 'specs\001\tasks_vi.md'
    $viLabel = "$([char]0x0110)$([char]0x0103)ng nh$([char]0x1EAD)p"
    [System.IO.File]::WriteAllText($nonAsciiTasks, "## Phase 1: $viLabel`n- [ ] T001 $viLabel`n- [ ] No ID $viLabel`n", $Utf8NoBom)
    $wsJsonAscii = Get-AutoloopWorkspaceStatus -TasksPath $nonAsciiTasks -RepoRoot $bomBracketDir -AsJson
    Assert-True ($wsJsonAscii -notmatch '[^\x00-\x7F]') "v1.5.0(#5417): Get-AutoloopWorkspaceStatus -AsJson emits pure 7-bit ASCII JSON"
    Assert-Equal (($wsJsonAscii | ConvertFrom-Json).open_count) 2 "v1.5.0(#5417): ASCII JSON round-trips cleanly via ConvertFrom-Json"
    # Verify non-ASCII actually appears in a serialized field via ConvertTo-AsciiJson escaping (open_task_ids or direct check)
    $viTaskPath = Join-Path $bomBracketDir "specs\001\tasks_$viLabel.md"
    [System.IO.File]::WriteAllText($viTaskPath, "- [ ] $viLabel`n", $Utf8NoBom)
    $wsJsonAscii2 = Get-AutoloopWorkspaceStatus -TasksPath $viTaskPath -RepoRoot $bomBracketDir -AsJson
    Assert-True ($wsJsonAscii2 -notmatch '[^\x00-\x7F]') "v1.5.0(#5417): non-ASCII task path produces pure 7-bit ASCII JSON"

    # Relative StatePath / RepoRoot after Push-Location inside bracketed cwd proj[v1.5]
    Push-Location -LiteralPath $bomBracketDir
    try {
        $wsRel = Get-AutoloopWorkspaceStatus -TasksPath 'specs/001/tasks.md' -RepoRoot '.'
        Assert-Equal ($wsRel.open_task_ids -join ',') 'T001' "v1.5.0(Rel+Bracket): Get-AutoloopWorkspaceStatus handles relative RepoRoot '.' after Push-Location"

        $initRel = Initialize-AutoloopState -StatePath '.specify/.autoloop-state.json' -FeatureDir 'specs/001' -TasksFile 'specs/001/tasks.md' -MaxIterations 3 -Fast
        Assert-Equal $initRel.version '1.6.1' "v1.6.1(Rel+Bracket): Initialize-AutoloopState creates relative state inside bracketed PS cwd"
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
    $relInstBase = Join-Path $TempRoot 'rel_targets[v1.5]'
    [void][System.IO.Directory]::CreateDirectory($relInstBase)
    Push-Location -LiteralPath $relInstBase
    try {
        & (Join-Path $RepoRoot 'install.ps1') -Target antigravity -ConfigRoot '.\cfg_ag[v1.5]' | Out-Null
        Assert-Equal ((Get-ChildItem -LiteralPath (Join-Path $relInstBase 'cfg_ag[v1.5]\skills') -Directory -Filter 'speckit-*').Count) 13 "v1.5.0(Rel+Bracket): install.ps1 antigravity installs 13 skills into relative bracketed ConfigRoot"
        Assert-True (Test-Path -LiteralPath (Join-Path $relInstBase 'cfg_ag[v1.5]\plugins\speckit-bridge\plugin.json')) "v1.5.0(Rel+Bracket): install.ps1 antigravity writes bridge plugin to PS cwd"

        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target agy -ConfigRoot '.\cfg_agy[v1.5]' | Out-Null
        Assert-True (Test-Path -LiteralPath (Join-Path $relInstBase 'cfg_agy[v1.5]\plugins\speckit-bridge\rules\AGENTS.md')) "v1.5.0(Rel+Bracket): install.ps1 agy target writes bridge rules"

        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target codex -ConfigRoot '.\cfg_codex[v1.5]' | Out-Null
        Assert-True (([System.IO.File]::ReadAllText((Join-Path $relInstBase 'cfg_codex[v1.5]\AGENTS.md'), $Utf8NoBom)) -match 'v1\.6\.1') "v1.6.1(Rel+Bracket): install.ps1 codex writes v1.6.1 AGENTS.md"

        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target claude -ConfigRoot '.\cfg_claude[v1.5]' | Out-Null
        Assert-True (([System.IO.File]::ReadAllText((Join-Path $relInstBase 'cfg_claude[v1.5]\rules\speckit-bridge.md'), $Utf8NoBom)) -match 'v1\.6\.1') "v1.6.1(Rel+Bracket): install.ps1 claude writes v1.6.1 speckit-bridge.md"

        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target cursor -ConfigRoot '.\cfg_cursor[v1.5]' | Out-Null
        $cursorMdc = [System.IO.File]::ReadAllText((Join-Path $relInstBase 'cfg_cursor[v1.5]\rules\speckit-bridge.mdc'), $Utf8NoBom)
        Assert-True ($cursorMdc -match 'alwaysApply: true' -and $cursorMdc -match 'v1\.6\.1') "v1.6.1(Rel+Bracket): install.ps1 cursor writes v1.6.1 speckit-bridge.mdc"

        $wsRelDir = Join-Path $relInstBase 'ws[v1.5]'
        [void][System.IO.Directory]::CreateDirectory($wsRelDir)
        [System.IO.File]::WriteAllText((Join-Path $wsRelDir 'AGENTS.md'), "# User Rules`n", $utf8WithBom)
        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target workspace -WorkspacePath '.\ws[v1.5]' | Out-Null
        $wsAgentsBytes = [System.IO.File]::ReadAllBytes((Join-Path $wsRelDir 'AGENTS.md'))
        Assert-True (-not ($wsAgentsBytes.Length -ge 3 -and $wsAgentsBytes[0] -eq 0xEF -and $wsAgentsBytes[1] -eq 0xBB -and $wsAgentsBytes[2] -eq 0xBF)) "v1.5.0(BOM+Rel+Bracket): install.ps1 workspace writes BOM-free AGENTS.md"
        $wsAgentsText = $Utf8NoBom.GetString($wsAgentsBytes)
        Assert-True ($wsAgentsText -match '# User Rules' -and $wsAgentsText -match 'SPECKIT-PLUS-BRIDGE:START' -and $wsAgentsText -match 'v1\.6\.1') "v1.6.1(BOM+Rel+Bracket): install.ps1 workspace preserves user content and injects v1.6.1 bridge"
    } finally {
        Pop-Location
    }

    # Live specify-cli v1.5.0 --script py smoke test (when specify is installed locally)
    $specifyCmd = Get-Command specify -ErrorAction SilentlyContinue
    if ($null -ne $specifyCmd) {
        $pyProj = Join-Path $TempRoot 'py_e2e_v150'
        [void][System.IO.Directory]::CreateDirectory($pyProj)
        Push-Location -LiteralPath $pyProj
        try {
            & $specifyCmd.Source init --here --force --non-interactive --ignore-agent-tools --integration agy --script py | Out-Null
            Assert-True ($LASTEXITCODE -eq 0) "v1.5.0(--script py): specify init --script py succeeds"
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
            Assert-True ($noSpecExit -ne 0) "v1.5.0(#5785): check_prerequisites.py --require-spec fails when spec.md is missing"
            # With spec.md + data-model.md + tasks.md, all Python setup scripts succeed
            [System.IO.File]::WriteAllText((Join-Path $pyFeat 'spec.md'), "# Spec`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $pyFeat 'data-model.md'), "# Data Model`n## User`n- email: string max 254`n", $Utf8NoBom)
            [System.IO.File]::WriteAllText((Join-Path $pyFeat 'tasks.md'), "# Tasks`n- [ ] T001 Implement User.email per data-model.md`n", $Utf8NoBom)
            $chkPy = (& python .specify/scripts/python/check_prerequisites.py --json --require-spec --template checklist-template) | ConvertFrom-Json
            Assert-True ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($chkPy.TEMPLATE_CONTENT)) "v1.5.0(--script py): check_prerequisites.py --require-spec --template returns TEMPLATE_CONTENT"
            $tasksPy = (& python .specify/scripts/python/setup_tasks.py --json) | ConvertFrom-Json
            Assert-True ($LASTEXITCODE -eq 0 -and ($tasksPy.AVAILABLE_DOCS -contains 'data-model.md')) "v1.5.0(--script py): setup_tasks.py detects data-model.md"
            $planPy = (& python .specify/scripts/python/setup_plan.py --json) | ConvertFrom-Json
            Assert-True ($LASTEXITCODE -eq 0 -and $planPy.BRANCH -eq '001-demo') "v1.5.0(--script py): setup_plan.py returns valid JSON"
            $tplPy = (& python .specify/scripts/python/resolve_template.py spec-template --json) | ConvertFrom-Json
            Assert-True ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($tplPy.TEMPLATE_CONTENT)) "v1.5.0(--script py): resolve_template.py returns spec-template content"
        } finally {
            Pop-Location
        }
    }

    # ------------------------------------------------------------------
    # R6: Version 1.6.1, UTF-8 no-BOM LF encoding, installers, agy strict
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] R6: Version 1.6.1, UTF-8 no-BOM LF, installers, agy validate --strict ==="
    $allRepoFiles = Get-ChildItem -LiteralPath $RepoRoot -Recurse -File | Where-Object { $_.FullName -notmatch '\\\.git\\' }
    foreach ($rf in $allRepoFiles) {
        $bytes = [System.IO.File]::ReadAllBytes($rf.FullName)
        $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
        Assert-True (-not $hasBom) "R6: File has UTF-8 BOM: $($rf.FullName)"
        $text = $Utf8NoBom.GetString($bytes)
        Assert-True (-not $text.Contains("`r")) "R6: File contains CR/CRLF: $($rf.FullName)"
        if ($rf.Name -ne 'Verify-SpecKitPlus.ps1' -and $rf.Name -ne 'verify_bash.sh') {
            Assert-True ($text -notmatch '1\.3\.[012]|1\.4\.0|1\.5\.1|1\.6\.0') "R6: Stale 1.3.x/1.4.0/1.5.1/1.6.0 reference found in $($rf.FullName)"
        }
    }

    $pluginJson = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'plugin.json'), $Utf8NoBom)
    Assert-True ($pluginJson -match '"version":\s*"1\.6\.1"') "R6: plugin.json version is 1.6.1"
    Assert-True ($agentsMd -match 'v1\.6\.1' -and $agentsMd -match '/speckit-autoloop') "R6: rules/AGENTS.md version is v1.6.1 and recommends /speckit-autoloop"
    Assert-True ($discussMd -match 'version:\s*"1\.6\.1"') "R6: speckit-discuss version is 1.6.1"
    Assert-True ($councilMd -match 'version:\s*"1\.6\.1"') "R6: speckit-council version is 1.6.1"
    Assert-True ($teamSkillMd -match 'version:\s*"1\.6\.1"') "R6: speckit-team-implement version is 1.6.1"
    Assert-True ($orchText -match 'v1\.6\.1' -and $orchText -match '"version":\s*"1\.6\.1"') "R6: teamwork-orchestration.md version is 1.6.1"
    Assert-True ($autoloopSkillMd -match 'name:\s*"speckit-autoloop"' -and $autoloopSkillMd -match 'version:\s*"1\.6\.1"' -and $autoloopSkillMd -match '--team' -and $autoloopSkillMd -match 'stalled_no_progress' -and $autoloopSkillMd -match 'human_decision_required') "R6: speckit-autoloop SKILL.md metadata and circuit breakers verified"
    Assert-True ($autoProtoText -match 'v1\.6\.1' -and $autoProtoText -match '"version":\s*"1\.6\.1"') "R6: autoloop-protocol.md version is 1.6.1"

    $readmeEn = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'README.md'), $Utf8NoBom)
    $readmeVi = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'README.vi.md'), $Utf8NoBom)
    Assert-True ($readmeEn -match 'v1\.6\.1' -and $readmeEn -match 'v1\.5\.0' -and $readmeEn -match '/speckit-autoloop' -and $readmeEn -match '--fast' -and $readmeEn -match 'speckit-converge-auditor' -and $readmeEn -match '--script py' -and $readmeEn -match 'PowerShell 5\.1' -and $readmeEn -match 'Constrained-Field' -and $readmeEn -match '--require-spec' -and $readmeEn -match '/speckit-graph' -and $readmeEn -match '-WithGraphify' -and $readmeEn -match '--with-graphify' -and $readmeEn -match 'hooks' -and $readmeEn -match '--graph') "R6: README.md updates to v1.6.1 and documents /speckit-graph hooks + /speckit-autoloop --graph + 3-agent autoloop + Spec Kit v1.5.0"
    Assert-True ($readmeVi -match 'v1\.6\.1' -and $readmeVi -match 'v1\.5\.0' -and $readmeVi -match '/speckit-autoloop' -and $readmeVi -match '--fast' -and $readmeVi -match 'speckit-converge-auditor' -and $readmeVi -match '--script py' -and $readmeVi -match 'PowerShell 5\.1' -and $readmeVi -match 'Constrained-Field' -and $readmeVi -match '--require-spec' -and $readmeVi -match '/speckit-graph' -and $readmeVi -match '-WithGraphify' -and $readmeVi -match '--with-graphify' -and $readmeVi -match 'hooks' -and $readmeVi -match '--graph') "R6: README.vi.md updates to v1.6.1 and documents /speckit-graph hooks + /speckit-autoloop --graph + 3-agent autoloop + Spec Kit v1.5.0"

    # Test install.ps1 against isolated temp -ConfigRoot (default 13 skills & -AddonOnly)
    $psInstFull = Join-Path $TempRoot 'ps_inst_full'
    & (Join-Path $RepoRoot 'install.ps1') -Target antigravity -ConfigRoot $psInstFull | Out-Null
    $fullSkillCount = (Get-ChildItem -LiteralPath (Join-Path $psInstFull 'skills') -Directory -Filter 'speckit-*').Count
    Assert-Equal $fullSkillCount 13 "R6: install.ps1 default installs 13 skills"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $psInstFull 'plugins\speckit-graph'))) "R6: install.ps1 without -WithGraphify does NOT create plugins\speckit-graph"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $psInstFull 'skills\speckit-graph'))) "R6: install.ps1 without -WithGraphify does NOT create skills\speckit-graph"
    $bridgeJson = [System.IO.File]::ReadAllText((Join-Path $psInstFull 'plugins\speckit-bridge\plugin.json'), $Utf8NoBom)
    Assert-True ($bridgeJson -match '"version":\s*"1\.6\.1"') "R6: install.ps1 writes speckit-bridge version 1.6.1"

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
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $psInstAddon 'plugins\speckit-graph'))) "R6: install.ps1 -AddonOnly without -WithGraphify does NOT create plugins\speckit-graph"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $psInstAddon 'skills\speckit-graph'))) "R6: install.ps1 -AddonOnly without -WithGraphify does NOT create skills\speckit-graph"

    # ------------------------------------------------------------------
    # v1.6.1: Core SHA-256 Guardrails, speckit-graph Addon & Helpers
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] v1.6.1: Core 0-byte SHA-256 guardrails, speckit-graph addon & helper suite ==="
    $expectedCoreHashes = [ordered]@{
        'speckit-analyze'      = '82db91f1458c032e049301be242a0a3bb3c917d1da19067a0c2f2558a5082f61'
        'speckit-checklist'    = '4500219b0476b7ac8561316ef24ef016c36e673b1c7a09bc64a401bce4dc37c1'
        'speckit-clarify'      = 'cbe6a433dce8e6dd91cc6762cba5fde37a05041f75b9e1b3aeaba33e03b5379e'
        'speckit-constitution' = '81a8c2600a88e03cde1aa2cd2d384867dcfa9db153cb840c2621a7949474564f'
        'speckit-converge'     = '434f96177ff66bff0d8937fbbbed7ff83941c6da2e03744fcd7858345a983e81'
        'speckit-implement'    = 'fffc41bdc19069c4b9904fdef741dfa2b636cd0586a88a681a05da7e09d6ca6b'
        'speckit-plan'         = '92a27f51e318a47f62ca70eade601a01b791a13d51ef85f48cde80417bf02322'
        'speckit-specify'      = 'fc6a4efff7ae7fb6303cd0fbae5b0b1b1b472dee5d9ea54db5234e29d9ffc649'
        'speckit-tasks'        = '459f173be5390643f66cb9f9846d43dd68f98bca5f3c096a195bb85453b3765e'
    }
    foreach ($coreName in $expectedCoreHashes.Keys) {
        $coreSkillFile = Join-Path $RepoRoot "skills\$coreName\SKILL.md"
        Assert-Equal (Get-FileSha256Lower -LiteralPath $coreSkillFile) $expectedCoreHashes[$coreName] "v1.6.1: Core skill $coreName/SKILL.md matches exact v1.5.0 SHA-256"
    }

    $allSkillMds = @(
        Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'skills') -Recurse -Filter 'SKILL.md' -File
        Get-ChildItem -LiteralPath (Join-Path $RepoRoot 'addons\speckit-graph\skills') -Recurse -Filter 'SKILL.md' -File
    )
    Assert-Equal $allSkillMds.Count 14 "v1.6.1: Expected 14 SKILL.md files across skills/ (13) and addons/speckit-graph/skills/ (1)"
    foreach ($skf in $allSkillMds) {
        Assert-True ($skf.Length -lt 24000) "v1.6.1: $($skf.FullName) total size ($($skf.Length) B) must be < 24000 bytes"
        $skRawText = [System.IO.File]::ReadAllText($skf.FullName, $Utf8NoBom)
        $skFm = [regex]::Match($skRawText, '(?s)^---\n.*?\n---\n(.*)$')
        Assert-True $skFm.Success "v1.6.1: $($skf.FullName) has valid YAML frontmatter"
        $skBodyBytes = $Utf8NoBom.GetByteCount($skFm.Groups[1].Value)
        Assert-True ($skBodyBytes -lt 24000) "v1.6.1: $($skf.FullName) body size ($skBodyBytes B) must be < 24000 bytes"
    }

    $graphAddonRoot = Join-Path $RepoRoot 'addons\speckit-graph'
    $graphPluginObj = [System.IO.File]::ReadAllText((Join-Path $graphAddonRoot 'plugin.json'), $Utf8NoBom) | ConvertFrom-Json
    Assert-Equal $graphPluginObj.name 'speckit-graph' "v1.6.1: addons/speckit-graph/plugin.json name is speckit-graph"
    Assert-Equal $graphPluginObj.version '1.6.1' "v1.6.1: addons/speckit-graph/plugin.json version is 1.6.1"
    Assert-True (Test-Path -LiteralPath (Join-Path $graphAddonRoot 'assets\logo.svg') -PathType Leaf) "v1.6.1: addons/speckit-graph/assets/logo.svg exists"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $graphAddonRoot 'mcp_config.json'))) "v1.6.1: addons/speckit-graph/mcp_config.json must NOT exist"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $RepoRoot 'mcp_config.json'))) "v1.6.1: repo root mcp_config.json must NOT exist"
    $graphSkillMd = [System.IO.File]::ReadAllText((Join-Path $graphAddonRoot 'skills\speckit-graph\SKILL.md'), $Utf8NoBom)
    $graphReadmeMd = [System.IO.File]::ReadAllText((Join-Path $graphAddonRoot 'README.md'), $Utf8NoBom)
    Assert-True ($graphSkillMd -match 'version:\s*"1\.6\.1"' -and $graphSkillMd -match 'uv tool install graphifyy' -and $graphSkillMd -match "two '?y'?s" -and $graphSkillMd -match 'Automatic Hook Invocation' -and $graphSkillMd -match 'Direct Interactive' -and $graphSkillMd -match 'NEVER silently install `graphifyy`') "v1.6.1: speckit-graph SKILL.md v1.6.1 documents graphifyy (two y's) CLI guidance, hook vs interactive Priority 3 branching, and no silent installs"
    Assert-True ($graphSkillMd -match 'hooks\s+<on\s*\\?\|\s*off\s*\\?\|\s*status>' -and $graphSkillMd -match 'INVALID_GRAPH_HOOK_ACTION' -and $graphSkillMd -match 'after_clarify' -and $graphSkillMd -match 'before_analyze' -and $graphSkillMd -match 'after_converge') "v1.6.1(R1): speckit-graph SKILL.md documents hooks command and Spec Kit v1.5.0 hook-event routing"
    Assert-True ($graphReadmeMd -match 'v1\.6\.1' -and $graphReadmeMd -match 'uv tool install graphifyy' -and $graphReadmeMd -match 'two `?y`?s' -and $graphReadmeMd -match 'Optional Backend Prerequisites' -and $graphReadmeMd -match 'hooks') "v1.6.1: addons/speckit-graph/README.md documents v1.6.1, hooks, and optional graphifyy CLI prerequisites"
    Assert-True ($readmeEn -match 'uv tool install graphifyy' -and $readmeVi -match 'uv tool install graphifyy') "v1.6.0: README.md and README.vi.md document optional uv tool install graphifyy"
    Assert-True ($agentsMd -match '## Rule 4' -and $agentsMd -match 'graph-context\.md' -and $agentsMd -match 'impact-report\.md' -and $agentsMd -match 'speckit-reviewer' -and $agentsMd -match 'speckit-converge-auditor') "v1.6.0: rules/AGENTS.md defines Rule 4 optional graph artifacts and read-only reviewer/auditor non-mutation guard"

    # 1. Resolve-SpecKitGraphMode (auto-detect, BOM + bracketed path, explicit override, invalid mode)
    $modeBase = Join-Path $TempRoot 'graph_modes_proj[v1.6]'
    Assert-Equal (Resolve-SpecKitGraphMode -FeatureDir '') 'scout' "v1.6.0(Mode): empty FeatureDir -> scout"
    Assert-Equal (Resolve-SpecKitGraphMode -FeatureDir (Join-Path $modeBase 'missing_feat')) 'scout' "v1.6.0(Mode): missing dir -> scout"
    $emptyFeat = Join-Path $modeBase 'specs\001-empty'
    [void][System.IO.Directory]::CreateDirectory($emptyFeat)
    Assert-Equal (Resolve-SpecKitGraphMode -FeatureDir $emptyFeat) 'scout' "v1.6.0(Mode): empty dir -> scout"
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
        Assert-Equal ((Get-ChildItem -LiteralPath (Join-Path $agGraphCfg 'skills') -Directory -Filter 'speckit-*').Count) 13 "v1.6.0(Install): antigravity -WithGraphify keeps 13 skills in skills/ without duplicating speckit-graph"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $agGraphCfg 'skills\speckit-graph'))) "v1.6.0(Install): antigravity -WithGraphify does not duplicate skills\speckit-graph"
        Assert-True (Test-Path -LiteralPath (Join-Path $agGraphCfg 'plugins\speckit-graph\plugin.json') -PathType Leaf) "v1.6.0(Install): antigravity -WithGraphify installs plugins\speckit-graph\plugin.json"
        Assert-True (Test-Path -LiteralPath (Join-Path $agGraphCfg 'plugins\speckit-graph\skills\speckit-graph\SKILL.md') -PathType Leaf) "v1.6.0(Install): antigravity -WithGraphify installs plugin SKILL.md"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $agGraphCfg 'plugins\speckit-graph\speckit-graph'))) "v1.6.0(Install): idempotent antigravity reinstall does NOT nest speckit-graph\speckit-graph"

        # agy (-AddonOnly -WithGraphify + idempotent reinstall)
        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target agy -ConfigRoot '.\cfg_agy[v1.6]' -WithGraphify | Out-Null
        & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target agy -ConfigRoot '.\cfg_agy[v1.6]' -WithGraphify | Out-Null
        $agyGraphCfg = Join-Path $gInstBase 'cfg_agy[v1.6]'
        Assert-Equal ((Get-ChildItem -LiteralPath (Join-Path $agyGraphCfg 'skills') -Directory -Filter 'speckit-*').Count) 4 "v1.6.0(Install): agy -AddonOnly -WithGraphify keeps 4 Plus skills in skills/"
        Assert-True (Test-Path -LiteralPath (Join-Path $agyGraphCfg 'plugins\speckit-graph\plugin.json') -PathType Leaf) "v1.6.0(Install): agy -WithGraphify installs plugins\speckit-graph\plugin.json"
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $agyGraphCfg 'plugins\speckit-graph\speckit-graph'))) "v1.6.0(Install): idempotent agy reinstall does NOT nest speckit-graph\speckit-graph"

        # codex, claude, cursor (-AddonOnly -WithGraphify + idempotent reinstall)
        foreach ($tName in @('codex', 'claude', 'cursor')) {
            $relCfg = ".\cfg_${tName}[v1.6]"
            & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target $tName -ConfigRoot $relCfg -WithGraphify | Out-Null
            & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target $tName -ConfigRoot $relCfg -WithGraphify | Out-Null
            $absCfg = Join-Path $gInstBase "cfg_${tName}[v1.6]"
            Assert-Equal ((Get-ChildItem -LiteralPath (Join-Path $absCfg 'skills') -Directory -Filter 'speckit-*').Count) 5 "v1.6.0(Install): $tName -AddonOnly -WithGraphify installs 5 skills (4 Plus + speckit-graph)"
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
        Assert-Equal ((Get-ChildItem -LiteralPath (Join-Path $wsGraphAbs '.agents\skills') -Directory -Filter 'speckit-*').Count) 5 "v1.6.0(Install): workspace -AddonOnly -WithGraphify installs 5 skills"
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
    Assert-Equal ((Get-ChildItem -LiteralPath (Join-Path $tempHomeCfg 'skills') -Directory -Filter 'speckit-*').Count) 5 "M2(TempHome): 1 preserved core + 4 Plus skills in skills/"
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

    $graphBashBlocks = [regex]::Matches($graphProtoText, '(?ms)^```bash\r?\n(.*?)^```[ \t]*\r?$') | ForEach-Object { $_.Groups[1].Value }
    $graphBashCode = ($graphBashBlocks | Where-Object { $_ -match 'speckit_graph_local_scout\(\)' } | Select-Object -First 1)
    Assert-True (-not [string]::IsNullOrWhiteSpace($graphBashCode)) "M2(Parity): could not find bash helper block in graph-protocol.md"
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
    $parBashScriptUnix = (& $gitBash -lc "cygpath -u '$($parBashScript -replace "'", "'\''")'").Trim()
    $parDirUnix = (& $gitBash -lc "cygpath -u '$($parDir -replace "'", "'\''")'").Trim()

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

    # ------------------------------------------------------------------
    # v1.6.1: R1 (/speckit-graph hooks on|off|status) & R2 (/speckit-autoloop --graph)
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] v1.6.1: R1 (speckit-graph hooks) & R2 (autoloop --graph, SHA-256 cache, isolation) ==="

    # R1 Contract checks in SKILL.md & graph-protocol.md
    Assert-True ($graphSkillMd -match 'hooks\s+<on\s*\\?\|\s*off\s*\\?\|\s*status>' -and $graphSkillMd -match 'INVALID_GRAPH_HOOK_ACTION') "v1.6.1(R1): speckit-graph SKILL.md documents hooks <on|off|status> and INVALID_GRAPH_HOOK_ACTION"
    Assert-True ($graphSkillMd -match 'after_clarify' -and $graphSkillMd -match 'before_analyze' -and $graphSkillMd -match 'after_converge') "v1.6.1(R1): speckit-graph SKILL.md documents after_clarify, before_analyze, and after_converge routing"
    Assert-True ($graphSkillMd -match 'tasks_appended' -and $graphSkillMd -match 'open_tasks_pending' -and ($graphSkillMd -match 'Converged' -or $graphSkillMd -match 'converged')) "v1.6.1(R1): speckit-graph SKILL.md gates after_converge sync strictly on converged (never tasks_appended/open_tasks_pending)"
    Assert-True ($graphProtoText -match 'v1\.6\.1' -and $graphProtoText -match 'function Invoke-SpecKitGraphHooks' -and $graphProtoText -match 'speckit_graph_hooks\(\)') "v1.6.1(R1): graph-protocol.md v1.6.1 defines PS1 and Bash hooks helpers"

    # R1 Functional tests (Invoke-SpecKitGraphHooks) in bracketed + spaced path
    $r1HooksDir = Join-Path $TempRoot 'hooks proj[v1.6.1]'
    [void][System.IO.Directory]::CreateDirectory($r1HooksDir)

    # 1a. Absent .specify/extensions.yml -> status is Read-Only, off is no-op, invalid action fails
    $hkAbsentStatus = Invoke-SpecKitGraphHooks -RepoRoot $r1HooksDir -Action 'status'
    Assert-Equal $hkAbsentStatus.action 'status' "v1.6.1(R1): absent status action=status"
    Assert-Equal $hkAbsentStatus.extensions_file '.specify/extensions.yml' "v1.6.1(R1): extensions_file normalized"
    Assert-True (-not $hkAbsentStatus.file_exists) "v1.6.1(R1): absent file_exists=false"
    Assert-Equal $hkAbsentStatus.overall_state 'off' "v1.6.1(R1): absent overall_state=off"
    Assert-True (-not $hkAbsentStatus.modified) "v1.6.1(R1): absent status modified=false"
    Assert-Equal $hkAbsentStatus.removed_count 0 "v1.6.1(R1): absent status removed_count=0"
    Assert-Equal $hkAbsentStatus.unrelated_hook_count 0 "v1.6.1(R1): absent status unrelated_hook_count=0"
    Assert-Equal (@($hkAbsentStatus.managed_hooks.Keys) -join ',') 'after_clarify,before_analyze,after_converge' "v1.6.1(R1): managed_hooks keys ordered"
    $hkAbsentJson = Invoke-SpecKitGraphHooks -RepoRoot $r1HooksDir -Action 'status' -AsJson
    Assert-Equal ((($hkAbsentJson | ConvertFrom-Json).managed_hooks.PSObject.Properties.Name) -join ',') 'after_clarify,before_analyze,after_converge' "v1.6.1(R1): -AsJson managed_hooks keys ordered"
    Assert-Equal $hkAbsentStatus.managed_hooks.after_clarify.effective_status 'missing' "v1.6.1(R1): absent after_clarify=missing"
    Assert-Equal $hkAbsentStatus.managed_hooks.before_analyze.effective_status 'missing' "v1.6.1(R1): absent before_analyze=missing"
    Assert-Equal $hkAbsentStatus.managed_hooks.after_converge.effective_status 'missing' "v1.6.1(R1): absent after_converge=missing"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $r1HooksDir '.specify'))) "v1.6.1(R1): status does NOT create .specify directory"

    $hkAbsentOff = Invoke-SpecKitGraphHooks -RepoRoot $r1HooksDir -Action 'off'
    Assert-Equal $hkAbsentOff.overall_state 'off' "v1.6.1(R1): absent off overall_state=off"
    Assert-True (-not $hkAbsentOff.file_exists -and -not $hkAbsentOff.modified -and $hkAbsentOff.removed_count -eq 0) "v1.6.1(R1): absent off is clean no-op"
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $r1HooksDir '.specify'))) "v1.6.1(R1): off on absent file does NOT create .specify"

    $threwBadAction = $false
    try {
        Invoke-SpecKitGraphHooks -RepoRoot $r1HooksDir -Action 'invalid_cmd' | Out-Null
    } catch { $threwBadAction = ($_.Exception.Message -match 'INVALID_GRAPH_HOOK_ACTION') }
    Assert-True $threwBadAction "v1.6.1(R1): invalid action throws INVALID_GRAPH_HOOK_ACTION"

    # 1b. hooks on creates BOM-free LF extensions.yml; idempotent on repeat
    $hkOn1 = Invoke-SpecKitGraphHooks -RepoRoot $r1HooksDir -Action 'on'
    $extYmlPath = Join-Path $r1HooksDir '.specify\extensions.yml'
    Assert-True (Test-Path -LiteralPath $extYmlPath -PathType Leaf) "v1.6.1(R1): hooks on creates .specify/extensions.yml"
    Assert-True ($hkOn1.file_exists -and $hkOn1.modified -and $hkOn1.overall_state -eq 'on') "v1.6.1(R1): hooks on returns overall_state=on"
    Assert-Equal $hkOn1.managed_hooks.after_clarify.mode 'scout' "v1.6.1(R1): after_clarify mode=scout"
    Assert-Equal $hkOn1.managed_hooks.before_analyze.mode 'impact' "v1.6.1(R1): before_analyze mode=impact"
    Assert-Equal $hkOn1.managed_hooks.after_converge.mode 'sync' "v1.6.1(R1): after_converge mode=sync"
    foreach ($ev in @('after_clarify', 'before_analyze', 'after_converge')) {
        $m = $hkOn1.managed_hooks.$ev
        Assert-True ($m.present -and $m.enabled -and (-not $m.optional) -and ($null -eq $m.condition) -and $m.effective_status -eq 'active') "v1.6.1(R1): $ev active with enabled=true optional=false condition=null"
    }
    $extBytes1 = [System.IO.File]::ReadAllBytes($extYmlPath)
    Assert-True (-not ($extBytes1.Length -ge 3 -and $extBytes1[0] -eq 0xEF -and $extBytes1[1] -eq 0xBB -and $extBytes1[2] -eq 0xBF)) "v1.6.1(R1): extensions.yml is BOM-free"
    $extTxt1 = $Utf8NoBom.GetString($extBytes1)
    Assert-True (-not $extTxt1.Contains("`r")) "v1.6.1(R1): extensions.yml uses pure LF"
    Assert-True ($extTxt1 -match 'command:\s*speckit\.graph' -and $extTxt1 -match 'condition:\s*null' -and $extTxt1 -match 'optional:\s*false' -and $extTxt1 -match 'enabled:\s*true') "v1.6.1(R1): extensions.yml contains Spec Kit v1.5.0 fields"

    $hkOn2 = Invoke-SpecKitGraphHooks -RepoRoot $r1HooksDir -Action 'on'
    Assert-Equal $hkOn2.overall_state 'on' "v1.6.1(R1): repeated hooks on keeps overall_state=on"
    $extTxt2 = [System.IO.File]::ReadAllText($extYmlPath, $Utf8NoBom)
    Assert-Equal ([regex]::Matches($extTxt2, 'command:\s*speckit\.graph').Count) 3 "v1.6.1(R1): repeated hooks on does not duplicate entries (3 total)"

    # 1c. hooks off on hooks-only file writes valid hooks: {} YAML
    $hkOffOnly = Invoke-SpecKitGraphHooks -RepoRoot $r1HooksDir -Action 'off'
    Assert-Equal $hkOffOnly.overall_state 'off' "v1.6.1(R1): hooks off sets overall_state=off"
    Assert-Equal $hkOffOnly.removed_count 3 "v1.6.1(R1): hooks off removes 3 entries"
    Assert-True $hkOffOnly.modified "v1.6.1(R1): hooks off sets modified=true"
    $extOffBytes = [System.IO.File]::ReadAllBytes($extYmlPath)
    Assert-True (-not ($extOffBytes.Length -ge 3 -and $extOffBytes[0] -eq 0xEF -and $extOffBytes[1] -eq 0xBB -and $extOffBytes[2] -eq 0xBF)) "v1.6.1(R1): off extensions.yml is BOM-free"
    $extOffTxt = $Utf8NoBom.GetString($extOffBytes)
    Assert-True (-not $extOffTxt.Contains("`r") -and $extOffTxt -match '(?m)^hooks:\s*\{\}') "v1.6.1(R1): off on hooks-only file writes valid LF hooks: {}"
    $hkPostOffSt = Invoke-SpecKitGraphHooks -RepoRoot $r1HooksDir -Action 'status'
    Assert-True ($hkPostOffSt.file_exists -and $hkPostOffSt.overall_state -eq 'off') "v1.6.1(R1): status after off reports file_exists=true, overall_state=off"

    # 1d. Preserve unrelated keys, flow lists, null keys, single-mapping events, empty arrays, & quoted special scalars
    $richHooksDir = Join-Path $TempRoot 'hooks rich[v1.6.1]'
    [void][System.IO.Directory]::CreateDirectory((Join-Path $richHooksDir '.specify'))
    $richExtPath = Join-Path $richHooksDir '.specify\extensions.yml'
    $richYaml = @(
        '# Spec Kit extensions config'
        'installed: [ext-alpha, ext-beta]'
        'settings:'
        '  note: "team: alpha # test"'
        'custom_empty: {}'
        'null_section:'
        'hooks:'
        '  after_clarify:'
        '    extension: other-ext'
        '    command: speckit.other'
        '    enabled: true'
        '    optional: true'
        '    condition: "env.CI is set"'
        '  before_analyze:'
        '    - extension: other-analyzer'
        '      command: other.cmd'
        '      enabled: true'
        '      prompt: "Check: [a] #b"'
        '    - extension: speckit-graph'
        '      command: speckit.graph'
        '      enabled: true'
        '  after_tasks: []'
        '  custom_event:'
        '    - extension: custom-ext'
        '      command: custom.cmd'
        '      enabled: true'
    ) -join "`n"
    [System.IO.File]::WriteAllText($richExtPath, $richYaml + "`n", $utf8WithBom)

    $richOn = Invoke-SpecKitGraphHooks -RepoRoot $richHooksDir -Action 'on'
    Assert-Equal $richOn.overall_state 'on' "v1.6.1(R1): rich hooks on -> overall_state=on"
    Assert-Equal $richOn.unrelated_hook_count 3 "v1.6.1(R1): preserves 3 unrelated hooks"
    $richAfterOnTxt = [System.IO.File]::ReadAllText($richExtPath, $Utf8NoBom)
    Assert-True ($richAfterOnTxt -match 'ext-alpha' -and $richAfterOnTxt -match 'ext-beta' -and $richAfterOnTxt -match 'team: alpha # test' -and $richAfterOnTxt -match 'other-ext' -and $richAfterOnTxt -match 'other-analyzer' -and $richAfterOnTxt -match 'custom-ext' -and $richAfterOnTxt -match 'after_tasks:\s*\[\]') "v1.6.1(R1): rich hooks on preserves flow lists, quoted scalars, single-mapping hooks, unrelated hooks, and after_tasks: []"

    # PyYAML round-trip check when PyYAML is available
    $prevPyYamlEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $hasPyYaml = $false
    try {
        & python -c "import yaml" 2>$null
        $hasPyYaml = ($LASTEXITCODE -eq 0)
    } finally { $ErrorActionPreference = $prevPyYamlEap }
    if ($hasPyYaml) {
        $pyYamlCheck = & python -c "import json, sys, yaml; d = yaml.safe_load(open(sys.argv[1], 'r', encoding='utf-8')); print(json.dumps({'installed': d.get('installed'), 'note': d.get('settings', {}).get('note'), 'after_tasks': d.get('hooks', {}).get('after_tasks'), 'ac_len': len(d['hooks']['after_clarify']), 'ba_len': len(d['hooks']['before_analyze']), 'av_len': len(d['hooks']['after_converge'])}))" $richExtPath
        Assert-True ($LASTEXITCODE -eq 0) "v1.6.1(R1): serialized extensions.yml parses via yaml.safe_load"
        $pyYamlObj = $pyYamlCheck | ConvertFrom-Json
        Assert-Equal ($pyYamlObj.installed -join ',') 'ext-alpha,ext-beta' "v1.6.1(R1): PyYAML round-trip preserves installed flow list"
        Assert-Equal $pyYamlObj.note 'team: alpha # test' "v1.6.1(R1): PyYAML round-trip preserves quoted colon+hash scalar"
        Assert-Equal (@($pyYamlObj.after_tasks).Count) 0 "v1.6.1(R1): PyYAML round-trip preserves after_tasks: []"
        Assert-Equal $pyYamlObj.ac_len 2 "v1.6.1(R1): PyYAML round-trip has 2 entries in after_clarify (other-ext + speckit-graph)"
        Assert-Equal $pyYamlObj.ba_len 2 "v1.6.1(R1): PyYAML round-trip has 2 entries in before_analyze (other-analyzer + speckit-graph)"
        Assert-Equal $pyYamlObj.av_len 1 "v1.6.1(R1): PyYAML round-trip has 1 entry in after_converge"
    }

    $richOff = Invoke-SpecKitGraphHooks -RepoRoot $richHooksDir -Action 'off'
    Assert-Equal $richOff.overall_state 'off' "v1.6.1(R1): rich hooks off -> overall_state=off"
    Assert-Equal $richOff.removed_count 3 "v1.6.1(R1): rich hooks off removes only 3 speckit-graph entries"
    Assert-Equal $richOff.unrelated_hook_count 3 "v1.6.1(R1): rich hooks off keeps 3 unrelated hooks"
    $richAfterOffTxt = [System.IO.File]::ReadAllText($richExtPath, $Utf8NoBom)
    Assert-True ($richAfterOffTxt -notmatch 'speckit-graph' -and $richAfterOffTxt -notmatch 'speckit\.graph') "v1.6.1(R1): rich hooks off removes all speckit-graph entries"
    Assert-True ($richAfterOffTxt -match 'other-ext' -and $richAfterOffTxt -match 'other-analyzer' -and $richAfterOffTxt -match 'custom-ext' -and $richAfterOffTxt -match 'after_tasks:\s*\[\]' -and $richAfterOffTxt -match 'ext-alpha') "v1.6.1(R1): rich hooks off preserves all unrelated hooks, empty arrays, and top-level keys"

    # 1e. Partial, disabled, skipped_by_condition, single-mapping status, and INVALID_EXTENSIONS_YAML
    $partHooksDir = Join-Path $TempRoot 'hooks_partial'
    [void][System.IO.Directory]::CreateDirectory((Join-Path $partHooksDir '.specify'))
    $partExtPath = Join-Path $partHooksDir '.specify\extensions.yml'
    $partYaml = @(
        'hooks:'
        '  after_clarify:'
        '    extension: speckit-graph'
        '    command: speckit.graph'
        '    enabled: true'
        '    condition: null'
        '  before_analyze:'
        '    - extension: speckit-graph'
        '      command: speckit.graph'
        '      enabled: false'
        '  after_converge:'
        '    - extension: speckit-graph'
        '      command: speckit.graph'
        '      enabled: true'
        '      condition: "env.CI == 1"'
    ) -join "`n"
    [System.IO.File]::WriteAllText($partExtPath, $partYaml + "`n", $Utf8NoBom)
    $partStatus = Invoke-SpecKitGraphHooks -RepoRoot $partHooksDir -Action 'status'
    Assert-Equal $partStatus.overall_state 'partial' "v1.6.1(R1): mixed active/disabled/condition -> overall_state=partial"
    Assert-Equal $partStatus.managed_hooks.after_clarify.effective_status 'active' "v1.6.1(R1): single-mapping after_clarify -> active"
    Assert-Equal $partStatus.managed_hooks.before_analyze.effective_status 'disabled' "v1.6.1(R1): enabled:false -> disabled"
    Assert-Equal $partStatus.managed_hooks.after_converge.effective_status 'skipped_by_condition' "v1.6.1(R1): non-empty condition -> skipped_by_condition"

    foreach ($badYaml in @(
        "`thooks:`n  after_clarify: []`n",
        "hooks:`n  after_clarify: `"unclosed`n",
        "- item1`n- item2`n"
    )) {
        [System.IO.File]::WriteAllText($partExtPath, $badYaml, $Utf8NoBom)
        $badShaBefore = Get-FileSha256Lower -LiteralPath $partExtPath
        foreach ($act in @('status', 'on', 'off')) {
            $threwInvalidYaml = $false
            try {
                Invoke-SpecKitGraphHooks -RepoRoot $partHooksDir -Action $act | Out-Null
            } catch { $threwInvalidYaml = ($_.Exception.Message -match 'INVALID_EXTENSIONS_YAML') }
            Assert-True $threwInvalidYaml "v1.6.1(R1): invalid YAML throws INVALID_EXTENSIONS_YAML on $act"
        }
        Assert-Equal (Get-FileSha256Lower -LiteralPath $partExtPath) $badShaBefore "v1.6.1(R1): invalid YAML never clobbers extensions.yml"
    }

    # R1 PS1 vs Bash (Python 3 + Node.js) parity for hooks on | status | off
    $allGraphBashBlocks = @($graphBashBlocks | Where-Object { $_ -match 'speckit_graph_hooks\(\)' -or $_ -match 'speckit_graph_local_scout\(\)' })
    Assert-True ($allGraphBashBlocks.Count -ge 1) "v1.6.1(R1): found bash hooks helper block in graph-protocol.md"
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
    $hooksParBashUnix = (& $gitBash -lc "cygpath -u '$($hooksParBashScript -replace "'", "'\''")'").Trim()

    $hkParPsDir = Join-Path $TempRoot 'hk_par_ps[v1.6.1]'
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
        $hkParBashDir = Join-Path $TempRoot "hk_par_${hkRt}[v1.6.1]"
        [void][System.IO.Directory]::CreateDirectory($hkParBashDir)
        $hkParBashUnixDir = (& $gitBash -lc "cygpath -u '$($hkParBashDir -replace "'", "'\''")'").Trim()
        $bashHkOut = ((& $gitBash -lc "'$hooksParBashUnix' '$hkParBashUnixDir' '$hkRt'") -join "`n")
        $bashHkPayloadFile = Join-Path $TempRoot "bash_hooks_par_$hkRt.json"
        [System.IO.File]::WriteAllText($bashHkPayloadFile, ($bashHkOut -replace "`r`n", "`n"), $Utf8NoBom)
        & node $hkCmpJs $psHkPayloadFile $bashHkPayloadFile
        Assert-True ($LASTEXITCODE -eq 0) "v1.6.1(R1-Parity-$hkRt): PS1 and Bash hooks JSON and YAML match 100%"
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

    # Initialize-AutoloopState -Graph & Step-AutoloopState preservation
    $stGraphPath = Join-Path $TempRoot 'autoloop_graph_state.json'
    $stGInit = Initialize-AutoloopState -StatePath $stGraphPath -FeatureDir 'specs/001-r2' -TasksFile 'specs/001-r2/tasks.md' -ImplMode 'team' -MaxIterations 5 -Graph
    Assert-Equal $stGInit.version '1.6.1' "v1.6.1(R2-State): Initialize-AutoloopState -Graph version=1.6.1"
    Assert-True ([bool]$stGInit.graph_enabled) "v1.6.1(R2-State): Initialize-AutoloopState -Graph sets graph_enabled=true"
    Assert-Equal (Step-AutoloopState -StatePath $stGraphPath -ConvergeOutcome 'tasks_appended' -OpenBefore @('T001') -OpenAfterImplement @() -OpenAfterConverge @('T002') -CodeFingerprintBefore 'fp1' -CodeFingerprintAfter 'fp2' -FindingSignatures @('missing|HIGH|FR-1|k1')) 'continue' "v1.6.1(R2-State): Step-AutoloopState continues"
    $stGResumed = Initialize-AutoloopState -StatePath $stGraphPath -FeatureDir 'specs/001-r2' -TasksFile 'specs/001-r2/tasks.md' -ImplMode 'team' -MaxIterations 5
    Assert-True ([bool]$stGResumed.graph_enabled) "v1.6.1(R2-State): resume without -Graph preserves graph_enabled=true"
    $stNoGraphPath = Join-Path $TempRoot 'autoloop_nograph_state.json'
    $stNGInit = Initialize-AutoloopState -StatePath $stNoGraphPath -FeatureDir 'specs/001-r2' -TasksFile 'specs/001-r2/tasks.md'
    Assert-True ($stNGInit.version -eq '1.6.1' -and (-not [bool]$stNGInit.graph_enabled)) "v1.6.1(R2-State): default Initialize-AutoloopState sets graph_enabled=false"

    # R2 PS1 vs Bash (Python 3 + Node.js) parity for workspace_status + graph_impact_decision + stamp_impact_hash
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
    $r2ParBashUnix = (& $gitBash -lc "cygpath -u '$($r2ParBashScript -replace "'", "'\''")'").Trim()

    $r2ParFixDir = Join-Path $TempRoot 'r2_par_fix[v1.6.1]'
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
        $r2ParUnixDir = (& $gitBash -lc "cygpath -u '$($r2ParFixDir -replace "'", "'\''")'").Trim()
        $bashR2Out = ((& $gitBash -lc "'$r2ParBashUnix' '$r2ParUnixDir' '$r2Rt'") -join "`n")
        $bashR2PayloadFile = Join-Path $TempRoot "bash_r2_par_$r2Rt.json"
        [System.IO.File]::WriteAllText($bashR2PayloadFile, ($bashR2Out -replace "`r`n", "`n"), $Utf8NoBom)
        & node $r2CmpJs $psR2PayloadFile $bashR2PayloadFile
        Assert-True ($LASTEXITCODE -eq 0) "v1.6.1(R2-Parity-$r2Rt): PS1 and Bash workspace_status, graph_impact_decision, and stamped impact-report.md match 100%"
    }

    # Run Git Bash suite (tests Bash R1..R5, Autoloop, BOM, v1.6.1 speckit-graph Python+Node parity, and install.sh)
    Write-Host "=== Running Git Bash test suite (tests/verify_bash.sh) ==="
    $bashTestUnix = (& $gitBash -lc "cygpath -u '$((Join-Path $RepoRoot 'tests\verify_bash.sh') -replace "'", "'\''")'").Trim()
    & $gitBash -lc "'$bashTestUnix'"
    Assert-True ($LASTEXITCODE -eq 0) "Bash verification suite failed with exit code $LASTEXITCODE"

    # Validate repo root, addons/speckit-graph, temp speckit-bridge, and temp speckit-graph via agy.EXE --strict
    $agyExe = 'C:\Users\ViDQ\AppData\Local\agy\bin\agy.EXE'
    Assert-True (Test-Path -LiteralPath $agyExe) "agy.EXE not found at $agyExe"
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

    Write-Host "`nALL SPECKIT PLUS v1.6.1 VERIFICATION CHECKS PASSED!"
} finally {
    Remove-Item -LiteralPath $TempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
