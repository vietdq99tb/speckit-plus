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
            version = '1.3.1'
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

        # (f) inherit mode: tracked WT edit + untracked file deletion
        [System.IO.File]::WriteAllText((Join-Path $r1Dir 'src\app.py'), "def v(): return 10`n", $Utf8NoBom)
        [System.IO.File]::WriteAllText((Join-Path $r1Dir 'src\untracked.py'), "x = 1`n", $Utf8NoBom)
        $traceInh = Get-WaveVerifiedTrace -BaseSha $baseSha -TasksPath 'specs/001/tasks.md' -WaveFiles @('src/app.py', 'src/untracked.py')
        $stateInh = [ordered]@{
            version = '1.3.1'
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
            version = '1.3.1'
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
    # R3 & R4: rules/AGENTS.md, speckit-specify, speckit-converge checks
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] R3 & R4: AGENTS.md, specify, converge rule checks ==="
    $agentsMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'rules\AGENTS.md'), $Utf8NoBom)
    $specifyMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-specify\SKILL.md'), $Utf8NoBom)
    $convergeMd = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'skills\speckit-converge\SKILL.md'), $Utf8NoBom)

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
    # R6: Version 1.3.1, UTF-8 no-BOM LF encoding, installers, agy strict
    # ------------------------------------------------------------------
    Write-Host "=== [PS1] R6: Version, UTF-8 no-BOM LF, installers, agy validate --strict ==="
    $allRepoFiles = Get-ChildItem -LiteralPath $RepoRoot -Recurse -File | Where-Object { $_.FullName -notmatch '\\\.git\\' }
    foreach ($rf in $allRepoFiles) {
        $bytes = [System.IO.File]::ReadAllBytes($rf.FullName)
        $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
        Assert-True (-not $hasBom) "R6: File has UTF-8 BOM: $($rf.FullName)"
        $text = $Utf8NoBom.GetString($bytes)
        Assert-True (-not $text.Contains("`r`n")) "R6: File contains CRLF: $($rf.FullName)"
        if ($rf.Name -ne 'Verify-SpecKitPlus.ps1' -and $rf.Name -ne 'verify_bash.sh') {
            Assert-True ($text -notmatch '1\.3\.0') "R6: Stale 1.3.0 reference found in $($rf.FullName)"
        }
    }

    $readmeEn = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'README.md'), $Utf8NoBom)
    $readmeVi = [System.IO.File]::ReadAllText((Join-Path $RepoRoot 'README.vi.md'), $Utf8NoBom)
    Assert-True ($readmeEn -match '1\.4\.x' -and $readmeEn -match 'v1\.4\.5\+') "R6: README.md preserves specify-cli 1.4.x / v1.4.5+"
    Assert-True ($readmeVi -match 'v1\.4\.5\+') "R6: README.vi.md preserves specify-cli v1.4.5+"

    # Test install.ps1 against isolated temp -ConfigRoot (default 12 skills & -AddonOnly)
    $psInstFull = Join-Path $TempRoot 'ps_inst_full'
    & (Join-Path $RepoRoot 'install.ps1') -Target antigravity -ConfigRoot $psInstFull | Out-Null
    $fullSkillCount = (Get-ChildItem -LiteralPath (Join-Path $psInstFull 'skills') -Directory -Filter 'speckit-*').Count
    Assert-Equal $fullSkillCount 12 "R6: install.ps1 default installs 12 skills"
    $bridgeJson = [System.IO.File]::ReadAllText((Join-Path $psInstFull 'plugins\speckit-bridge\plugin.json'), $Utf8NoBom)
    Assert-True ($bridgeJson -match '"version":\s*"1\.3\.1"') "R6: install.ps1 writes speckit-bridge version 1.3.1"

    $psInstAddon = Join-Path $TempRoot 'ps_inst_addon'
    New-Item -ItemType Directory -Force -Path (Join-Path $psInstAddon 'skills\speckit-specify') | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $psInstAddon 'skills\speckit-specify\SKILL.md'), "CORE_KEEP`n", $Utf8NoBom)
    & (Join-Path $RepoRoot 'install.ps1') -AddonOnly -Target antigravity -ConfigRoot $psInstAddon | Out-Null
    Assert-Equal ([System.IO.File]::ReadAllText((Join-Path $psInstAddon 'skills\speckit-specify\SKILL.md'), $Utf8NoBom)) "CORE_KEEP`n" "R6: install.ps1 -AddonOnly preserves existing core skill"
    Assert-True (Test-Path -LiteralPath (Join-Path $psInstAddon 'skills\speckit-team-implement\SKILL.md')) "R6: install.ps1 -AddonOnly installs Plus skills"

    # Run Git Bash suite (tests Bash R1, R2, R5, and install.sh)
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

    Write-Host "`nALL SPECKIT PLUS v1.3.1 VERIFICATION CHECKS PASSED!"
} finally {
    Remove-Item -LiteralPath $TempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
