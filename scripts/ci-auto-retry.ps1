# Keeps the iOS CI moving while the GitHub-hosted macOS runner pools are
# congested. This is the local/manual fallback; the primary rotation is the
# `rotate` job in ios-ci.yml (scripts/ci-rotate-run.ps1), which runs inside each
# CI run. Run locally with -Ref <branch> or -AllBranches:
#
#   - the newest push/workflow_dispatch run for each branch is monitored
#   - a run that already has a runner (in_progress)                  -> do nothing
#   - a run still queued after QueueSwitchSeconds (default 300s),
#     or a run whose jobs were all cancelled ("not acquired")        -> cancel it
#     and dispatch the same branch with the NEXT runner image
#   - a run that really failed (a job ran and failed)               -> do nothing
#     (that is a code problem, a different pool will not help)
#   - a successful run                                              -> do nothing
#
# Pushed runs are included: a push has no `runner` input, so it starts on the
# workflow default (or CI_RUNNER); the rotation dispatches it explicitly with
# the next label. No workflow edit or extra commit is needed to change pools.
#
# The rotation index is kept in %TEMP%\deliverystat-ci-runner.txt, but the
# current label is read from the run's job labels when available.
#
# Usage:
#   pwsh -NoProfile -File scripts/ci-auto-retry.ps1 -Ref <branch>
#   pwsh -NoProfile -File scripts/ci-auto-retry.ps1 -AllBranches
param(
    [string]$Repo = "viktoreory/delivery-stat-ios-build",
    [string]$Workflow = "ios-ci.yml",
    [string]$Ref = "main",
    [switch]$AllBranches,
    [int]$QueueSwitchSeconds = 300
)

$ErrorActionPreference = "Stop"

$labels = @("macos-26", "macos-15", "macos-15-intel", "macos-26-intel")
$stateFile = Join-Path $env:TEMP "deliverystat-ci-runner.txt"

$savedIndex = 0
if (Test-Path $stateFile) {
    $saved = Get-Content $stateFile -Raw -ErrorAction SilentlyContinue
    if ($saved -and $saved.Trim() -match "^\d+$") {
        $savedIndex = [int]$saved.Trim() % $labels.Count
    }
}

function Get-RunJobLabels([string]$RunId) {
    try {
        $raw = gh api "repos/$Repo/actions/runs/$RunId/jobs" 2>$null
    } catch {
        return @()
    }
    if (-not $raw) { return @() }
    $parsed = $raw | ConvertFrom-Json
    return @($parsed.jobs | ForEach-Object { $_.labels } | Select-Object -Unique)
}

function Get-RunJobs([string]$RunId) {
    $jobRaw = gh run view $RunId --repo $Repo --json jobs 2>$null
    if (-not $jobRaw) { return @() }
    return @(($jobRaw | ConvertFrom-Json).jobs)
}

# ConvertFrom-Json turns ISO timestamps into [datetime] values (Kind=Utc on
# PowerShell 7), while older versions leave a string. Re-parsing a [datetime]
# as a string drops its UTC designator and treats it as local time, which on a
# UTC+1 host makes every run look one hour older than it is.
function ConvertTo-UtcDateTime($Value) {
    if ($null -eq $Value) { return $null }
    if ($Value -is [datetimeoffset]) { return $Value.UtcDateTime }
    if ($Value -is [datetime]) {
        if ($Value.Kind -eq [System.DateTimeKind]::Unspecified) {
            return [datetime]::SpecifyKind($Value, [System.DateTimeKind]::Utc)
        }
        return $Value.ToUniversalTime()
    }
    $text = [string]$Value
    if (-not $text) { return $null }
    return [datetimeoffset]::Parse(
        $text,
        [System.Globalization.CultureInfo]::InvariantCulture
    ).UtcDateTime
}

function Invoke-Rotation([string]$TargetRef) {
    $prefix = "[$TargetRef]"
    $raw = gh run list --repo $Repo --workflow $Workflow --branch $TargetRef --limit 20 --json databaseId,event,status,conclusion,createdAt,headSha,url 2>$null
    if (-not $raw) { Write-Output "$prefix no workflow run found"; return }
    $runs = @(
        $raw | ConvertFrom-Json |
            Where-Object { $_.event -in @("push", "workflow_dispatch") } |
            Sort-Object createdAt -Descending
    )
    if ($runs.Count -eq 0) {
        Write-Output "$prefix no push/workflow_dispatch run found"
        return
    }
    $run = $runs[0]

    # Do not rotate a stale run after the branch has moved: wait for the run of
    # the new tip to appear and rotate that one instead.
    $tip = $null
    try {
        $tipRaw = gh api "repos/$Repo/git/ref/heads/$TargetRef" 2>$null
        if ($tipRaw) { $tip = ($tipRaw | ConvertFrom-Json).object.sha }
    } catch {
        $tip = $null
    }
    if ($tip -and $run.headSha -and $run.headSha -ne $tip) {
        Write-Output "$prefix latest run $($run.databaseId) is for $($run.headSha.Substring(0, 7)); branch tip is $($tip.Substring(0, 7)) - waiting for the new run"
        return
    }

    $jobLabels = @(Get-RunJobLabels $run.databaseId)
    $current = $labels | Where-Object { $jobLabels -contains $_ } | Select-Object -First 1
    $index = if ($current) { [Array]::IndexOf($labels, $current) } else { $savedIndex }
    if ($index -lt 0) { $index = $savedIndex }
    $current = $labels[$index]

    if ($run.status -eq "completed" -and $run.conclusion -eq "success") {
        Write-Output "$prefix run $($run.databaseId) succeeded - nothing to do"
        return
    }

    if ($run.status -eq "in_progress") {
        Write-Output "$prefix run $($run.databaseId) is running on $current - waiting"
        return
    }

    $switch = $false

    if ($run.status -eq "completed") {
        # Distinguish "no runner was ever acquired" (jobs cancelled) from a real
        # build failure. Only the former is worth retrying on another pool.
        $jobs = @(Get-RunJobs $run.databaseId)
        $realFailure = @($jobs | Where-Object { $_.conclusion -eq "failure" }).Count -gt 0

        if ($realFailure) {
            Write-Output "$prefix run $($run.databaseId) failed in a job - not rotating, the code needs a look"
            return
        }
        $switch = $true
    } else {
        # Use the timezone-safe helper: ConvertFrom-Json already turns the
        # timestamp into a [datetime], and parsing its local string form would
        # shift it by the host's UTC offset.
        $createdUtc = ConvertTo-UtcDateTime $run.createdAt
        if (-not $createdUtc) {
            Write-Output "$prefix run $($run.databaseId) has no createdAt - waiting"
            return
        }
        $age = ([datetime]::UtcNow - $createdUtc).TotalSeconds
        if ($age -ge $QueueSwitchSeconds) {
            $switch = $true
        } else {
            Write-Output "$prefix run $($run.databaseId) queued for $([int]$age)s (< ${QueueSwitchSeconds}s) on $current - waiting"
            return
        }
    }

    $nextIndex = ($index + 1) % $labels.Count
    $next = $labels[$nextIndex]
    Write-Output "$prefix switching runner: $current -> $next (run $($run.databaseId) was $($run.status) $($run.conclusion))"

    if ($run.status -ne "completed") {
        gh run cancel $run.databaseId --repo $Repo 2>$null | Out-Null
        Start-Sleep -Seconds 3
    }

    gh workflow run $Workflow --repo $Repo --ref $TargetRef -f "runner=$next"
    Set-Content -Path $stateFile -Value $nextIndex -Encoding utf8
}

if ($AllBranches) {
    $raw = gh run list --repo $Repo --workflow $Workflow --limit 100 --json headBranch,event,status,conclusion,createdAt 2>$null
    if (-not $raw) { Write-Output "no workflow runs found"; exit 0 }
    $branches = @(
        $raw | ConvertFrom-Json |
            Where-Object { $_.event -in @("push", "workflow_dispatch") } |
            Select-Object -ExpandProperty headBranch -Unique
    )
    foreach ($branch in $branches) {
        Invoke-Rotation $branch
    }
} else {
    Invoke-Rotation $Ref
}
