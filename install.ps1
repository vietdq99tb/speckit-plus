[CmdletBinding()]
param(
    [switch]$AddonOnly,
    [switch]$WithGraphify,
    [ValidateSet("antigravity", "agy", "codex", "claude", "cursor", "workspace")]
    [string]$Target = "antigravity",
    [AllowEmptyString()]
    [string]$ConfigRoot = "",
    [AllowEmptyString()]
    [string]$WorkspacePath = (Get-Location).ProviderPath
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$PlusSkills = @("speckit-discuss", "speckit-council", "speckit-team-implement", "speckit-autoloop", "speckit-qa")
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Resolve-LiteralProviderPath {
    param([Parameter(Mandatory = $true)][string]$PathArg)
    return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($PathArg)
}

function Ensure-DirectoryLiteral {
    param([Parameter(Mandatory = $true)][string]$DirPath)
    if ([string]::IsNullOrWhiteSpace($DirPath)) { return }
    $resolved = Resolve-LiteralProviderPath $DirPath
    [void][System.IO.Directory]::CreateDirectory($resolved)
}

function Clear-FileReadOnly {
    param([Parameter(Mandatory = $true)][string]$FilePath)
    $parentDir = Split-Path -Parent $FilePath
    if (-not [string]::IsNullOrWhiteSpace($parentDir) -and (Test-Path -LiteralPath $parentDir -PathType Container)) {
        $pItem = Get-Item -LiteralPath $parentDir -Force
        if (($pItem.Attributes -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
            $pItem.Attributes = $pItem.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly)
        }
    }
    if (Test-Path -LiteralPath $FilePath -PathType Leaf) {
        $item = Get-Item -LiteralPath $FilePath -Force
        if (($item.Attributes -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
            $item.Attributes = $item.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly)
        }
    }
}

function Clear-DirectoryReadOnly {
    param(
        [Parameter(Mandatory = $true)][string]$DirPath,
        [switch]$NoRecurse
    )
    if (-not (Test-Path -LiteralPath $DirPath -PathType Container)) { return }
    $rootItem = Get-Item -LiteralPath $DirPath -Force
    if (($rootItem.Attributes -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
        $rootItem.Attributes = $rootItem.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly)
    }
    if ($NoRecurse) { return }
    foreach ($item in @(Get-ChildItem -LiteralPath $DirPath -Recurse -Force)) {
        if ($null -ne $item -and (($item.Attributes -band [System.IO.FileAttributes]::ReadOnly) -ne 0)) {
            $item.Attributes = $item.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly)
        }
    }
}

function ConvertTo-Utf8LfString {
    param([AllowEmptyString()][string]$Text)
    if ($null -eq $Text) { return "" }
    return $Text.TrimStart([char]0xFEFF).Replace("`r`n", "`n").Replace("`r", "`n")
}

function Write-Utf8NoBomFile {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Content
    )
    Clear-FileReadOnly $FilePath
    if ([System.IO.File]::Exists($FilePath)) {
        $bytes = $Utf8NoBom.GetBytes($Content)
        $fs = [System.IO.File]::Open($FilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
        try {
            $fs.SetLength(0)
            if ($bytes.Length -gt 0) {
                $fs.Write($bytes, 0, $bytes.Length)
            }
        } finally {
            $fs.Dispose()
        }
    } else {
        [System.IO.File]::WriteAllText($FilePath, $Content, $Utf8NoBom)
    }
}

function Convert-DirectoryTextFilesToUtf8Lf {
    param([Parameter(Mandatory = $true)][string]$DirPath)
    $textExts = @(".md", ".mdc", ".ps1", ".psm1", ".sh", ".bash", ".py", ".js", ".mjs", ".cjs", ".json", ".yml", ".yaml", ".svg", ".txt")
    $files = Get-ChildItem -LiteralPath $DirPath -Recurse -File -Force
    foreach ($f in $files) {
        if (($f.Name.Length -gt 1) -and ($f.Name.Substring(1).Contains('.')) -and ($textExts -contains $f.Extension.ToLowerInvariant())) {
            $raw = [System.IO.File]::ReadAllText($f.FullName, $Utf8NoBom)
            $norm = ConvertTo-Utf8LfString $raw
            Write-Utf8NoBomFile -FilePath $f.FullName -Content $norm
        }
    }
}

if ($Target -eq "workspace") {
    if ([string]::IsNullOrWhiteSpace($WorkspacePath)) {
        throw "WorkspacePath cannot be empty or whitespace when -Target is 'workspace'."
    }
    if ($PSBoundParameters.ContainsKey('ConfigRoot') -and (-not [string]::IsNullOrEmpty($ConfigRoot))) {
        Write-Host "[WARN] -ConfigRoot is ignored when -Target is 'workspace' (using -WorkspacePath)."
    }
    $WorkspacePath = Resolve-LiteralProviderPath $WorkspacePath
} else {
    if ($PSBoundParameters.ContainsKey('ConfigRoot') -and [string]::IsNullOrWhiteSpace($ConfigRoot)) {
        throw "ConfigRoot cannot be empty or whitespace when specified."
    }
    if (-not [string]::IsNullOrWhiteSpace($ConfigRoot)) {
        $ConfigRoot = Resolve-LiteralProviderPath $ConfigRoot
    }
    if (-not [string]::IsNullOrWhiteSpace($WorkspacePath)) {
        $WorkspacePath = Resolve-LiteralProviderPath $WorkspacePath
    }
}

if ($IsWindows -or ($env:OS -eq 'Windows_NT')) {
    if (-not [string]::IsNullOrWhiteSpace($env:HOME) -and ($env:HOME -match '^[A-Za-z]:[\\/]')) {
        $EffectiveHome = $env:HOME
    } elseif (-not [string]::IsNullOrWhiteSpace($env:USERPROFILE)) {
        $EffectiveHome = $env:USERPROFILE
    } else {
        $EffectiveHome = $HOME
    }
} else {
    $EffectiveHome = if (-not [string]::IsNullOrWhiteSpace($env:HOME)) { $env:HOME } else { $HOME }
}

switch ($Target) {
    { $_ -in @("antigravity", "agy") } {
        $BaseDir = if ($ConfigRoot) { $ConfigRoot } else { Join-Path $EffectiveHome ".gemini\config" }
        $SkillsDir = Join-Path $BaseDir "skills"
    }
    "codex" {
        $BaseDir = if ($ConfigRoot) { $ConfigRoot } else { Join-Path $EffectiveHome ".codex" }
        $SkillsDir = if ($ConfigRoot) { Join-Path $ConfigRoot "skills" } else { Join-Path $EffectiveHome ".agents\skills" }
    }
    "claude" {
        $BaseDir = if ($ConfigRoot) { $ConfigRoot } else { Join-Path $EffectiveHome ".claude" }
        $SkillsDir = Join-Path $BaseDir "skills"
    }
    "cursor" {
        $BaseDir = if ($ConfigRoot) { $ConfigRoot } else { Join-Path $EffectiveHome ".cursor" }
        $SkillsDir = Join-Path $BaseDir "skills"
    }
    "workspace" {
        $BaseDir = Join-Path $WorkspacePath ".agents"
        $SkillsDir = Join-Path $BaseDir "skills"
    }
}

if ($Target -in @("antigravity", "agy")) {
    $GraphDestDir = Join-Path $BaseDir "plugins\speckit-graph"
} else {
    $GraphDestDir = Join-Path $SkillsDir "speckit-graph"
}
$HadExistingGraph = Test-Path -LiteralPath $GraphDestDir

if ($Target -eq "workspace") {
    Clear-DirectoryReadOnly $WorkspacePath -NoRecurse
}
Clear-DirectoryReadOnly $BaseDir -NoRecurse
Ensure-DirectoryLiteral $SkillsDir
Clear-DirectoryReadOnly $SkillsDir -NoRecurse

$SourceSkills = Get-ChildItem -LiteralPath (Join-Path $RepoRoot "skills") -Directory -Force | Where-Object { $_.Name -like 'speckit-*' }
foreach ($skill in $SourceSkills) {
    if ($AddonOnly -and ($PlusSkills -notcontains $skill.Name)) {
        Write-Host "[SKIP] Core skill preserved: $($skill.Name)"
        continue
    }
    $destSkillDir = Join-Path $SkillsDir $skill.Name
    # Remove existing target directory first so Copy-Item never nests skills/<name>/<name>/ on reinstall
    if (Test-Path -LiteralPath $destSkillDir) {
        Clear-DirectoryReadOnly $destSkillDir
        Remove-Item -LiteralPath $destSkillDir -Recurse -Force
    }
    Copy-Item -LiteralPath $skill.FullName -Destination $destSkillDir -Recurse -Force
    Clear-DirectoryReadOnly $destSkillDir
    Convert-DirectoryTextFilesToUtf8Lf -DirPath $destSkillDir
    Write-Host "[OK] Installed skill: $($skill.Name) -> $destSkillDir"
}

$BridgeSource = ConvertTo-Utf8LfString ([System.IO.File]::ReadAllText((Join-Path $RepoRoot "rules\AGENTS.md"), $Utf8NoBom))

if ($Target -in @("antigravity", "agy")) {
    $BridgePluginDir = Join-Path $BaseDir "plugins\speckit-bridge"
    Clear-DirectoryReadOnly (Join-Path $BaseDir "plugins") -NoRecurse
    Clear-DirectoryReadOnly $BridgePluginDir
    Ensure-DirectoryLiteral (Join-Path $BridgePluginDir "rules")
    Ensure-DirectoryLiteral (Join-Path $BridgePluginDir "assets")
    Clear-DirectoryReadOnly $BridgePluginDir
    $LogoSrc = Join-Path $RepoRoot "assets\logo.svg"
    if (-not (Test-Path -LiteralPath $LogoSrc -PathType Leaf)) {
        throw "Bridge logo file not found: $LogoSrc"
    }
    $LogoContent = ConvertTo-Utf8LfString ([System.IO.File]::ReadAllText($LogoSrc, $Utf8NoBom))
    Write-Utf8NoBomFile -FilePath (Join-Path $BridgePluginDir "assets\logo.svg") -Content $LogoContent
    $BridgeManifest = ConvertTo-Utf8LfString @'
{
  "$schema": "https://antigravity.google/schemas/v1/plugin.json",
  "name": "speckit-bridge",
  "displayName": "SpecKit Plus Workflow Bridge",
  "version": "1.7.0",
  "description": "Automatic cross-session context bridge (Rules 1-5): per-feature discussion binding, optional code-graph artifact consumption, open-task convergence deduplication, implementation/autoloop recommender, and /speckit-qa session report intake & post-convergence verification hints for SpecKit Plus (14 bundled skills: 9 core + 5 Plus).",
  "logo": "assets/logo.svg",
  "author": {
    "name": "vietdq99tb",
    "url": "https://github.com/vietdq99tb"
  },
  "repository": "https://github.com/vietdq99tb/speckit-plus",
  "license": "MIT"
}
'@
    Write-Utf8NoBomFile -FilePath (Join-Path $BridgePluginDir "plugin.json") -Content $BridgeManifest
    Write-Utf8NoBomFile -FilePath (Join-Path $BridgePluginDir "rules\AGENTS.md") -Content $BridgeSource
    Convert-DirectoryTextFilesToUtf8Lf -DirPath $BridgePluginDir
    Write-Host "[OK] Installed Antigravity bridge plugin -> $BridgePluginDir"
}
elseif ($Target -eq "claude") {
    $RulesDir = Join-Path $BaseDir "rules"
    Ensure-DirectoryLiteral $RulesDir
    $ClaudeBridgeFile = Join-Path $RulesDir "speckit-bridge.md"
    Write-Utf8NoBomFile -FilePath $ClaudeBridgeFile -Content $BridgeSource
    Write-Host "[OK] Installed Claude Code bridge rule -> $ClaudeBridgeFile"
}
elseif ($Target -eq "cursor") {
    $RulesDir = Join-Path $BaseDir "rules"
    Ensure-DirectoryLiteral $RulesDir
    $CursorBridgeFile = Join-Path $RulesDir "speckit-bridge.mdc"
    $MdcContent = ConvertTo-Utf8LfString ("---`ndescription: SpecKit Plus Workflow Bridge Rules`nalwaysApply: true`n---`n`n" + $BridgeSource)
    Write-Utf8NoBomFile -FilePath $CursorBridgeFile -Content $MdcContent
    Write-Host "[OK] Installed Cursor bridge rule -> $CursorBridgeFile"
}
else {
    # codex or workspace: upsert managed block in AGENTS.md
    $AgentsFile = if ($Target -eq "codex") { Join-Path $BaseDir "AGENTS.md" } else { Join-Path $WorkspacePath "AGENTS.md" }
    Ensure-DirectoryLiteral (Split-Path -Parent $AgentsFile)
    Clear-FileReadOnly $AgentsFile
    $StartTag = "<!-- SPECKIT-PLUS-BRIDGE:START -->"
    $EndTag = "<!-- SPECKIT-PLUS-BRIDGE:END -->"
    $ManagedBlock = "$StartTag`n$($BridgeSource.Trim())`n$EndTag`n"
    if (Test-Path -LiteralPath $AgentsFile) {
        $Existing = ConvertTo-Utf8LfString ([System.IO.File]::ReadAllText($AgentsFile, $Utf8NoBom))
        $Pattern = "(?s)" + [regex]::Escape($StartTag) + ".*?" + [regex]::Escape($EndTag) + "[ \t]*\r?\n?"
        if ($Existing -match $Pattern) {
            $occ = [ref]0
            $Updated = [regex]::Replace($Existing, $Pattern, {
                param($m)
                $occ.Value++
                if ($occ.Value -eq 1) { $ManagedBlock } else { '' }
            })
            $Updated = ([regex]::Replace((ConvertTo-Utf8LfString $Updated), "`n{3,}", "`n`n")).TrimEnd("`n") + "`n"
        } elseif ([string]::IsNullOrWhiteSpace($Existing)) {
            $Updated = $ManagedBlock
        } else {
            $Updated = $Existing.TrimEnd() + "`n`n" + $ManagedBlock
        }
        $Updated = ConvertTo-Utf8LfString $Updated
        Write-Utf8NoBomFile -FilePath $AgentsFile -Content $Updated
    } else {
        Write-Utf8NoBomFile -FilePath $AgentsFile -Content $ManagedBlock
    }
    Write-Host "[OK] Installed bridge rules block -> $AgentsFile"
}

if ($WithGraphify -or $HadExistingGraph) {
    $GraphAddonDir = Join-Path $RepoRoot "addons\speckit-graph"
    if (-not (Test-Path -LiteralPath $GraphAddonDir -PathType Container)) {
        throw "Optional Graphify addon directory not found: $GraphAddonDir"
    }
    $GraphVerb = if ($WithGraphify) { "Installed" } else { "Upgraded existing" }
    if ($Target -in @("antigravity", "agy")) {
        Ensure-DirectoryLiteral (Join-Path $BaseDir "plugins")
        Clear-DirectoryReadOnly (Join-Path $BaseDir "plugins") -NoRecurse
        if (Test-Path -LiteralPath $GraphDestDir) {
            Clear-DirectoryReadOnly $GraphDestDir
            Remove-Item -LiteralPath $GraphDestDir -Recurse -Force
        }
        Copy-Item -LiteralPath $GraphAddonDir -Destination $GraphDestDir -Recurse -Force
        Clear-DirectoryReadOnly $GraphDestDir
        Convert-DirectoryTextFilesToUtf8Lf -DirPath $GraphDestDir
        Write-Host "[OK] $GraphVerb Antigravity Graphify addon plugin -> $GraphDestDir"
    } else {
        $GraphSkillSrc = Join-Path $GraphAddonDir "skills\speckit-graph"
        if (-not (Test-Path -LiteralPath $GraphSkillSrc -PathType Container)) {
            throw "Optional Graphify skill directory not found: $GraphSkillSrc"
        }
        if (Test-Path -LiteralPath $GraphDestDir) {
            Clear-DirectoryReadOnly $GraphDestDir
            Remove-Item -LiteralPath $GraphDestDir -Recurse -Force
        }
        Copy-Item -LiteralPath $GraphSkillSrc -Destination $GraphDestDir -Recurse -Force
        Clear-DirectoryReadOnly $GraphDestDir
        Convert-DirectoryTextFilesToUtf8Lf -DirPath $GraphDestDir
        Write-Host "[OK] $GraphVerb optional Graphify skill: speckit-graph -> $GraphDestDir"
    }
}

Write-Host "`nSpecKit Plus v1.7.0 installation complete for target '$Target'!"
