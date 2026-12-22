<#
.SYNOPSIS
    Read-only PC health report for Windows 11.

.DESCRIPTION
    Runs five checks and marks each one FINE, WARNING, PROBLEM or COULD NOT CHECK:
      1. Free disk space on each local drive
      2. Memory in use
      3. Time since the last restart
      4. Windows Defender real-time protection and the firewall
      5. Critical and error events in the System event log (last 24 hours)

    The script only reads information. It never changes settings or deletes anything.

    Exit codes (the Nagios-style convention many monitoring tools understand):
      0 = everything fine
      1 = at least one WARNING (and no PROBLEM)
      2 = at least one PROBLEM
      3 = at least one COULD NOT CHECK (and nothing worse)
    When results are mixed the most serious wins: PROBLEM, then WARNING, then COULD NOT CHECK.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\Invoke-PcHealthReport.ps1
#>

# ---- Limits (change these to suit) -------------------------------------------
$Limits = @{
    DiskWarnFreePercent    = 15   # warning when free space is under 15%
    DiskProblemFreePercent = 5    # problem when free space is under 5%
    MemoryWarnPercent      = 85   # warning when 85% or more of memory is in use
    MemoryProblemPercent   = 95   # problem when 95% or more is in use
    UptimeWarnDays         = 14   # warning after 14 days without a restart
    UptimeProblemDays      = 30   # problem after 30 days
    EventWarnErrorCount    = 10   # warning when more than 10 errors in 24 hours
    EventHours             = 24   # how far back to look in the event log
}

# ---- Helpers -----------------------------------------------------------------
function New-CheckResult {
    param([string]$Name, [string]$Status, [string]$Detail)
    [pscustomobject]@{ Name = $Name; Status = $Status; Detail = $Detail }
}

# How serious each status is (higher = more serious), and the exit code for each.
$StatusRank     = @{ 'FINE' = 0; 'COULD NOT CHECK' = 1; 'WARNING' = 2; 'PROBLEM' = 3 }
$StatusExitCode = @{ 'FINE' = 0; 'COULD NOT CHECK' = 3; 'WARNING' = 1; 'PROBLEM' = 2 }

# ---- Data gathering (read-only; tests replace these with fake data) ----------
function Get-DiskData {
    Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop
}

function Get-OsData {
    Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
}

function Get-DefenderData {
    Get-MpComputerStatus -ErrorAction Stop
}

function Get-FirewallData {
    Get-NetFirewallProfile -ErrorAction Stop
}

function Get-SystemEventData {
    param([int]$Hours)
    $filter = @{ LogName = 'System'; Level = 1, 2; StartTime = (Get-Date).AddHours(-$Hours) }
    try {
        Get-WinEvent -FilterHashtable $filter -ErrorAction Stop
    } catch {
        # Get-WinEvent treats "no matching events" as an error; that simply means zero events.
        if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { return @() }
        throw
    }
}

function Get-Now { Get-Date }

# ---- Checks ------------------------------------------------------------------
function Test-DiskSpace {
    try {
        $disks = @(Get-DiskData)
    } catch {
        return New-CheckResult 'Disk space' 'COULD NOT CHECK' $_.Exception.Message
    }
    if ($disks.Count -eq 0) {
        return New-CheckResult 'Disk space' 'COULD NOT CHECK' 'No local drives were found.'
    }
    foreach ($d in $disks) {
        $name = "Disk $($d.DeviceID)"
        if (-not $d.Size -or $d.Size -le 0) {
            New-CheckResult $name 'COULD NOT CHECK' 'Drive size is unknown.'
            continue
        }
        $pct    = [math]::Round(100 * $d.FreeSpace / $d.Size, 1)
        $detail = '{0}% free ({1} GB of {2} GB)' -f $pct, [math]::Round($d.FreeSpace / 1GB, 1), [math]::Round($d.Size / 1GB, 1)
        if     ($pct -lt $Limits.DiskProblemFreePercent) { $status = 'PROBLEM' }
        elseif ($pct -lt $Limits.DiskWarnFreePercent)    { $status = 'WARNING' }
        else                                             { $status = 'FINE' }
        New-CheckResult $name $status $detail
    }
}

function Test-Memory {
    try {
        $os = Get-OsData
        if (-not $os.TotalVisibleMemorySize) { throw 'Total memory is unknown.' }
        $pct = [math]::Round(100 * (1 - $os.FreePhysicalMemory / $os.TotalVisibleMemorySize), 1)
    } catch {
        return New-CheckResult 'Memory in use' 'COULD NOT CHECK' "$($_.Exception.Message)"
    }
    $detail = '{0}% in use ({1} GB of {2} GB)' -f $pct,
        [math]::Round(($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1MB, 1),
        [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
    if     ($pct -ge $Limits.MemoryProblemPercent) { $status = 'PROBLEM' }
    elseif ($pct -ge $Limits.MemoryWarnPercent)    { $status = 'WARNING' }
    else                                           { $status = 'FINE' }
    New-CheckResult 'Memory in use' $status $detail
}

function Test-Uptime {
    try {
        $os = Get-OsData
        if (-not $os.LastBootUpTime) { throw 'Last restart time is unknown.' }
        $days = [math]::Round(((Get-Now) - $os.LastBootUpTime).TotalDays, 1)
    } catch {
        return New-CheckResult 'Time since restart' 'COULD NOT CHECK' "$($_.Exception.Message)"
    }
    $detail = "$days days since the last restart"
    if     ($days -ge $Limits.UptimeProblemDays) { $status = 'PROBLEM' }
    elseif ($days -ge $Limits.UptimeWarnDays)    { $status = 'WARNING' }
    else                                         { $status = 'FINE' }
    New-CheckResult 'Time since restart' $status $detail
}

function Test-Protection {
    $off     = @()
    $unknown = @()

    try {
        $mp = Get-DefenderData
        if (-not $mp.RealTimeProtectionEnabled) { $off += 'Defender real-time protection' }
    } catch {
        $unknown += 'Defender'
    }

    try {
        $profiles = @(Get-FirewallData)
        if ($profiles.Count -eq 0) { throw 'No firewall profiles found.' }
        foreach ($p in $profiles) {
            if (-not $p.Enabled) { $off += "Firewall ($($p.Name))" }
        }
    } catch {
        $unknown += 'Firewall'
    }

    if ($off.Count -gt 0) {
        $detail = 'Turned off: ' + ($off -join ', ')
        if ($unknown.Count -gt 0) { $detail += '. Could not check: ' + ($unknown -join ', ') }
        return New-CheckResult 'Defender and firewall' 'PROBLEM' $detail
    }
    if ($unknown.Count -gt 0) {
        return New-CheckResult 'Defender and firewall' 'COULD NOT CHECK' ('Could not read: ' + ($unknown -join ', '))
    }
    New-CheckResult 'Defender and firewall' 'FINE' 'Defender real-time protection and all firewall profiles are on'
}

function Test-EventLog {
    try {
        $events = @(Get-SystemEventData -Hours $Limits.EventHours)
    } catch {
        return New-CheckResult 'System event log' 'COULD NOT CHECK' "$($_.Exception.Message)"
    }
    $critical = @($events | Where-Object { $_.Level -eq 1 }).Count
    $errors   = @($events | Where-Object { $_.Level -eq 2 }).Count
    $detail   = "$critical critical, $errors errors in the last $($Limits.EventHours) hours"
    if     ($critical -gt 0)                          { $status = 'PROBLEM' }
    elseif ($errors -gt $Limits.EventWarnErrorCount)  { $status = 'WARNING' }
    else                                              { $status = 'FINE' }
    New-CheckResult 'System event log' $status $detail
}

# ---- Report ------------------------------------------------------------------
function Get-HealthResults {
    @(Test-DiskSpace) + @(Test-Memory) + @(Test-Uptime) + @(Test-Protection) + @(Test-EventLog)
}

function Get-ExitCode {
    param($Results)
    $worst = 'FINE'
    foreach ($r in $Results) {
        if ($StatusRank[$r.Status] -gt $StatusRank[$worst]) { $worst = $r.Status }
    }
    $StatusExitCode[$worst]
}

function Format-HealthReport {
    param($Results)
    $lines = @()
    $lines += 'PC Health Report - ' + (Get-Now).ToString('yyyy-MM-dd HH:mm')
    $lines += ('-' * 60)
    foreach ($r in $Results) {
        $lines += ('{0,-17} {1,-22} {2}' -f "[$($r.Status)]", $r.Name, $r.Detail)
    }
    $lines += ('-' * 60)
    switch (Get-ExitCode $Results) {
        0 { $lines += 'Overall: FINE - nothing needs attention (exit code 0)' }
        1 { $lines += 'Overall: WARNING - something needs a look (exit code 1)' }
        2 { $lines += 'Overall: PROBLEM - something needs fixing (exit code 2)' }
        3 { $lines += 'Overall: COULD NOT CHECK - some checks could not run (exit code 3)' }
    }
    $lines
}

# ---- Run (skipped when the tests load this file with a dot) ------------------
if ($MyInvocation.InvocationName -ne '.') {
    $results = Get-HealthResults
    Format-HealthReport $results | Write-Output
    exit (Get-ExitCode $results)
}
