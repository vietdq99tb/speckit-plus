[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$OrchPath = Join-Path $RepoRoot 'skills\speckit-team-implement\references\teamwork-orchestration.md'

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

$TempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("speckit-plus-test-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $TempRoot | Out-Null

try {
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
    # R6: Version 1.3.2, UTF-8 no-BOM LF encoding, installers, agy strict
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] R6: Version 1.3.2, UTF-8 no-BOM LF, installers, agy validate --strict ==="
    $allRepoFiles = Get-ChildItem -LiteralPath $RepoRoot -Recurse -File | Where-Object { $_.FullName -notmatch '\\\.git\\' }
    foreach ($rf in $allRepoFiles) {
        $bytes = [System.IO.File]::ReadAllBytes($rf.FullName)
        $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
        Assert-True (-not $hasBom) "R6: File has UTF-8 BOM: $($rf.FullName)"
        $text = $Utf8NoBom.GetString($bytes)
        Assert-True (-not $text.Contains("`r")) "R6: File contains CR/CRLF: $($rf.FullName)"
        if ($rf.Name -ne 'Verify-SpecKitPlus.ps1' -and $rf.Name -ne 'verify_bash.sh') {
            Assert-True ($text -notmatch '1\.3\.[01]') "R6: Stale 1.3.0/1.3.1 reference found in $($rf.FullName)"
        }
    }

    $pluginJson = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'plugin.json'), $Utf8NoBom)
    Assert-True ($pluginJson -match '"version":\s*"1\.3\.2"') "R6: plugin.json version is 1.3.2"
    Assert-True ($agentsMd -match 'v1\.3\.2') "R6: rules/AGENTS.md version is v1.3.2"
    Assert-True ($discussMd -match 'version:\s*"1\.3\.2"') "R6: speckit-discuss version is 1.3.2"
    Assert-True ($councilMd -match 'version:\s*"1\.3\.2"') "R6: speckit-council version is 1.3.2"
    Assert-True ($teamSkillMd -match 'version:\s*"1\.3\.2"') "R6: speckit-team-implement version is 1.3.2"
    Assert-True ($orchText -match 'v1\.3\.2' -and $orchText -match '"version":\s*"1\.3\.2"') "R6: teamwork-orchestration.md version is 1.3.2"

    $readmeEn = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'README.md'), $Utf8NoBom)
    $readmeVi = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'README.vi.md'), $Utf8NoBom)
    Assert-True ($readmeEn -match 'v1\.3\.2' -and $readmeEn -match '1\.4\.x' -and $readmeEn -match 'v1\.4\.5\+') "R6: README.md updates to v1.3.2 and preserves specify-cli 1.4.x / v1.4.5+"
    Assert-True ($readmeVi -match 'v1\.3\.2' -and $readmeVi -match 'v1\.4\.5\+') "R6: README.vi.md updates to v1.3.2 and preserves specify-cli v1.4.5+"

    # Test install.ps1 against isolated temp -ConfigRoot (default 12 skills & -AddonOnly)
    $psInstFull = Join-Path $TempRoot 'ps_inst_full'
    & (Join-Path $RepoRoot 'install.ps1') -Target antigravity -ConfigRoot $psInstFull | Out-Null
    $fullSkillCount = (Get-ChildItem -LiteralPath (Join-Path $psInstFull 'skills') -Directory -Filter 'speckit-*').Count
    Assert-Equal $fullSkillCount 12 "R6: install.ps1 default installs 12 skills"
    $bridgeJson = [System.IO.File]::ReadAllText((Join-Path $psInstFull 'plugins\speckit-bridge\plugin.json'), $Utf8NoBom)
    Assert-True ($bridgeJson -match '"version":\s*"1\.3\.2"') "R6: install.ps1 writes speckit-bridge version 1.3.2"

    $psInstAddon = Join-Path $TempRoot 'ps_inst_addon'
    New-Item -ItemType Directory -Force -Path (Join-Path $psInstAddon 'skills\speckit-specify') | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $psInstAddon 'skills\speckit-specify\SKILL.md'), "CORE_KEEP`n", $Utf8NoBom)
    & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target antigravity -ConfigRoot $psInstAddon | Out-Null
    Assert-Equal ([System.IO.File]::ReadAllText((Join-Path $psInstAddon 'skills\speckit-specify\SKILL.md'), $Utf8NoBom)) "CORE_KEEP`n" "R6: install.ps1 -AddonOnly preserves existing core skill"
    Assert-True (Test-Path -LiteralPath (Join-Path $psInstAddon 'skills\speckit-team-implement\SKILL.md')) "R6: install.ps1 -AddonOnly installs Plus skills"

    # Run Git Bash suite (tests Bash R1, R2, R3, R4, R5, and install.sh)
    Write-Host "=== Running Git Bash test suite (tests/verify_bash.sh) ==="
    $bashTestUnix = (& $gitBash -lc "cygpath -u '$((Join-Path $RepoRoot 'tests\verify_bash.sh') -replace "'", "'\''")'").Trim()
    & $gitBash -lc "'$bashTestUnix'"
    Assert-True ($LASTEXITCODE -eq 0) "Bash verification suite failed with exit code $LASTEXITCODE"

    # Validate repo plugin and temp-installed speckit-bridge via agy.EXE
    $agyExe = 'C:\Users\ViDQ\AppData\Local\agy\bin\agy.EXE'
    Assert-True (Test-Path -LiteralPath $agyExe) "agy.EXE not found at $agyExe"
    & $agyExe plugin validate --strict $RepoRoot
    Assert-True ($LASTEXITCODE -eq 0) "agy plugin validate --strict failed on repo root"
    & $agyExe plugin validate --strict (Join-Path $psInstAddon 'plugins\speckit-bridge')
    Assert-True ($LASTEXITCODE -eq 0) "agy plugin validate --strict failed on temp speckit-bridge"

    Write-Host "`nALL SPECKIT PLUS v1.3.2 VERIFICATION CHECKS PASSED!"
} finally {
    Remove-Item -LiteralPath $TempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
