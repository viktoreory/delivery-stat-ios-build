# Creates a private GitHub repo for this project and pushes main, so the
# macOS CI workflow starts running. Run from the project root:
#
#   ./scripts/publish-to-github.ps1                 # repo "deliverystat", private
#   ./scripts/publish-to-github.ps1 -Name my-app    # custom name
#   ./scripts/publish-to-github.ps1 -Public         # public (CI minutes are free)
param(
    [string]$Name = "deliverystat",
    [switch]$Public
)

$ErrorActionPreference = "Stop"

$gh = (Get-Command gh -ErrorAction SilentlyContinue).Source
if (-not $gh) {
    $fallback = "C:\Program Files\GitHub CLI\gh.exe"
    if (Test-Path $fallback) { $gh = $fallback } else { throw "gh not found. Install it with: winget install GitHub.cli" }
}

& $gh auth status *> $null
if ($LASTEXITCODE -ne 0) {
    Write-Host "Signing in to GitHub (a browser window will open)..." -ForegroundColor Cyan
    & $gh auth login --hostname github.com --git-protocol https --web
    if ($LASTEXITCODE -ne 0) { throw "GitHub sign-in failed." }
}

$visibility = if ($Public) { "--public" } else { "--private" }

Write-Host "Creating $Name and pushing main..." -ForegroundColor Cyan
& $gh repo create $Name $visibility --source . --remote origin --push
if ($LASTEXITCODE -ne 0) { throw "Repo creation/push failed (does the repo already exist?)." }

& $gh repo view --web
Write-Host "`nDone. Next: GitHub -> Actions tab -> 'iOS build' to see the first compile." -ForegroundColor Green
