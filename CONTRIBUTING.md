# Contributing to PC Health Report

Thanks for helping! Bug reports, ideas and pull requests are all welcome, including small ones like fixing a typo.

## Ways to help

- **Report a bug.** [Open an issue](https://github.com/odeyshus/pc-health-report/issues/new) and say:
  - what you ran
  - what you expected
  - what happened instead

  Paste the report output, but remove anything private first.
- **Suggest a check or a better limit.** Open an issue explaining what goes wrong on real PCs and how the check would catch it.
- **Try it somewhere new.** Results from Windows 10 or Windows Server are useful, because those haven't been tested yet.
- **Improve the docs.** If a step in the README or [docs/scheduling.md](docs/scheduling.md) confused you, it will confuse others too.

## Making a change

1. Fork the repo and create a branch, for example `fix-disk-check`.
2. Make your change in `Invoke-PcHealthReport.ps1`, and add or update tests in `tests/`.
3. Run the tests in Windows PowerShell 5.1 from the project folder:

   ```powershell
   Import-Module Pester -RequiredVersion 3.4.0
   Invoke-Pester .\tests
   ```

   The tests need Pester 3.4.0, which comes with Windows. The first line stops PowerShell loading a newer version if you have one.

   All tests must pass. They use fake data, so they should pass on any Windows PC.
4. Open a pull request saying what you changed and why. The [Tests workflow](.github/workflows/tests.yml) runs automatically on it.

## Ground rules for changes

These keep the tool safe to run on a schedule:

- **Read-only.** A check must never change a setting, restart a service or delete anything.
- **Nothing to install.** Use only what ships with Windows: PowerShell 5.1 and its built-in commands.
- **No admin needed.** If a check can't run without admin, it must report COULD NOT CHECK, not crash or ask for elevation.
- **Each new check gets tests** for FINE, WARNING (if it has one), PROBLEM and COULD NOT CHECK.
- **Nothing private in output.** No computer names, user names or account details in the report.
- **Keep it small.** About five checks is the point. A new check should replace a weaker one or catch something important.

## Be kind

Be patient and respectful in issues and reviews. Everyone here is learning, including the author.
