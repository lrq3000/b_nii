param(
  [string]$CommitMessage = "Update NIfTI viewer and data",
  [string]$Remote = "origin",
  [string]$Branch = "main",
  [switch]$SkipConvert,
  [switch]$DryRun
)

$ErrorActionPreference = "Stop"

function Invoke-Step([string]$Command) {
  Write-Host "> $Command"
  if ($DryRun) { return }
  Invoke-Expression $Command
  if ($LASTEXITCODE -ne 0) {
    throw "Command failed: $Command"
  }
}

function Ensure-Tool([string]$Name) {
  if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
    throw "Required tool not found: $Name"
  }
}

$repoRoot = (Resolve-Path ".").Path
$convertScript = Join-Path $repoRoot "scripts/convert_dicoms_to_nii.ps1"

Ensure-Tool git

if (-not (Test-Path -LiteralPath (Join-Path $repoRoot ".git"))) {
  throw "This folder is not a git repository: $repoRoot"
}

if (-not (Test-Path -LiteralPath $convertScript)) {
  throw "Conversion script not found: $convertScript"
}

if (-not $SkipConvert) {
  Invoke-Step "powershell -ExecutionPolicy Bypass -File `"$convertScript`""
}

$remoteExists = git remote
if ($LASTEXITCODE -ne 0) {
  throw "Unable to list git remotes."
}
if (-not ($remoteExists -contains $Remote)) {
  throw "Git remote '$Remote' does not exist."
}

Invoke-Step "git add ."

$staged = git diff --cached --name-only
if ($LASTEXITCODE -ne 0) {
  throw "Unable to inspect staged changes."
}

if ([string]::IsNullOrWhiteSpace(($staged -join ""))) {
  Write-Host "No staged changes after conversion. Nothing to commit or push."
  exit 0
}

Invoke-Step "git commit -m `"$CommitMessage`""
Invoke-Step "git push $Remote $Branch"

Write-Host "Deployment completed."
