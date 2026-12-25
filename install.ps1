[CmdletBinding()]
param(
    [switch]$AddonOnly,
    [switch]$WithGraphify,
    [ValidateSet("antigravity", "agy", "codex", "claude", "cursor", "workspace")]
    [string]$Target = "antigravity",
    [string]$ConfigRoot = "",
    [string]$WorkspacePath = (Get-Location).ProviderPath
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$PlusSkills = @("speckit-discuss", "speckit-council", "speckit-team-implement", "speckit-autoloop")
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

if (-not [string]::IsNullOrWhiteSpace($ConfigRoot)) {
    $ConfigRoot = Resolve-LiteralProviderPath $ConfigRoot
}
if (-not [string]::IsNullOrWhiteSpace($WorkspacePath)) {
    $WorkspacePath = Resolve-LiteralProviderPath $WorkspacePath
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

Ensure-DirectoryLiteral $SkillsDir

$SourceSkills = Get-ChildItem -LiteralPath (Join-Path $RepoRoot "skills") -Directory
foreach ($skill in $SourceSkills) {
    if ($AddonOnly -and ($PlusSkills -notcontains $skill.Name)) {
        Write-Host "[SKIP] Core skill preserved: $($skill.Name)"
        continue
    }
    $destSkillDir = Join-Path $SkillsDir $skill.Name
    # Remove existing target directory first so Copy-Item never nests skills/<name>/<name>/ on reinstall
    if (Test-Path -LiteralPath $destSkillDir) {
        Remove-Item -LiteralPath $destSkillDir -Recurse -Force
    }
    Copy-Item -LiteralPath $skill.FullName -Destination $destSkillDir -Recurse -Force
    Write-Host "[OK] Installed skill: $($skill.Name) -> $destSkillDir"
}

$BridgeSource = [System.IO.File]::ReadAllText((Join-Path $RepoRoot "rules\AGENTS.md"), $Utf8NoBom)

if ($Target -in @("antigravity", "agy")) {
    $BridgePluginDir = Join-Path $BaseDir "plugins\speckit-bridge"
    Ensure-DirectoryLiteral (Join-Path $BridgePluginDir "rules")
    $BridgeManifest = @'
{
  "$schema": "https://antigravity.google/schemas/v1/plugin.json",
  "name": "speckit-bridge",
  "displayName": "SpecKit Plus Workflow Bridge",
  "version": "1.6.1",
  "description": "Automatic cross-session context bridge, per-feature discussion binding, optional code-graph artifact consumption, open-task convergence deduplication, and implementation/autoloop recommender for SpecKit Plus.",
  "author": {
    "name": "vietdq99tb",
    "url": "https://github.com/vietdq99tb"
  },
  "repository": "https://github.com/vietdq99tb/speckit-plus",
  "license": "MIT"
}
'@
    [System.IO.File]::WriteAllText((Join-Path $BridgePluginDir "plugin.json"), $BridgeManifest, $Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $BridgePluginDir "rules\AGENTS.md"), $BridgeSource, $Utf8NoBom)
    Write-Host "[OK] Installed Antigravity bridge plugin -> $BridgePluginDir"
}
elseif ($Target -eq "claude") {
    $RulesDir = Join-Path $BaseDir "rules"
    Ensure-DirectoryLiteral $RulesDir
    [System.IO.File]::WriteAllText((Join-Path $RulesDir "speckit-bridge.md"), $BridgeSource, $Utf8NoBom)
    Write-Host "[OK] Installed Claude Code bridge rule -> $(Join-Path $RulesDir 'speckit-bridge.md')"
}
elseif ($Target -eq "cursor") {
    $RulesDir = Join-Path $BaseDir "rules"
    Ensure-DirectoryLiteral $RulesDir
    $MdcContent = "---`ndescription: SpecKit Plus Workflow Bridge Rules`nalwaysApply: true`n---`n`n" + $BridgeSource
    [System.IO.File]::WriteAllText((Join-Path $RulesDir "speckit-bridge.mdc"), $MdcContent, $Utf8NoBom)
    Write-Host "[OK] Installed Cursor bridge rule -> $(Join-Path $RulesDir 'speckit-bridge.mdc')"
}
else {
    # codex or workspace: upsert managed block in AGENTS.md
    $AgentsFile = if ($Target -eq "codex") { Join-Path $BaseDir "AGENTS.md" } else { Join-Path $WorkspacePath "AGENTS.md" }
    Ensure-DirectoryLiteral (Split-Path -Parent $AgentsFile)
    $StartTag = "<!-- SPECKIT-PLUS-BRIDGE:START -->"
    $EndTag = "<!-- SPECKIT-PLUS-BRIDGE:END -->"
    $ManagedBlock = "$StartTag`n$($BridgeSource.Trim())`n$EndTag`n"
    if (Test-Path -LiteralPath $AgentsFile) {
        $Existing = [System.IO.File]::ReadAllText($AgentsFile, $Utf8NoBom)
        $Pattern = "(?s)" + [regex]::Escape($StartTag) + ".*?" + [regex]::Escape($EndTag) + "\r?\n?"
        if ($Existing -match $Pattern) {
            $Updated = [regex]::Replace($Existing, $Pattern, { param($m) $ManagedBlock })
        } elseif ([string]::IsNullOrWhiteSpace($Existing)) {
            $Updated = $ManagedBlock
        } else {
            $Updated = $Existing.TrimEnd() + "`n`n" + $ManagedBlock
        }
        [System.IO.File]::WriteAllText($AgentsFile, $Updated, $Utf8NoBom)
    } else {
        [System.IO.File]::WriteAllText($AgentsFile, $ManagedBlock, $Utf8NoBom)
    }
    Write-Host "[OK] Installed bridge rules block -> $AgentsFile"
}

if ($WithGraphify) {
    $GraphAddonDir = Join-Path $RepoRoot "addons\speckit-graph"
    if (-not (Test-Path -LiteralPath $GraphAddonDir -PathType Container)) {
        throw "Optional Graphify addon directory not found: $GraphAddonDir"
    }
    if ($Target -in @("antigravity", "agy")) {
        $GraphPluginDir = Join-Path $BaseDir "plugins\speckit-graph"
        Ensure-DirectoryLiteral (Join-Path $BaseDir "plugins")
        if (Test-Path -LiteralPath $GraphPluginDir) {
            Remove-Item -LiteralPath $GraphPluginDir -Recurse -Force
        }
        Copy-Item -LiteralPath $GraphAddonDir -Destination $GraphPluginDir -Recurse -Force
        Write-Host "[OK] Installed Antigravity Graphify addon plugin -> $GraphPluginDir"
    } else {
        $GraphSkillSrc = Join-Path $GraphAddonDir "skills\speckit-graph"
        if (-not (Test-Path -LiteralPath $GraphSkillSrc -PathType Container)) {
            throw "Optional Graphify skill directory not found: $GraphSkillSrc"
        }
        $DestGraphSkillDir = Join-Path $SkillsDir "speckit-graph"
        if (Test-Path -LiteralPath $DestGraphSkillDir) {
            Remove-Item -LiteralPath $DestGraphSkillDir -Recurse -Force
        }
        Copy-Item -LiteralPath $GraphSkillSrc -Destination $DestGraphSkillDir -Recurse -Force
        Write-Host "[OK] Installed optional Graphify skill: speckit-graph -> $DestGraphSkillDir"
    }
}

Write-Host "`nSpecKit Plus v1.6.1 installation complete for target '$Target'!"
