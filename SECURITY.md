# Security policy

Auto-Fixer runs with administrator rights on Windows 10 and 11 PCs, often PCs that belong to someone else. We take security problems in it seriously.

## Reporting a problem privately

Please **don't** open a public issue, discussion or pull request for a security problem.

Use GitHub's private vulnerability reporting instead:

1. Open this repository's **Security** tab.
2. Click **Report a vulnerability**.
3. Fill in the form. Only the maintainer can see it.

Please include:

- the Auto-Fixer version (main menu **About**, or `ModuleVersion` in `AutoFixer/AutoFixer.psd1`),
- the Windows edition and build (for example Windows 11 23H2),
- what you did, what happened and what you expected,
- whether it needs administrator rights, Technician mode or the Online add-ons switch.

Never include passwords, keys, computer names, user names or other personal details. Auto-Fixer's own reports are redacted by default, so attach one of those instead of a raw log.

## What happens next

We reply inside the private report, work on a fix there, and publish a GitHub security advisory when the fix is out. Tell us if you'd like to be credited in it.

## What counts

A security problem is anything that breaks Auto-Fixer's safety promises, for example a way to make it:

- change the PC without asking first,
- run a program or script it should not,
- send data off the PC, or reach the internet when it should not,
- save personal data (names, serials, keys) that should be redacted, or
- let a standard user gain administrator rights through it.

A repair that simply fails, or a wrong message on screen, is a normal bug: please report it as a public issue.

## Supported versions

| Version | Gets security fixes |
| --- | --- |
| Newest version on the `main` branch | Yes |
| Anything older | No, please update |

Only the newest version gets fixes.
