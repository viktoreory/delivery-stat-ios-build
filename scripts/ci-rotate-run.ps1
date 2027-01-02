# Runs inside an ios-ci.yml workflow run on ubuntu-latest. Watches the macOS
# jobs of that run: if a macOS job is still queued after QueueSwitchSeconds
# (default 180s) while no other macOS job holds a runner, it dispatches the
# same branch again on the same `xcode-27` pool. The new run shares the
# workflow's concurrency group, so it cancels this run. `xcode-27` is the only
# GitHub-hosted image with Xcode 27 and it is arm64-only; there is no other
# pool to rotate to.
#
# The two macOS jobs acquire runners independently: one can start and finish
# while the other is still queued (e.g. the archive job runs, compile waits for
# a machine). A running job is never cancelled by the retry; the script keeps
# watching and retries once that job finishes and the queued one is still stuck.
param(
    [Parameter(Mandatory = $true)][string]$RunId,
    [Parameter(Mandatory = $true)][string]$Ref,
    [string]$Repo = "viktoreory/delivery-stat-ios-build",
    [int]$QueueSwitchSeconds = 180,
    [int]$PollSeconds = 20,
    [int]$MaxMinutes = 45
)

$ErrorActionPreference = "Stop"

$runnerLabel = "xcode-27"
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

# ConvertFrom-Json turns ISO timestamps into [datetime] values (Kind=Utc on
# PowerShell 7), while older versions leave a string. Re-parsing a [datetime]
# as a string drops its UTC designator and treats it as local time, which on a
# non-UTC host shifts the queue age by the host's UTC offset.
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

$runInfo = Get-RunInfo
if (-not $runInfo) {
    Write-Output "run $RunId not readable - nothing to retry"
    exit 0
}

$createdUtc = ConvertTo-UtcDateTime $runInfo.created_at
if (-not $createdUtc) { $createdUtc = [datetime]::UtcNow }
$deadline = (Get-Date).AddMinutes($MaxMinutes)

# A newer run on the same branch (a new push, or another retry) cancels this
# run through the workflow concurrency group. Its jobs then show up as
# cancelled without a runner, which must NOT be mistaken for a stuck queue.
function Test-RunSuperseded {
    $listRaw = gh run list --repo $Repo --workflow ios-ci.yml --branch $Ref --limit 20 --json databaseId,createdAt,event 2>$null
    if (-not $listRaw) { return $false }
    foreach ($other in @($listRaw | ConvertFrom-Json)) {
        if ($other.databaseId -eq $RunId) { continue }
        if ($other.event -notin @("push", "workflow_dispatch")) { continue }
        $otherCreated = ConvertTo-UtcDateTime $other.createdAt
        if ($otherCreated -and $otherCreated -gt $createdUtc) { return $true }
    }
    return $false
}

Write-Output "watching run $RunId on branch $Ref (created $($runInfo.created_at))"

while ((Get-Date) -lt $deadline) {
    $jobs = @(Get-RunJobs)
    $macJobs = @($jobs | Where-Object { $_.name -in $macJobNames })

    if ($macJobs.Count -eq 0) {
        Write-Output "no macOS jobs visible yet - waiting"
        Start-Sleep -Seconds $PollSeconds
        continue
    }

    # A real failure is a code problem: retrying on the same runner will not fix it.
    $failed = @($macJobs | Where-Object { $_.status -eq "completed" -and $_.conclusion -eq "failure" })
    if ($failed.Count -gt 0) {
        Write-Output "a macOS job failed ($($failed[0].name)) - not retrying, the code needs a look"
        exit 0
    }

    $queued = @($macJobs | Where-Object { $_.status -in @("queued", "pending") })
    $running = @($macJobs | Where-Object { $_.status -in @("in_progress", "waiting") })
    $completed = @($macJobs | Where-Object { $_.status -eq "completed" })
    $retry = $false

    $jobLabels = @($macJobs | ForEach-Object { $_.labels } | Select-Object -Unique)
    $current = if ($jobLabels -contains $runnerLabel) { $runnerLabel } else { $jobLabels | Select-Object -First 1 }
    if (-not $current) { $current = "unknown" }

    if ($queued.Count -eq 0) {
        # No macOS job is waiting for a runner any more: the remaining ones
        # either already have a runner or finished. If all of them were
        # cancelled without ever acquiring one, retry immediately; otherwise
        # there is nothing to do.
        $allCancelled = $running.Count -eq 0 -and
            $completed.Count -eq $macJobs.Count -and
            @($completed | Where-Object { $_.conclusion -ne "cancelled" }).Count -eq 0
        if ($allCancelled) {
            if (Test-RunSuperseded) {
                Write-Output "run $RunId was superseded by a newer run on $Ref - not retrying"
                exit 0
            }
            Write-Output "all macOS jobs were cancelled without a runner - retrying now on $runnerLabel"
            $retry = $true
        } else {
            Write-Output "no queued macOS jobs left - not retrying"
            exit 0
        }
    } elseif ($running.Count -gt 0) {
        # Dispatching a new run would cancel the job that already has a runner
        # through the concurrency group. Keep watching: the queued job may still
        # be stuck after the running job finishes.
        Write-Output "a macOS job already has a runner ($($running[0].name): $($running[0].status)); queued: $(($queued | ForEach-Object { $_.name }) -join ', ') - waiting"
        Start-Sleep -Seconds $PollSeconds
        continue
    } else {
        # Only queued (and possibly already completed) macOS jobs remain. Use
        # the oldest queued job's start time so a job that entered the queue
        # later is not retried too early.
        $oldestQueued = $null
        foreach ($job in $queued) {
            $started = ConvertTo-UtcDateTime $job.started_at
            if ($started -and $started.Year -gt 2000 -and (-not $oldestQueued -or $started -lt $oldestQueued)) {
                $oldestQueued = $started
            }
        }
        if (-not $oldestQueued) { $oldestQueued = $createdUtc }
        $age = ([datetime]::UtcNow - $oldestQueued).TotalSeconds

        if ($age -ge $QueueSwitchSeconds) {
            Write-Output "macOS job(s) queued for $([int]$age)s (>= ${QueueSwitchSeconds}s) on $current - retrying on $runnerLabel"
            $retry = $true
        } else {
            Write-Output "macOS job(s) queued for $([int]$age)s (< ${QueueSwitchSeconds}s) on $current - waiting"
            Start-Sleep -Seconds $PollSeconds
            continue
        }
    }

    if ($retry) {
        Write-Output "re-dispatching run on $runnerLabel (run $RunId)"
        gh workflow run ios-ci.yml --repo $Repo --ref $Ref
        Start-Sleep -Seconds 5
        gh run cancel $RunId --repo $Repo 2>$null | Out-Null
        exit 0
    }
}

Write-Output "stopped watching after $MaxMinutes minutes without retrying"
exit 0
