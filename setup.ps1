$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$SrcSkill = Join-Path $RepoRoot "skills\yoink"

$Targets = @(
    (Join-Path $HOME ".gemini\config\skills\yoink"),
    (Join-Path $HOME ".gemini\antigravity\skills\yoink"),
    (Join-Path $HOME ".gemini\skills\yoink")
)

foreach ($Dest in $Targets) {
    New-Item -ItemType Directory -Force -Path $Dest | Out-Null
    Copy-Item -Path (Join-Path $SrcSkill "*") -Destination $Dest -Recurse -Force
    Write-Host "[OK] Installed Yoink skill to $Dest"
}
