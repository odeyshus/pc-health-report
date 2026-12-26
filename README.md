# PC Health Report

[![Tests](https://github.com/odeyshus/pc-health-report/actions/workflows/tests.yml/badge.svg?branch=main&event=push)](https://github.com/odeyshus/pc-health-report/actions/workflows/tests.yml?query=branch%3Amain+event%3Apush) [![PowerShell 5.1](https://img.shields.io/badge/PowerShell-5.1-5391FE?logo=powershell&logoColor=white)](https://learn.microsoft.com/powershell/) [![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

A one-command, read-only health check for a Windows 11 PC that marks each check **FINE**, **WARNING**, **PROBLEM** or **COULD NOT CHECK** and returns an exit code a scheduled task can act on.

Most PC trouble that reaches a helpdesk was visible days earlier. A disk fills up, the PC hasn't been restarted in a month, or the firewall got switched off. Nobody looks until something breaks. This tool looks at every sign-in and every midday, and says plainly whether anything needs attention.

## Design goals

- **Read-only, always.** The script only asks Windows questions. It never changes settings, restarts services or deletes anything, so it's safe to run unattended on a schedule.
- **Nothing to install.** It uses only Windows PowerShell 5.1 and the commands that ship with Windows 11. No modules, no downloads, no administrator rights.
- **A check that can't run says so.** If Windows refuses an answer, for example because another antivirus has replaced Defender, that check reports **COULD NOT CHECK** with the reason. The other checks still run, and the script never crashes or asks for admin.
- **A plain report and a standard exit code.** The report is a short table anyone can read. The exit code follows the Nagios plugin convention, so Task Scheduler or a monitoring system can act on it.
- **Private by default.** The report contains no computer name, user name or account details, so it's safe to paste into a ticket.

See [docs/scheduling.md](docs/scheduling.md) to run it automatically with Task Scheduler.

## Quickstart

### Run a report

Download or clone this folder, open PowerShell in it, and run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Invoke-PcHealthReport.ps1
```

### Run it automatically

One Task Scheduler task with two triggers: **5 minutes after you sign in** and **every day at 12:00**. It also runs on battery, and catches up if the PC was asleep. The copy-and-paste command and the by-hand steps are in [docs/scheduling.md](docs/scheduling.md). Each run saves the latest result to `last-report.txt`.

### Read the exit code

| Code | Meaning |
|---|---|
| 0 | Everything fine |
| 1 | At least one WARNING (and no PROBLEM) |
| 2 | At least one PROBLEM |
| 3 | At least one COULD NOT CHECK, and nothing worse |

When results are mixed, the most serious one wins: PROBLEM, then WARNING, then COULD NOT CHECK. A known warning is something you can act on now, so it outranks a check that couldn't run.

## What it checks

| Check | FINE | WARNING | PROBLEM |
|---|---|---|---|
| Free disk space (each local drive) | 15% or more free | under 15% | under 5% |
| Memory in use | under 85% | 85% or more | 95% or more |
| Time since last restart | under 14 days | 14 days or more | 30 days or more |
| Defender real-time protection and firewall (Domain, Private, Public) | all on | — | any off |
| System event log, last 24 hours | 10 or fewer errors, no critical | more than 10 errors | any critical event |

The limits are at the top of the script in `$Limits` and are easy to change.

## A real result

From the computer it was built on:

```
PC Health Report - 2026-12-22 09:28
------------------------------------------------------------
[FINE]            Disk C:                72.1% free (335.2 GB of 464.6 GB)
[FINE]            Memory in use          68.5% in use (10.9 GB of 15.9 GB)
[FINE]            Time since restart     0.9 days since the last restart
[FINE]            Defender and firewall  Defender real-time protection and all firewall profiles are on
[PROBLEM]         System event log       1 critical, 4 errors in the last 24 hours
------------------------------------------------------------
Overall: PROBLEM - something needs fixing (exit code 2)
```

The PROBLEM was real. The critical event was *Kernel-Power 41*: the PC had restarted the day before without shutting down cleanly (a crash or a loss of power). Windows logged it but showed nothing on screen.

## How it works

The script has three layers:

1. **Gather.** Small functions ask Windows for facts. They only read.
   - `Get-CimInstance` for drives, memory and boot time
   - `Get-MpComputerStatus` for Defender
   - `Get-NetFirewallProfile` for the firewall
   - `Get-WinEvent` for the System event log
2. **Judge.** One function per check compares the facts with `$Limits` and returns a result: name, status and a one-line detail.
3. **Report.** The results are printed as a table with an overall line, and the script exits with the code for the most serious status.

Because gathering is kept apart from judging, the tests can swap in fake data for the gather functions and leave the rest untouched.

## Error handling

Each check is wrapped in `try`/`catch`. A failure to read becomes a **COULD NOT CHECK** result whose detail is Windows' own error message, never a crash:

```
[COULD NOT CHECK] Defender and firewall  Could not read: Defender
...
Overall: COULD NOT CHECK - some checks could not run (exit code 3)
```

The Defender and firewall check is judged as a whole. If something is **off** and something else **can't be read**, it still reports PROBLEM, because a switched-off protection is the more urgent fact.

`Get-WinEvent` treats "no matching events" as an error. The script recognises that specific error (`NoMatchingEventsFound`) and counts it as zero events, so a healthy PC doesn't report COULD NOT CHECK.

## Test coverage

The [Tests workflow](.github/workflows/tests.yml) runs on every push to `main` and on pull requests. It uses a Windows runner with Windows PowerShell 5.1 and Pester 3.4.0, the same versions that ship with Windows 11.

There are 33 tests. Every test uses fake data, so the results never depend on the machine running them. They cover:
- FINE, WARNING, PROBLEM and COULD NOT CHECK for every check
- exit codes for mixed results
- the report text
- a run where every source fails at once

Run them locally from the project folder:

```powershell
Import-Module Pester -RequiredVersion 3.4.0
Invoke-Pester .\tests
```

```
Tests completed in 3.53s
Passed: 33 Failed: 0 Skipped: 0 Pending: 0 Inconclusive: 0
```

The first line matters if you have also installed a newer Pester. PowerShell loads the newest version by default, and these tests fail in Pester 6.

## What broke and how I fixed it

- **A test failed with COULD NOT CHECK when it should have been FINE.** I was testing the case where `Get-WinEvent` finds no events. I first checked that the real error and my fake error had the same ID, and they did. So the code wasn't wrong; the test setup was. In Pester 3.4, a mock set up inside one test stays active for the rest of its `Describe` block, and also inside any `Context` in it. An earlier test's fake "Access is denied" was still replacing the function I wanted to test. Moving the test into its own `Describe` fixed it.
- **`1..0` counts down in PowerShell.** My helper for making fake events used `1..$Count`. With a count of 0, PowerShell gives `1, 0`, not nothing, so "zero critical events" would have made one. I caught it before running the tests and replaced it with a plain `for` loop.
- **Task Scheduler skips tasks on battery by default.** I found this while setting up the midday trigger for laptops: the default settings only start a task on mains power. Someone working unplugged all day would never have been checked, and nothing would have said so. The task now uses `-AllowStartIfOnBatteries -DontStopIfGoingOnBatteries`.
- **The first real run said PROBLEM.** Before blaming the code, I looked at the events themselves. It was a real unexpected shutdown from the day before, so the tool was right.
- **All 33 tests failed on a PC where they used to pass.** The errors said commands such as `Get-DiskData` didn't exist, but the script hadn't changed. The PC had both Pester 3.4.0 and 6.3.0 installed, and `Invoke-Pester` had loaded 6.3.0. With 3.4.0 loaded, all 33 passed. The test instructions now load 3.4.0 first, as the GitHub workflow already did.

## Known limitations

- **Windows only.** Built and tested on Windows 11 with PowerShell 5.1. Windows 10 and Windows Server 2016 or later should work but are untested.
- **Third-party antivirus.** If another antivirus is installed, Defender may be off by design. The tool reports that as PROBLEM or COULD NOT CHECK, so you may want to adjust it for that PC.
- **The event log check counts errors.** It doesn't judge which ones matter. Some harmless errors appear on most PCs, so the warning limit is more than 10 a day. Even so, on the PC it was built on a normal restart logged 12 start-up errors, which gives WARNING for the next 24 hours, and an unclean shutdown (Kernel-Power 41) gives PROBLEM for 24 hours. Whether those levels are right is an open question in the issues.
- **One computer, no alerts.** It checks the PC it runs on and writes a report. It doesn't collect results from many machines or send emails. The exit code is the hook for a tool that does.
- **Local fixed drives only**, not USB or network drives.

## Contributing

Contributions are welcome: bug reports, new check ideas, test results from Windows 10 or Windows Server, and doc fixes. See [CONTRIBUTING.md](CONTRIBUTING.md) for how to make a change and the ground rules (read-only, nothing to install, tests for every case).

[Open an issue](https://github.com/odeyshus/pc-health-report/issues/new) · [See open issues](https://github.com/odeyshus/pc-health-report/issues)

## License

[MIT](LICENSE)
