# Keeps the iOS CI moving while the GitHub-hosted macOS runner pools are
# congested. Intended to be run periodically (every ~5 minutes, e.g. from an
# OpenCode automation):
#
#   - a dispatched run that already has a runner (in_progress)  -> do nothing
#   - a dispatched run still queued after QueueSwitchSeconds,
#     or a run whose jobs were all cancelled ("not acquired")    -> cancel it
#     and dispatch a new run with the NEXT runner image
#   - a run that really failed (a job ran and failed)           -> do nothing
#     (that is a code problem, a different pool will not help)
#   - a successful run                                          -> do nothing
#
# The rotation index is kept in %TEMP%\deliverystat-ci-runner.txt.
#
# Usage:
#   pwsh -NoProfile -File scripts/ci-auto-retry.ps1 [-Ref <branch>]
param(
    [string]$Repo = "viktoreory/delivery-stat-ios-build",
    [string]$Workflow = "ios-ci.yml",
    [string]$Ref = "main",
    [int]$QueueSwitchSeconds = 300
)

$ErrorActionPreference = "Stop"

$labels = @("macos-26", "macos-15", "macos-15-intel", "macos-26-intel")
$stateFile = Join-Path $env:TEMP "deliverystat-ci-runner.txt"

$index = 0
if (Test-Path $stateFile) {
    $saved = Get-Content $stateFile -Raw -ErrorAction SilentlyContinue
    if ($saved -and $saved.Trim() -match "^\d+$") {
        $index = [int]$saved.Trim() % $labels.Count
    }
}
$current = $labels[$index]

$raw = gh run list --repo $Repo --workflow $Workflow --event workflow_dispatch --branch $Ref --limit 1 --json databaseId,status,conclusion,createdAt 2>$null
if (-not $raw) { Write-Output "no workflow_dispatch run found"; exit 0 }
$run = @($raw | ConvertFrom-Json)[0]

if ($run.status -eq "completed" -and $run.conclusion -eq "success") {
    Write-Output "run $($run.databaseId) succeeded - nothing to do"
    exit 0
}

if ($run.status -eq "in_progress") {
    Write-Output "run $($run.databaseId) is running on $current - waiting"
    exit 0
}

$switch = $false

if ($run.status -eq "completed") {
    # Distinguish "no runner was ever acquired" (jobs cancelled) from a real
    # build failure (a job ran and failed). Only the former is worth retrying
    # on another pool.
    $jobRaw = gh run view $run.databaseId --repo $Repo --json jobs 2>$null
    $jobs = @()
    if ($jobRaw) { $jobs = @(($jobRaw | ConvertFrom-Json).jobs) }
    $realFailure = @($jobs | Where-Object { $_.conclusion -eq "failure" }).Count -gt 0

    if ($realFailure) {
        Write-Output "run $($run.databaseId) failed in a job - not rotating, the code needs a look"
        exit 0
    }
    $switch = $true
} else {
    # `[datetime]::Parse(..., RoundtripKind)` returns Kind=Unspecified for a
    # trailing Z on this host, and ToUniversalTime() would then treat the UTC
    # value as local time (one hour of error). DateTimeOffset handles Z.
    $createdUtc = [datetimeoffset]::Parse(
        $run.createdAt,
        [System.Globalization.CultureInfo]::InvariantCulture
    ).UtcDateTime
    $age = ([datetime]::UtcNow - $createdUtc).TotalSeconds
    if ($age -ge $QueueSwitchSeconds) {
        $switch = $true
    } else {
        Write-Output "run $($run.databaseId) queued for $([int]$age)s (< ${QueueSwitchSeconds}s) on $current - waiting"
        exit 0
    }
}

$nextIndex = ($index + 1) % $labels.Count
$next = $labels[$nextIndex]
Write-Output "switching runner: $current -> $next (run $($run.databaseId) was $($run.status) $($run.conclusion))"

if ($run.status -ne "completed") {
    gh run cancel $run.databaseId --repo $Repo 2>$null | Out-Null
    Start-Sleep -Seconds 3
}

gh workflow run $Workflow --repo $Repo --ref $Ref -f "runner=$next"
Set-Content -Path $stateFile -Value $nextIndex -Encoding utf8
