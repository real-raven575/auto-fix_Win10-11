# Changelog

Every change to Auto-Fixer, newest first. Numbers in brackets are the pull requests on GitHub.

## 1.3.8 (not released yet)

- Menus explain their **[ADMIN]** and **[CHG]** tags at the bottom. Picking Technician mode now offers to turn Online on (off unless you press Y). (#27)

## 1.3.0 to 1.3.7

- **The Auto-Fixer window** (`AutoFix-GUI.bat`): follows your Windows light or dark mode, accent colour and high contrast theme. It runs the scan, the findings, Repair, Clean up and Printers, with an "Are you sure?" box before every change, last results on Home and a Recommended next step. (#24, #26, #28, #29, #41)
- **Printers**: a read-only printer and spooler check, then the common printer fixes. (#22)
- **Clean up**: disk space used and free per drive, and before and after figures for Disk Cleanup. (#36)
- **Windows tweaks** (Technician, Windows 11): the classic right-click menu, with an undo. (#33)
- The findings lists name the crashing apps and services when redaction is off. (#25)
- A picked log entry shows as separate lines that fit the window. (#31)
- `Tools\Retry-StoreAppUpdates.ps1` retries Store app updates blocked by an open app (0x80073D02). (#23)
- The wiki now lives in `docs/wiki` and is published to the Wiki tab on merge. (#32)
- README: status, AI credit and GitHub Issues feedback. (#35)

## 1.2.x

- **Office and Outlook**: OST and PST inventory and the mail dates in each PST, read-only. (#19)
- **Sign-in source check** (Network and domain, key S), read-only. (#17)
- A shared lint script and the one-off script template. (#20)
- **Clean up**: Disk Cleanup and Optimize drives. (#15)
- **Network and domain**: saved drive passwords, domain check, join, trust repair and leave. (#10)
- **View results inside Auto-Fixer**, with no browser needed. (#11)
- A read-only DISM version and repair source check. (#12)
- The Auto-Fixer progress panel. (#13)
- One folder per PC for logs, with the PC id and UTC time in each file name; open it with X from any menu. (#14, #16)
- The Branded look by default, with Plain as a setting. (#9)
- About and credits screen and `docs/CREDITS.md`. (#8)

## 1.2

- **SFC and DISM repairs**, built from raven575's SFC + DISM Repair Tool v1.1. (#7)

## Before 1.2

- The read-only scan engine, issue signatures and report. (#1)
- The menu, the first-launch choice of Standard or Technician mode, and `settings.json`. (#6)
- `AutoFix.bat` launcher, serial-number redaction and one-key Y/N questions. (#5)
- Event Viewer channels, the System log fix on PowerShell 5.1 and the Store app update finding. (#4)
- SFC + DISM Repair Tool v1.1 kept unchanged in `reference/`. (#3)
