# Runs inside an ios-ci.yml workflow run on ubuntu-latest. Watches the macOS
# jobs of that run: if they are still queued after QueueSwitchSeconds (default
# 300s), it dispatches the same branch on the next runner pool. The new run
# shares the workflow's concurrency group, so it cancels this run. If any
# macOS job already got a runner, or completed, this script just exits.
param(
    [Parameter(Mandatory = $true)][string]$RunId,
    [Parameter(Mandatory = $true)][string]$Ref,
    [string]$Repo = "viktoreory/delivery-stat-ios-build",
    [int]$QueueSwitchSeconds = 300,
    [int]$PollSeconds = 20,
    [int]$MaxMinutes = 18
)

$ErrorActionPreference = "Stop"

$labels = @("macos-26", "macos-15", "macos-15-intel", "macos-26-intel")
$macJobNames = @("Compile (no signing)", "Archive unsigned .ipa (sideload)")

function Get-RunInfo {
    $raw = gh api "repos/$Repo/actions/runs/$RunId" 2>$null
    if (-not $raw) { return $null }
    return $raw | ConvertFrom-Json
}

function Get-RunJobs {
    $raw = gh api "repos/$Repo/actions/runs/$RunId/jobs?per_page=100" 2>$null
    if (-not $raw) { return @() }
    return @(($raw | ConvertFrom-Json).jobs)
}

$runInfo = Get-RunInfo
if (-not $runInfo) {
    Write-Output "run $RunId not readable - nothing to rotate"
    exit 0
}

$createdUtc = [datetimeoffset]::Parse(
    $runInfo.created_at,
    [System.Globalization.CultureInfo]::InvariantCulture
).UtcDateTime
$deadline = (Get-Date).AddMinutes($MaxMinutes)

Write-Output "watching run $RunId on branch $Ref (created $($runInfo.created_at))"

while ((Get-Date) -lt $deadline) {
    $jobs = @(Get-RunJobs)
    $macJobs = @($jobs | Where-Object { $_.name -in $macJobNames })

    if ($macJobs.Count -eq 0) {
        Write-Output "no macOS jobs visible yet - waiting"
        Start-Sleep -Seconds $PollSeconds
        continue
    }

    $running = @($macJobs | Where-Object { $_.status -in @("in_progress", "waiting") })
    if ($running.Count -gt 0) {
        Write-Output "a macOS job already has a runner ($($running[0].name): $($running[0].status)) - not rotating"
        exit 0
    }

    $completed = @($macJobs | Where-Object { $_.status -eq "completed" })
    $switch = $false

    if ($completed.Count -gt 0) {
        $realFailure = @($completed | Where-Object { $_.conclusion -eq "failure" }).Count -gt 0
        if ($realFailure) {
            Write-Output "a macOS job failed - not rotating, the code needs a look"
            exit 0
        }
        $hasSuccess = @($completed | Where-Object { $_.conclusion -eq "success" }).Count -gt 0
        if ($hasSuccess) {
            Write-Output "a macOS job already succeeded - not rotating"
            exit 0
        }
        $allCancelled = @($completed | Where-Object { $_.conclusion -ne "cancelled" }).Count -eq 0
        if ($allCancelled -and $completed.Count -eq $macJobs.Count) {
            Write-Output "all macOS jobs were cancelled without a runner - rotating now"
            $switch = $true
        } else {
            Write-Output "waiting for macOS jobs to settle - sleeping"
            Start-Sleep -Seconds $PollSeconds
            continue
        }
    } else {
        $age = ([datetime]::UtcNow - $createdUtc).TotalSeconds
        if ($age -ge $QueueSwitchSeconds) {
            Write-Output "macOS jobs queued for $([int]$age)s (>= ${QueueSwitchSeconds}s) - rotating"
            $switch = $true
        } else {
            Write-Output "macOS jobs queued for $([int]$age)s (< ${QueueSwitchSeconds}s) - waiting"
            Start-Sleep -Seconds $PollSeconds
            continue
        }
    }

    if ($switch) {
        $jobLabels = @($macJobs | ForEach-Object { $_.labels } | Select-Object -Unique)
        $current = $labels | Where-Object { $jobLabels -contains $_ } | Select-Object -First 1
        $index = if ($current) { [Array]::IndexOf($labels, $current) } else { 0 }
        if ($index -lt 0) { $index = 0 }
        $next = $labels[($index + 1) % $labels.Count]

        Write-Output "switching runner: $current -> $next (run $RunId)"
        gh workflow run ios-ci.yml --repo $Repo --ref $Ref -f "runner=$next"
        Start-Sleep -Seconds 5
        gh run cancel $RunId --repo $Repo 2>$null | Out-Null
        exit 0
    }
}

Write-Output "stopped watching after $MaxMinutes minutes without rotating"
exit 0
