[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$YearMonth,

    [Parameter(Mandatory = $false)]
    [switch]$NoClipboard,

    [Parameter(Mandatory = $false)]
    [switch]$NoAnomaly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Show-Usage {
    Write-Host "Usage:"
    Write-Host "  .\Export-BootLog.ps1 [-YearMonth YYYYMM] [-NoClipboard] [-NoAnomaly]"
    Write-Host ""
    Write-Host "Examples:"
    Write-Host "  .\Export-BootLog.ps1"
    Write-Host "  .\Export-BootLog.ps1 -YearMonth 202602"
    Write-Host "  .\Export-BootLog.ps1 -YearMonth 202602 -NoClipboard -NoAnomaly"
}

function Resolve-YearMonth {
    param(
        [string]$Value
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return (Get-Date).ToString("yyyyMM")
    }

    if ($Value -notmatch '^\d{6}$') {
        throw "YearMonth must be exactly 6 digits (YYYYMM)."
    }

    $year = [int]$Value.Substring(0, 4)
    $month = [int]$Value.Substring(4, 2)
    if ($month -lt 1 -or $month -gt 12) {
        throw "YearMonth month part must be between 01 and 12."
    }

    return $Value
}

function Join-EventIds {
    param(
        [array]$Events
    )

    if (-not $Events -or $Events.Count -eq 0) {
        return "-"
    }

    $ids = $Events |
        Select-Object -ExpandProperty Id -Unique |
        Sort-Object
    return ($ids -join ",")
}

function Format-HhMm {
    param(
        [Nullable[datetime]]$Time
    )

    if ($null -eq $Time) {
        return "-"
    }
    return $Time.Value.ToString("HH:mm")
}

try {
    $resolvedYearMonth = Resolve-YearMonth -Value $YearMonth
}
catch {
    Write-Error $_.Exception.Message
    Show-Usage
    exit 1
}

$year = [int]$resolvedYearMonth.Substring(0, 4)
$month = [int]$resolvedYearMonth.Substring(4, 2)
$startTime = Get-Date -Year $year -Month $month -Day 1 -Hour 0 -Minute 0 -Second 0
$endTime = $startTime.AddMonths(1)

$bootEventIds = @(6005, 12)
$shutdownEventIds = @(6006, 13)
$anomalyEventIds = @(41, 6008)

$targetIds = @()
$targetIds += $bootEventIds
$targetIds += $shutdownEventIds
if (-not $NoAnomaly) {
    $targetIds += $anomalyEventIds
}

try {
    $events = Get-WinEvent -FilterHashtable @{
        LogName   = "System"
        Id        = $targetIds
        StartTime = $startTime
        EndTime   = $endTime
    }
}
catch {
    Write-Error "Failed to read System event logs via Get-WinEvent. Run PowerShell as Administrator if needed, or check local Event Log access permissions."
    Write-Error $_.Exception.Message
    exit 1
}

$eventsByDate = @{}
foreach ($ev in $events) {
    if ($null -eq $ev.TimeCreated) {
        continue
    }
    $dateKey = $ev.TimeCreated.ToString("yyyy-MM-dd")
    if (-not $eventsByDate.ContainsKey($dateKey)) {
        $eventsByDate[$dateKey] = New-Object System.Collections.Generic.List[object]
    }
    [void]$eventsByDate[$dateKey].Add($ev)
}

$machineName = if ([string]::IsNullOrWhiteSpace($env:COMPUTERNAME)) { "-" } else { $env:COMPUTERNAME }
$userName = if ([string]::IsNullOrWhiteSpace($env:USERNAME)) { "-" } else { $env:USERNAME }

$lines = New-Object System.Collections.Generic.List[string]
$header = "Date`tBootTime`tShutdownTime`tStatus`tBootEventIds`tShutdownEventIds`tAnomalyEventIds`tMachineName`tUserName`tNote"
[void]$lines.Add($header)

for ($day = $startTime; $day -lt $endTime; $day = $day.AddDays(1)) {
    $dateKey = $day.ToString("yyyy-MM-dd")
    $dayEvents = if ($eventsByDate.ContainsKey($dateKey)) { $eventsByDate[$dateKey] } else { @() }

    $bootEvents = @($dayEvents | Where-Object { $_.Id -in $bootEventIds })
    $shutdownEvents = @($dayEvents | Where-Object { $_.Id -in $shutdownEventIds })
    $anomalyEvents = if ($NoAnomaly) { @() } else { @($dayEvents | Where-Object { $_.Id -in $anomalyEventIds }) }

    $bootTime = $null
    if ($bootEvents.Count -gt 0) {
        $bootTime = ($bootEvents | Sort-Object TimeCreated -Descending | Select-Object -First 1).TimeCreated
    }

    $shutdownTime = $null
    if ($shutdownEvents.Count -gt 0) {
        $shutdownTime = ($shutdownEvents | Sort-Object TimeCreated | Select-Object -First 1).TimeCreated
    }

    $bootEventIdsText = Join-EventIds -Events $bootEvents
    $shutdownEventIdsText = Join-EventIds -Events $shutdownEvents
    $anomalyEventIdsText = if ($NoAnomaly) { "-" } else { Join-EventIds -Events $anomalyEvents }

    if ($null -ne $bootTime -and $null -ne $shutdownTime) {
        $status = "OK"
    }
    elseif ($null -ne $bootTime -and $null -eq $shutdownTime) {
        $status = "NoShutdown"
    }
    elseif ($null -eq $bootTime -and $null -ne $shutdownTime) {
        $status = "NoBoot"
    }
    else {
        $status = "NoData"
    }

    $notes = New-Object System.Collections.Generic.List[string]
    switch ($status) {
        "NoShutdown" { [void]$notes.Add("WARN: Shutdown missing") }
        "NoBoot" { [void]$notes.Add("WARN: Boot missing") }
        "NoData" { [void]$notes.Add("WARN: No events found") }
    }

    if ($anomalyEventIdsText -ne "-") {
        [void]$notes.Add("ANOMALY:41/6008 detected")
    }

    $noteText = if ($notes.Count -gt 0) { $notes -join "; " } else { "-" }

    $line = @(
        $dateKey,
        (Format-HhMm -Time $bootTime),
        (Format-HhMm -Time $shutdownTime),
        $status,
        $bootEventIdsText,
        $shutdownEventIdsText,
        $anomalyEventIdsText,
        $machineName,
        $userName,
        $noteText
    ) -join "`t"

    [void]$lines.Add($line)
}

$tsv = $lines -join [Environment]::NewLine

if (-not $NoClipboard) {
    try {
        Set-Clipboard -Value $tsv
    }
    catch {
        Write-Error "Failed to copy TSV to clipboard. Re-run with -NoClipboard if clipboard is unavailable."
        Write-Error $_.Exception.Message
        exit 1
    }
}

Write-Output $tsv
