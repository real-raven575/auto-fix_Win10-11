# Contributing

Thanks for helping. Ideas and bug reports go in [GitHub Issues](https://github.com/real-raven575/auto-fix_Win10-11/issues/new/choose).

## Pull requests

Every change must keep Auto-Fixer's promises (see **Safe by default** in the [README](README.md)):

- Read-only checks first. A step that changes the PC says what it will do and asks Y/N first.
- Personal data is redacted on screen and in every file.
- No telemetry. A step that goes online says where and why first, and only with the Online switch on.
- Runs on the stock Windows PowerShell 5.1 with nothing to install.

Before you open a pull request:

1. Add or update Pester tests for the change, and a short manual test list in the pull request.
2. Run the lint and the tests, the same as CI:

   ```powershell
   .\Tools\Invoke-Lint.ps1
   Invoke-Pester ./Tests
   ```

3. Keep every PowerShell file pure ASCII with no BOM (the lint checks this).
4. Update the README section for the tool you changed, and `docs/CREDITS.md` if you start a new Windows program.
5. Test changes on a virtual machine, never on someone else's PC without the owner's OK.

Never put real names, computer names, IP addresses, serial numbers or keys in code, tests, issues or pull requests.

By contributing, you agree that your work is shared under the [MIT License](LICENSE).
