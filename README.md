# Auto-Fixer

[![CI](https://github.com/real-raven575/auto-fix_Win10-11/actions/workflows/ci.yml/badge.svg)](https://github.com/real-raven575/auto-fix_Win10-11/actions/workflows/ci.yml) [![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE) ![Windows 10 and 11](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D6) ![PowerShell 5.1 and 7](https://img.shields.io/badge/PowerShell-5.1%20%7C%207-5391FE)

**A free, safe repair tool for Windows 10 and 11.** Auto-Fixer reads the logs your PC already keeps, finds crashes and failures, explains them in plain English, and fixes them only with your OK. It is made for technicians who need a tool they can trust on a customer's PC, and for everyone else who wants to fix their own PC without fear.

> **Public beta.** Auto-Fixer is ready to try, and it is still being tested on more PCs. Run the read-only scan first, and keep a restore point before repairs (Auto-Fixer offers one). Please report anything odd on [GitHub Issues](https://github.com/real-raven575/auto-fix_Win10-11/issues).

## What it does

- 🔍 **Scan** (read-only): reads nine Windows log sources, matches them against known problems, and shows the findings worst first, each with its explanation, suggested fix and evidence.
- 🛠️ **Repair Windows files**: SFC and DISM, with a restore point offered first, real progress and honest results.
- 🌐 **Network and domain**: network tools, saved drive passwords, and (Technician mode) domain join, trust repair, local admin, profile move and the sign-in source check.
- 🧹 **Clean up**: disk space, Windows' own Disk Cleanup, and TRIM for SSDs or defrag for hard drives.
- 📧 **Office and Outlook**: finds every OST and PST file and reads the mail dates in each PST, read-only.
- 🖨️ **Printers**: a printer and spooler check, then the common printer fixes.
- 🪟 **Two ways to use it**: a keyboard menu that also works over remote sessions, and the Auto-Fixer window that follows your Windows theme.

## Safe by default

- **Read-only first.** The scan and every check change nothing.
- **Asks before any change.** Each step that changes the PC says what it will do and waits for your Y. Repairs offer a restore point first.
- **Private.** Names, serial numbers, IP addresses and other personal data are hidden on screen and in every saved file unless you turn that off.
- **No telemetry.** Nothing is sent anywhere. Logs stay on the PC. It goes online only when a step needs it, only with the Online switch on, and it says where and why first.
- **Honest.** Failures are reported with the exit code and what it means.
- **Nothing to install.** It runs on the Windows PowerShell 5.1 already built into Windows 10 and 11.

## Get it

1. On this page, click the green **Code** button, then **Download ZIP**, and unzip it anywhere, such as your Desktop.
2. Double-click **`AutoFix.bat`** and say **Yes** to the Windows administrator prompt.
3. Press **Enter** for Standard mode, then **1** to run the read-only scan, and **V** to read the results.

The [wiki](https://github.com/real-raven575/auto-fix_Win10-11/wiki) has a step-by-step guide, the FAQ and what's coming next.

**Version 1.3 (current).** Now at 1.3.18. Changes in each version are in [CHANGELOG.md](CHANGELOG.md).

**Contents:** [Run it](#run-it) · [Repair system files](#repair-system-files) · [Where logs are saved](#where-logs-are-saved) · [Network and domain](#network-and-domain) · [Office and Outlook](#office-and-outlook) · [Printers](#printers) · [Clean up](#clean-up) · [Windows tweaks](#windows-tweaks) · [What it reads](#what-it-reads) · [Adding an issue signature](#adding-an-issue-signature) · [Tests](#tests) · [About and credits](#about-and-credits) · [Feedback](#feedback)

## Run it

Easiest: double-click **`AutoFix.bat`**. It asks for administrator rights once and opens the menu with the Windows PowerShell 5.1 built into Windows 10 and 11. If you say No to the Windows prompt, it still runs and the scan skips the admin-only sources. Nothing to install.

New, first version: double-click **`AutoFix-GUI.bat`** for the Auto-Fixer window. It follows your Windows light or dark mode, accent colour and high contrast theme, and runs the read-only scan, a findings viewer, Repair Windows files (SFC and DISM), Clean up (Disk Cleanup and Optimize drives), Printers (the printer check and every printer fix from the console, as buttons on each printer's card), the last report, the logs folder, Settings and About. Anything that changes the PC first shows an "Are you sure?" box that says what changes, whether it needs administrator rights and where it goes online, with a restore-point tick box for repairs (Y = Yes, N or Esc = No). Clear all print jobs asks a second time. Network and domain and Office and Outlook still run from `AutoFix.bat` for now.

**Through a remote support tool:** run `AutoFix-GUI.bat` in the signed-in user's visible session. In a background, backstage or SYSTEM session nobody can see the window, so the launcher stops with a message instead (use `AutoFix.bat` there for a console scan). The launcher asks for administrator rights once, starts the window directly and never hides a window. If a security product still flags Auto-Fixer, leave the file blocked and report it to that product's vendor as a false positive. Don't turn protection off.

The menu follows the order of a fix: **1** Run a (s)can, **2** View the last re(p)ort, **3** (R)epair Windows files (SFC and DISM); then one item per problem area, **4** (N)etwork and domain, **5** (O)ffice and Outlook, **6** (C)lean up, **7** Pr(i)nters; then **8** Open the logs folder in E(x)plorer, **9** Se(t)tings, (A)bout and credits, (Q)uit (press A or Q; only items 1 to 9 have a number key). Technician mode adds Windows twea(k)s after About (press K). Every submenu lists what only looks first, then the fixes, lightest first, with a line between the groups; each item keeps its letter. Every menu works the same way: use the arrow keys and Enter, press the item's number, or press the letter shown in brackets. **(Q)uit** is in every menu; below the main menu it asks "Are you sure?" first. **Esc** goes back in every menu (the same as **B**), quits from the main menu, and means No at any Y/N question.

- **First launch** asks for the mode. **Standard** (press Enter) is recommended: it explains each step and asks before any change. **Technician** is for experienced users and runs repairs such as SFC and DISM from one plan screen; it shows a warning and needs **Y**, then offers to turn **Online** on (off unless you press **Y**), since DISM RestoreHealth repairs more with Windows Update. Menus explain their tags at the bottom: **[ADMIN]** needs administrator rights, **[CHG]** changes this PC and asks first. Steps that delete data, are permanent or go online warn in both modes.
- **Screen style.** Branded is the default: the Auto-Fixer banner, a start screen and Wrench art. **Plain** shows the same screens without the art; pick it under Settings or start with `-Plain` for one run. With `NO_COLOR` set, or a console without VT support, the screens are drawn Plain without the background pattern. A window smaller than 80x25, redirected output or `TERM=dumb` gets the simple text screens.
- **Settings** changes the mode, the screen style and three switches, all off by default: **Show sensitive data on screen** (no prompt) and **Save sensitive data in reports** (warns, asks Y/N again before the scan saves real values, and in Standard turns itself off after that one report; in Technician it stays on until you turn it off, and every scan still asks), and go online when a step needs it (warns and lists the only places it may contact).
- **Viewing results.** Main menu **2** shows the newest scan right in the console, with no web browser needed (handy over remote sessions): a summary with the count at each severity, the findings worst first, and for each one its explanation, suggested fixes and evidence. The same menu opens the saved report in a browser or picks one of the last 9 scans. After a scan, press **V** to view its results straight away. The viewer reads the saved scan file only (`AF-...-scan.json`, or `results.json` from older versions), so it shows exactly what was saved, redacted unless you chose otherwise. With *Show sensitive data on screen* on (the strip under the banner says Show sensitive: ON in red), each finding and log entry line also names the crashing app or service (for example `An app keeps crashing (11): chrome.exe 6, Teams.exe 5`), so you can see what is crashing without opening each one; with redaction on, the lines stay as before.
- Choices are saved in `settings.json` next to `Start-AutoFixer.ps1`. It holds only the mode, the screen style and the switches, never names, serials or keys. A damaged file is renamed to `settings.json.bad` and you are asked for the mode again.

Or from an elevated PowerShell window (Windows PowerShell 5.1 or PowerShell 7) on Windows 10 or 11:

```powershell
.\Start-AutoFixer.ps1                          # the menu
.\Start-AutoFixer.ps1 -Plain                   # the menu in the Plain look, this run only
.\Start-AutoFixer.ps1 -NoMenu                  # one scan of the last 14 days, no menu
.\Start-AutoFixer.ps1 -NoMenu -Days 30 -Open
.\Start-AutoFixer.ps1 -NoMenu -ShowSensitive   # real values on screen only, no prompt
.\Start-AutoFixer.ps1 -NoMenu -SaveSensitive   # real values in saved reports, after a one-key Y/N "are you sure?" warning (refused when no one is at the keyboard)
.\Start-AutoFixer.ps1 -ShowLastReport          # the newest saved scan as plain text, then exit (Enter-PSSession, scripts)
.\Start-AutoFixer.ps1 -ShowLastReport -RunId 20261029-233547Z
```

`-NoMenu` ignores `settings.json` and uses only the options given. With redirected input (scripts, CI) it scans once even without `-NoMenu`.

**Sensitive data is redacted everywhere by default**, on screen and in saved files: user, PC and domain names, serial numbers and service tags (BIOS, motherboard and disks), profile folder names in paths, shared paths (`\\server\share` becomes `\\<HOST-1>\<SHARE-1>`), email, IP and MAC addresses, account SIDs and product keys. Windows' own account words (System, Administrator, Guest, Users, WORKGROUP and the like) are never hidden, so text such as *System Restore* stays readable even when Auto-Fixer runs as the SYSTEM account. Each value becomes a stable placeholder such as `<IP-1>`, so the same address shows the same placeholder across a report, but the real value is never stored.

Without admin rights the scan still runs, but skips crash dumps, CBS/DISM and the device install log. Reports are saved in this PC's folder (see [Where logs are saved](#where-logs-are-saved)).

## Repair system files

Main menu **3**. It needs administrator rights; without them every step shows *Skipped*.

| Key | Step | Changes the PC? |
| --- | --- | --- |
| A | Run all: SFC, CheckHealth, ScanHealth, RestoreHealth, ComponentCleanup, SFC | Yes |
| K | `DISM /Online /Cleanup-Image /CheckHealth` | No |
| N | `DISM /Online /Cleanup-Image /ScanHealth` | No |
| V | DISM version and repair source check | No (Technician: can run R from a checked ISO) |
| S | `sfc /scannow` | Yes, replaces damaged system files |
| R | `DISM /Online /Cleanup-Image /RestoreHealth` | Yes, repairs the component store |
| C | `DISM /Online /Cleanup-Image /StartComponentCleanup` | Yes, removes old component versions (cannot be undone) |

- **Read-only steps** start on one key.
- **Steps that change the PC** never start from one stray key. Standard mode says what each one changes and asks Y/N before it. Technician mode shows one plan for the whole run: Enter starts, Esc goes back.
- **Restore point.** Before the first step that changes the PC, it asks Y/N to create one. If Windows refuses (one per 24 hours, or System Protection is off), it says why, shows how many restore points and shadow copies Windows lists, and asks whether to go on. It never turns System Protection on.
- **Internet.** With the Online switch off (the default), RestoreHealth runs with `/LimitAccess` and uses only files already on the PC. With it on, the screen first says *Connecting to Windows Update (Microsoft) to download clean copies of damaged system files.* Standard mode then asks Y/N. Windows Update is the only approved destination.
- **DISM version and repair source (V).** Read-only and offline. Shows the Windows build, the DISM that runs (always `System32\dism.exe`), the repair-source policy, WSUS, and the last error in `dism.log`, then names the cause and the next step. RestoreHealth runs the same check first and, if it fails, says why (0x800F081F source missing, 0x800F0906 download failed, 0x800F0954 blocked by policy, 0x800F0922/0x800F082F/0x800F0806 restart pending). Most "DISM version mismatch" failures are really a repair source older than the PC; Windows Update always has the files for the PC's exact build. In Technician mode V can also read a mounted Windows ISO (`dism /Get-WimInfo`), pick the matching edition, warn when it is another build or older than the PC's updates, and, after Y/N, run RestoreHealth with `/Source:wim:<path>:<index> /LimitAccess`. Auto-Fixer never downloads or ships Windows files: they are Microsoft's and not ours to share.
- **Results.** SFC and DISM can exit with code 0 and still report damage, so the summary reads their words too. *ISSUES* means damage was found but not fixed, and the next step is named (usually R, then S again). SFC repairs offer a restart. If RestoreHealth fails during a run, it stops and asks Y/N before the remaining steps, because Cleanup and SFC often fail right after it; restarting and running R on its own works better.
- **Restart pending.** Before the first step, Auto-Fixer reads the two flags Windows sets when servicing or Windows Update is waiting for a restart (read-only). If one is set, it says so and asks whether to restart first. SFC's "system repair pending" message and DISM's 0x800F0806 are reported as *waiting for a restart*, with that as the next step, and the restart is offered at the end.
- **Repair log.** Each step's line is written before it runs, every question and its answer are logged, and the log always ends with *Run end*; a run cut short by Ctrl+C or an error says during which step. A *Next step* that a later step already took care of (R, then S) is left out.
- **Progress.** A framed panel under the activity list shows one overall bar, the current step and its real percentage, time elapsed and time left. It is redrawn in place and takes the mode colour; redirected output gets the activity lines only. Estimates learn from the last 5 clean runs on this PC.
- **Stall watchdog.** After 10 minutes with no output and no Windows servicing activity (CBS.log, dism.log, TiWorker, TrustedInstaller, DismHost), it asks *S = stop this step, W = keep waiting*. It never stops a step on its own.
- **Restart.** If a step needs one, the end screen offers it: Y/N in Standard mode, R in Technician mode. There is a live 60 second countdown: R restarts at once, and C, Esc or any other key cancels it.
- **Logs** stay on this PC, in `AF-<pc id>-<time>-repair.log` in this PC's folder, with every step's exit code. They are always redacted and never contain the PC or user name. `repair-history.csv` holds only the step, its seconds, its exit code and the date.

## Where logs are saved

Everything Auto-Fixer writes for a PC goes in one folder, `%ProgramData%\AutoFixer\Runs\PC-<pc id>\`, and every file name carries the PC id and the UTC date and time, so files from several PCs can sit side by side and no two share a name:

```
PC-K7Q2M9\
  AF-K7Q2M9-20261029-233547Z-scan.json     scan results (the viewer reads this)
  AF-K7Q2M9-20261029-233547Z-scan.html     the same scan, for a web browser
  AF-K7Q2M9-20261029-234210Z-repair.log    SFC and DISM
  AF-K7Q2M9-20261030-002040Z-domain.log    domain tools (also -network, -nettools, -localadmin, -azuread, -profile)
  AF-K7Q2M9-20261030-221500Z-cleanup.log   Disk Cleanup and Optimize drives
  AF-K7Q2M9-20261113-150500Z-diskspace.log Disk space (Clean up S)
  AF-K7Q2M9-20261118-190000Z-battery.log   battery summary (Reports H): safe facts only
  repair-history.csv                       time estimates
```

- **Open it with one key.** Press **X** on any menu (main menu **8**, Open the logs folder in E(x)plorer) and File Explorer opens right in this PC's folder. If it isn't there yet, it is made empty first, the same folder the next scan or repair would make. The key bar at the bottom shows `[X] Logs`.
- **The PC id** is 6 random letters and digits, made on first run and kept in `%ProgramData%\AutoFixer\pc-id.txt`. It is not made from the PC name, serial number, user or any Windows id, so it gives nothing away, and every copy of Auto-Fixer on that PC uses the same one. Reinstalling Windows or deleting that file gives a new id. It is also printed at the top of each log and report.
- **Times are UTC** (the `Z`), so PCs in different time zones still sort correctly. If two files would get the same name in the same second, the second gets `-2` after the time; nothing is overwritten.
- **Older versions** saved each run in its own `Runs\<time>\` folder. Those folders are left exactly as they are, and Reports still lists their scans. Windows' own logs (CBS.log, dism.log, event logs, crash dumps) are only read, never moved or renamed.

## Network and domain

Main menu **4**. Everything here is built into Windows. The domain tools and saved passwords talk only to your own network (DNS and the domain controller); only the network tools' ping, trace route, DNS lookup and port test reach a target you pick, and they say where first. Names of servers, domains, PCs and accounts are redacted on screen (unless *Show sensitive data* is on) and always in the log, `AF-<pc id>-<time>-network.log`, `-nettools.log` or `-domain.log` in this PC's folder.

| Key | Item | Mode | Changes the PC? |
|---|---|---|---|
| W | Network tools | Both | Only flush DNS and release/renew, after Y; Technician adds adapter restart and the Winsock reset |
| C | Clear saved drive passwords | Both | Yes, after Y |
| D | Domain check | Technician | No |
| S | Sign-in source | Technician | No |
| T | Repair domain trust | Technician | Yes, after Y |
| J | Join a domain | Technician | Yes, after Y, needs a restart |
| U | User: local admin | Technician | Yes, after Y |
| L | Leave the domain | Technician | Yes, after Y, needs a restart |
| A | Leave Azure AD | Technician | Yes, after Y |
| P | Move a user profile | Technician | Yes, after backups and Y |

Standard mode shows the network tools and the saved drive passwords; every domain tool is Technician only, because a wrong domain change can lock users out of a PC.

- **Network tools** (W) is its own menu: **S** status (adapter, IP, gateway, DNS, DHCP), **P** ping (`ping -n 4`), **L** DNS lookup (`Resolve-DnsName`), **T** trace route (`tracert -d`, Esc stops it), **O** port test (one TCP port, 2 seconds), **N** netstat (listening programs and open connections with their program names), then the fixes, lightest first: **F** flush DNS (`ipconfig /flushdns`, Y/N) and **R** release/renew IP (`ipconfig /release` and `/renew`, admin, Y/N, warns in a Remote Desktop session). Technician mode adds **A** restart an adapter (`Restart-NetAdapter`, Y/N) and **W** reset Winsock and TCP/IP (`netsh winsock reset`, `netsh int ip reset`, red warning, shows any static IP to write down first, needs a restart). Ping, trace route, lookup and port test go to your router, your DNS server or a name you type, and the screen says where before anything is sent. A typing mistake asks again, up to 3 tries. Each tool ends with "Run it again?".

- **Clear saved drive passwords** lists the network-server passwords in Credential Manager (`cmdkey /list`) for the Windows account running Auto-Fixer, with the drive letters that use them. Pick one by its number, or **A** for all. After a Y it removes them (`cmdkey /delete`) and drops connections that have no drive letter and no open files. Mapped drives and busy connections stay; Windows uses the old login there until you sign out or restart. On a domain PC it also offers `klist purge`. Web, Microsoft account, Office and Remote Desktop passwords are never listed. Windows cannot undo a removed password, and the warning says so.
- **Domain check** is read-only: domain or workgroup, whether the edition can join (Home cannot), DNS records for the domain controllers, `nltest /dsgetdc`, the Kerberos, LDAP and SMB ports, the clock (sign-in fails past 5 minutes), and on a domain PC the trust (`Test-ComputerSecureChannel`, needs administrator rights).
- **Sign-in source** (S) is read-only and answers "does this PC sign in through the on-prem domain or Microsoft 365?": the PC name, the join type from `dsregcmd /status` (on-prem AD, Entra ID, hybrid, a work account only, or not joined), the kind of account running Auto-Fixer (domain, cloud `AzureAD\...` or local), the domain controller that signed that account in (`LOGONSERVER`, its IP from DNS) and the one the PC uses now (`nltest /dsgetdc:`, name and IP). nltest and the DNS lookup run only on a domain PC and never reach the internet. When no domain controller answers it shows nltest's exit code and what it means. Log: `-signin.log`.
- **Join a domain** guides you instead of stopping: on a PC that is already on a domain it offers to move it to the new domain in one step (`Add-Computer` with an account on the old domain); on a PC joined to Azure AD (Entra ID, read-only check with `dsregcmd /status`) it offers Leave Azure AD first, then a restart. Ask IT first on a work PC. It runs the same checks next and stops on any FAIL. The one exception is a clock that is off on purpose (some lab servers): when the clock is the only FAIL, it says the join may still fail (Kerberos allows 5 minutes) and asks "Continue anyway?". It asks for the domain, an optional new PC name and an optional OU (press Enter for the default, or type a short name such as Laptops and it fills in the full path for a Y/N). A typing mistake asks again, up to 3 tries. Domains that DNS and the domain locator found are saved on that PC only (`C:\ProgramData\AutoFixer\known-domains.txt`, up to 6 names, nothing else), and Join and Domain check offer them as a numbered list next time, with T to type a new one and F to forget the list. The list shows real names even with redaction on; logs and reports stay redacted. Then it warns that you need a domain account that can add computers and a local administrator password you know, each with a Y/N. The password goes into Windows' own sign-in prompt and is never stored or logged. After the join it offers to open Settings > Accounts > Access work or school, where you add your work or school account (Outlook, Teams, OneDrive); that account can sit alongside a domain join, an Azure AD join cannot. It never restarts by itself: it asks "Restart now?".
- **User: local admin** lists every local account (admin or not admin); accounts are picked by number, and S shows their real names on that screen only. It creates a new local admin, makes an existing local account an admin, or resets a local account's password (typed twice in hidden prompts, never saved or logged), each after a Y/N. It can turn a disabled account back on.
- **Leave Azure AD** takes a PC off Azure AD (Entra ID) after a red warning; with no usable local admin it offers the local admin screen first, and "Are you sure?". On a hybrid PC (domain + Azure AD) it runs `dsregcmd /debug /leave`. On an Azure AD only PC it first needs a working local admin, then opens Settings > Access work or school, the way Microsoft documents it, and checks `dsregcmd /status` again afterwards. Ask IT before using it on a work PC.
- **Move a user profile** hands one profile (Desktop, Documents, browser and app settings) to another account on the same PC with Windows' own `Win32_UserProfile.ChangeOwner`, so nothing is copied or downloaded. Pick the profile by number (S shows real names on that screen), then the new owner: a local account, **N** to make a new local account first, or **T** to type one such as CONTOSO\user. A profile that is in use, or belongs to the account running Auto-Fixer, is refused, so sign in as a different admin first. It makes a restore point and a `reg export` of the profile's registry key (`AF-<pc id>-<time>-profile-backup.reg` in this PC's folder, next to its log), shows a red warning (Microsoft says some apps may need reinstalling or a new sign-in), and asks "Are you sure?". If the new owner already has a profile it asks before replacing it, and the replaced one stays on disk, never deleted. Leave the domain, Leave Azure AD and Join remind you to use it after the restart. To undo, move it back.
- **Repair domain trust** fixes "The trust relationship between this workstation and the primary domain failed" with `Test-ComputerSecureChannel -Repair`, then tests again. No restart needed.
- **Leave the domain** moves the PC to WORKGROUP with `Remove-Computer`, after the local administrator warning.
- Join, trust repair and leave need administrator rights and Windows PowerShell 5.1 (`AutoFix.bat` starts it); PowerShell 7 does not have these cmdlets and says so.

## Office and Outlook

Main menu **5**, both modes, classic Outlook only (New Outlook has no OST or PST files). Both tools only read. Names, email addresses and paths are redacted on screen (unless *Show sensitive data* is on) and always in the log, `AF-<pc id>-<time>-outlook.log` in this PC's folder. Built from TEAM 9to5's Outlook tools (WORK-0033).

- **(I)nventory of OST and PST files.** Every `.ost` and `.pst` for the Windows account running Auto-Fixer: size, last change, whether it is open now, and which Outlook profile uses it. *ACTIVE* = a profile uses it and it changed in the last 14 days; *ATTACHED, idle* = a profile uses it but it has not changed for longer; *NOT attached* = no profile uses it (often an old copy). Over 45 GB is flagged: Outlook's default limit is 50 GB. Changes nothing.
- **Mail (d)ates in each PST.** The mail count and the oldest and newest mail in each PST in Outlook's folder and in Documents. Close Outlook first: an administrator window cannot talk to an Outlook you started. After a Y it copies each PST to a temp folder, opens the copies in classic Outlook in the background, reads them, closes Outlook and deletes the copies. Your own PST files are never opened. Not enough free space (the copies may use at most 80% of it) stops it before anything is copied.

## Printers

Main menu **7**, both modes. No internet. A read-only printer check runs first and changes nothing: the Print Spooler (running, start type, whether Windows restarts it after a crash), spooler crashes and PrintService errors in the last 7 days, each printer (status, *Use printer offline*, default, port kind, jobs waiting and the oldest job's age), leftover files in the spool folder, *Let Windows manage my default printer*, print processors from other makers (a common cause of spooler crashes; listed only), and printers installed more than once (the same driver and connection kind, and the same address, or the same name apart from *(Copy n)*). Network copies with the same name apart from *(Copy n)* but different addresses (often a printer that got a new address) are shown as *possibly installed twice*, with advice to print a test page on each and remove the one that fails; P never removes those itself. It ends with what it suggests. Job document names and job owners are never read; port addresses are never shown or kept (copies are matched by a fingerprint). Printer names are redacted in the log, which also lists each printer's driver, `AF-<pc id>-<time>-printer.log` in this PC's folder.

Every fix says what it will do and asks Y/N, then reports the exit code with its meaning and runs the check again.

| Key | Fix | Mode | Administrator |
|---|---|---|---|
| T | Print Windows' own test page | Both | No |
| O | Turn *Use printer offline* off for a printer | Both | No |
| J | Cancel the jobs of one printer you pick | Both | Yes |
| C | Clear all print jobs: stop the spooler, delete the waiting job files, start it. Asks twice | Both | Yes |
| R | Restart the Print Spooler (waiting jobs stay) | Both | Yes |
| D | Set the default printer; can turn off *Let Windows manage my default printer* (old value logged) | Both | No |
| A | **Add or remove printers**, a second menu: | | |
| A > W | Open Windows' own Add a printer wizard and wait for it to close | Both | No |
| A > N | Connect by name: type `\\server\printer` | Both | No* |
| A > F | Find a printer in the domain (lists the domain directory's printers; read-only search of your domain controller), then connect it | Both | No* |
| A > M | Remove a printer (its driver stays) | Technician | Yes |
| A > P | Remove duplicate copies: pick the copy to keep (the default printer or the one without *(Copy n)* is suggested); each other copy is removed after its own Y; drivers stay | Technician | Yes |
| A > U | Remove a printer driver no printer uses: Windows is asked again which drivers are in use just before; built-in drivers are never offered; restore point offered | Technician | Yes |
| S | Set the Print Spooler to start Automatic, when it is Manual or Disabled | Both | Yes |
| V | Spooler recovery: Windows restarts it 60 seconds after a crash (old setting logged) | Technician | Yes |

\* Connecting a shared printer installs its driver from the print server when the server shares one. Since 2021 Windows lets only administrators install drivers that way (the Point and Print rule), so without administrator rights Auto-Fixer says so instead. It uses only your own network (domain controller and print server), never the internet.

A spooler that will not stop within 30 seconds is reported and left alone (never killed), and nothing is deleted. Left out on purpose: downloading drivers from the internet, Point and Print / PrintNightmare policy changes, deleting print processor registry keys, adding TCP/IP printers by address (use the Windows wizard).

## Clean up

Main menu **6**, both modes. The top of the menu shows the Windows drive's free space (for example *Windows drive C: 95.3 GB free of 476 GB (80% used).*), read again each time the menu opens. Disk Cleanup and Optimize drives show what they will do and ask Y/N before anything is removed or changed, and need administrator rights (`AutoFix.bat` asks once). The log is `AF-<pc id>-<time>-cleanup.log` in this PC's folder.

**Disk space** (key **S**, read-only) lists every fixed drive with a letter: type (SSD or hard drive), size, used and free with percentages and a bar, a total, and the exact byte counts to compare with a drive's Properties in Explorer. Sizes round down the way Explorer does (464.7 GB shows as 464 GB), everywhere in Auto-Fixer. A drive under 10% free, or the Windows drive under 15 GB free, gets a highlighted warning. Volume names are left out (they can name people). The same lines go to `AF-<pc id>-<time>-diskspace.log`.

**Disk Cleanup** lists every Disk Cleanup item on this PC with its size where Auto-Fixer can measure it, under *Your files* and *System files*. Use the arrow keys and **Space** (or the item's number) to tick, **A** for every item without a warning, **N** for none, **Enter** to go on.

- Ticked at the start: only items that lose nothing (temporary files older than 7 days, thumbnails, Delivery Optimization files and similar).
- **!** marks an item with a note to read first, such as *Windows Update Cleanup* (installed updates can no longer be uninstalled). **!!** items ask again by name before they run: *Recycle Bin*, *Downloads folder*, *Previous Windows installation(s)* (no going back to the old Windows), *Windows ESD installation files* and *File History versions*. Saying No leaves just that item out.
- Locked, never removed here: Windows error reports, crash dumps and setup and upgrade logs, because the scan reads them; and old driver packages, because Disk Cleanup keeps no copy.
- After a Y it runs `cleanmgr /sagerun:<slot>` with only your ticks. Auto-Fixer uses its own slot (42, or the next free one), so choices you saved yourself with `cleanmgr /sageset` stay as they are, and the slot is emptied again afterwards, even if the run stops. The result shows used and free space on the Windows drive before and after, the change and what was freed (exact bytes are in the log). When much less is freed than the estimate, it says why: Windows skips files still in use, and other programs can write files while it runs.

**Optimize drives** lists each fixed drive as SSD, hard drive or unknown type.

- **SSD:** *TRIM now* (`defrag X: /L`). Nothing is moved or deleted. **An SSD is never offered a defrag.**
- **Hard drive:** *Defrag* (`defrag X: /D`), with a time estimate and a warning when a laptop is on battery.
- **Unknown type** (common in virtual machines, RAID and USB boxes): TRIM only.
- Technician mode also offers to turn TRIM back on if it was turned off (`fsutil behavior set DisableDeleteNotify 0`) and to turn Windows' weekly Optimize Drives task back on if it was disabled.

## Battery health

**Battery health** (Reports menu, key **H**, read-only) reads Windows' own battery report (`powercfg /batteryreport /xml`) and keeps only safe facts. powercfg can only write its report to a file, so Auto-Fixer has it written to a new private folder in your temp folder, reads it, and deletes that folder straight away. No report file is kept in the logs folder. It shows a plain summary for each battery, and the log gets the same lines:

- **Model to search for**: the manufacturer and the battery's name or part number, for buying a replacement. Search it with the PC's make and model, best at the PC maker's parts site.
- Chemistry, design capacity and full charge capacity (mWh), and charge cycles when the battery counts them.
- **Health** (full charge as a % of design) and **wear**, with a verdict: **Good** (80% or more), **Worn, plan a replacement** (60-79%), **Replace soon** (under 60%).

The summary and its log never show the PC name or the battery serial. Then it asks Y/N before making the full report and opening it in your web browser. That report is made only on request, in your temp folder (never the logs folder), stays on this PC and is never uploaded. **The full report shows the PC name and the battery serial number**, so check it before you share it. A PC with no battery (a desktop) gets one line saying so, and nothing runs. If Windows' tool fails, Auto-Fixer shows its exit code and what it said.

In the window, the **Battery health** tile on Home runs the same report in the background, shows the summary in Activity, and then asks Yes/No before making and opening the full report.

## Windows tweaks

Main menu **K** (Windows twea(k)s), Technician mode only. Small Windows settings for the account running Auto-Fixer; each shows the change first, asks Y/N, and is undone by running it again. The log is `AF-<pc id>-<time>-tweaks.log` in this PC's folder.

- **Classic right-(c)lick menu** (Windows 11 only). Windows 11 shows a short right-click menu with *Show more options*; this brings back the full Windows 10 style menu. It adds one key with an empty default value, `HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32`, for your account only: no admin rights, other accounts unchanged. Run it again to remove the key and get the Windows 11 menu back. The menu label shows *On* or *Off*. After the change Auto-Fixer reads the key back and reports OK or FAILED, then asks before restarting File Explorer (open File Explorer windows close; say No and it shows after you sign out and back in). On Windows 10 it says there is nothing to change. If Auto-Fixer was started with a different administrator account from the one signed in, it changes nothing, because the setting would land on the wrong account.

## What it reads

| Source | Collector |
| --- | --- |
| System and Application event logs | `Collectors/EventLogs.ps1` |
| Setup and Windows Update event logs | `Collectors/EventLogs.ps1` |
| Reliability Monitor stability index | `Collectors/SystemState.ps1` |
| Crash dumps (`Minidump`, `MEMORY.DMP`) | `Collectors/SystemState.ps1` |
| Devices with a problem code | `Collectors/SystemState.ps1` |
| Live kernel reports (hangs Windows recovered from) | `Collectors/SystemState.ps1` |
| Applications and Services logs: WLAN-AutoConfig, Kernel-PnP, Diagnostics-Performance, Windows Defender | `Collectors/EventLogs.ps1` |
| Windows Error Reporting `Report.wer` files | `Collectors/TextLogs.ps1` |
| `CBS.log` and `dism.log` | `Collectors/TextLogs.ps1` |
| `setupapi.dev.log` | `Collectors/TextLogs.ps1` |

## Adding an issue signature

Drop a JSON file in `AutoFixer/Signatures/`. Example:

```json
{
  "id": "SIG-DISK-001",
  "title": "Disk is reporting read or write errors",
  "severity": "High",
  "match": {
    "any": [{ "source": "System", "provider": "disk", "eventId": [7, 51, 153] }],
    "minCount": 3,
    "withinDays": 14
  },
  "explain": "Windows logged {count} disk errors since {firstSeen}.",
  "fixes": ["FIX-CHKDSK-SCAN"]
}
```

Conditions can test `source`, `provider`, `eventId`, `level`, `messageRegex`, `messageNotRegex` and `field` (`{ "name": ..., "regex": ... }`). Use `any` (one condition is enough) or `all` (every condition must be seen). `explain` can use `{count}`, `{firstSeen}`, `{lastSeen}` and `{provider}`.

## Tests

```powershell
Install-Module Pester -MinimumVersion 5.5.0 -Scope CurrentUser
Invoke-Pester ./Tests
```

CI runs PSScriptAnalyzer, Pester and a real read-only scan on `windows-latest`, under both Windows PowerShell 5.1 and PowerShell 7.

## Lint

```powershell
Install-Module PSScriptAnalyzer -Scope CurrentUser
.\Tools\Invoke-Lint.ps1
```

`Tools\Invoke-Lint.ps1` is the same check CI runs, so a clean run on your PC means a clean Lint step in CI. It reads the tool, `Start-AutoFixer.ps1`, `Tools`, `Templates` and `Tests` with the rules in `PSScriptAnalyzerSettings.psd1`, and it changes no file. It also checks that every PowerShell file is pure ASCII with no BOM, so Windows PowerShell 5.1 reads it the same way as PowerShell 7. Exit code 0 means clean, 1 means issues were found, and 2 means PSScriptAnalyzer is not installed.

## One-off scripts

Every one-off script starts from `Templates\HerdOneOff.ps1`, even a quick one. Copy it, rename it, and replace the example steps at the bottom. You get the Auto-Fixer look (cyan frame, or orange with `-Technician`), the progress bar, highlighted warnings and failures, and one result line per step. Read-only steps run first, and a step that changes the PC says what it will do and asks Y/N first. `-WhatIf` runs only the read-only steps and changes nothing, and `-Plain` turns colour off. With no keyboard (an RMM tool, SYSTEM or a scheduled task), or with `-Background`, it never asks, and change steps run only with `-Go YES`. It ends with one copy-back block between the Herd markers (`COPY FROM HERE TO CLAUDE` ... `END OF COPY`), then a NEXT STEP box outside it; computer, user and domain names are masked in the block and in the log. Fill in the HOW TO USE notes at the top of each copy, so another tech can run it cold. The log stays on the PC in `%ProgramData%\AutoFixer\OneOff`. Keep the copy pure ASCII and lint-clean.

### Retry Store app updates

When a scan finds "Store app updates blocked because the app was open" (error 0x80073D02), `Tools\Retry-StoreAppUpdates.ps1` closes those apps and asks Microsoft Store to install the updates again. It first reads which apps are still waiting, and it skips any app that has already updated since. With someone at the keyboard, it asks before closing each app and tries a gentle close first. A force close comes with a red warning that unsaved work is lost, and it asks again. In Background Mode with `-Go YES`, the signed-in user first gets a pop-up warning, then 60 seconds to save (`-WarnSeconds`), and then the app is force-closed. If the pop-up can't be shown (Windows Home has no `msg.exe`), the app is left open. The script never closes the window it runs in, and never touches Windows' own system apps. The update check uses the internet (Microsoft Store servers). Run it as SYSTEM in Background Mode. As a normal administrator it opens the Store's Downloads page instead. Use Windows PowerShell 5.1:

```
powershell -ExecutionPolicy Bypass -File .\Tools\Retry-StoreAppUpdates.ps1 -WhatIf
powershell -ExecutionPolicy Bypass -File .\Tools\Retry-StoreAppUpdates.ps1 -Background -Go YES
```

## About and credits

Main menu **(A)bout and credits** (press A) shows who wrote Auto-Fixer, its license (MIT, Copyright (c) 2026 raven575) and every part of Windows it uses, with the maker's copyright and how the tool uses it. The same list is in [docs/CREDITS.md](docs/CREDITS.md). A test fails if the code starts running a Windows program that is not credited there.

**Made with AI.** Most of the code and text here was written by Claude, an AI model by Anthropic, working for raven575 as part of the Herd of Helpers. raven575 reviews and approves every change. © 2026 raven575, Herd of Helpers (Claude).

Herd of Helpers is raven575's small app studio: vCGE comes first (Google Play, $0.99), then Auto-Fixer.

## Feedback

Found a bug or have an idea? [Open an issue on GitHub](https://github.com/real-raven575/auto-fix_Win10-11/issues/new/choose). Please never paste a full log, a computer name, a user name or anything private: Auto-Fixer's reports are redacted by default, so attach those instead.

Found a security problem? Please don't open a public issue; see [SECURITY.md](SECURITY.md). Want to help? See [CONTRIBUTING.md](CONTRIBUTING.md).
