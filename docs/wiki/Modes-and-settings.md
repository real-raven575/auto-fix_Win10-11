# Modes and settings

| | Standard (default) | Technician (opt-in) |
|---|---|---|
| Who | Anyone | Experienced users and IT |
| Changes | Explains each step, asks Y/N before each one | One plan screen for the whole run: Enter starts, Esc goes back |
| Extra tools | Network tools, saved drive passwords, Clean up, Office and Outlook, Printers | Adds the domain tools, sign-in source check, local admin, leave Azure AD, profile move, Winsock reset, ISO repair source, printer and driver removal, Windows tweaks |
| Always | Anything that deletes data, is permanent or goes online warns first, in both modes | |

Switching to Technician shows a warning and needs **Y**. It then offers to turn **Online** on (off unless you press **Y**), because DISM RestoreHealth repairs more with Windows Update.

**Settings** (main menu, Se(t)tings) stores only these in `settings.json` next to the tool:
- Mode and screen style (**Branded** default, or **Plain**; `-Plain` for one run, or set `NO_COLOR`).
- Show sensitive data on screen: off.
- Save sensitive data in reports: OFF; warns, asks again before every save; in Standard it turns itself off after one report, in Technician it stays on until you turn it off.
- Go online when a step needs it: off; lists the only places it may contact (today: Windows Update, for DISM RestoreHealth).

A damaged `settings.json` is renamed to `settings.json.bad` and the tool asks for the mode again.
