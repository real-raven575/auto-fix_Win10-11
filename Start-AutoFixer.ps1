<#
.SYNOPSIS
    Scans this PC's logs for crashes and failures and writes a report.

.DESCRIPTION
    Opens a menu (Scan, Repair, Network and domain, View the last report, Settings, About,
    Quit). On first
    launch it asks for the mode: Standard (default) or Technician. The choice, the
    screen style and the on/off switches are saved in settings.json next to this
    script. -NoMenu runs one scan straight away
    using only the options given on the command line. -ShowLastReport prints the
    newest saved scan as plain text, for remote shells with no browser or menu keys.

    The scan only reads logs and never changes the machine. Run it as administrator
    to include crash dumps, CBS/DISM and device install logs.

    Sensitive data (user and PC names, serial numbers and service tags, profile paths,
    emails, IP and MAC addresses, SIDs, product keys) is redacted on screen and in saved reports by default.

.EXAMPLE
    .\Start-AutoFixer.ps1                              # menu
    .\Start-AutoFixer.ps1 -Plain                       # menu without the Branded art, this run only
    .\Start-AutoFixer.ps1 -NoMenu -Days 30 -Open
    .\Start-AutoFixer.ps1 -NoMenu -ShowSensitive       # real values on screen, files stay redacted
    .\Start-AutoFixer.ps1 -ShowLastReport              # newest saved scan as text, then exit
    .\Start-AutoFixer.ps1 -Gui                         # the Auto-Fixer window (or double-click AutoFix-GUI.bat)
    .\Start-AutoFixer.ps1 -ShowLastReport -RunId 20261029-233547Z
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 90)] [int] $Days = 14,
    [string] $OutputRoot = (Join-Path $env:ProgramData 'AutoFixer\Runs'),
    # Shows real values on screen. No prompt: nothing is written to disk by this switch.
    [switch] $ShowSensitive,
    # Saves real values in the report files, after a one-key Y/N "are you sure?" warning.
    [switch] $SaveSensitive,
    # Opens the saved report in the browser when the scan finishes.
    [switch] $Open,
    # One scan, no menu and no settings.json. For scripts and CI.
    [switch] $NoMenu,
    # Default: settings.json next to this script.
    [string] $SettingsPath,
    # The Plain look for this run: the same screens without the Branded art. Not saved.
    [switch] $Plain,
    # Prints the newest saved scan (or -RunId) as plain text and exits. Reads the saved scan file only.
    [switch] $ShowLastReport,
    # With -ShowLastReport: the run folder name, such as 20261028-140300.
    [string] $RunId,
    # Opens the Auto-Fixer window instead of the console menu. Needs -STA (AutoFix-GUI.bat does this).
    [switch] $Gui,
    # With -Gui: loads the window files and checks them without showing anything. For CI.
    [switch] $GuiCheckOnly
)

$ErrorActionPreference = 'Stop'
# Windows PowerShell 5.1 leaves $PSScriptRoot empty in param defaults under -File, so set it here.
if (-not $SettingsPath) { $SettingsPath = Join-Path $PSScriptRoot 'settings.json' }
Import-Module (Join-Path $PSScriptRoot 'AutoFixer\AutoFixer.psd1') -Force

function Invoke-Scan([bool] $ShowOnScreen, [bool] $SaveUnredacted, [int] $ScanDays, [string] $ReportRoot, [bool] $OpenReport, [string] $Style = 'Branded') {
    # One redactor for screen and file, so placeholders such as <IP-1> match in both.
    $redactor = New-AfRedactor -Disabled:$ShowOnScreen

    Write-Host ''
    Write-Host '  Auto-Fixer - scan only, nothing will be changed' -ForegroundColor Cyan
    foreach ($switch in (Get-AfSensitiveSwitch -ShowSensitive $ShowOnScreen -SaveSensitive $SaveUnredacted)) {
        Write-Host ('  {0}: ' -f $switch.Name) -ForegroundColor DarkGray -NoNewline
        Write-Host $switch.Value -ForegroundColor $switch.Color
    }
    Write-Host ''

    $result = Invoke-AutoFixerScan -Days $ScanDays -Redactor $redactor
    $fileRedactor = $redactor
    if (-not $redactor.Enabled) { $fileRedactor = $null }
    if ($Style -ne 'Plain') { $Style = 'Branded' }
    $saved = Export-AutoFixerReport -Result $result -OutputRoot $ReportRoot -Redactor $fileRedactor -IncludeSensitive:$SaveUnredacted -Style $Style

    Write-Host ''
    if ($result.Findings.Count -eq 0) {
        Write-Host 'No known problems found.' -ForegroundColor Green
    }
    foreach ($finding in $result.Findings) {
        Write-Host ('[{0}] {1}' -f $finding.Severity, $finding.Title) -ForegroundColor Yellow
        Write-Host ('    {0}' -f (Protect-AfText -Redactor $redactor -Text $finding.Explanation))
    }
    Write-Host ''
    Write-Host ('Report saved to {0}' -f (Protect-AfText -Redactor $redactor -Text $saved.Html))
    if ($OpenReport) { Invoke-Item -LiteralPath $saved.Html }
}

if ($ShowLastReport) {
    try { Show-AutoFixerReport -OutputRoot $OutputRoot -RunId $RunId }
    catch { Write-Host ('  {0}' -f $_.Exception.Message) -ForegroundColor Yellow; exit 1 }
    exit 0
}

if ($Gui) {
    if ($GuiCheckOnly) {
        $problems = @(Test-AfGuiLoad)
        $problems | ForEach-Object { Write-Host ('  {0}' -f $_) -ForegroundColor Yellow }
        if ($problems.Count -gt 0) { exit 1 }
        Write-Host '  The Auto-Fixer window files load.' -ForegroundColor Green
        exit 0
    }
    $why = Test-AfGuiSession
    if ($why) { Write-Host ('  {0}' -f $why) -ForegroundColor Yellow; exit 2 }
    try { Start-AfGui -SettingsPath $SettingsPath -OutputRoot $OutputRoot -Days $Days -Plain:$Plain }
    catch {
        # AutoFix-GUI.bat starts this console minimized, so say it in a message box too.
        $message = 'The Auto-Fixer window stopped with an error: {0}' -f $_.Exception.Message
        Write-Host ('  {0}' -f $message) -ForegroundColor Yellow
        try {
            Add-Type -AssemblyName PresentationFramework
            [void][System.Windows.MessageBox]::Show(($message + [Environment]::NewLine + [Environment]::NewLine + 'Double-click AutoFix.bat to use the console menu instead.'), 'Auto-Fixer', 'OK', 'Warning')
        }
        catch { Write-Verbose 'No message box available.' }
        exit 1
    }
    exit 0
}

# A menu needs a keyboard; with redirected input (scheduled runs, CI) scan once instead.
$interactive = $true
try { $interactive = -not [Console]::IsInputRedirected } catch { $interactive = $true }

if ($NoMenu -or -not $interactive) {
    $includeSensitive = $false
    if ($SaveSensitive -and -not $interactive) {
        # No one at the keyboard can answer "Are you sure?" (remote or scheduled runs), so never save real values.
        Write-Host '  -SaveSensitive needs a person at the keyboard. Saved reports hide sensitive data.' -ForegroundColor Yellow
    }
    elseif ($SaveSensitive) {
        $includeSensitive = Confirm-AfSaveSensitive
        if (-not $includeSensitive) { Write-Host '  Saved reports hide sensitive data.' -ForegroundColor Yellow }
    }
    # No menu: the report takes the look saved in settings.json (read only, never rewritten), or Plain with -Plain.
    $noMenuStyle = 'Branded'
    if ($Plain) { $noMenuStyle = 'Plain' }
    else {
        try { if ((Get-Content -LiteralPath $SettingsPath -Raw -ErrorAction Stop | ConvertFrom-Json).style -eq 'Plain') { $noMenuStyle = 'Plain' } }
        catch { Write-Verbose ('No saved look: {0}' -f $_.Exception.Message) }
    }
    Invoke-Scan -ShowOnScreen $ShowSensitive.IsPresent -SaveUnredacted $includeSensitive -ScanDays $Days -ReportRoot $OutputRoot -OpenReport $Open.IsPresent -Style $noMenuStyle
    return
}

if ($ShowSensitive -or $SaveSensitive) {
    Write-Host '  -ShowSensitive and -SaveSensitive only apply with -NoMenu. In the menu, use Settings.' -ForegroundColor Yellow
}
# Fit the window to the 80x25 menu (classic console only; Windows Terminal keeps its own size).
Set-AfConsoleSize
Invoke-AfMainMenu -SettingsPath $SettingsPath -OutputRoot $OutputRoot -Plain:$Plain -ScanAction {
    param([bool] $ShowOnScreen, [bool] $SaveUnredacted, [string] $Style = 'Branded')
    Invoke-Scan -ShowOnScreen $ShowOnScreen -SaveUnredacted $SaveUnredacted -ScanDays $Days -ReportRoot $OutputRoot -OpenReport $Open.IsPresent -Style $Style
}
