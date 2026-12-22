# Run the report automatically with Task Scheduler

Task Scheduler is the part of Windows that runs programs at set times or events. These steps create
one task with **two triggers**:

1. **When you sign in**, after a 5-minute delay. Windows records a crash during the *next* start-up,
   so this catches "the last session ended in a crash" straight away. The delay lets start-up
   finish, so the memory reading isn't inflated by programs still loading.
2. **Every day at midday.** This catches people who never restart and just close the lid. If the PC
   is asleep or off at midday, the check runs as soon as it's back.

Each run saves the latest result to `last-report.txt` in the project folder.

The task runs as you, so it does **not** need administrator rights.

## Option A: PowerShell (copy and paste)

Open PowerShell **in the project folder**, then run:

```powershell
$folder   = (Get-Location).Path
$command  = "& '$folder\Invoke-PcHealthReport.ps1' | Out-File -Encoding utf8 '$folder\last-report.txt'; exit `$LASTEXITCODE"
$action   = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command `"$command`""
$signIn   = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
$signIn.Delay = 'PT5M'
$midday   = New-ScheduledTaskTrigger -Daily -At 12pm
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
Register-ScheduledTask -TaskName 'PC Health Report' -Action $action -Trigger $signIn, $midday -Settings $settings -Description 'Read-only PC health report at sign-in and midday'
```

What each line does:

- `$folder`: remembers where the script lives.
- `$command`: runs the report, saves its text to `last-report.txt`, and passes the exit code on to Task Scheduler.
- `New-ScheduledTaskAction`: *what* to run (PowerShell, hidden, with that command).
- `$signIn`: run when *you* sign in. Naming the user is what lets a normal (non-admin) account create a sign-in task.
- `$signIn.Delay = 'PT5M'`: wait 5 minutes after sign-in. `PT5M` is the standard way of writing "a period of 5 minutes".
- `$midday`: run every day at 12:00.
- `-StartWhenAvailable`: if the PC was asleep or off at midday, run as soon as it's back.
- `-AllowStartIfOnBatteries -DontStopIfGoingOnBatteries`: by default Windows **skips scheduled tasks on battery**. Without this, a laptop used unplugged would never be checked.
- `-ExecutionTimeLimit 10 minutes`: if something ever hangs, Windows stops it instead of leaving it running.
- `Register-ScheduledTask`: saves the task in Task Scheduler.

## Option B: by hand in the Task Scheduler window

1. Press Start, type **Task Scheduler**, open it.
2. Click **Create Task...** (not *Basic Task*, which allows only one trigger). Name it `PC Health Report`.
3. **Triggers** tab:
   - **New...**, then *Begin the task:* **At log on**, *Specific user* (you), tick **Delay task for: 5 minutes**.
   - **New...**, then **Daily**, at **12:00:00 PM**.
4. **Actions** tab, **New...**, then **Start a program**:
   - Program: `powershell.exe`
   - Arguments (change the path to your folder):
     `-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "& 'C:\path\to\pc-health-report\Invoke-PcHealthReport.ps1' | Out-File -Encoding utf8 'C:\path\to\pc-health-report\last-report.txt'; exit $LASTEXITCODE"`
5. **Conditions** tab: untick **Start the task only if the computer is on AC power**.
6. **Settings** tab: tick **Run task as soon as possible after a scheduled start is missed**, and set
   **Stop the task if it runs longer than** to **1 hour**.
7. Click **OK**.

## Test it now and see the result

```powershell
Start-ScheduledTask -TaskName 'PC Health Report'
```

Wait a few seconds, then:

```powershell
Get-Content .\last-report.txt
```

```powershell
(Get-ScheduledTaskInfo -TaskName 'PC Health Report').LastTaskResult
```

`LastTaskResult` is the exit code. In the Task Scheduler window the same number shows in the
**Last Run Result** column, as `(0x0)` to `(0x3)`.

| Code | Meaning |
|---|---|
| 0 | All fine |
| 1 | Warning |
| 2 | Problem |
| 3 | A check could not run |

## Remove it

```powershell
Unregister-ScheduledTask -TaskName 'PC Health Report' -Confirm:$false
```
