[CmdletBinding()]
param(
    [switch]$AddonOnly,
    [string]$ConfigRoot = "$HOME\.gemini\config"
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path

$PlusSkills = @("speckit-discuss", "speckit-council", "speckit-team-implement")
$SkillsDir = Join-Path $ConfigRoot "skills"
$BridgePluginDir = Join-Path $ConfigRoot "plugins\speckit-bridge"

New-Item -ItemType Directory -Force -Path $SkillsDir, (Join-Path $BridgePluginDir "rules") | Out-Null

$SourceSkills = Get-ChildItem -Path (Join-Path $RepoRoot "skills") -Directory
foreach ($skill in $SourceSkills) {
    if ($AddonOnly -and ($PlusSkills -notcontains $skill.Name)) {
        Write-Host "[SKIP] Core skill preserved: $($skill.Name)"
        continue
    }
    $target = Join-Path $SkillsDir $skill.Name
    Copy-Item -LiteralPath $skill.FullName -Destination $target -Recurse -Force
    Write-Host "[OK] Installed skill: $($skill.Name) -> $target"
}

$BridgeManifest = @{
    name        = "speckit-bridge"
    displayName = "SpecKit Plus Workflow Bridge"
    version     = "1.1.0"
    description = "Automatic cross-session context bridge and dual implementation recommender for SpecKit Plus."
} | ConvertTo-Json -Depth 4

Set-Content -LiteralPath (Join-Path $BridgePluginDir "plugin.json") -Value $BridgeManifest -Encoding UTF8
Copy-Item -LiteralPath (Join-Path $RepoRoot "rules\AGENTS.md") -Destination (Join-Path $BridgePluginDir "rules\AGENTS.md") -Force
Write-Host "[OK] Installed bridge rule plugin -> $BridgePluginDir"
Write-Host "`nSpecKit Plus installation complete! Open a new Antigravity chat session (or check Customizations -> Plugins) to activate."
