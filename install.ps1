param(
    [string]$SkillsDir = (Join-Path $HOME ".agents\skills"),
    [string]$AgentsDir = (Join-Path $HOME ".omp\agent\agents"),
    [switch]$DryRun,
    [switch]$NoBackup
)

$ErrorActionPreference = "Stop"
$PackageRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$Stamp = Get-Date -Format "yyyyMMdd-HHmmss"

function Copy-ItemSafe {
    param(
        [string]$Source,
        [string]$Destination,
        [switch]$IsDirectory
    )
    $exists = Test-Path -LiteralPath $Destination
    if ($DryRun) {
        $action = if ($exists -and -not $NoBackup) { "backup + overwrite" } elseif ($exists) { "overwrite" } else { "create" }
        Write-Host "[DRY-RUN] $action : $Source -> $Destination"
        return
    }
    $parent = Split-Path -Parent $Destination
    if (-not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    if ($exists -and -not $NoBackup) {
        $backup = "$Destination.bak.$Stamp"
        Move-Item -LiteralPath $Destination -Destination $backup -Force
        Write-Host "[BACKUP] $Destination -> $backup"
    }
    if ($IsDirectory) {
        if (Test-Path -LiteralPath $Destination) {
            Remove-Item -LiteralPath $Destination -Recurse -Force
        }
        Copy-Item -LiteralPath $Source -Destination $Destination -Recurse -Force
    } else {
        Copy-Item -LiteralPath $Source -Destination $Destination -Force
    }
    Write-Host "[OK] $Destination"
}

$skillDirs = Get-ChildItem -LiteralPath (Join-Path $PackageRoot "skills") -Directory
foreach ($dir in $skillDirs) {
    Copy-ItemSafe -Source $dir.FullName -Destination (Join-Path $SkillsDir $dir.Name) -IsDirectory
}

$agentFiles = Get-ChildItem -LiteralPath (Join-Path $PackageRoot "agents") -Filter "*.md" -File
foreach ($file in $agentFiles) {
    Copy-ItemSafe -Source $file.FullName -Destination (Join-Path $AgentsDir $file.Name)
}

Write-Host ""
if ($DryRun) {
    Write-Host "Dry run complete. No files were changed."
} else {
    Write-Host "Installed $($skillDirs.Count) skills to $SkillsDir and $($agentFiles.Count) agents to $AgentsDir."
    Write-Host "Verify with: omp skill list --json"
}
