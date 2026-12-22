# Pester 3.4 tests (Pester 3.4 comes with Windows 10 and 11).
# Run from the project folder:  Invoke-Pester .\tests
# Every check gets fake data, so the results never depend on this computer.

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $here '..\Invoke-PcHealthReport.ps1')

function New-FakeDisk($Letter, $SizeGB, $FreeGB) {
    [pscustomobject]@{ DeviceID = $Letter; Size = $SizeGB * 1GB; FreeSpace = $FreeGB * 1GB }
}

Describe 'Disk space' {
    It 'is FINE with 50% free' {
        Mock Get-DiskData { New-FakeDisk 'C:' 100 50 }
        (Test-DiskSpace).Status | Should Be 'FINE'
    }
    It 'is WARNING with 10% free' {
        Mock Get-DiskData { New-FakeDisk 'C:' 100 10 }
        (Test-DiskSpace).Status | Should Be 'WARNING'
    }
    It 'is PROBLEM with 3% free' {
        Mock Get-DiskData { New-FakeDisk 'C:' 100 3 }
        (Test-DiskSpace).Status | Should Be 'PROBLEM'
    }
    It 'gives one result per drive' {
        Mock Get-DiskData { New-FakeDisk 'C:' 100 50; New-FakeDisk 'D:' 100 2 }
        $r = @(Test-DiskSpace)
        $r.Count     | Should Be 2
        $r[1].Name   | Should Be 'Disk D:'
        $r[1].Status | Should Be 'PROBLEM'
    }
    It 'is COULD NOT CHECK when Windows refuses' {
        Mock Get-DiskData { throw 'Access is denied' }
        (Test-DiskSpace).Status | Should Be 'COULD NOT CHECK'
    }
}

Describe 'Memory in use' {
    # Win32_OperatingSystem reports memory in KB
    It 'is FINE at 50%' {
        Mock Get-OsData { [pscustomobject]@{ TotalVisibleMemorySize = 1000; FreePhysicalMemory = 500 } }
        (Test-Memory).Status | Should Be 'FINE'
    }
    It 'is WARNING at 90%' {
        Mock Get-OsData { [pscustomobject]@{ TotalVisibleMemorySize = 1000; FreePhysicalMemory = 100 } }
        (Test-Memory).Status | Should Be 'WARNING'
    }
    It 'is PROBLEM at 97%' {
        Mock Get-OsData { [pscustomobject]@{ TotalVisibleMemorySize = 1000; FreePhysicalMemory = 30 } }
        (Test-Memory).Status | Should Be 'PROBLEM'
    }
    It 'is COULD NOT CHECK when Windows refuses' {
        Mock Get-OsData { throw 'Access is denied' }
        (Test-Memory).Status | Should Be 'COULD NOT CHECK'
    }
}

Describe 'Time since restart' {
    $now = Get-Date '2026-06-30 12:00'
    It 'is FINE after 2 days' {
        Mock Get-Now { $now }
        Mock Get-OsData { [pscustomobject]@{ LastBootUpTime = $now.AddDays(-2) } }
        (Test-Uptime).Status | Should Be 'FINE'
    }
    It 'is WARNING after 20 days' {
        Mock Get-Now { $now }
        Mock Get-OsData { [pscustomobject]@{ LastBootUpTime = $now.AddDays(-20) } }
        (Test-Uptime).Status | Should Be 'WARNING'
    }
    It 'is PROBLEM after 45 days' {
        Mock Get-Now { $now }
        Mock Get-OsData { [pscustomobject]@{ LastBootUpTime = $now.AddDays(-45) } }
        (Test-Uptime).Status | Should Be 'PROBLEM'
    }
    It 'is COULD NOT CHECK when Windows refuses' {
        Mock Get-OsData { throw 'Access is denied' }
        (Test-Uptime).Status | Should Be 'COULD NOT CHECK'
    }
}

Describe 'Defender and firewall' {
    $allOn = @(
        [pscustomobject]@{ Name = 'Domain';  Enabled = $true },
        [pscustomobject]@{ Name = 'Private'; Enabled = $true },
        [pscustomobject]@{ Name = 'Public';  Enabled = $true }
    )
    It 'is FINE when everything is on' {
        Mock Get-DefenderData { [pscustomobject]@{ RealTimeProtectionEnabled = $true } }
        Mock Get-FirewallData { $allOn }
        (Test-Protection).Status | Should Be 'FINE'
    }
    It 'is PROBLEM when Defender real-time protection is off' {
        Mock Get-DefenderData { [pscustomobject]@{ RealTimeProtectionEnabled = $false } }
        Mock Get-FirewallData { $allOn }
        (Test-Protection).Status | Should Be 'PROBLEM'
    }
    It 'is PROBLEM and names the profile when one firewall profile is off' {
        Mock Get-DefenderData { [pscustomobject]@{ RealTimeProtectionEnabled = $true } }
        Mock Get-FirewallData { [pscustomobject]@{ Name = 'Public'; Enabled = $false } }
        $r = Test-Protection
        $r.Status | Should Be 'PROBLEM'
        $r.Detail | Should Match 'Public'
    }
    It 'is COULD NOT CHECK when Defender cannot be read (e.g. another antivirus)' {
        Mock Get-DefenderData { throw 'Defender is not running' }
        Mock Get-FirewallData { $allOn }
        (Test-Protection).Status | Should Be 'COULD NOT CHECK'
    }
    It 'still reports PROBLEM if something is off and something else cannot be read' {
        Mock Get-DefenderData { throw 'Defender is not running' }
        Mock Get-FirewallData { [pscustomobject]@{ Name = 'Public'; Enabled = $false } }
        (Test-Protection).Status | Should Be 'PROBLEM'
    }
}

Describe 'System event log' {
    function New-FakeEvents($Critical, $Errors) {
        # Note: 1..0 counts down to 0 in PowerShell, so loop with a plain for instead.
        $list = @()
        for ($i = 0; $i -lt $Critical; $i++) { $list += [pscustomobject]@{ Level = 1 } }
        for ($i = 0; $i -lt $Errors;   $i++) { $list += [pscustomobject]@{ Level = 2 } }
        $list
    }
    It 'is FINE with a few errors and no critical events' {
        Mock Get-SystemEventData { New-FakeEvents 0 3 }
        (Test-EventLog).Status | Should Be 'FINE'
    }
    It 'is FINE with no events at all' {
        Mock Get-SystemEventData { @() }
        (Test-EventLog).Status | Should Be 'FINE'
    }
    It 'is WARNING with more than 10 errors' {
        Mock Get-SystemEventData { New-FakeEvents 0 11 }
        (Test-EventLog).Status | Should Be 'WARNING'
    }
    It 'is PROBLEM with a critical event' {
        Mock Get-SystemEventData { New-FakeEvents 1 0 }
        (Test-EventLog).Status | Should Be 'PROBLEM'
    }
    It 'is COULD NOT CHECK when the log cannot be read' {
        Mock Get-SystemEventData { throw 'Access is denied' }
        (Test-EventLog).Status | Should Be 'COULD NOT CHECK'
    }
}

# In Pester 3.4 a Mock lasts for the whole Describe (and any Context inside it),
# so the Get-SystemEventData mocks above would hide the real function here.
# This test needs its own Describe to start clean.
Describe 'System event log when Get-WinEvent finds nothing' {
    It 'treats "no matching events" as zero events, not a failure' {
        Mock Get-WinEvent {
            $ex = New-Object System.Exception 'No events were found that match the specified selection criteria.'
            throw (New-Object System.Management.Automation.ErrorRecord $ex, 'NoMatchingEventsFound,Microsoft.PowerShell.Commands.GetWinEventCommand', 'ObjectNotFound', $null)
        }
        (Test-EventLog).Status | Should Be 'FINE'
    }
}

Describe 'Exit code and report' {
    It 'is 0 when all checks are FINE' {
        Get-ExitCode @((New-CheckResult 'a' 'FINE' ''), (New-CheckResult 'b' 'FINE' '')) | Should Be 0
    }
    It 'is 1 when one check is WARNING' {
        Get-ExitCode @((New-CheckResult 'a' 'FINE' ''), (New-CheckResult 'b' 'WARNING' '')) | Should Be 1
    }
    It 'is 3 when one check is COULD NOT CHECK and the rest are FINE' {
        Get-ExitCode @((New-CheckResult 'a' 'FINE' ''), (New-CheckResult 'b' 'COULD NOT CHECK' '')) | Should Be 3
    }
    It 'is 1 when there is a WARNING and a COULD NOT CHECK (warning is more serious)' {
        Get-ExitCode @((New-CheckResult 'a' 'COULD NOT CHECK' ''), (New-CheckResult 'b' 'WARNING' '')) | Should Be 1
    }
    It 'is 2 when any check is PROBLEM, even alongside warnings' {
        Get-ExitCode @((New-CheckResult 'a' 'WARNING' ''), (New-CheckResult 'b' 'PROBLEM' '')) | Should Be 2
    }
    It 'is 2 when there is a PROBLEM and a COULD NOT CHECK' {
        Get-ExitCode @((New-CheckResult 'a' 'PROBLEM' ''), (New-CheckResult 'b' 'COULD NOT CHECK' '')) | Should Be 2
    }
    It 'says COULD NOT CHECK on the overall line when that is the worst result' {
        $text = Format-HealthReport @((New-CheckResult 'Disk C:' 'FINE' 'ok'), (New-CheckResult 'Defender and firewall' 'COULD NOT CHECK' 'x'))
        ($text -join "`n") | Should Match 'Overall: COULD NOT CHECK.*exit code 3'
    }
    It 'prints every check and an overall line' {
        $text = Format-HealthReport @((New-CheckResult 'Disk C:' 'FINE' 'ok'), (New-CheckResult 'Memory in use' 'WARNING' 'high'))
        ($text -join "`n") | Should Match 'Disk C:'
        ($text -join "`n") | Should Match 'Overall: WARNING'
    }
    It 'runs all five checks without crashing when every source fails' {
        Mock Get-DiskData { throw 'x' }
        Mock Get-OsData { throw 'x' }
        Mock Get-DefenderData { throw 'x' }
        Mock Get-FirewallData { throw 'x' }
        Mock Get-SystemEventData { throw 'x' }
        $r = @(Get-HealthResults)
        $r.Count | Should Be 5
        @($r | Where-Object { $_.Status -ne 'COULD NOT CHECK' }).Count | Should Be 0
    }
}
