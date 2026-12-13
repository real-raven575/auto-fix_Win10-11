# The Auto-Fixer window (WPF, layout B "Fluent Panel"). Start it with Start-AfGui, or
# Start-AutoFixer.ps1 -Gui, or AutoFix-GUI.bat. Needs Windows and a single-threaded (STA)
# PowerShell; Windows PowerShell 5.1 is STA by default. Nothing here loads WPF until
# Start-AfGui runs, so the module still imports on any machine.
#
# Layout lives in MainWindow.xaml, tiles in menu.json, colours in theme.json + Theme.ps1.
# Scan, findings, Repair Windows files and Clean up run here; the other tiles point to AutoFix.bat.
# A task that changes the PC always shows the "Are you sure?" dialog first (Show-AfGuiConfirm).

$script:AfGuiPages = @('PageFirstRun', 'PageHome', 'PageScan', 'PageSoon', 'PageSettings', 'PageAbout', 'PageRepair', 'PageCleanup', 'PageTask', 'PageFindings', 'PagePrinters')
$script:AfGuiNames = @(
    'RailColumn', 'LogoImage', 'AppNamePanel', 'WordmarkImage', 'AppNameText', 'HerdLine', 'Rail', 'RailFooter', 'ModeBadge', 'ModeBadgeText', 'HeaderText',
    'PageScroll', 'FirstRunHerd', 'FirstRunPlain', 'FirstRunHerdArt', 'FirstRunPlainArt', 'FirstRunStandard', 'FirstRunTechnician', 'HomeIntro', 'TileHost', 'HomeLegend', 'ScanIntro', 'ScanPercent',
    'ScanStep', 'ScanBar', 'ScanTime', 'ScanStart', 'ScanOpenReport', 'ScanActivity', 'FindingsTitle', 'FindingsHost', 'SoonText',
    'ModeStandard', 'ModeTechnician', 'ShowSensitiveBox', 'SaveSensitiveBox', 'OnlineBox', 'StyleBranded', 'StylePlain',
    'ThemeSystem', 'ThemeLight', 'ThemeDark', 'AboutHost', 'StatusHost', 'ScanViewFindings',
    'RepairAdminNote', 'RepairHost', 'CleanAdminNote', 'CleanMeasure', 'CleanItemsHost', 'CleanTotal', 'CleanRun', 'DriveHost',
    'TaskPercent', 'TaskStep', 'TaskBar', 'TaskTime', 'TaskBack', 'TaskActivity', 'FindingsRuns', 'FindingsOpen', 'FindingsSummary', 'FindingsList',
    'PrintAdminNote', 'PrintCheck', 'PrintHost', 'TaskStop', 'TaskNext', 'HomeLast', 'HomeLastHost'
) + $script:AfGuiPages

# Severity word -> the tag colours that show it. The word itself is always on screen.
$script:AfGuiSeverityTag = @{ Critical = 'FAIL'; High = 'FAIL'; Medium = 'WARN'; Low = 'INFO'; Info = 'INFO' }
$script:AfGuiStatusTag = @{ Done = 'OK'; Skipped = 'WARN'; Failed = 'FAIL'; Running = 'INFO' }

$script:AfGuiScanScript = {
    # Runs in its own runspace so the window never freezes. Sends redacted events back.
    param($ModulePath, $Days, $OutputRoot, $ShowOnScreen, $SaveUnredacted, $Sync, $Style = 'Branded')
    try {
        Import-Module $ModulePath -Force
        $redactor = New-AfRedactor -Disabled:$ShowOnScreen
        $onEvent = {
            param($e)
            $summary = $null
            if ($e.Summary) { $summary = Protect-AfText -Redactor $redactor -Text ([string]$e.Summary) }
            $Sync.Events.Enqueue([pscustomobject]@{
                    Type = $e.Type; Step = $e.Step; Index = $e.Index; Total = $e.Total; Status = $e.Status
                    Percent = $e.Percent; SecondsLeft = $e.SecondsLeft; Elapsed = $e.Elapsed; Summary = $summary
                })
        }
        $result = Invoke-AutoFixerScan -Days $Days -Redactor $redactor -OnEvent $onEvent
        $Sync.Saving = $true
        $fileRedactor = $redactor
        if (-not $redactor.Enabled) { $fileRedactor = $null }
        $saved = Export-AutoFixerReport -Result $result -OutputRoot $OutputRoot -Redactor $fileRedactor -IncludeSensitive:$SaveUnredacted -Style $Style
        $Sync.Html = $saved.Html
        $Sync.Failed = @($result.Steps | Where-Object { $_.Status -eq 'Failed' }).Count
        $Sync.Findings = @(foreach ($f in $result.Findings) {
                [pscustomobject]@{
                    Severity    = [string]$f.Severity
                    Title       = Protect-AfText -Redactor $redactor -Text ([string]$f.Title)
                    Explanation = Protect-AfText -Redactor $redactor -Text ([string]$f.Explanation)
                    Count       = $f.Count
                }
            })
    }
    catch { $Sync.Error = $_.Exception.Message }
    finally { $Sync.Done = $true }
}

$script:AfGuiTaskScript = {
    # A change task (or the Disk Cleanup measure) in its own runspace. The engine function
    # runs inside the module with the dialog's answers; its Write-Host lines arrive in the
    # Information stream, which the window reads on its timer.
    param($ModulePath, $TaskText, $Arguments, $Answers, $Sync)
    try {
        $module = Import-Module $ModulePath -Force -PassThru
        # The array is built here, in the task's runspace, so the window never has to.
        $Sync.Result = [object[]]@(& $module {
                param($TaskText, $Arguments, $Answers, $Sync)
                # Sync carries StopRequested from the window's Stop button (Test-AfStopRequested).
                $script:AfGuiRun = @{ Answers = $Answers; Sync = $Sync }
                try { & ($ExecutionContext.SessionState.Module.NewBoundScriptBlock([scriptblock]::Create($TaskText))) $Arguments }
                finally { $script:AfGuiRun = $null }
            } $TaskText $Arguments $Answers $Sync)
    }
    catch { $Sync.Error = $_.Exception.Message }
    finally { $Sync.Done = $true }
}

function Test-AfGuiSupported {
    # Returns $null when the window can open here, or one line saying why not.
    [CmdletBinding()]
    [OutputType([string])]
    param()

    if ([Environment]::OSVersion.Platform -ne 'Win32NT') { return 'The Auto-Fixer window needs Windows 10 or 11.' }
    if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
        return 'The Auto-Fixer window needs a single-threaded PowerShell. Use AutoFix-GUI.bat, or start PowerShell with -STA.'
    }
    return $null
}

function Test-AfGuiSession {
    # Returns $null when this PowerShell runs in a visible user session, or one line saying
    # why not. A remote tool's background mode or a service runs in session 0, without a
    # desktop, or as SYSTEM: nobody can see a window there, and security products treat an
    # admin window that nobody can see as suspicious. The parameters are for the tests.
    [CmdletBinding()]
    [OutputType([string])]
    param([Nullable[int]] $SessionId, [Nullable[bool]] $Interactive, [string] $UserSid)

    if ($null -eq $SessionId) { $SessionId = [Diagnostics.Process]::GetCurrentProcess().SessionId }
    if ($null -eq $Interactive) { $Interactive = [Environment]::UserInteractive }
    if (-not $UserSid) {
        try { $UserSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
        catch { $UserSid = '' }
    }
    if ($SessionId -eq 0 -or -not $Interactive -or $UserSid -eq 'S-1-5-18') {
        return "The Auto-Fixer window cannot open in a background or SYSTEM session, because nobody can see it there. Run AutoFix-GUI.bat in the signed-in user's visible session, or use AutoFix.bat for a console scan."
    }
    return $null
}

function ConvertTo-AfBrush {
    # '#RRGGBB' -> a frozen brush; 'sys:Window' -> the Windows high contrast brush.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Value)

    if ($Value.StartsWith('sys:')) {
        $name = '{0}Brush' -f $Value.Substring(4)
        return [System.Windows.Media.Brush]([System.Windows.SystemColors]::$name)
    }
    $brush = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString($Value))
    $brush.Freeze()
    # New-Object wraps the brush in a PSObject. Stored as-is in Window.Resources, WPF
    # rejects it ("not a valid value for property 'Background'"), so hand back the brush.
    return $brush.psobject.BaseObject
}

function Set-AfGuiTitleBar {
    # Dark title bar in dark mode (Windows 10 2004+ and 11). Skipped quietly elsewhere.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Window, [bool] $Dark)

    try {
        if (-not ('AutoFixerGui.Dwm' -as [type])) {
            Add-Type -Namespace AutoFixerGui -Name Dwm -MemberDefinition '[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(System.IntPtr hwnd, int attr, ref int value, int size);'
        }
        $hwnd = (New-Object System.Windows.Interop.WindowInteropHelper $Window).Handle
        if ($hwnd -eq [IntPtr]::Zero) { return }
        $value = [int]$Dark
        # 20 = DWMWA_USE_IMMERSIVE_DARK_MODE; 19 on Windows 10 builds before 20H1.
        if ([AutoFixerGui.Dwm]::DwmSetWindowAttribute($hwnd, 20, [ref]$value, 4) -ne 0) {
            [void][AutoFixerGui.Dwm]::DwmSetWindowAttribute($hwnd, 19, [ref]$value, 4)
        }
    }
    catch { Write-Verbose ('Title bar colour not set: {0}' -f $_.Exception.Message) }
}

function Update-AfGuiTheme {
    # Reads the Windows colours and refills every brush key. DynamicResource does the rest,
    # so the open window changes on the spot. Returns $true when something changed.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Window, [Parameter(Mandatory)] [hashtable] $State, [switch] $Force)

    $win = Get-AfWindowsTheme
    $highContrast = $win.HighContrast -or [System.Windows.SystemParameters]::HighContrast
    $setting = 'System'
    if ($State.Settings) { $setting = [string]$State.Settings.Theme }
    $signature = '{0}|{1}|{2}|{3}' -f $win.AppsLight, $win.Accent, $highContrast, $setting
    if (-not $Force -and $signature -eq $State.ThemeSignature) { return $false }
    $State.ThemeSignature = $signature

    $base = Resolve-AfThemeBase -Setting $setting -AppsLight $win.AppsLight
    $palette = Get-AfThemePalette -Base $base -Accent $win.Accent -HighContrast:$highContrast -ThemeData $State.ThemeData
    $res = $Window.Resources
    foreach ($k in $palette.Colors.Keys) { $res[('{0}Brush' -f $k)] = ConvertTo-AfBrush $palette.Colors[$k] }
    foreach ($k in $palette.Groups.Keys) {
        $res[('Group_{0}_Fg' -f $k)] = ConvertTo-AfBrush $palette.Groups[$k].Fg
        $res[('Group_{0}_Bg' -f $k)] = ConvertTo-AfBrush $palette.Groups[$k].Bg
    }
    foreach ($k in $palette.Tags.Keys) {
        $res[('Tag_{0}_Fg' -f $k)] = ConvertTo-AfBrush $palette.Tags[$k].Fg
        $res[('Tag_{0}_Bg' -f $k)] = ConvertTo-AfBrush $palette.Tags[$k].Bg
    }
    foreach ($k in $palette.Badges.Keys) {
        $res[('Badge_{0}_Fg' -f $k)] = ConvertTo-AfBrush $palette.Badges[$k].Fg
        $res[('Badge_{0}_Bg' -f $k)] = ConvertTo-AfBrush $palette.Badges[$k].Bg
    }
    $State.Base = $palette.Base
    $script:AfGuiDark = ($palette.Base -eq 'Dark')
    Set-AfGuiTitleBar -Window $Window -Dark ($palette.Base -eq 'Dark')
    return $true
}

function New-AfGuiText {
    [CmdletBinding()]
    param([string] $Text, [string] $Brush, [double] $Size = 0, [switch] $SemiBold, [switch] $Wrap, [switch] $Icon)

    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $Text
    if ($Brush) { $t.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Brush) }
    if ($Size -gt 0) { $t.FontSize = $Size }
    if ($SemiBold) { $t.FontWeight = [System.Windows.FontWeights]::SemiBold }
    if ($Wrap) { $t.TextWrapping = 'Wrap' }
    if ($Icon) {
        $t.FontFamily = New-Object System.Windows.Media.FontFamily 'Segoe Fluent Icons, Segoe MDL2 Assets'
        $t.VerticalAlignment = 'Center'
    }
    return $t
}

function New-AfGuiChip {
    # A small tag such as ADMIN or HIGH: the word stays, colour only repeats it.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Word, [Parameter(Mandatory)] [string] $TagKey, [string] $Glyph)

    $border = New-Object System.Windows.Controls.Border
    $border.CornerRadius = 4
    $border.Padding = '6,1'
    $border.Margin = '0,0,6,0'
    $border.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, ('Tag_{0}_Bg' -f $TagKey))
    $panel = New-Object System.Windows.Controls.StackPanel
    $panel.Orientation = 'Horizontal'
    if ($Glyph) {
        $g = New-AfGuiText -Text ([string][char][Convert]::ToInt32($Glyph, 16)) -Brush ('Tag_{0}_Fg' -f $TagKey) -Size 11 -Icon
        $g.Margin = '0,0,4,0'
        [void]$panel.Children.Add($g)
    }
    [void]$panel.Children.Add((New-AfGuiText -Text $Word -Brush ('Tag_{0}_Fg' -f $TagKey) -Size 11 -SemiBold))
    $border.Child = $panel
    return $border
}

function Get-AfGuiTagGlyph {
    # Segoe icon codepoint shown next to a tag word. The word is always shown too.
    [CmdletBinding()]
    [OutputType([string])]
    param([string] $Tag)
    $glyphs = @{ ADMIN = 'EA18'; CHG = 'E70F'; OK = 'E930'; WARN = 'E7BA'; FAIL = 'EA39'; INFO = 'E946'; SOON = 'E823'; TECHNICIAN = 'E90F' }
    return $glyphs[$Tag]
}

function New-AfGuiTile {
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Item, [Parameter(Mandatory)] $Window)

    $button = New-Object System.Windows.Controls.Button
    $button.Style = $Window.FindResource('Tile')
    $button.Tag = $Item
    $plain = ([string]$Item.label).Replace('&', '')
    $words = @($Item.tags) -join ', '
    [System.Windows.Automation.AutomationProperties]::SetName($button, (($plain, $words) -join ' ').Trim())
    [System.Windows.Automation.AutomationProperties]::SetHelpText($button, [string]$Item.description)
    $button.ToolTip = [string]$Item.description

    $grid = New-Object System.Windows.Controls.DockPanel
    $iconBox = New-Object System.Windows.Controls.Border
    $iconBox.Width = 40; $iconBox.Height = 40; $iconBox.CornerRadius = 8
    $iconBox.HorizontalAlignment = 'Left'
    $iconBox.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, ('Group_{0}_Bg' -f $Item.group))
    $glyph = New-AfGuiText -Text ([string][char][Convert]::ToInt32([string]$Item.icon, 16)) -Brush ('Group_{0}_Fg' -f $Item.group) -Size 20 -Icon
    $glyph.HorizontalAlignment = 'Center'
    $iconBox.Child = $glyph
    [System.Windows.Controls.DockPanel]::SetDock($iconBox, 'Top')
    [void]$grid.Children.Add($iconBox)

    $label = New-Object System.Windows.Controls.AccessText
    $label.Text = ConvertTo-AfWpfLabel ([string]$Item.label)
    $label.FontSize = 15
    $label.FontWeight = [System.Windows.FontWeights]::SemiBold
    $label.Margin = '0,10,0,6'
    $label.TextWrapping = 'Wrap'
    [System.Windows.Controls.DockPanel]::SetDock($label, 'Top')
    [void]$grid.Children.Add($label)

    $chips = New-Object System.Windows.Controls.WrapPanel
    foreach ($tag in @($Item.tags)) { [void]$chips.Children.Add((New-AfGuiChip -Word $tag -TagKey $tag -Glyph (Get-AfGuiTagGlyph $tag))) }
    if (@($Item.tags).Count -eq 0 -and $Item.id -eq 'scan') { [void]$chips.Children.Add((New-AfGuiChip -Word 'READ-ONLY' -TagKey 'OK' -Glyph 'E930')) }
    [System.Windows.Controls.DockPanel]::SetDock($chips, 'Bottom')
    $chips.VerticalAlignment = 'Bottom'
    [void]$grid.Children.Add($chips)
    $button.Content = $grid
    return $button
}

function New-AfGuiRailItem {
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Item, [Parameter(Mandatory)] [hashtable] $State)

    $li = New-Object System.Windows.Controls.ListBoxItem
    $li.Tag = $Item
    $plain = ([string]$Item.label).Replace('&', '')
    $li.ToolTip = $plain
    [System.Windows.Automation.AutomationProperties]::SetName($li, $plain)
    $panel = New-Object System.Windows.Controls.StackPanel
    $panel.Orientation = 'Horizontal'
    $glyph = New-AfGuiText -Text ([string][char][Convert]::ToInt32([string]$Item.icon, 16)) -Brush ('Group_{0}_Fg' -f $Item.group) -Size 16 -Icon
    $glyph.Width = 20
    [void]$panel.Children.Add($glyph)
    $label = New-AfGuiText -Text $plain
    $label.Margin = '12,0,0,0'
    $label.VerticalAlignment = 'Center'
    [void]$panel.Children.Add($label)
    $State.RailLabels.Add($label)
    $li.Content = $panel
    return $li
}

function Set-AfGuiArt {
    # Shows Art\<File> in an Image, or hides the Image when there is no file. Returns $true when shown.
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)] $Image, [string] $File)

    if ($File) {
        $path = Join-Path (Join-Path $script:AfGuiFolder 'Art') $File
        if (Test-Path -LiteralPath $path) {
            $Image.Source = New-Object System.Windows.Media.Imaging.BitmapImage ([Uri]$path)
            $Image.Visibility = 'Visible'
            return $true
        }
    }
    $Image.Visibility = 'Collapsed'
    return $false
}

function Set-AfGuiAppId {
    # Gives this PowerShell process its own taskbar identity, so the button shows the
    # Auto-Fixer icon instead of PowerShell's. Skipped quietly where Windows lacks it.
    [CmdletBinding()]
    param([string] $AppId = 'HerdOfHelpers.AutoFixer')

    try {
        if (-not ('AutoFixerGui.Shell' -as [type])) {
            Add-Type -Namespace AutoFixerGui -Name Shell -MemberDefinition '[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string appId);'
        }
        [void][AutoFixerGui.Shell]::SetCurrentProcessExplicitAppUserModelID($AppId)
    }
    catch { Write-Verbose ('Taskbar identity not set: {0}' -f $_.Exception.Message) }
}

function Set-AfGuiWindowIcon {
    # Title-bar and taskbar icon from Art\<File>; leaves the default icon when there is none.
    [CmdletBinding()]
    param($Window, [string] $File)

    if (-not $Window -or -not $File) { return }
    $path = Join-Path (Join-Path $script:AfGuiFolder 'Art') $File
    if (Test-Path -LiteralPath $path) { $Window.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create([Uri]$path) }
}

function Update-AfGuiChrome {
    # Mode badge, Branded/Plain bits, status bar. Call after any settings change.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State)

    $s = $State.Settings
    $mode = 'Standard'
    if ($s) { $mode = [string]$s.Mode }
    $Ui.ModeBadgeText.Text = ('{0} MODE' -f $mode.ToUpperInvariant())
    $Ui.ModeBadge.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, ('Badge_{0}_Bg' -f $mode))
    $Ui.ModeBadgeText.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, ('Badge_{0}_Fg' -f $mode))
    [System.Windows.Automation.AutomationProperties]::SetName($Ui.ModeBadge, ('{0} mode' -f $mode))

    $plain = $State.ForcePlain -or ($s -and $s.Style -eq 'Plain') -or (-not $s -and $State.FirstRunStyle -eq 'Plain')
    # AUTO-FIXER wordmark in place of the plain text name; the text stays for high contrast.
    $shown = Set-AfGuiArt -Image $Ui.WordmarkImage -File (Get-AfGuiWordmark -Plain $plain -Base $State.Base)
    if ($shown) { $Ui.AppNameText.Visibility = 'Collapsed' } else { $Ui.AppNameText.Visibility = 'Visible' }
    [void](Set-AfGuiArt -Image $Ui.FirstRunHerdArt -File (Get-AfGuiWordmark -Plain $false -Base $State.Base))
    [void](Set-AfGuiArt -Image $Ui.FirstRunPlainArt -File (Get-AfGuiWordmark -Plain $true -Base $State.Base))
    if ($plain) { $Ui.HerdLine.Visibility = 'Collapsed' } else { $Ui.HerdLine.Visibility = 'Visible' }
    # Left-bar logo: Wrench in Branded. The Plain lockup already starts with the four-bar
    # mark, so Plain shows the mark here only when the lockup can't show.
    $logo = Get-AfGuiLogo -Plain $plain -Base $State.Base
    if ($plain -and $shown) { $logo = $null }
    [void](Set-AfGuiArt -Image $Ui.LogoImage -File $logo)
    Set-AfGuiWindowIcon -Window $Ui.Window -File (Get-AfGuiLogo -Plain $plain -Base $State.Base)

    $Ui.StatusHost.Children.Clear()
    $add = {
        param($glyph, $text, $value, $valueBrush)
        $p = New-Object System.Windows.Controls.StackPanel
        $p.Orientation = 'Horizontal'
        $p.Margin = '0,0,24,0'
        $g = New-AfGuiText -Text ([string][char][Convert]::ToInt32($glyph, 16)) -Brush 'MutedBrush' -Size 12 -Icon
        $g.Margin = '0,0,6,0'
        [void]$p.Children.Add($g)
        [void]$p.Children.Add((New-AfGuiText -Text $text -Brush 'MutedBrush' -Size 12))
        if ($value) {
            [void]$p.Children.Add((New-AfGuiText -Text (' ' + $value) -Brush $valueBrush -Size 12 -SemiBold))
            $text = '{0} {1}' -f $text, $value
        }
        [System.Windows.Automation.AutomationProperties]::SetName($p, $text)
        [void]$Ui.StatusHost.Children.Add($p)
    }
    $show = $s -and $s.ShowSensitive
    $pc = [Environment]::MachineName
    if (-not $show) { $pc = Protect-AfText -Redactor $State.Redactor -Text $pc }
    & $add 'E7F4' ('PC: {0}' -f $pc)
    $admin = 'No (some logs are skipped)'
    if ($State.IsAdmin) { $admin = 'Yes' }
    & $add 'EA18' ('Administrator: {0}' -f $admin)
    $net = 'Off'
    if ($s -and $s.Online) { $net = 'On only when a step needs it (asks first)' }
    & $add 'E774' ('Internet: {0}' -f $net)
    # Same names and colours as Settings: OFF green (safe), ON red.
    foreach ($switch in (Get-AfSensitiveSwitch -ShowSensitive $show -SaveSensitive ($s -and $s.SaveSensitive))) {
        & $add 'E72E' ('{0}:' -f $switch.Name) $switch.Value (@{ $true = 'Tag_FAIL_Fg'; $false = 'Tag_OK_Fg' }[$switch.On])
    }
    $bg = 'none'
    if ($State.Scan) { $bg = 'scan' }
    if ($State.Task) { $bg = [string]$State.Task.Plan.Title }
    & $add 'E823' ('Background run: {0}' -f $bg)
    if ($State.Note) { & $add 'E946' $State.Note }
}

function Show-AfGuiPage {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State, [Parameter(Mandatory)] [string] $Page, [string] $Title)

    foreach ($p in $script:AfGuiPages) { $Ui[$p].Visibility = 'Collapsed' }
    $Ui[$Page].Visibility = 'Visible'
    if ($Title) { $Ui.HeaderText.Text = $Title }
    $Ui.PageScroll.ScrollToTop()
    $State.Page = $Page
    # A note such as "Opened the logs folder" belongs to the click that made it; clear it on the next page.
    if ($State.Note) {
        $State.Note = $null
        Update-AfGuiChrome -Ui $Ui -State $State
    }
}

function Test-AfGuiPassScroll {
    <#
    .SYNOPSIS
        True when an inner scroll box can't move any further in the wheel's direction,
        so the wheel should scroll the page instead. Delta > 0 is wheel up.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([double] $Offset, [double] $Scrollable, [int] $Delta)

    if ($Scrollable -le 0) { return $true }
    if ($Delta -gt 0) { return ($Offset -le 0.5) }
    return ($Offset -ge ($Scrollable - 0.5))
}

function Get-AfGuiChildScrollViewer {
    # The ScrollViewer inside a control's template (a ListBox has one).
    param($Element)
    if ($Element -is [System.Windows.Controls.ScrollViewer]) { return $Element }
    if ($Element -isnot [System.Windows.Media.Visual]) { return $null }
    $count = [System.Windows.Media.VisualTreeHelper]::GetChildrenCount($Element)
    for ($i = 0; $i -lt $count; $i++) {
        $found = Get-AfGuiChildScrollViewer -Element ([System.Windows.Media.VisualTreeHelper]::GetChild($Element, $i))
        if ($found) { return $found }
    }
    return $null
}

function Step-AfGuiScrollChain {
    # PreviewMouseWheel handler body: let the inner box scroll while it can; at its top or
    # bottom (or when it has nothing to scroll) hand the wheel to the page.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Inner, [Parameter(Mandatory)] $Outer, [Parameter(Mandatory)] $WheelArgs)

    $viewer = Get-AfGuiChildScrollViewer -Element $Inner
    if ($viewer -and -not (Test-AfGuiPassScroll -Offset $viewer.VerticalOffset -Scrollable $viewer.ScrollableHeight -Delta $WheelArgs.Delta)) { return }
    $WheelArgs.Handled = $true
    $Outer.ScrollToVerticalOffset($Outer.VerticalOffset - $WheelArgs.Delta)
}

function Set-AfGuiRailLock {
    # Locks the left bar on the first-run page. Not IsEnabled: a disabled ListBox paints a
    # bright white system background, even in dark mode.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [bool] $Locked)

    foreach ($list in $Ui.Rail, $Ui.RailFooter) {
        $list.IsHitTestVisible = -not $Locked
        $list.Opacity = 1
        $nav = [System.Windows.Input.KeyboardNavigationMode]::Once
        if ($Locked) { $list.Opacity = 0.45; $nav = [System.Windows.Input.KeyboardNavigationMode]::None }
        [System.Windows.Input.KeyboardNavigation]::SetTabNavigation($list, $nav)
        [System.Windows.Input.KeyboardNavigation]::SetDirectionalNavigation($list, $nav)
    }
}

function Complete-AfGuiFirstRun {
    # Saves the chosen mode, unlocks the left bar and shows Home. Shows the page directly:
    # Invoke-AfGuiItem ignores clicks while the first-run page is open.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State,
        [Parameter(Mandatory)] [ValidateSet('Standard', 'Technician')] [string] $Mode,
        [ValidateSet('Branded', 'Plain')] [string] $Style = 'Branded',
        [bool] $Online = $false
    )

    $s = Get-AfDefaultSettings
    $s.Mode = $Mode
    $s.Style = $Style
    $s.Online = $Online
    $State.Settings = $s
    Save-AfSettings -Settings $s -Path $State.SettingsPath
    Set-AfGuiRailLock -Ui $Ui -Locked $false
    Update-AfGuiChrome -Ui $Ui -State $State
    Select-AfGuiRail -Ui $Ui -State $State -Id 'home'
    Show-AfGuiHomeLast -Ui $Ui -State $State -Window $Ui.Window
    Show-AfGuiPage -Ui $Ui -State $State -Page 'PageHome' -Title 'Home'
}

function New-AfGuiWindow {
    # Parses MainWindow.xaml and returns the window plus a name -> element table.
    [CmdletBinding()]
    param()

    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml
    $window = [System.Windows.Markup.XamlReader]::Parse((Get-Content -LiteralPath (Join-Path $script:AfGuiFolder 'MainWindow.xaml') -Raw))
    $ui = @{}
    foreach ($n in $script:AfGuiNames) { $ui[$n] = $window.FindName($n) }
    # Kept in the table so Update-AfGuiChrome can set the title-bar and taskbar icon.
    $ui.Window = $window
    return @{ Window = $window; Ui = $ui }
}

function Select-AfGuiRail {
    # Marks the rail item for an id without running it again.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State, [string] $Id)

    $State.Syncing = $true
    try {
        foreach ($list in $Ui.Rail, $Ui.RailFooter) {
            $match = $null
            foreach ($li in $list.Items) { if ($li.Tag.id -eq $Id) { $match = $li } }
            $list.SelectedItem = $match
        }
    }
    finally { $State.Syncing = $false }
}

function Invoke-AfGuiItem {
    # What a tile or rail item does.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State, [Parameter(Mandatory)] $Item)

    if ($State.Page -eq 'PageFirstRun') { return }
    $title = ([string]$Item.label).Replace('&', '')
    Select-AfGuiRail -Ui $Ui -State $State -Id $Item.id
    switch ([string]$Item.action) {
        'home' { Show-AfGuiHomeLast -Ui $Ui -State $State -Window $Ui.Window; Show-AfGuiPage -Ui $Ui -State $State -Page 'PageHome' -Title 'Home' }
        'scan' { Show-AfGuiPage -Ui $Ui -State $State -Page 'PageScan' -Title $title; $Ui.ScanStart.Focus() | Out-Null }
        'settings' { Sync-AfGuiSettingsPage -Ui $Ui -State $State; Show-AfGuiPage -Ui $Ui -State $State -Page 'PageSettings' -Title 'Settings' }
        'about' { Show-AfGuiPage -Ui $Ui -State $State -Page 'PageAbout' -Title 'About and credits' }
        'report' {
            $run = @(Get-AfReportRun -OutputRoot $State.OutputRoot -Count 1)
            if ($run.Count -gt 0 -and (Test-Path -LiteralPath $run[0].Html)) { Invoke-Item -LiteralPath $run[0].Html; $State.Note = 'Opened the last report in your browser.' }
            else { $State.Note = 'No saved scan yet. Run a scan first.' }
            Update-AfGuiChrome -Ui $Ui -State $State
        }
        'logs' {
            $State.Note = Protect-AfText -Redactor $State.Redactor -Text (Open-AfLogFolder -OutputRoot $State.OutputRoot)
            Update-AfGuiChrome -Ui $Ui -State $State
        }
        'findings' { Show-AfGuiFindingsPage -Ui $Ui -State $State -Window $Ui.Window; Show-AfGuiPage -Ui $Ui -State $State -Page 'PageFindings' -Title $title }
        'repair' {
            # While a task runs, its page stays the one to come back to.
            if ($State.Task) { Show-AfGuiPage -Ui $Ui -State $State -Page 'PageTask' -Title $State.Task.Plan.Title; return }
            Show-AfGuiRepairPage -Ui $Ui -State $State -Window $Ui.Window
            Show-AfGuiPage -Ui $Ui -State $State -Page 'PageRepair' -Title $title
        }
        'printers' {
            if ($State.Task) { Show-AfGuiPage -Ui $Ui -State $State -Page 'PageTask' -Title $State.Task.Plan.Title; return }
            # The check first, like the console; again after a fix.
            if (-not $State.PrintCheck -or $State.PrintStale) {
                if (Start-AfGuiTask -Ui $Ui -State $State -Window $Ui.Window -Plan (Get-AfGuiPrinterCheckPlan)) { return }
            }
            Show-AfGuiPrintersPage -Ui $Ui -State $State -Window $Ui.Window
            Show-AfGuiPage -Ui $Ui -State $State -Page 'PagePrinters' -Title $title
        }
        'battery' {
            if ($State.Task) { Show-AfGuiPage -Ui $Ui -State $State -Page 'PageTask' -Title $State.Task.Plan.Title; return }
            [void](Start-AfGuiTask -Ui $Ui -State $State -Window $Ui.Window -Plan (Get-AfGuiBatteryPlan -OutputRoot $State.OutputRoot))
        }
        'cleanup' {
            if ($State.Task) { Show-AfGuiPage -Ui $Ui -State $State -Page 'PageTask' -Title $State.Task.Plan.Title; return }
            Show-AfGuiCleanupPage -Ui $Ui -State $State -Window $Ui.Window
            Show-AfGuiPage -Ui $Ui -State $State -Page 'PageCleanup' -Title $title
        }
        default {
            $Ui.SoonText.Text = [string]$Item.description
            Show-AfGuiPage -Ui $Ui -State $State -Page 'PageSoon' -Title $title
        }
    }
}

function Sync-AfGuiSettingsPage {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State)

    $s = $State.Settings
    $State.Loading = $true
    try {
        $Ui.ModeStandard.IsChecked = ($s.Mode -eq 'Standard')
        $Ui.ModeTechnician.IsChecked = ($s.Mode -eq 'Technician')
        $Ui.ShowSensitiveBox.IsChecked = [bool]$s.ShowSensitive
        $Ui.SaveSensitiveBox.IsChecked = [bool]$s.SaveSensitive
        $Ui.OnlineBox.IsChecked = [bool]$s.Online
        $Ui.StyleBranded.IsChecked = ($s.Style -ne 'Plain')
        $Ui.StylePlain.IsChecked = ($s.Style -eq 'Plain')
        $Ui.ThemeSystem.IsChecked = ($s.Theme -eq 'System')
        $Ui.ThemeLight.IsChecked = ($s.Theme -eq 'Light')
        $Ui.ThemeDark.IsChecked = ($s.Theme -eq 'Dark')
    }
    finally { $State.Loading = $false }
}

function Show-AfGuiQuestion {
    # Yes/No box; No is the default. Y and N work as keys, like the console.
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)] $Window, [Parameter(Mandatory)] [string] $Text, [string] $Icon = 'Warning')

    return (Show-AfGuiMessage -Window $Window -Text $Text -Icon $Icon)
}

function Show-AfGuiMessage {
    # The themed box behind every Yes/No question and notice, in place of Windows' grey
    # MessageBox. Returns $true only for Yes. -NoShow returns the parts unshown, for tests.
    # The handlers below run while this function is on the stack (ShowDialog), so $d and
    # $answer are this function's own; no closures needed.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Window, [Parameter(Mandatory)] [string] $Text, [string] $Title = 'Auto-Fixer: Are you sure?', [string] $Icon = 'Warning', [switch] $OkOnly, [switch] $NoShow)

    $answer = @{ Yes = $false }
    $d = New-Object System.Windows.Window
    # WPF refuses an owner that was never shown (the splash or a test); centre on screen then.
    $d.WindowStartupLocation = 'CenterScreen'
    if ($Window.IsLoaded) { $d.Owner = $Window; $d.WindowStartupLocation = 'CenterOwner' }
    $d.Resources = $Window.Resources
    $d.Icon = $Window.Icon
    $d.Title = $Title
    $d.SizeToContent = 'Height'
    $d.Width = 480
    $d.ResizeMode = 'NoResize'
    $d.ShowInTaskbar = $false
    $d.FontFamily = $Window.FontFamily
    $d.SetResourceReference([System.Windows.Window]::BackgroundProperty, 'CardBrush')
    $d.SetResourceReference([System.Windows.Window]::ForegroundProperty, 'TextBrush')
    $dark = [bool]$script:AfGuiDark
    $d.Add_SourceInitialized({ Set-AfGuiTitleBar -Window $d -Dark $dark })

    $stack = New-Object System.Windows.Controls.StackPanel
    $stack.Margin = '24,20,24,20'
    $row = New-Object System.Windows.Controls.DockPanel
    $glyph = @{ Warning = 'E7BA'; Question = 'E9CE'; Information = 'E946' }[$Icon]
    if (-not $glyph) { $glyph = 'E946' }
    $brush = 'TextBrush'
    if ($Icon -eq 'Warning') { $brush = 'Tag_WARN_Fg' }
    $mark = New-AfGuiText -Text ([string][char][Convert]::ToInt32($glyph, 16)) -Brush $brush -Size 22 -Icon
    $mark.Margin = '0,0,14,0'
    $mark.VerticalAlignment = 'Top'
    [System.Windows.Controls.DockPanel]::SetDock($mark, 'Left')
    [void]$row.Children.Add($mark)
    [void]$row.Children.Add((New-AfGuiText -Text $Text -Brush 'TextBrush' -Wrap))
    [void]$stack.Children.Add($row)
    if (-not $OkOnly) {
        $ask = New-AfGuiText -Text 'Y = Yes, N or Esc = No.' -Brush 'MutedBrush'
        $ask.Margin = '36,12,0,0'
        [void]$stack.Children.Add($ask)
    }

    $buttons = New-Object System.Windows.Controls.StackPanel
    $buttons.Orientation = 'Horizontal'
    $buttons.HorizontalAlignment = 'Right'
    $buttons.Margin = '0,16,0,0'
    $yes = New-Object System.Windows.Controls.Button
    $no = New-Object System.Windows.Controls.Button
    $no.Style = $Window.FindResource('PlainButton')
    $no.IsCancel = $true
    if ($OkOnly) { $no.Content = 'OK' }
    else {
        $yes.Style = $Window.FindResource('AccentButton')
        $yes.Content = '_Yes'
        $no.Content = '_No'
        [void]$buttons.Children.Add($yes)
    }
    [void]$buttons.Children.Add($no)
    [void]$stack.Children.Add($buttons)
    $d.Content = $stack
    [System.Windows.Automation.AutomationProperties]::SetName($d, $Title)
    [System.Windows.Automation.AutomationProperties]::SetHelpText($d, $Text)

    $yes.Add_Click({ $answer.Yes = $true; $d.Close() })
    $no.Add_Click({ $d.Close() })
    $okOnlyFlag = [bool]$OkOnly
    $d.Add_PreviewKeyDown({
            $e = $args[1]
            $k = [string]$e.Key
            if ($e.Key -eq 'System') { $k = [string]$e.SystemKey }
            if ($k -eq 'Y' -and -not $okOnlyFlag) { $e.Handled = $true; $answer.Yes = $true; $d.Close() }
            elseif ($k -eq 'N' -or $k -eq 'Escape') { $e.Handled = $true; $d.Close() }
        })
    # No (or OK) has the focus, so Enter never says Yes by accident.
    $d.Add_ContentRendered({ [void]$no.Focus() })
    if ($NoShow) { return @{ Dialog = $d; Answer = $answer; Yes = $yes; No = $no } }
    [void]$d.ShowDialog()
    return [bool]$answer.Yes
}


function Get-AfGuiText {
    # The warning texts, word for word the same as the console's.
    [CmdletBinding()]
    [OutputType([string])]
    param([ValidateSet('Technician', 'TechnicianOnline', 'Online', 'SaveSensitive')] [string] $Name)

    switch ($Name) {
        'Technician' { 'WARNING: Technician mode runs repairs such as SFC and DISM with one key, without the extra step-by-step questions Standard mode asks. Steps that delete data, are permanent or go online still warn first. Choose it only if you know these tools and accept responsibility for the changes.' + [Environment]::NewLine + [Environment]::NewLine + 'Are you sure?' }
        'TechnicianOnline' { 'Technician tip: DISM RestoreHealth repairs more when it can download clean files from Windows Update. You can also change this later under Settings.' + [Environment]::NewLine + [Environment]::NewLine + (Get-AfGuiText -Name 'Online') }
        'Online' { 'With this on, a step may connect to the internet when it needs to. Each connection is announced first, and only these places are ever contacted:' + [Environment]::NewLine + '    Windows Update (Microsoft): DISM RestoreHealth downloads clean system files.' + [Environment]::NewLine + 'Auto-Fixer never sends your data anywhere.' + [Environment]::NewLine + [Environment]::NewLine + 'Turn it on?' }
        'SaveSensitive' { 'Saved reports will contain real names, serial numbers, addresses and other personal data. Anyone who opens the files can read them.' + [Environment]::NewLine + [Environment]::NewLine + 'Are you sure?' }
    }
}

function Save-AfGuiSettings {
    # Saves settings.json at once, then refreshes the status bar and colours.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State, [Parameter(Mandatory)] $Window)
    Save-AfSettings -Settings $State.Settings -Path $State.SettingsPath
    Update-AfGuiChrome -Ui $Ui -State $State
    [void](Update-AfGuiTheme -Window $Window -State $State)
}

function New-AfGuiActivityText {
    # Activity text that wraps inside the list instead of running off to the right.
    [CmdletBinding()]
    param([string] $Text)

    $t = New-AfGuiText -Text $Text -Brush 'TextBrush' -Wrap
    $t.VerticalAlignment = 'Center'
    return $t
}

function Add-AfGuiActivity {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [string] $Word, [Parameter(Mandatory)] [string] $TagKey, [Parameter(Mandatory)] [string] $Text)

    # A DockPanel, not a horizontal StackPanel, so the text gets a width and can wrap.
    $row = New-Object System.Windows.Controls.DockPanel
    $row.Margin = '0,2'
    [void]$row.Children.Add((New-AfGuiChip -Word $Word -TagKey $TagKey -Glyph (Get-AfGuiTagGlyph $TagKey)))
    [void]$row.Children.Add((New-AfGuiActivityText -Text $Text))
    [System.Windows.Automation.AutomationProperties]::SetName($row, ('{0}: {1}' -f $Word, $Text))
    [void]$Ui.ScanActivity.Items.Add($row)
    $Ui.ScanActivity.ScrollIntoView($row)
}

function Show-AfGuiFindings {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] $Window, [object[]] $Findings)

    $Ui.FindingsHost.Children.Clear()
    $Ui.FindingsTitle.Visibility = 'Visible'
    if (@($Findings).Count -eq 0) {
        $card = New-Object System.Windows.Controls.Border
        $card.Style = $Window.FindResource('Card')
        $row = New-Object System.Windows.Controls.StackPanel
        $row.Orientation = 'Horizontal'
        [void]$row.Children.Add((New-AfGuiChip -Word 'OK' -TagKey 'OK' -Glyph 'E930'))
        [void]$row.Children.Add((New-AfGuiText -Text 'No known problems found.' -Brush 'TextBrush'))
        $card.Child = $row
        [void]$Ui.FindingsHost.Children.Add($card)
        return
    }
    foreach ($f in $Findings) {
        $tag = $script:AfGuiSeverityTag[$f.Severity]
        if (-not $tag) { $tag = 'INFO' }
        $card = New-Object System.Windows.Controls.Border
        $card.Style = $Window.FindResource('Card')
        $stack = New-Object System.Windows.Controls.StackPanel
        $head = New-Object System.Windows.Controls.StackPanel
        $head.Orientation = 'Horizontal'
        [void]$head.Children.Add((New-AfGuiChip -Word $f.Severity.ToUpperInvariant() -TagKey $tag -Glyph (Get-AfGuiTagGlyph $tag)))
        [void]$head.Children.Add((New-AfGuiText -Text $f.Title -Brush 'TextBrush' -SemiBold -Wrap))
        [void]$stack.Children.Add($head)
        $body = New-AfGuiText -Text $f.Explanation -Brush 'MutedBrush' -Wrap
        $body.Margin = '0,6,0,0'
        [void]$stack.Children.Add($body)
        $card.Child = $stack
        [System.Windows.Automation.AutomationProperties]::SetName($card, ('{0}: {1}' -f $f.Severity, $f.Title))
        [void]$Ui.FindingsHost.Children.Add($card)
    }
}

function Start-AfGuiScan {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State, [Parameter(Mandatory)] $Window)

    if ($State.Scan) { return }
    if ($State.Task) { Add-AfGuiActivity -Ui $Ui -Word 'WAIT' -TagKey 'WARN' -Text ('{0} is still running. Start the scan when it ends.' -f $State.Task.Plan.Title); return }
    $s = $State.Settings
    $saveUnredacted = $false
    if ($s.SaveSensitive) {
        $saveUnredacted = Show-AfGuiQuestion -Window $Window -Text (Get-AfGuiText 'SaveSensitive')
        if (-not $saveUnredacted) { Add-AfGuiActivity -Ui $Ui -Word 'INFO' -TagKey 'INFO' -Text 'This report hides sensitive data.' }
        elseif ($s.Mode -eq 'Technician') {
            # Technician: the setting stays on until it is turned off in Settings; each scan still asks.
            Add-AfGuiActivity -Ui $Ui -Word 'WARN' -TagKey 'WARN' -Text 'This report saves sensitive data. "Save sensitive data in reports" stays ON until you turn it OFF in Settings.'
        }
        else {
            # Standard: one report only. The setting turns itself off, so it never stays on by accident.
            $s.SaveSensitive = $false
            Save-AfGuiSettings -Ui $Ui -State $State -Window $Window
            Sync-AfGuiSettingsPage -Ui $Ui -State $State
            Add-AfGuiActivity -Ui $Ui -Word 'WARN' -TagKey 'WARN' -Text 'This report only saves sensitive data. "Save sensitive data in reports" is now OFF again.'
        }
    }

    $sync = [hashtable]::Synchronized(@{ Events = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'; Done = $false; Saving = $false; Error = $null; Html = $null; Findings = $null; Failed = 0 })
    $ps = [powershell]::Create()
    [void]$ps.AddScript($script:AfGuiScanScript.ToString())
    [void]$ps.AddArgument((Join-Path $script:AfModuleRoot 'AutoFixer.psd1'))
    [void]$ps.AddArgument($State.Days)
    [void]$ps.AddArgument($State.OutputRoot)
    [void]$ps.AddArgument([bool]$s.ShowSensitive)
    [void]$ps.AddArgument($saveUnredacted)
    [void]$ps.AddArgument($sync)
    # The saved report takes the window's look (a -Plain run stays Plain).
    $reportStyle = 'Branded'
    if ($State.ForcePlain -or ($s -and $s.Style -eq 'Plain')) { $reportStyle = 'Plain' }
    [void]$ps.AddArgument($reportStyle)
    $State.Scan = @{ PowerShell = $ps; Sync = $sync; Handle = $ps.BeginInvoke() }
    $State.SavingShown = $false
    $State.ChecksDone = $false

    $Ui.ScanActivity.Items.Clear()
    $Ui.FindingsHost.Children.Clear()
    $Ui.FindingsTitle.Visibility = 'Collapsed'
    $Ui.ScanOpenReport.Visibility = 'Collapsed'
    $Ui.ScanViewFindings.Visibility = 'Collapsed'
    $Ui.ScanStart.IsEnabled = $false
    $Ui.ScanBar.Value = 0
    $Ui.ScanPercent.Text = '0%'
    $Ui.ScanStep.Text = 'Starting the scan...'
    $Ui.ScanTime.Text = ''
    $Window.TaskbarItemInfo.ProgressState = 'Normal'
    $Window.TaskbarItemInfo.ProgressValue = 0
    Update-AfGuiChrome -Ui $Ui -State $State
    $State.ScanTimer.Start()
}

function Get-AfGuiScanPercent {
    <#
    .SYNOPSIS
        The window's scan bar. The checks fill 0 to 90%. After them, working out the
        findings and saving the report (often 30 to 50 s) creeps from 90 toward 99%
        with the seconds spent, so the bar never sits still at 100% (gate 13,
        PROGRESS RULE). 100% is shown only when the report is saved.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param([double] $CheckPercent = 0, [double] $SavingSeconds = -1)

    if ($SavingSeconds -lt 0) { return [int][math]::Floor(0.9 * [math]::Max(0.0, [math]::Min(100.0, $CheckPercent))) }
    return [int](90 + [math]::Floor(9 * (1 - [math]::Exp(-$SavingSeconds / 20))))
}

function Update-AfGuiScan {
    # Runs on the window's timer: shows queued progress, then the result.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State, [Parameter(Mandatory)] $Window)

    $scan = $State.Scan
    if (-not $scan) { $State.ScanTimer.Stop(); return }
    $e = $null
    while ($scan.Sync.Events.TryDequeue([ref]$e)) {
        $percent = Get-AfGuiScanPercent -CheckPercent ([double]$e.Percent)
        if ($e.Type -ne 'StepStarted' -and $e.Index + 1 -eq $e.Total) { $State.ChecksDone = $true; $percent = 90 }
        $Ui.ScanBar.Value = $percent
        $Ui.ScanPercent.Text = ('{0}%' -f $percent)
        $Window.TaskbarItemInfo.ProgressValue = $percent / 100
        if ($e.Type -eq 'StepStarted') {
            $Ui.ScanStep.Text = ('Step {0} of {1}: {2}' -f ($e.Index + 1), $e.Total, $e.Step)
            if ($null -ne $e.SecondsLeft) { $Ui.ScanTime.Text = ('About {0} s left' -f [int]$e.SecondsLeft) }
        }
        else {
            $tag = $script:AfGuiStatusTag[[string]$e.Status]
            if (-not $tag) { $tag = 'INFO' }
            $line = '{0} - {1} ({2} s)' -f $e.Step, $e.Summary, $e.Elapsed
            Add-AfGuiActivity -Ui $Ui -Word ([string]$e.Status).ToUpperInvariant() -TagKey $tag -Text $line
        }
    }
    if (-not $scan.Sync.Done) {
        if (($scan.Sync.Saving -or $State.ChecksDone) -and -not $State.SavingShown) {
            # The last check is done; the findings analysis and the report still take a while.
            $State.SavingShown = $true
            $State.SavingStart = [DateTime]::UtcNow
            $Ui.ScanStep.Text = 'All checks done. Working out the findings and saving the report. This can take up to a minute.'
        }
        if ($State.SavingShown) {
            # Keep the bar and the seconds moving on every tick while the report is made.
            $seconds = ([DateTime]::UtcNow - $State.SavingStart).TotalSeconds
            $percent = Get-AfGuiScanPercent -SavingSeconds $seconds
            $Ui.ScanBar.Value = $percent
            $Ui.ScanPercent.Text = ('{0}%' -f $percent)
            $Window.TaskbarItemInfo.ProgressValue = $percent / 100
            $Ui.ScanTime.Text = ('{0} s so far' -f [int]$seconds)
        }
        return
    }

    $State.ScanTimer.Stop()
    try { [void]$scan.PowerShell.EndInvoke($scan.Handle) } catch { Write-Verbose $_.Exception.Message }
    $scan.PowerShell.Dispose()
    $State.Scan = $null
    $Ui.ScanStart.IsEnabled = $true
    $Ui.ScanStart.Content = '_Scan again'
    $Window.TaskbarItemInfo.ProgressState = 'None'
    if ($scan.Sync.Error) {
        $Ui.ScanStep.Text = 'The scan stopped.'
        Add-AfGuiActivity -Ui $Ui -Word 'FAILED' -TagKey 'FAIL' -Text (Protect-AfText -Redactor $State.Redactor -Text $scan.Sync.Error)
        return
    }
    $Ui.ScanBar.Value = 100
    $Ui.ScanPercent.Text = '100%'
    $Ui.ScanTime.Text = ''
    $Ui.ScanStep.Text = 'Scan finished. Nothing on this PC was changed.'
    if ($scan.Sync.Failed -gt 0) { $Ui.ScanStep.Text = ('Scan finished, but {0} step(s) failed (see Activity). Nothing on this PC was changed.' -f $scan.Sync.Failed) }
    $State.LastHtml = $scan.Sync.Html
    if ($State.LastHtml) { $Ui.ScanOpenReport.Visibility = 'Visible'; $Ui.ScanViewFindings.Visibility = 'Visible' }
    Update-AfGuiChrome -Ui $Ui -State $State
    Show-AfGuiFindings -Ui $Ui -Window $Window -Findings $scan.Sync.Findings
}

function Show-AfGuiConfirm {
    <#
    .SYNOPSIS
        The "Are you sure?" dialog for a task that changes the PC: what it does, whether
        it changes the PC, administrator rights, where it goes online and the time, plus
        a restore-point box when the task offers one. Y = Yes, N or Esc = No; No has focus.
        Returns Yes and RestorePoint.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Dark', Justification = 'Used by the SourceInitialized handler.')]
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Window, [Parameter(Mandatory)] $Plan, [bool] $Dark)

    $answer = @{ Yes = $false; RestorePoint = [bool]$Plan.RestorePoint; Option = $false }
    $d = New-Object System.Windows.Window
    $d.Owner = $Window
    $d.Resources = $Window.Resources
    $d.Icon = $Window.Icon
    $d.Title = 'Auto-Fixer: Are you sure?'
    $d.SizeToContent = 'Height'
    $d.Width = 600
    $d.ResizeMode = 'NoResize'
    $d.ShowInTaskbar = $false
    $d.WindowStartupLocation = 'CenterOwner'
    $d.FontFamily = $Window.FontFamily
    $d.SetResourceReference([System.Windows.Window]::BackgroundProperty, 'CardBrush')
    $d.SetResourceReference([System.Windows.Window]::ForegroundProperty, 'TextBrush')
    $d.Add_SourceInitialized({ Set-AfGuiTitleBar -Window $d -Dark $Dark })

    $stack = New-Object System.Windows.Controls.StackPanel
    $stack.Margin = '24,20,24,20'
    $head = New-Object System.Windows.Controls.StackPanel
    $head.Orientation = 'Horizontal'
    $head.Margin = '0,0,0,12'
    # Same order as the page cards: ADMIN, then CHG.
    if ($Plan.Admin) { [void]$head.Children.Add((New-AfGuiChip -Word 'ADMIN' -TagKey 'ADMIN' -Glyph (Get-AfGuiTagGlyph 'ADMIN'))) }
    if ($Plan.Changes) { [void]$head.Children.Add((New-AfGuiChip -Word 'CHG' -TagKey 'CHG' -Glyph (Get-AfGuiTagGlyph 'CHG'))) }
    [void]$head.Children.Add((New-AfGuiText -Text $Plan.Title -Brush 'TextBrush' -Size 18 -SemiBold -Wrap))
    [void]$stack.Children.Add($head)
    $lines = @(Get-AfGuiConfirmLines -Plan $Plan)
    # One block per line so a wrapped bullet lines up under its own text, not the left edge.
    $body = New-Object System.Windows.Controls.StackPanel
    [System.Windows.Automation.AutomationProperties]::SetName($body, ($lines -join [Environment]::NewLine))
    foreach ($line in $lines) {
        if ($line.StartsWith('  - ')) {
            $row = New-Object System.Windows.Controls.DockPanel
            $dash = New-AfGuiText -Text '-' -Brush 'TextBrush'
            $dash.Margin = '8,0,8,0'
            [System.Windows.Controls.DockPanel]::SetDock($dash, 'Left')
            [void]$row.Children.Add($dash)
            [void]$row.Children.Add((New-AfGuiText -Text $line.Substring(4) -Brush 'TextBrush' -Wrap))
            [void]$body.Children.Add($row)
        }
        elseif ($line) { [void]$body.Children.Add((New-AfGuiText -Text $line -Brush 'TextBrush' -Wrap)) }
        else { $gap = New-Object System.Windows.Controls.Border; $gap.Height = 10; [void]$body.Children.Add($gap) }
    }
    [void]$stack.Children.Add($body)

    $box = $null
    if ($Plan.RestorePoint) {
        $box = New-Object System.Windows.Controls.CheckBox
        $box.Content = 'Create a restore point first (recommended). If Windows cannot make one, nothing is changed.'
        $settings = $null
        if ($Plan.Arguments -is [System.Collections.IDictionary] -and $Plan.Arguments.Contains('Settings')) { $settings = $Plan.Arguments['Settings'] }
        if ($Plan.Kind -eq 'repair' -and $settings -and $settings.Mode -eq 'Technician') {
            # Technician repairs warn and go on without one (raven575, 2026-11-18).
            $box.Content = 'Create a restore point first (recommended). If Windows cannot make one, you get a warning and the repair still runs.'
        }
        # A TextBlock as the content so the longer line wraps instead of running off the edge.
        $boxText = [string]$box.Content
        $box.Content = New-AfGuiText -Text $boxText -Brush 'TextBrush' -Wrap
        [System.Windows.Automation.AutomationProperties]::SetName($box, $boxText)
        $box.IsChecked = $true
        $box.Margin = '0,14,0,0'
        $box.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'TextBrush')
        [void]$stack.Children.Add($box)
    }
    $optionBox = $null
    if ($Plan.OptionPrompt) {
        $optionBox = New-Object System.Windows.Controls.CheckBox
        $optionBox.Content = New-AfGuiText -Text $Plan.OptionText -Brush 'TextBrush' -Wrap
        $optionBox.IsChecked = [bool]$Plan.OptionChecked
        $optionBox.Margin = '0,14,0,0'
        [System.Windows.Automation.AutomationProperties]::SetName($optionBox, $Plan.OptionText)
        [void]$stack.Children.Add($optionBox)
    }
    $ask = New-AfGuiText -Text 'Are you sure?  Y = Yes, N or Esc = No.' -Brush 'TextBrush' -SemiBold
    $ask.Margin = '0,16,0,0'
    [void]$stack.Children.Add($ask)

    $buttons = New-Object System.Windows.Controls.StackPanel
    $buttons.Orientation = 'Horizontal'
    $buttons.HorizontalAlignment = 'Right'
    $buttons.Margin = '0,16,0,0'
    $yes = New-Object System.Windows.Controls.Button
    $yes.Style = $Window.FindResource('AccentButton')
    $yes.Content = '_Yes, start'
    $no = New-Object System.Windows.Controls.Button
    $no.Style = $Window.FindResource('PlainButton')
    $no.Content = '_No'
    $no.IsCancel = $true
    [void]$buttons.Children.Add($yes)
    [void]$buttons.Children.Add($no)
    [void]$stack.Children.Add($buttons)
    $d.Content = $stack
    [System.Windows.Automation.AutomationProperties]::SetName($d, ('Are you sure? {0}' -f $Plan.Title))
    [System.Windows.Automation.AutomationProperties]::SetHelpText($d, ($lines -join ' '))

    $yes.Add_Click({ $answer.Yes = $true; $d.Close() })
    $no.Add_Click({ $d.Close() })
    $d.Add_PreviewKeyDown({
            $e = $args[1]
            $k = [string]$e.Key
            if ($e.Key -eq 'System') { $k = [string]$e.SystemKey }
            if ($k -eq 'Y') { $e.Handled = $true; $answer.Yes = $true; $d.Close() }
            elseif ($k -eq 'N' -or $k -eq 'Escape') { $e.Handled = $true; $d.Close() }
        })
    $d.Add_ContentRendered({ [void]$no.Focus() })
    [void]$d.ShowDialog()
    if ($box) { $answer.RestorePoint = [bool]$box.IsChecked }
    if ($optionBox) { $answer.Option = [bool]$optionBox.IsChecked }
    return [pscustomobject]$answer
}

function Start-AfGuiTask {
    # Asks first when the plan changes the PC, then runs it in the background on PageTask.
    # Returns $true when it started.
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State, [Parameter(Mandatory)] $Window, [Parameter(Mandatory)] $Plan)

    if ($State.Task -or $State.Scan) {
        [void](Show-AfGuiMessage -Window $Window -Text 'Something is already running. Wait for it to finish first.' -Title 'Auto-Fixer' -Icon 'Information' -OkOnly)
        return $false
    }
    $answers = @{}
    foreach ($k in $Plan.Answers.Keys) { $answers[$k] = $Plan.Answers[$k] }
    if ($Plan.Changes -or $Plan.Ask) {
        $reply = Show-AfGuiConfirm -Window $Window -Plan $Plan -Dark ($State.Base -eq 'Dark')
        # Steps that lose data ask a second time; No is the default button.
        if ($reply.Yes -and $Plan.SecondAsk) {
            $reply.Yes = Show-AfGuiQuestion -Window $Window -Text $Plan.SecondAsk
        }
        if (-not $reply.Yes) {
            $State.Note = 'Nothing was changed.'
            Update-AfGuiChrome -Ui $Ui -State $State
            return $false
        }
        if ($Plan.RestorePoint) { $answers['Create a restore point first?'] = [bool]$reply.RestorePoint }
        if ($Plan.OptionPrompt) { $answers[$Plan.OptionPrompt] = [bool]$reply.Option }
    }

    $sync = [hashtable]::Synchronized(@{ Done = $false; Error = $null; Result = $null; StopRequested = $false })
    $ps = [powershell]::Create()
    [void]$ps.AddScript($script:AfGuiTaskScript.ToString())
    [void]$ps.AddArgument((Join-Path $script:AfModuleRoot 'AutoFixer.psd1'))
    [void]$ps.AddArgument($Plan.Task)
    [void]$ps.AddArgument($Plan.Arguments)
    [void]$ps.AddArgument($answers)
    [void]$ps.AddArgument($sync)
    $State.Task = @{ Plan = $Plan; PowerShell = $ps; Sync = $sync; Started = (Get-Date); Seen = 0; Pending = @{ Text = ''; Color = $null }; Handle = $ps.BeginInvoke() }

    $Ui.TaskActivity.Items.Clear()
    $Ui.TaskNext.Children.Clear()
    $Ui.TaskBack.Visibility = 'Collapsed'
    $Ui.TaskStop.Content = '_Stop'
    $Ui.TaskStop.IsEnabled = $true
    $Ui.TaskStop.Visibility = 'Visible'
    $Ui.TaskBar.Value = 0
    $Ui.TaskPercent.Text = '0%'
    $Ui.TaskStep.Text = ('{0}: running. You can use other pages; the bar keeps going.' -f $Plan.Title)
    $Ui.TaskTime.Text = ''
    $Window.TaskbarItemInfo.ProgressState = 'Normal'
    $Window.TaskbarItemInfo.ProgressValue = 0
    Show-AfGuiPage -Ui $Ui -State $State -Page 'PageTask' -Title $Plan.Title
    Update-AfGuiChrome -Ui $Ui -State $State
    $State.TaskTimer.Start()
    return $true
}

function Request-AfGuiTaskStop {
    # The Stop button: asks first, then tells the running task to stop. SFC, DISM, Disk
    # Cleanup and Optimize end Windows' own tool at once (what is already done stays done);
    # a printer task finishes the step it is on.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State, [Parameter(Mandatory)] $Window)

    $task = $State.Task
    if (-not $task -or $task.Sync.StopRequested) { return }
    $text = 'Stop {0}?' -f $task.Plan.Title
    if ($task.Plan.Kind -eq 'repair' -and -not $task.Plan.Changes) { $text += [Environment]::NewLine + 'It only reads, so nothing has been changed.' }
    elseif ($task.Plan.Kind -eq 'repair') { $text += [Environment]::NewLine + 'Windows keeps any files it already fixed. Run it again later to finish.' }
    elseif ($task.Plan.Kind -eq 'clean') { $text += [Environment]::NewLine + 'What was already removed stays removed.' }
    elseif ($task.Plan.Kind -eq 'optimize') { $text += [Environment]::NewLine + 'Stopping part-way is safe; nothing is lost.' }
    else { $text += [Environment]::NewLine + 'The step it is on finishes first.' }
    if (-not (Show-AfGuiQuestion -Window $Window -Text $text)) { return }
    # The task may have ended while the question was open.
    if ($State.Task -ne $task) { return }
    $task.Sync.StopRequested = $true
    $Ui.TaskStop.IsEnabled = $false
    $Ui.TaskStop.Content = 'Stopping...'
    Add-AfGuiTaskLine -Ui $Ui -Tag 'WARN' -Text 'Stopping at your request...'
}

function Show-AfGuiFieldError {
    # A calm "that did not work" on a text box: its background eases to a muted dark red and
    # back once, over about 1.4 s. One slow fade, never a flash; skipped when Windows has
    # animations turned off.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Box, [bool] $Dark)

    if (-not [System.Windows.SystemParameters]::ClientAreaAnimation) { return }
    $from = [System.Windows.Media.Colors]::Transparent
    if ($Box.Background -is [System.Windows.Media.SolidColorBrush]) { $from = $Box.Background.Color }
    $to = if ($Dark) { [System.Windows.Media.Color]::FromRgb(0x5A, 0x2A, 0x2A) } else { [System.Windows.Media.Color]::FromRgb(0xF3, 0xD6, 0xD6) }
    $brush = New-Object System.Windows.Media.SolidColorBrush $from
    $Box.Background = $brush
    $fade = New-Object System.Windows.Media.Animation.ColorAnimation
    $fade.From = $from
    $fade.To = $to
    $fade.Duration = [System.Windows.Duration]::new([timespan]::FromMilliseconds(700))
    $fade.AutoReverse = $true
    $fade.EasingFunction = New-Object System.Windows.Media.Animation.SineEase
    # Back on the theme colour afterwards, so a later light/dark switch still applies.
    $target = $Box
    $fade.Add_Completed({ $target.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'WindowBrush') }.GetNewClosure())
    $brush.BeginAnimation([System.Windows.Media.SolidColorBrush]::ColorProperty, $fade)
}

function Get-AfGuiActivityText {
    # The Activity rows as plain text, one per line ("OK    SFC scan finished"): the selected
    # rows, or every row with -All. Each row's accessible name holds "WORD: text".
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] $List, [switch] $All)

    $rows = if ($All -or $List.SelectedItems.Count -eq 0) { @($List.Items) } else { @($List.Items | Where-Object { $List.SelectedItems.Contains($_) }) }
    $lines = foreach ($row in $rows) {
        $name = [string][System.Windows.Automation.AutomationProperties]::GetName($row)
        if ($name -match '^([A-Z]+): (.*)$') { '{0,-6}{1}' -f $Matches[1], $Matches[2] } else { $name }
    }
    return ($lines -join [Environment]::NewLine)
}

function Enable-AfGuiActivityCopy {
    # Activity can be copied: click or Shift/Ctrl-click rows, then Ctrl+C or right-click
    # Copy; Ctrl+A or "Copy all" takes every row.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $List)

    $menu = New-Object System.Windows.Controls.ContextMenu
    foreach ($spec in @(@{ Header = '_Copy'; All = $false }, @{ Header = 'Copy _all'; All = $true })) {
        $item = New-Object System.Windows.Controls.MenuItem
        $item.Header = $spec.Header
        $item.Tag = $spec.All
        $item.Add_Click({
                $target = $this.Parent.PlacementTarget
                $text = Get-AfGuiActivityText -List $target -All:([bool]$this.Tag)
                if ($text) { [System.Windows.Clipboard]::SetText($text) }
            })
        [void]$menu.Items.Add($item)
    }
    $List.ContextMenu = $menu
    $copy = New-Object System.Windows.Input.CommandBinding ([System.Windows.Input.ApplicationCommands]::Copy)
    $copy.Add_Executed({
            $text = Get-AfGuiActivityText -List $this
            if ($text) { [System.Windows.Clipboard]::SetText($text) }
        })
    [void]$List.CommandBindings.Add($copy)
}

function Add-AfGuiTaskLine {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [string] $Tag, [Parameter(Mandatory)] [string] $Text)

    $row = New-Object System.Windows.Controls.DockPanel
    $row.Margin = '0,2'
    [void]$row.Children.Add((New-AfGuiChip -Word $Tag -TagKey $Tag -Glyph (Get-AfGuiTagGlyph $Tag)))
    [void]$row.Children.Add((New-AfGuiActivityText -Text $Text))
    [System.Windows.Automation.AutomationProperties]::SetName($row, ('{0}: {1}' -f $Tag, $Text))
    [void]$Ui.TaskActivity.Items.Add($row)
    $Ui.TaskActivity.ScrollIntoView($row)
}

function Stop-AfGuiTickError {
    # A scan or task timer hit an error while showing progress or the result. The work in
    # the background has already run (and written its log), so the window stays open,
    # stops that timer and says so in Activity instead of closing.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State, [Parameter(Mandatory)] $Window,
        [Parameter(Mandatory)] [ValidateSet('Scan', 'Task')] [string] $Which, [Parameter(Mandatory)] $ErrorRecord
    )
    $why = Protect-AfText -Redactor $State.Redactor -Text ([string]$ErrorRecord.Exception.Message)
    try { $Window.TaskbarItemInfo.ProgressState = 'None' } catch { Write-Verbose $_.Exception.Message }
    if ($Which -eq 'Scan') {
        $State.ScanTimer.Stop()
        $State.Scan = $null
        $Ui.ScanStart.IsEnabled = $true
        $Ui.ScanStart.Content = '_Scan again'
        $Ui.ScanStep.Text = 'The window hit an error showing the scan.'
        Add-AfGuiActivity -Ui $Ui -Word 'FAILED' -TagKey 'FAIL' -Text ('The window hit an error showing the scan ({0}). Saved reports are in the Auto-Fixer output folder.' -f $why)
    }
    else {
        $State.TaskTimer.Stop()
        $State.Task = $null
        $Ui.TaskStop.Visibility = 'Collapsed'
        $Ui.TaskStep.Text = 'The window hit an error showing the result.'
        Add-AfGuiTaskLine -Ui $Ui -Tag 'FAIL' -Text ('The window hit an error showing the result ({0}). The task itself ran; its log in the Auto-Fixer output folder has the outcome.' -f $why)
        $Ui.TaskBack.Visibility = 'Visible'
    }
    Update-AfGuiChrome -Ui $Ui -State $State
}

function Update-AfGuiTask {
    # Runs on the window's timer: new engine lines into Activity, the bar by time, then the result.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State, [Parameter(Mandatory)] $Window)

    $task = $State.Task
    if (-not $task) { $State.TaskTimer.Stop(); return }
    $info = $task.PowerShell.Streams.Information
    $records = New-Object System.Collections.Generic.List[object]
    while ($task.Seen -lt $info.Count) {
        $data = $info[$task.Seen].MessageData
        $task.Seen++
        if ($data -is [System.Management.Automation.HostInformationMessage]) { $records.Add($data) }
        else { $records.Add([pscustomobject]@{ Message = [string]$data; NoNewLine = $false; ForegroundColor = $null }) }
    }
    $show = $State.Settings -and $State.Settings.ShowSensitive
    foreach ($line in @(ConvertFrom-AfGuiHostLine -Records $records.ToArray() -Pending $task.Pending)) {
        $text = $line.Text
        if (-not $show) { $text = Protect-AfText -Redactor $State.Redactor -Text $text }
        Add-AfGuiTaskLine -Ui $Ui -Tag $line.Tag -Text $text
    }
    $elapsed = ((Get-Date) - $task.Started).TotalSeconds
    if (-not $task.Sync.Done) {
        $p = Get-AfGuiTimeProgress -Elapsed $elapsed -Estimate $task.Plan.Seconds
        $Ui.TaskBar.Value = $p.Percent
        $Ui.TaskPercent.Text = ('~{0}%' -f $p.Percent)
        $Ui.TaskTime.Text = $p.Text
        $Window.TaskbarItemInfo.ProgressValue = $p.Percent / 100
        return
    }

    $State.TaskTimer.Stop()
    $Ui.TaskStop.Visibility = 'Collapsed'
    try { [void]$task.PowerShell.EndInvoke($task.Handle) } catch { Write-Verbose $_.Exception.Message }
    $task.PowerShell.Dispose()
    $State.Task = $null
    $Window.TaskbarItemInfo.ProgressState = 'None'
    $kind = $task.Plan.Kind
    $result = ConvertTo-AfGuiArray $task.Sync.Result
    # Lists stay lists; a task that returns one result may print other output first.
    if ($kind -notin 'measure', 'printdrivers', 'printdomain') {
        if ($result.Length) { $result = $result[$result.Length - 1] } else { $result = $null }
    }
    $errorText = $null
    if ($task.Sync.Error) { $errorText = Protect-AfText -Redactor $State.Redactor -Text $task.Sync.Error }
    $outcome = Get-AfGuiTaskOutcome -Kind $kind -Result $result -ErrorText $errorText
    $Ui.TaskBar.Value = 100
    $Ui.TaskPercent.Text = '100%'
    $Ui.TaskTime.Text = ('Took {0}.' -f (Format-AfSpan $elapsed))
    # A title such as 'Optimize drive C:' already ends in a colon.
    $sep = if ($task.Plan.Title.EndsWith(':')) { ' -' } else { ':' }
    $Ui.TaskStep.Text = ('{0}{1} {2}' -f $task.Plan.Title, $sep, $outcome.Text)
    Add-AfGuiTaskLine -Ui $Ui -Tag $outcome.Tag -Text $outcome.Text
    $Ui.TaskBack.Visibility = 'Visible'
    if ($kind -eq 'repair' -and -not $errorText) {
        Add-AfGuiNextSteps -Panel $Ui.TaskNext -State $State -Window $Window -Items (Get-AfGuiNextStep -Steps $result.Steps -Hints $result.Hints)
    }
    $State.TaskBackPage = 'PageRepair'
    if ($kind -in 'measure', 'clean', 'optimize') { $State.TaskBackPage = 'PageCleanup' }
    if ($kind -like 'print*') { $State.TaskBackPage = 'PagePrinters' }
    if ($kind -eq 'battery') {
        $State.TaskBackPage = 'PageHome'
        if ($result -and $result.Ok -and -not $errorText) {
            # Same question as the console. Made only on request, in the temp folder, never in the logs.
            $open = Show-AfGuiQuestion -Window $Window -Text ('Make and open the full battery report in your web browser?

{0}' -f $script:AfBatteryFullReportWarning) -Icon 'Question'
            if ($open) {
                try {
                    $full = New-AfBatteryFullReport -RunPowercfg { param($Arguments) Invoke-AfPowercfg -Arguments $Arguments }
                    if ($full) { Invoke-Item -LiteralPath $full }
                    else { Add-AfGuiTaskLine -Ui $Ui -Tag 'FAIL' -Text 'The full report could not be made.' }
                }
                catch { Add-AfGuiTaskLine -Ui $Ui -Tag 'FAIL' -Text ('The report did not open: {0}' -f $_.Exception.Message) }
            }
        }
    }
    if ($kind -eq 'printfix') {
        # The console checks again after each fix; Back to Printers does the same.
        $State.PrintStale = $true
        $State.PrintLast = $outcome.Text
    }
    if ($kind -in 'printcheck', 'printdrivers', 'printdomain' -and -not $errorText) {
        if ($kind -eq 'printcheck') {
            $State.PrintCheck = $result
            $State.PrintStale = $false
            $State.PrintDrivers = $null
            $State.PrintShared = $null
            # Printer names can hold a server, office or person's name.
            Add-AfRedactionName -Redactor $State.Redactor -Names @($result.Printers | ForEach-Object { $_.Name })
        }
        if ($kind -eq 'printdrivers') { $State.PrintDrivers = @($result | Where-Object { $_ }) }
        if ($kind -eq 'printdomain') { $State.PrintShared = @($result | Where-Object { $_ }) }
        Show-AfGuiPrintersPage -Ui $Ui -State $State -Window $Window
        Show-AfGuiPage -Ui $Ui -State $State -Page 'PagePrinters' -Title 'Printers'
        $note = $outcome.Text
        if ($kind -eq 'printcheck' -and $State.PrintLast) { $note = 'Last fix: {0} The check shows what changed.' -f $State.PrintLast; $State.PrintLast = $null }
        $State.Note = Protect-AfText -Redactor $State.Redactor -Text $note
        Update-AfGuiChrome -Ui $Ui -State $State
        return
    }
    if ($kind -eq 'measure' -and -not $errorText) {
        $State.CleanItems = @($result | Where-Object { $_ })
        Show-AfGuiCleanupPage -Ui $Ui -State $State -Window $Window
        Show-AfGuiPage -Ui $Ui -State $State -Page 'PageCleanup' -Title 'Clean up'
        # After the page change, which clears the last note.
        $State.Note = $outcome.Text
        Update-AfGuiChrome -Ui $Ui -State $State
        return
    }
    if ($kind -eq 'clean') { $State.CleanItems = $null }
    Update-AfGuiChrome -Ui $Ui -State $State
}

function New-AfGuiActionCard {
    # A card with chips, a title, a line of text and one button; returns the button.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Panel, [Parameter(Mandatory)] $Window, [string[]] $Tags = @(), [string] $Title, [string] $Text, [string] $Button, [bool] $Enabled = $true)

    $card = New-Object System.Windows.Controls.Border
    $card.Style = $Window.FindResource('Card')
    $dock = New-Object System.Windows.Controls.DockPanel
    $b = New-Object System.Windows.Controls.Button
    $b.Style = $Window.FindResource('PlainButton')
    $b.Content = $Button
    $b.VerticalAlignment = 'Center'
    $b.Margin = '12,0,0,0'
    $b.IsEnabled = $Enabled
    [System.Windows.Automation.AutomationProperties]::SetName($b, ('{0} {1}' -f $Button, $Title))
    [System.Windows.Controls.DockPanel]::SetDock($b, 'Right')
    [void]$dock.Children.Add($b)
    $stack = New-Object System.Windows.Controls.StackPanel
    $head = New-Object System.Windows.Controls.StackPanel
    $head.Orientation = 'Horizontal'
    foreach ($t in $Tags) {
        $key = $t
        if ($t -eq 'READ-ONLY') { $key = 'OK' }
        [void]$head.Children.Add((New-AfGuiChip -Word $t -TagKey $key -Glyph (Get-AfGuiTagGlyph $key)))
    }
    [void]$head.Children.Add((New-AfGuiText -Text $Title -Brush 'TextBrush' -SemiBold))
    [void]$stack.Children.Add($head)
    $body = New-AfGuiText -Text $Text -Brush 'MutedBrush' -Wrap
    $body.Margin = '0,6,0,0'
    [void]$stack.Children.Add($body)
    [void]$dock.Children.Add($stack)
    $card.Child = $dock
    [void]$Panel.Children.Add($card)
    return $b
}

function Add-AfGuiNextSteps {
    # Recommended next: one line per item, with a button that asks first (the usual
    # "Are you sure?") and then runs the suggested SFC/DISM steps.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Panel, [Parameter(Mandatory)] [hashtable] $State, [Parameter(Mandatory)] $Window, $Items)

    foreach ($item in (ConvertTo-AfGuiArray $Items)) {
        $row = New-Object System.Windows.Controls.DockPanel
        $row.Margin = '0,6,0,0'
        if (@($item.Queue).Count) {
            $b = New-Object System.Windows.Controls.Button
            $b.Style = $Window.FindResource('PlainButton')
            $b.Content = Get-AfGuiNextButton -Queue $item.Queue
            $b.Margin = '12,0,0,0'
            $b.VerticalAlignment = 'Center'
            $b.IsEnabled = [bool]$State.IsAdmin
            # As one string: a string[] in a WPF Tag can come back wrapped, which would drop steps.
            $b.Tag = (@($item.Queue) -join ',')
            [System.Windows.Controls.DockPanel]::SetDock($b, 'Right')
            # Runs later, while Start-AfGui is on the stack: $State, $Ui and $Window are its own.
            $b.Add_Click({
                    $plan = Get-AfGuiRepairPlan -Queue ([string]$this.Tag -split ',') -Settings $State.Settings -OutputRoot $State.OutputRoot
                    [void](Start-AfGuiTask -Ui $Ui -State $State -Window $Window -Plan $plan)
                })
            [void]$row.Children.Add($b)
        }
        $text = New-AfGuiText -Text ('Recommended next: {0}' -f $item.Text) -Brush 'TextBrush' -Wrap
        $text.VerticalAlignment = 'Center'
        [void]$row.Children.Add($text)
        [void]$Panel.Children.Add($row)
    }
}

function Show-AfGuiHomeLast {
    # Home's Last results card: the newest saved scan and the newest SFC/DISM run, read
    # from the logs folder so they are still there after a restart, with what to run next.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State, [Parameter(Mandatory)] $Window)

    $panel = $Ui.HomeLastHost
    $panel.Children.Clear()
    # No logs folder known yet (for example before the first run is set up): nothing to show.
    if (-not $State.OutputRoot) { $Ui.HomeLast.Visibility = 'Collapsed'; return }
    $scan = @(Get-AfReportRun -OutputRoot $State.OutputRoot -Count 1)
    $repair = $null
    try { $repair = Get-AfLastRepairRun -OutputRoot $State.OutputRoot } catch { Write-Verbose $_.Exception.Message }
    if (-not $scan.Count -and -not $repair) { $Ui.HomeLast.Visibility = 'Collapsed'; return }
    $Ui.HomeLast.Visibility = 'Visible'
    $title = New-AfGuiText -Text 'Last results' -Brush 'TextBrush' -Size 16 -SemiBold
    $title.Margin = '0,0,0,6'
    [void]$panel.Children.Add($title)
    $addRow = {
        param($Text, $Buttons)
        $row = New-Object System.Windows.Controls.DockPanel
        $row.Margin = '0,4,0,0'
        $bar = New-Object System.Windows.Controls.StackPanel
        $bar.Orientation = 'Horizontal'
        [System.Windows.Controls.DockPanel]::SetDock($bar, 'Right')
        foreach ($b in $Buttons) { $b.Margin = '8,0,0,0'; [void]$bar.Children.Add($b) }
        [void]$row.Children.Add($bar)
        $t = New-AfGuiText -Text $Text -Brush 'TextBrush' -Wrap
        $t.VerticalAlignment = 'Center'
        [void]$row.Children.Add($t)
        [void]$panel.Children.Add($row)
    }
    $newButton = {
        param($Words, $Tag)
        $b = New-Object System.Windows.Controls.Button
        $b.Style = $Window.FindResource('PlainButton')
        $b.Content = $Words
        $b.Tag = $Tag
        $b
    }
    if ($scan.Count) {
        $model = $null
        try { $model = Read-AfReportModel -Path $scan[0].Path } catch { Write-Verbose $_.Exception.Message }
        $view = & $newButton 'View findings' $null
        # Click handlers run later, while Start-AfGui is on the stack: $Ui and $State are its own.
        $view.Add_Click({ Invoke-AfGuiItem -Ui $Ui -State $State -Item @($State.AllItems | Where-Object { $_.action -eq 'findings' })[0] })
        $buttons = @($view)
        if ($scan[0].Html -and (Test-Path -LiteralPath $scan[0].Html)) {
            $open = & $newButton 'Open report' $scan[0].Html
            $open.Add_Click({ if (Test-Path -LiteralPath $this.Tag) { Invoke-Item -LiteralPath $this.Tag } })
            $buttons += $open
        }
        & $addRow ('Last scan: {0}' -f (Get-AfReportRunLabel -Run $scan[0] -Model $model)) $buttons
    }
    if ($repair) {
        $steps = ConvertTo-AfGuiArray $repair.Steps
        $what = (@($steps | ForEach-Object { '{0} {1}' -f $_.Name, $_.Tag }) -join ', ')
        # One plain phrase, not 'no step finished (did not finish)'.
        if (-not $what) { $what = 'stopped before any step finished' }
        elseif (-not $repair.Finished) { $what += ' (did not finish)' }
        $log = & $newButton 'Open log' $repair.Path
        $log.Add_Click({ if (Test-Path -LiteralPath $this.Tag) { Invoke-Item -LiteralPath $this.Tag } })
        & $addRow ('Last repair: {0}  {1}' -f $repair.Written.ToString('yyyy-MM-dd HH:mm'), $what) @($log)
        if ($repair.Finished) { Add-AfGuiNextSteps -Panel $panel -State $State -Window $Window -Items (Get-AfGuiNextStep -Steps $steps -Hints $repair.Hints) }
    }
}

function Show-AfGuiRepairPage {
    # One card per SFC and DISM step, then Run all, from the engine's own step list.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State, [Parameter(Mandatory)] $Window)

    $Ui.RepairHost.Children.Clear()
    $admin = [bool]$State.IsAdmin
    if ($admin) { $Ui.RepairAdminNote.Visibility = 'Collapsed' } else { $Ui.RepairAdminNote.Visibility = 'Visible' }
    $historyPath = Get-AfHistoryPath -OutputRoot $State.OutputRoot
    $queues = New-Object System.Collections.Generic.List[object]
    foreach ($key in $script:AfRepairSteps.Keys) {
        $step = $script:AfRepairSteps[$key]
        $tags = @('ADMIN', 'READ-ONLY')
        if ($step.Changes) { $tags = @('ADMIN', 'CHG') }
        $text = '{0} Time: {1}.' -f $step.What, (Format-AfApprox (Get-AfRepairEstimate -Key $key -HistoryPath $historyPath))
        $queues.Add([pscustomobject]@{ Button = (New-AfGuiActionCard -Panel $Ui.RepairHost -Window $Window -Tags $tags -Title $step.Name -Text $text -Button 'Run' -Enabled $admin); Queue = @($key) })
    }
    $all = 0.0
    foreach ($key in $script:AfRunAll) { $all += Get-AfRepairEstimate -Key $key -HistoryPath $historyPath }
    $text = 'SFC, then the four DISM steps, then SFC again: the full repair, in the order Microsoft suggests. Time: {0}.' -f (Format-AfApprox $all)
    $queues.Add([pscustomobject]@{ Button = (New-AfGuiActionCard -Panel $Ui.RepairHost -Window $Window -Tags @('ADMIN', 'CHG') -Title 'Run all (SFC, 4 DISM, SFC)' -Text $text -Button 'Run all' -Enabled $admin); Queue = @($script:AfRunAll) })
    # The click handlers run later, while Start-AfGui is on the stack: $Ui, $State and
    # $Window then resolve to its own $ui, $state and $window (names ignore case).
    foreach ($q in $queues) {
        $q.Button.Tag = $q.Queue
        $q.Button.Add_Click({
                $plan = Get-AfGuiRepairPlan -Queue @($this.Tag) -Settings $State.Settings -OutputRoot $State.OutputRoot
                [void](Start-AfGuiTask -Ui $Ui -State $State -Window $Window -Plan $plan)
            })
    }
}

function Show-AfGuiCleanItems {
    # The Disk Cleanup tick boxes, grouped like the console: Your files, System files, Other.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State)

    $Ui.CleanItemsHost.Children.Clear()
    # @($null) would be one item, so drop nulls: before any measure there are none.
    $items = @($State.CleanItems | Where-Object { $_ })
    if ($items.Count -eq 0) {
        $Ui.CleanTotal.Visibility = 'Collapsed'
        $Ui.CleanRun.Visibility = 'Collapsed'
        return
    }
    $group = $null
    foreach ($item in $items) {
        if ($item.Group -ne $group) {
            $group = $item.Group
            $g = New-AfGuiText -Text $group -Brush 'TextBrush' -SemiBold
            $g.Margin = '0,10,0,4'
            [void]$Ui.CleanItemsHost.Children.Add($g)
        }
        $box = New-Object System.Windows.Controls.CheckBox
        $box.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'TextBrush')
        $box.Margin = '0,2'
        $label = '{0}  ({1})' -f $item.Label, (Format-AfSize $item.Size)
        if ($item.Locked) { $label = '{0}  ({1})' -f $item.Label, $item.Locked; $box.IsEnabled = $false }
        elseif ($item.Note) { $label += '  {0}' -f $item.Note }
        if ($item.Warn -ge 2) { $label += '  You will be asked again.' }
        if ($item.Locked) {
            # Locked: a lock icon and dimmed text, so it is plainly not a choice.
            $content = New-Object System.Windows.Controls.DockPanel
            $lock = New-AfGuiText -Text ([string][char]0xE72E) -Brush 'MutedBrush' -Icon
            $lock.Margin = '0,0,6,0'
            [System.Windows.Controls.DockPanel]::SetDock($lock, 'Left')
            [void]$content.Children.Add($lock)
            [void]$content.Children.Add((New-AfGuiText -Text $label -Brush 'MutedBrush' -Wrap))
            $box.Content = $content
            $box.ToolTip = 'Locked: this item cannot be ticked.'
            [System.Windows.Controls.ToolTipService]::SetShowOnDisabled($box, $true)
            $box.IsChecked = $false
        }
        else {
            $box.Content = New-AfGuiText -Text $label -Brush 'TextBrush' -Wrap
            $box.IsChecked = [bool]$item.Checked
        }
        $box.Tag = $item
        [System.Windows.Automation.AutomationProperties]::SetName($box, $label)
        # Runs while Start-AfGui is on the stack, so $ui and $state are its own.
        $box.Add_Click({ $this.Tag.Checked = [bool]$this.IsChecked; Update-AfGuiCleanTotal -Ui $ui -State $state })
        [void]$Ui.CleanItemsHost.Children.Add($box)
    }
    $Ui.CleanTotal.Visibility = 'Visible'
    $Ui.CleanRun.Visibility = 'Visible'
    Update-AfGuiCleanTotal -Ui $Ui -State $State
}

function Update-AfGuiCleanTotal {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State)

    $total = Get-AfCheckListTotal -Items @($State.CleanItems)
    $text = 'Ticked: about {0}' -f (Format-AfSize $total.Bytes)
    if ($total.Unknown) { $text += ', plus {0} item(s) Windows measures as it goes' -f $total.Unknown }
    $Ui.CleanTotal.Text = $text
    $Ui.CleanRun.IsEnabled = [bool]$State.IsAdmin -and @($State.CleanItems | Where-Object { $_.Checked }).Count -gt 0
}

function Show-AfGuiCleanupPage {
    # Disk Cleanup state and one card per drive for Optimize drives.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State, [Parameter(Mandatory)] $Window)

    $admin = [bool]$State.IsAdmin
    if ($admin) { $Ui.CleanAdminNote.Visibility = 'Collapsed' } else { $Ui.CleanAdminNote.Visibility = 'Visible' }
    $Ui.CleanMeasure.IsEnabled = $admin
    Show-AfGuiCleanItems -Ui $Ui -State $State
    $Ui.DriveHost.Children.Clear()
    $drives = @()
    try { $drives = @(Get-AfDriveList) } catch { [void]$Ui.DriveHost.Children.Add((New-AfGuiText -Text ('Could not list the drives: {0}' -f $_.Exception.Message) -Brush 'MutedBrush' -Wrap)) }
    foreach ($drive in $drives) {
        $action = Get-AfDriveAction -Media $drive.Media
        $what = 'TRIM (SSD)'
        if ($action -eq 'DEFRAG') { $what = 'Defrag (hard drive)' }
        $text = '{0}. {1} free of {2}.' -f $what, (Format-AfSize $drive.Free), (Format-AfSize $drive.Size)
        $b = New-AfGuiActionCard -Panel $Ui.DriveHost -Window $Window -Tags @('ADMIN', 'CHG') -Title ('Drive {0}:' -f $drive.Letter) -Text $text -Button 'Optimize' -Enabled $admin
        $b.Tag = $drive
        $b.Add_Click({
                $plan = Get-AfGuiOptimizePlan -Drive $this.Tag -Settings $State.Settings -OutputRoot $State.OutputRoot
                [void](Start-AfGuiTask -Ui $Ui -State $State -Window $Window -Plan $plan)
            })
    }
}

function New-AfGuiButtonCard {
    # A card with chips, a title, a line of text and a row of buttons. Each button is
    # @{ Text; Tag; Enabled; Tags }; returns the buttons made, each with its Tag set.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Panel, [Parameter(Mandatory)] $Window, [string[]] $Tags = @(), [string] $Title, [string] $Text, [object[]] $Buttons = @(), $Extra)

    $card = New-Object System.Windows.Controls.Border
    $card.Style = $Window.FindResource('Card')
    $stack = New-Object System.Windows.Controls.StackPanel
    $head = New-Object System.Windows.Controls.WrapPanel
    # Words without colours of their own borrow one: the word is always shown.
    $colour = @{ 'READ-ONLY' = 'OK'; DEFAULT = 'OK'; OFFLINE = 'WARN' }
    foreach ($t in $Tags) {
        $key = $t
        if ($colour.ContainsKey($t)) { $key = $colour[$t] }
        [void]$head.Children.Add((New-AfGuiChip -Word $t -TagKey $key -Glyph (Get-AfGuiTagGlyph $key)))
    }
    [void]$head.Children.Add((New-AfGuiText -Text $Title -Brush 'TextBrush' -SemiBold -Wrap))
    [void]$stack.Children.Add($head)
    if ($Text) {
        $body = New-AfGuiText -Text $Text -Brush 'MutedBrush' -Wrap
        $body.Margin = '0,6,0,0'
        [void]$stack.Children.Add($body)
    }
    if ($Extra) { $Extra.Margin = '0,8,0,0'; [void]$stack.Children.Add($Extra) }
    $made = @()
    if (@($Buttons).Count) {
        $row = New-Object System.Windows.Controls.WrapPanel
        $row.Margin = '0,10,0,0'
        foreach ($spec in $Buttons) {
            $b = New-Object System.Windows.Controls.Button
            $b.Style = $Window.FindResource('PlainButton')
            $label = $spec.Text
            if ($spec.Tags) { $label = '{0}  [{1}]' -f $spec.Text, ($spec.Tags -join '] [') }
            $b.Content = $label
            $b.Margin = '0,0,8,4'
            $b.IsEnabled = $spec.Enabled -ne $false
            $b.Tag = $spec.Tag
            [System.Windows.Automation.AutomationProperties]::SetName($b, ('{0}: {1}' -f $spec.Text, $Title))
            [void]$row.Children.Add($b)
            $made += $b
        }
        [void]$stack.Children.Add($row)
    }
    $card.Child = $stack
    [void]$Panel.Children.Add($card)
    return $made
}

function Start-AfGuiPrinterFix {
    # A printer button: the plan for its fix, then the dialog and the background run.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State, [Parameter(Mandatory)] $Window, [Parameter(Mandatory)] [hashtable] $Spec)

    $show = { param($Text) if ($State.Settings.ShowSensitive) { [string]$Text } else { Protect-AfText -Redactor $State.Redactor -Text ([string]$Text) } }
    $params = @{ Key = $Spec.Key; Check = $State.PrintCheck; Settings = $State.Settings; OutputRoot = $State.OutputRoot; Show = $show }
    foreach ($k in 'Printer', 'Group', 'Keep', 'Driver', 'Path') { if ($Spec.ContainsKey($k)) { $params[$k] = $Spec[$k] } }
    $plan = Get-AfGuiPrinterFixPlan @params
    [void](Start-AfGuiTask -Ui $Ui -State $State -Window $Window -Plan $plan)
}

function Show-AfGuiPrintersPage {
    # The printer check as cards, each with the console's fixes as buttons: printers,
    # the Print Spooler, then adding and (Technician) removing printers and drivers.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State, [Parameter(Mandatory)] $Window)

    $panel = $Ui.PrintHost
    $panel.Children.Clear()
    $admin = [bool]$State.IsAdmin
    $tech = $State.Settings.Mode -eq 'Technician'
    if ($admin) { $Ui.PrintAdminNote.Visibility = 'Collapsed' } else { $Ui.PrintAdminNote.Visibility = 'Visible' }
    $check = $State.PrintCheck
    if (-not $check) { return }
    $show = { param($Text) if ($State.Settings.ShowSensitive) { [string]$Text } else { Protect-AfText -Redactor $State.Redactor -Text ([string]$Text) } }
    $heading = { param($Text) $h = New-AfGuiText -Text $Text -Brush 'TextBrush' -Size 16 -SemiBold; $h.Margin = '0,16,0,6'; [void]$panel.Children.Add($h) }
    $buttons = New-Object System.Collections.Generic.List[object]
    $btn = { param($Text, $Key, $Extra) $tag = @{ Key = $Key }; if ($Extra) { foreach ($k in $Extra.Keys) { $tag[$k] = $Extra[$k] } }
        $tags = @(); if ($script:AfGuiPrinterAdminKeys -contains $Key) { $tags += 'ADMIN' }
        @{ Text = $Text; Tag = $tag; Tags = $tags; Enabled = ($admin -or $script:AfGuiPrinterAdminKeys -notcontains $Key) } }
    $add = { param($Made) foreach ($b in @($Made)) { $buttons.Add($b) } }
    $yesNo = @{ $true = 'Yes'; $false = 'No' }

    # What the check found, as the console lists it.
    $spool = '{0} file(s), {1}' -f $check.SpoolFileCount, (Format-AfSize $check.SpoolBytes)
    if ($check.SpoolReadable -eq $false) { $spool = 'could not check (needs administrator)' }
    $summary = @(
        ('Print Spooler: {0}, starts {1}. Restarts by itself after a crash: {2}.' -f $check.SpoolerState, $check.StartMode, $yesNo[[bool]$check.RecoveryRestarts])
        ('Last 7 days: {0} spooler crash(es), {1} PrintService error(s). Spool folder: {2}.' -f $check.Crashes, $check.PrintErrors, $spool)
        ('Windows picks the default printer: {0}.' -f $yesNo[[bool]$check.WindowsManagesDefault])
    ) -join [Environment]::NewLine
    [void]$panel.Children.Add((New-AfGuiText -Text $summary -Brush 'MutedBrush' -Wrap))

    & $heading 'What we suggest'
    foreach ($s in @(Get-AfPrinterSuggestion -Check $check -Mode $State.Settings.Mode)) {
        $tag = 'INFO'
        if ($s.Key -ne '-') { $tag = 'WARN' }
        $row = New-Object System.Windows.Controls.DockPanel
        $row.Margin = '0,2'
        $chip = New-AfGuiChip -Word $tag -TagKey $tag -Glyph (Get-AfGuiTagGlyph $tag)
        [System.Windows.Controls.DockPanel]::SetDock($chip, 'Left')
        [void]$row.Children.Add($chip)
        [void]$row.Children.Add((New-AfGuiText -Text (& $show $s.Text) -Brush 'TextBrush' -Wrap))
        [void]$panel.Children.Add($row)
    }

    & $heading 'Printers'
    if (-not (ConvertTo-AfGuiArray $check.Printers).Count) { [void]$panel.Children.Add((New-AfGuiText -Text 'No printers are installed.' -Brush 'MutedBrush')) }
    foreach ($p in $check.Printers) {
        $tags = @()
        if ($p.Default) { $tags += 'DEFAULT' }
        if ($p.Offline) { $tags += 'OFFLINE' }
        $text = 'Status: {0}. Port: {1}. Jobs waiting: {2}' -f $p.Status, $p.PortKind, $p.Jobs
        if ($null -ne $p.OldestMinutes) { $text += ', the oldest {0} min' -f $p.OldestMinutes }
        $text += '. Driver: {0}.' -f $p.Driver
        $specs = @(& $btn 'Print a test page' 'T' @{ Printer = $p })
        if ($p.Offline) { $specs += & $btn 'Online again' 'O' @{ Printer = $p } }
        if ($p.Jobs -gt 0) { $specs += & $btn 'Cancel its jobs' 'J' @{ Printer = $p } }
        if (-not $p.Default) { $specs += & $btn 'Make default' 'D' @{ Printer = $p } }
        if ($tech) { $specs += & $btn 'Remove' 'M' @{ Printer = $p } }
        & $add (New-AfGuiButtonCard -Panel $panel -Window $Window -Tags $tags -Title (& $show $p.Name) -Text $text -Buttons $specs)
    }
    foreach ($g in @($check.PossibleDuplicates | Where-Object { $_ })) {
        $text = 'They may be the same printer at different addresses. Print a test page on each and remove the one that fails (Technician mode).'
        [void](New-AfGuiButtonCard -Panel $panel -Window $Window -Tags @('WARN') -Title ('Possibly installed twice: {0}' -f (($g.Names | ForEach-Object { & $show $_ }) -join ', ')) -Text $text)
    }
    foreach ($g in @($check.Duplicates | Where-Object { $_ })) {
        $title = 'Installed {0} times: {1}' -f @($g.Names).Count, (($g.Names | ForEach-Object { & $show $_ }) -join ', ')
        if (-not $tech) {
            [void](New-AfGuiButtonCard -Panel $panel -Window $Window -Tags @('WARN') -Title $title -Text 'Remove the extra copies in Settings > Printers, or switch to Technician mode in Settings.')
            continue
        }
        $combo = New-Object System.Windows.Controls.ComboBox
        $combo.MinWidth = 260
        $combo.HorizontalAlignment = 'Left'
        foreach ($n in $g.Names) {
            $ci = New-Object System.Windows.Controls.ComboBoxItem
            $ci.Content = & $show $n
            $ci.Tag = [string]$n
            [void]$combo.Items.Add($ci)
            if ($n -eq $g.Keep) { $combo.SelectedItem = $ci }
        }
        [System.Windows.Automation.AutomationProperties]::SetName($combo, 'Copy to keep')
        $made = @(New-AfGuiButtonCard -Panel $panel -Window $Window -Tags @('WARN') -Title $title -Text 'Pick the copy to keep (the suggested one is picked). The others are removed; drivers stay.' `
                -Extra $combo -Buttons @(& $btn 'Remove the other copies' 'P' @{ Group = $g; Combo = $combo }))
        & $add $made
    }

    & $heading 'Print Spooler'
    $specs = @((& $btn 'Restart the spooler' 'R'), (& $btn 'Clear all print jobs' 'C'))
    if ($check.StartMode -ne 'Auto') { $specs += & $btn 'Start Automatic' 'S' }
    if ($tech) { $specs += & $btn 'Restart after a crash (recovery)' 'V' }
    $text = 'Restart it when printing is stuck. Clear all print jobs deletes every waiting job on every printer and asks twice.'
    & $add (New-AfGuiButtonCard -Panel $panel -Window $Window -Tags @('CHG') -Title ('Print Spooler: {0}' -f $check.SpoolerState) -Text $text -Buttons $specs)

    & $heading 'Add or remove printers'
    & $add (New-AfGuiButtonCard -Panel $panel -Window $Window -Tags @('CHG') -Title 'Add a printer' -Text 'Windows'' own wizard works on any PC. Find in the domain lists printers your domain shares; it reads only.' `
            -Buttons @((& $btn 'Open the Windows wizard' 'W'), @{ Text = 'Find in the domain'; Tag = @{ List = 'Domain' } }))
    $box = New-Object System.Windows.Controls.TextBox
    $box.MinWidth = 320
    $box.HorizontalAlignment = 'Left'
    $box.Padding = '6,4'
    [System.Windows.Automation.AutomationProperties]::SetName($box, 'Shared printer, as \\server\printer')
    # A wrong path gets a message right under the box (and a slow red tint), not just the status bar.
    $boxError = New-AfGuiText -Text '' -Brush 'Tag_FAIL_Fg' -Wrap
    $boxError.Margin = '0,6,0,0'
    $boxError.Visibility = 'Collapsed'
    $boxStack = New-Object System.Windows.Controls.StackPanel
    [void]$boxStack.Children.Add($box)
    [void]$boxStack.Children.Add($boxError)
    $box.Add_TextChanged({ $boxError.Visibility = 'Collapsed' }.GetNewClosure())
    & $add (New-AfGuiButtonCard -Panel $panel -Window $Window -Tags @('CHG') -Title 'Connect by name' -Text 'Type the shared printer as \\server\printer. The driver comes from the print server, never the internet.' `
            -Extra $boxStack -Buttons @(& $btn 'Connect' 'N' @{ Box = $box; BoxError = $boxError }))
    foreach ($f in @($State.PrintShared | Where-Object { $_ })) {
        & $add (New-AfGuiButtonCard -Panel $panel -Window $Window -Title (& $show $f.Path) -Text (& $show ('Name: {0}. Location: {1}. Driver: {2}.' -f $f.Name, $f.Location, $f.Driver)) `
                -Buttons @(& $btn 'Connect' 'N' @{ Path = $f.Path }))
    }
    if ($tech) {
        & $add (New-AfGuiButtonCard -Panel $panel -Window $Window -Tags @('ADMIN', 'CHG') -Title 'Unused printer drivers' -Text 'Lists drivers no printer uses; built-in drivers are never listed. Removing one offers a restore point first.' `
                -Buttons @(@{ Text = 'Find unused drivers'; Tag = @{ List = 'Drivers' } }))
        foreach ($d in @($State.PrintDrivers | Where-Object { $_ })) {
            & $add (New-AfGuiButtonCard -Panel $panel -Window $Window -Title $d -Text 'No printer uses this driver.' -Buttons @(& $btn 'Remove this driver' 'U' @{ Driver = $d }))
        }
    }

    # Every button: a list (read-only, no dialog) or a fix. Runs while Start-AfGui is on
    # the stack, so $Ui, $State and $Window are its own.
    foreach ($b in $buttons) {
        $b.Add_Click({
                $spec = @{} + $this.Tag
                if ($spec.List) {
                    $plan = Get-AfGuiPrinterListPlan -List $spec.List -Check $State.PrintCheck
                    [void](Start-AfGuiTask -Ui $Ui -State $State -Window $Window -Plan $plan)
                    return
                }
                if ($spec.Combo) { $spec.Keep = [string]$spec.Combo.SelectedItem.Tag; $spec.Remove('Combo') }
                if ($spec.Box) {
                    $typed = $spec.Box
                    $spec.Path = ([string]$typed.Text).Trim()
                    $spec.Remove('Box')
                    if ($spec.Path -notmatch '^\\\\[^\\\s]+\\[^\\]+$') {
                        $msg = 'That is not a \\server\printer path, so nothing was started. Example: \\printsrv\Front Desk'
                        if (-not $spec.Path) { $msg = 'Type the shared printer first, as \\server\printer. Example: \\printsrv\Front Desk' }
                        if ($spec.BoxError) { $spec.BoxError.Text = $msg; $spec.BoxError.Visibility = 'Visible' }
                        Show-AfGuiFieldError -Box $typed -Dark ($State.Base -eq 'Dark')
                        $State.Note = $msg
                        Update-AfGuiChrome -Ui $Ui -State $State
                        [void]$typed.Focus()
                        return
                    }
                }
                $spec.Remove('BoxError')
                Start-AfGuiPrinterFix -Ui $Ui -State $State -Window $Window -Spec $spec
            })
    }
}

function Show-AfGuiFindingsRun {
    # One saved scan: summary lines, then a card per finding that opens to its details.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State, [Parameter(Mandatory)] $Window, [Parameter(Mandatory)] $Run)

    $State.FindingsRun = $Run
    $Ui.FindingsList.Children.Clear()
    $Ui.FindingsOpen.IsEnabled = [bool]($Run.Html -and (Test-Path -LiteralPath $Run.Html))
    try { $model = Read-AfReportModel -Path $Run.Path }
    catch { $Ui.FindingsSummary.Text = ('This scan file cannot be read: {0}.' -f $_.Exception.Message); return }
    $Ui.FindingsSummary.Text = (@(Get-AfReportSummaryLines -Model $model) -join [Environment]::NewLine)
    if (@($model.findings).Count -eq 0) {
        [void]$Ui.FindingsList.Children.Add((New-AfGuiText -Text 'Nothing matched a known problem signature.' -Brush 'TextBrush'))
        return
    }
    foreach ($f in @($model.findings)) {
        $tag = $script:AfGuiSeverityTag[[string]$f.severity]
        if (-not $tag) { $tag = 'INFO' }
        $card = New-Object System.Windows.Controls.Border
        $card.Style = $Window.FindResource('Card')
        $exp = New-Object System.Windows.Controls.Expander
        $exp.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'TextBrush')
        $head = New-Object System.Windows.Controls.StackPanel
        $head.Orientation = 'Horizontal'
        [void]$head.Children.Add((New-AfGuiChip -Word ([string]$f.severity).ToUpperInvariant() -TagKey $tag -Glyph (Get-AfGuiTagGlyph $tag)))
        [void]$head.Children.Add((New-AfGuiText -Text ('{0} ({1})' -f $f.title, $f.count) -Brush 'TextBrush' -SemiBold -Wrap))
        $exp.Header = $head
        $body = New-AfGuiText -Text ((@(Get-AfFindingLines -Finding $f -Evidence) | ForEach-Object { $_.TrimStart() }) -join [Environment]::NewLine).Trim() -Brush 'TextBrush' -Wrap
        $body.Margin = '0,8,0,0'
        $exp.Content = $body
        [System.Windows.Automation.AutomationProperties]::SetName($exp, ('{0}: {1}, {2} entries' -f $f.severity, $f.title, $f.count))
        $card.Child = $exp
        [void]$Ui.FindingsList.Children.Add($card)
    }
}

function Show-AfGuiFindingsPage {
    # The newest saved scans as choices; the newest one is shown.
    [CmdletBinding()]
    param([Parameter(Mandatory)] [hashtable] $Ui, [Parameter(Mandatory)] [hashtable] $State, [Parameter(Mandatory)] $Window)

    # A drop-down, newest first: the summary and findings stay near the top of the page.
    $Ui.FindingsRuns.Items.Clear()
    $Ui.FindingsList.Children.Clear()
    $runs = @(Get-AfReportRun -OutputRoot $State.OutputRoot -Count 9)
    if ($runs.Count -eq 0) {
        $Ui.FindingsRuns.IsEnabled = $false
        $Ui.FindingsSummary.Text = 'No saved scan yet. Run a scan first.'
        $Ui.FindingsOpen.IsEnabled = $false
        return
    }
    $Ui.FindingsRuns.IsEnabled = $true
    foreach ($run in $runs) {
        $item = New-Object System.Windows.Controls.ComboBoxItem
        $model = $null
        try { $model = Read-AfReportModel -Path $run.Path } catch { Write-Verbose $_.Exception.Message }
        $item.Content = Get-AfReportRunLabel -Run $run -Model $model
        $item.Tag = $run
        [void]$Ui.FindingsRuns.Items.Add($item)
    }
    # Selecting before the handler is added shows the newest once, below, not twice.
    $Ui.FindingsRuns.SelectedIndex = 0
    if (-not $State.FindingsPickHooked) {
        $State.FindingsPickHooked = $true
        $Ui.FindingsRuns.Add_SelectionChanged({
                if ($this.SelectedItem) { Show-AfGuiFindingsRun -Ui $Ui -State $State -Window $Window -Run $this.SelectedItem.Tag }
            })
    }
    Show-AfGuiFindingsRun -Ui $Ui -State $State -Window $Window -Run $runs[0]
}

function Get-AfGuiSplashPlan {
    # Which splash cards to show and for how long (ms). Branded: Herd of Helpers, then
    # Auto-Fixer. Plain: Auto-Fixer only. 3.5 s in all, like the console splash.
    [CmdletBinding()]
    param([bool] $Plain)

    # The Auto-Fixer card shows the AUTO-FIXER wordmark for the look (see Get-AfGuiWordmark).
    $autoFixer = [pscustomobject]@{ Art = $null; Wordmark = $true; Title = 'Auto-Fixer'; Line = 'PC check and repair for Windows 10 and 11'; Ms = 2000 }
    if ($Plain) { $autoFixer.Ms = 3500; return @($autoFixer) }
    $herd = [pscustomobject]@{ Art = 'splash-herd'; Wordmark = $false; Title = 'Herd of Helpers'; Line = 'presents'; Ms = 1500 }
    return @($herd, $autoFixer)
}

function Restore-AfGuiWindow {
    # AutoFix-GUI.bat starts PowerShell minimized, and Windows hands that "minimized" to the
    # first window the process shows. Bring the window back to normal size and to the front.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Window)

    if ([string]$Window.WindowState -eq 'Minimized') { $Window.WindowState = 'Normal' }
    [void]$Window.Activate()
}

function Show-AfGuiSplash {
    # Borderless start card. Any key or click skips it. Art\splash-*.png shows when TEAM
    # Creative's art is added; until then the card is text only.
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Resources, [bool] $Plain, [string] $Version, [string] $Base = 'Light')

    $cards = @(Get-AfGuiSplashPlan -Plain $Plain)
    $wordmark = Get-AfGuiWordmark -Plain $Plain -Base $Base
    $splash = New-Object System.Windows.Window
    $splash.Resources = $Resources
    $splash.WindowStyle = 'None'
    $splash.ResizeMode = 'NoResize'
    $splash.ShowInTaskbar = $false
    $splash.Topmost = $true
    $splash.Width = 560; $splash.Height = 320
    $splash.WindowStartupLocation = 'CenterScreen'
    $splash.FontFamily = New-Object System.Windows.Media.FontFamily 'Segoe UI Variable Text, Segoe UI'
    $splash.SetResourceReference([System.Windows.Window]::BackgroundProperty, 'CardBrush')
    $splash.SetResourceReference([System.Windows.Window]::BorderBrushProperty, 'AccentOnSurfaceBrush')
    $splash.BorderThickness = 1
    [System.Windows.Automation.AutomationProperties]::SetName($splash, 'Auto-Fixer is starting')

    $stack = New-Object System.Windows.Controls.StackPanel
    $stack.VerticalAlignment = 'Center'
    $stack.HorizontalAlignment = 'Center'
    $art = New-Object System.Windows.Controls.Image
    $art.MaxWidth = 480; $art.MaxHeight = 180; $art.Margin = '0,0,0,12'
    $title = New-AfGuiText -Text '' -Brush 'TextBrush' -Size 40 -SemiBold
    $title.HorizontalAlignment = 'Center'
    $line = New-AfGuiText -Text '' -Brush 'MutedBrush' -Size 16
    $line.HorizontalAlignment = 'Center'
    $bar = New-Object System.Windows.Controls.ProgressBar
    $bar.IsIndeterminate = $true; $bar.Height = 4; $bar.Width = 220; $bar.Margin = '0,24,0,8'; $bar.BorderThickness = 0
    $bar.SetResourceReference([System.Windows.Controls.ProgressBar]::ForegroundProperty, 'AccentBrush')
    $bar.SetResourceReference([System.Windows.Controls.ProgressBar]::BackgroundProperty, 'ProgressTrackBrush')
    $foot = New-AfGuiText -Text ('Version {0}   -   press any key to skip' -f $Version) -Brush 'MutedBrush' -Size 12
    $foot.HorizontalAlignment = 'Center'
    foreach ($c in $art, $title, $line, $bar, $foot) { [void]$stack.Children.Add($c) }
    $splash.Content = $stack

    $index = @{ Value = -1 }
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $next = {
        $index.Value = $index.Value + 1
        if ($index.Value -ge $cards.Count) { $timer.Stop(); $splash.Close(); return }
        $card = $cards[$index.Value]
        $title.Text = $card.Title
        $line.Text = $card.Line
        $file = $null
        if ($card.Art) { $file = Get-AfGuiSplashArt -Name $card.Art -Base $Base }
        if ($card.Wordmark) { $file = $wordmark }
        # The wordmark already says AUTO-FIXER, so the text title steps aside for it.
        $title.Visibility = 'Visible'
        $line.Visibility = 'Visible'
        if ((Set-AfGuiArt -Image $art -File $file) -and $card.Wordmark) { $title.Visibility = 'Collapsed' }
        $timer.Interval = [TimeSpan]::FromMilliseconds($card.Ms)
    }
    $timer.Add_Tick($next)
    $skip = { $timer.Stop(); $splash.Close() }
    $splash.Add_KeyDown($skip)
    $splash.Add_MouseDown($skip)
    & $next
    $timer.Start()
    $splash.Add_ContentRendered({ Restore-AfGuiWindow -Window $splash })
    [void]$splash.ShowDialog()
}

function Test-AfGuiLoad {
    <#
    .SYNOPSIS
        Loads the window files without showing anything and returns one line per problem
        (none = good). Used by AutoFix-GUI.bat in CI and by the Pester tests.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $why = Test-AfGuiSupported
    if ($why) { return $why }
    @(Test-AfGuiMenu)
    try {
        $parts = New-AfGuiWindow
        $window = $parts.Window
        foreach ($n in $script:AfGuiNames) { if (-not $parts.Ui[$n]) { "MainWindow.xaml has no element named '$n'." } }
        foreach ($style in 'Tile', 'AccentButton', 'PlainButton', 'Card', 'RailItem') {
            if (-not $window.TryFindResource($style)) { "MainWindow.xaml has no '$style' style." }
        }
        $data = Read-AfThemeFile
        foreach ($p in (Get-AfThemePalette -Base Light -ThemeData $data), (Get-AfThemePalette -Base Dark -ThemeData $data), (Get-AfThemePalette -HighContrast -ThemeData $data)) {
            foreach ($v in @($p.Colors.Values) + @($p.Groups.Values | ForEach-Object { $_.Fg; $_.Bg }) + @($p.Tags.Values | ForEach-Object { $_.Fg; $_.Bg })) {
                try { [void](ConvertTo-AfBrush $v) } catch { "Colour '$v' ($($p.Base)) is not a brush: $($_.Exception.Message)" }
            }
        }
        # Put the theme into the window the way Start-AfGui does, so WPF itself checks
        # every brush (a wrapped brush fails here, as it would on a real PC).
        foreach ($setting in 'Light', 'Dark') {
            $state = @{ Settings = [pscustomobject]@{ Theme = $setting }; ThemeData = $data; ThemeSignature = '' }
            try {
                [void](Update-AfGuiTheme -Window $window -State $state -Force)
                if (-not ($window.Background -is [System.Windows.Media.Brush])) { "The $setting theme did not give the window a background brush." }
            }
            catch { 'The {0} theme could not be applied: {1}' -f $setting, $_.Exception.Message }
        }
        $window.Close()
    }
    catch { 'The window did not load: {0}' -f $_.Exception.Message }
}

function Start-AfGui {
    <#
    .SYNOPSIS
        Opens the Auto-Fixer window. Uses the same settings.json and engine as the console
        menu. Runs the scan, the findings viewer, Repair Windows files and Clean up; the
        other tasks stay in AutoFix.bat for now.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $SettingsPath,
        [Parameter(Mandatory)] [string] $OutputRoot,
        [ValidateRange(1, 90)] [int] $Days = 14,
        # The Plain look for this run only, like the console's -Plain.
        [switch] $Plain
    )

    $why = Test-AfGuiSupported
    if ($why) { throw $why }
    # Before any window exists, so the taskbar button takes the window's own icon.
    Set-AfGuiAppId
    $parts = New-AfGuiWindow
    $window = $parts.Window
    $ui = $parts.Ui
    $window.TaskbarItemInfo = New-Object System.Windows.Shell.TaskbarItemInfo
    Enable-AfGuiActivityCopy -List $ui.ScanActivity
    Enable-AfGuiActivityCopy -List $ui.TaskActivity

    $state = @{
        Settings = (Read-AfSettings -Path $SettingsPath); SettingsPath = $SettingsPath; OutputRoot = $OutputRoot; Days = $Days
        ForcePlain = $Plain.IsPresent; ThemeData = (Read-AfThemeFile); ThemeSignature = ''; Base = 'Light'
        Menu = (Read-AfGuiMenu); Redactor = (New-AfRedactor); IsAdmin = (Test-AfIsAdmin)
        RailLabels = (New-Object System.Collections.Generic.List[object]); Page = ''; Syncing = $false; Loading = $false
        Scan = $null; Note = $null; LastHtml = $null; Narrow = $false; FirstRunStyle = 'Branded'
        Task = $null; TaskBackPage = 'PageHome'; CleanItems = $null; FindingsRun = $null
        PrintCheck = $null; PrintStale = $true; PrintLast = $null; PrintDrivers = $null; PrintShared = $null
    }
    [void](Update-AfGuiTheme -Window $window -State $state -Force)

    # Left bar: Home, every tile, then Settings and About at the bottom.
    $homeItem = [pscustomobject]@{ id = 'home'; label = '&Home'; icon = 'E80F'; group = 'app'; tags = @(); action = 'home'; description = 'All tasks.' }
    [void]$ui.Rail.Items.Add((New-AfGuiRailItem -Item $homeItem -State $state))
    foreach ($item in $state.Menu.Tiles) {
        [void]$ui.Rail.Items.Add((New-AfGuiRailItem -Item $item -State $state))
        $tile = New-AfGuiTile -Item $item -Window $window
        $tile.Add_Click({ Invoke-AfGuiItem -Ui $ui -State $state -Item $this.Tag })
        [void]$ui.TileHost.Children.Add($tile)
    }
    foreach ($item in $state.Menu.Footer) { [void]$ui.RailFooter.Items.Add((New-AfGuiRailItem -Item $item -State $state)) }
    $state.AllItems = @($homeItem) + @($state.Menu.Tiles) + @($state.Menu.Footer)

    $onRail = {
        # $this is the list that changed.
        if ($state.Syncing -or -not $this.SelectedItem) { return }
        Invoke-AfGuiItem -Ui $ui -State $state -Item $this.SelectedItem.Tag
    }
    $ui.Rail.Add_SelectionChanged($onRail)
    $ui.RailFooter.Add_SelectionChanged($onRail)
    # Clicking the item that is already selected (for example Printers after a printer task
    # finished) raises no SelectionChanged, so it would do nothing. Remember on mouse down
    # whether the item was already selected; on mouse up, open it again like Back does.
    $onRailDown = {
        param($s, $e)
        $state.RailReclick = $null
        $hit = [System.Windows.Controls.ItemsControl]::ContainerFromElement($s, $e.OriginalSource)
        if ($hit -and $hit.IsSelected) { $state.RailReclick = $hit }
    }
    $onRailUp = {
        param($s, $e)
        $hit = [System.Windows.Controls.ItemsControl]::ContainerFromElement($s, $e.OriginalSource)
        $again = $state.RailReclick
        $state.RailReclick = $null
        if ($again -and $hit -eq $again) { Invoke-AfGuiItem -Ui $ui -State $state -Item $again.Tag }
    }
    # Enter on the selected item does the same from the keyboard.
    $onRailKey = {
        param($s, $e)
        if ($e.Key -eq 'Return' -and $s.SelectedItem) { $e.Handled = $true; Invoke-AfGuiItem -Ui $ui -State $state -Item $s.SelectedItem.Tag }
    }
    foreach ($list in $ui.Rail, $ui.RailFooter) {
        $list.Add_PreviewMouseLeftButtonDown($onRailDown)
        $list.Add_PreviewMouseLeftButtonUp($onRailUp)
        $list.Add_KeyDown($onRailKey)
    }

    # Mouse wheel over the Activity box scrolls the box first, then the page once the box hits its end.
    $ui.ScanActivity.Add_PreviewMouseWheel({ param($s, $e) Step-AfGuiScrollChain -Inner $s -Outer $ui.PageScroll -WheelArgs $e })

    # About: the same facts as the console About page.
    $about = @(
        @('Auto-Fixer', ('Version {0}' -f $script:AfVersion)),
        @('Publisher', 'raven575'),
        @('Written by', $script:AfCreditsLine),
        @('License', 'MIT License, Copyright (c) 2026 raven575'),
        @('Project', $script:AfProjectUrl),
        @('Privacy', 'No telemetry. Logs stay on this PC unless you share them.')
    )
    foreach ($pair in $about) {
        [void]$ui.AboutHost.Children.Add((New-AfGuiText -Text $pair[0] -Brush 'MutedBrush' -Size 12))
        $v = New-AfGuiText -Text $pair[1] -Brush 'TextBrush' -Wrap
        $v.Margin = '0,0,0,10'
        [void]$ui.AboutHost.Children.Add($v)
    }

    # First start: choose the mode. Nothing is saved until a choice is made.
    $finishFirstRun = {
        param([string] $Mode, [bool] $Online = $false)
        $style = 'Branded'
        if ($ui.FirstRunPlain.IsChecked) { $style = 'Plain' }
        Complete-AfGuiFirstRun -Ui $ui -State $state -Mode $Mode -Style $style -Online $Online
    }
    # Picking a look previews it straight away (wordmark in the left bar).
    $ui.FirstRunHerd.Add_Checked({ $state.FirstRunStyle = 'Branded'; Update-AfGuiChrome -Ui $ui -State $state })
    $ui.FirstRunPlain.Add_Checked({ $state.FirstRunStyle = 'Plain'; Update-AfGuiChrome -Ui $ui -State $state })
    $ui.FirstRunStandard.Add_Click({ & $finishFirstRun 'Standard' })
    $ui.FirstRunTechnician.Add_Click({
            $mode = 'Standard'
            $online = $false
            if (Show-AfGuiQuestion -Window $window -Text (Get-AfGuiText 'Technician')) {
                $mode = 'Technician'
                # Same offer as the console: Online stays off unless this is answered Yes.
                $online = [bool](Show-AfGuiQuestion -Window $window -Text (Get-AfGuiText 'TechnicianOnline') -Icon 'Question')
            }
            & $finishFirstRun $mode $online
        })

    # Settings: saved on every change, like the console.
    $ui.ModeStandard.Add_Checked({ if (-not $state.Loading) { $state.Settings.Mode = 'Standard'; Save-AfGuiSettings -Ui $ui -State $state -Window $window } })
    $ui.ModeTechnician.Add_Checked({
            if ($state.Loading) { return }
            if (Show-AfGuiQuestion -Window $window -Text (Get-AfGuiText 'Technician')) {
                $state.Settings.Mode = 'Technician'
                if (-not $state.Settings.Online -and (Show-AfGuiQuestion -Window $window -Text (Get-AfGuiText 'TechnicianOnline') -Icon 'Question')) { $state.Settings.Online = $true }
                Save-AfGuiSettings -Ui $ui -State $state -Window $window
            }
            Sync-AfGuiSettingsPage -Ui $ui -State $state
        })
    $ui.ShowSensitiveBox.Add_Click({ $state.Settings.ShowSensitive = [bool]$ui.ShowSensitiveBox.IsChecked; Save-AfGuiSettings -Ui $ui -State $state -Window $window })
    $ui.SaveSensitiveBox.Add_Click({
            $on = [bool]$ui.SaveSensitiveBox.IsChecked
            if ($on -and -not (Show-AfGuiQuestion -Window $window -Text (Get-AfGuiText 'SaveSensitive'))) { $on = $false }
            $state.Settings.SaveSensitive = $on; Save-AfGuiSettings -Ui $ui -State $state -Window $window; Sync-AfGuiSettingsPage -Ui $ui -State $state
        })
    $ui.OnlineBox.Add_Click({
            $on = [bool]$ui.OnlineBox.IsChecked
            if ($on -and -not (Show-AfGuiQuestion -Window $window -Text (Get-AfGuiText 'Online') -Icon 'Question')) { $on = $false }
            $state.Settings.Online = $on; Save-AfGuiSettings -Ui $ui -State $state -Window $window; Sync-AfGuiSettingsPage -Ui $ui -State $state
        })
    $ui.StyleBranded.Add_Checked({ if (-not $state.Loading) { $state.Settings.Style = 'Branded'; Save-AfGuiSettings -Ui $ui -State $state -Window $window } })
    $ui.StylePlain.Add_Checked({ if (-not $state.Loading) { $state.Settings.Style = 'Plain'; Save-AfGuiSettings -Ui $ui -State $state -Window $window } })
    $ui.ThemeSystem.Add_Checked({ if (-not $state.Loading) { $state.Settings.Theme = 'System'; Save-AfGuiSettings -Ui $ui -State $state -Window $window } })
    $ui.ThemeLight.Add_Checked({ if (-not $state.Loading) { $state.Settings.Theme = 'Light'; Save-AfGuiSettings -Ui $ui -State $state -Window $window } })
    $ui.ThemeDark.Add_Checked({ if (-not $state.Loading) { $state.Settings.Theme = 'Dark'; Save-AfGuiSettings -Ui $ui -State $state -Window $window } })

    # Scan.
    $state.ScanTimer = New-Object System.Windows.Threading.DispatcherTimer
    $state.ScanTimer.Interval = [TimeSpan]::FromMilliseconds(200)
    $state.ScanTimer.Add_Tick({
            # An error here must not close the window: say so in Activity and let the user carry on.
            try { Update-AfGuiScan -Ui $ui -State $state -Window $window }
            catch { Stop-AfGuiTickError -Ui $ui -State $state -Window $window -Which 'Scan' -ErrorRecord $_ }
        })
    $ui.ScanStart.Add_Click({ Start-AfGuiScan -Ui $ui -State $state -Window $window })
    $ui.ScanOpenReport.Add_Click({ if ($state.LastHtml -and (Test-Path -LiteralPath $state.LastHtml)) { Invoke-Item -LiteralPath $state.LastHtml } })
    $ui.ScanViewFindings.Add_Click({ Invoke-AfGuiItem -Ui $ui -State $state -Item @($state.AllItems | Where-Object { $_.action -eq 'findings' })[0] })
    $ui.FindingsOpen.Add_Click({ if ($state.FindingsRun -and (Test-Path -LiteralPath $state.FindingsRun.Html)) { Invoke-Item -LiteralPath $state.FindingsRun.Html } })

    # Change tasks (Repair Windows files, Clean up): each asks first, then runs in the background.
    $state.TaskTimer = New-Object System.Windows.Threading.DispatcherTimer
    $state.TaskTimer.Interval = [TimeSpan]::FromMilliseconds(250)
    $state.TaskTimer.Add_Tick({
            try { Update-AfGuiTask -Ui $ui -State $state -Window $window }
            catch { Stop-AfGuiTickError -Ui $ui -State $state -Window $window -Which 'Task' -ErrorRecord $_ }
        })
    $ui.PrintCheck.Add_Click({ [void](Start-AfGuiTask -Ui $ui -State $state -Window $window -Plan (Get-AfGuiPrinterCheckPlan)) })
    $ui.CleanMeasure.Add_Click({ [void](Start-AfGuiTask -Ui $ui -State $state -Window $window -Plan (Get-AfGuiMeasurePlan)) })
    $ui.CleanRun.Add_Click({
            $plan = Get-AfGuiCleanPlan -Items @($state.CleanItems) -Settings $state.Settings -OutputRoot $state.OutputRoot
            if (@($plan.Arguments['Chosen']).Count -gt 0) { [void](Start-AfGuiTask -Ui $ui -State $state -Window $window -Plan $plan) }
        })
    $ui.TaskStop.Add_Click({ Request-AfGuiTaskStop -Ui $ui -State $state -Window $window })
    $ui.TaskBack.Add_Click({
            $id = @{ PageCleanup = 'cleanup'; PagePrinters = 'printers'; PageHome = 'home' }[[string]$state.TaskBackPage]
            if (-not $id) { $id = 'repair' }
            Invoke-AfGuiItem -Ui $ui -State $state -Item @($state.AllItems | Where-Object { $_.id -eq $id })[0]
        })

    # Follow Windows: checks the light/dark mode, accent colour and high contrast every
    # 1.5 s on the window's own thread and recolours when one changes.
    $themeTimer = New-Object System.Windows.Threading.DispatcherTimer
    $themeTimer.Interval = [TimeSpan]::FromMilliseconds(1500)
    # A theme change also swaps the black/white Plain wordmark.
    $themeTimer.Add_Tick({
            try { if (Update-AfGuiTheme -Window $window -State $state) { Update-AfGuiChrome -Ui $ui -State $state } }
            catch { Write-Verbose ('Theme check skipped: {0}' -f $_.Exception.Message) }
        })
    $window.Add_SourceInitialized({ if (Update-AfGuiTheme -Window $window -State $state -Force) { Update-AfGuiChrome -Ui $ui -State $state } })

    # Narrow window: the left bar folds to icons, like Windows Settings.
    $window.Add_SizeChanged({
            $narrow = $window.ActualWidth -lt 760
            if ($narrow -eq $state.Narrow) { return }
            $state.Narrow = $narrow
            $vis = 'Visible'
            if ($narrow) { $ui.RailColumn.Width = New-Object System.Windows.GridLength 60; $vis = 'Collapsed' }
            else { $ui.RailColumn.Width = New-Object System.Windows.GridLength 284 }
            $ui.AppNamePanel.Visibility = $vis
            foreach ($l in $state.RailLabels) { $l.Visibility = $vis }
        })

    # Keys: Alt+letter (or the letter alone on Home, like the console) runs that item; Esc goes Home.
    $window.Add_PreviewKeyDown({
            $e = $args[1]
            if ($state.Page -eq 'PageFirstRun') {
                if ($e.Key -eq 'S' -or $e.SystemKey -eq 'S') { $e.Handled = $true; & $finishFirstRun 'Standard' }
                elseif ($e.Key -eq 'T' -or $e.SystemKey -eq 'T') { $e.Handled = $true; $ui.FirstRunTechnician.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Button]::ClickEvent))) }
                return
            }
            if ($e.Key -eq 'Escape') {
                if ($state.Page -ne 'PageHome') { $e.Handled = $true; Invoke-AfGuiItem -Ui $ui -State $state -Item $homeItem }
                return
            }
            $key = $null
            if ($e.Key -eq 'System') { $key = [string]$e.SystemKey }
            elseif ($state.Page -eq 'PageHome' -and [System.Windows.Input.Keyboard]::Modifiers -eq 'None') { $key = [string]$e.Key }
            if (-not $key -or $key.Length -ne 1) { return }
            foreach ($item in $state.AllItems) {
                if ((Get-AfAccessKey -Label ([string]$item.label)) -eq $key) { $e.Handled = $true; Invoke-AfGuiItem -Ui $ui -State $state -Item $item; return }
            }
        })

    $window.Add_Closing({
            $e = $args[1]
            if ($state.Task) {
                $text = '{0} is still running. Stop it and close Auto-Fixer?' -f $state.Task.Plan.Title
                if (Show-AfGuiQuestion -Window $window -Text ($text + [Environment]::NewLine + 'What it already did stays done. The result is not shown here.')) {
                    # Same stop as the Stop button; Stop() then ends the run and its tool.
                    $state.Task.Sync.StopRequested = $true
                    try { $state.Task.PowerShell.Stop() } catch { Write-Verbose $_.Exception.Message }
                }
                else { $e.Cancel = $true }
                return
            }
            if (-not $state.Scan) { return }
            if (Show-AfGuiQuestion -Window $window -Text ('A scan is still running. Stop it and close Auto-Fixer?' + [Environment]::NewLine + 'Nothing on this PC has been changed.')) {
                try { $state.Scan.PowerShell.Stop() } catch { Write-Verbose $_.Exception.Message }
            }
            else { $e.Cancel = $true }
        })
    $window.Add_Closed({ $themeTimer.Stop(); $state.ScanTimer.Stop(); $state.TaskTimer.Stop() })

    $splashPlain = $state.ForcePlain -or ($state.Settings -and $state.Settings.Style -eq 'Plain')
    # A splash problem must never stop the tool from opening.
    try { Show-AfGuiSplash -Resources $window.Resources -Plain $splashPlain -Version $script:AfVersion -Base $state.Base }
    catch { Write-Verbose ('Splash skipped: {0}' -f $_.Exception.Message) }

    Update-AfGuiChrome -Ui $ui -State $state
    if (-not $state.Settings) {
        Set-AfGuiRailLock -Ui $ui -Locked $true
        Show-AfGuiPage -Ui $ui -State $state -Page 'PageFirstRun' -Title 'Welcome to Auto-Fixer'
    }
    else { Invoke-AfGuiItem -Ui $ui -State $state -Item $homeItem }
    $themeTimer.Start()
    # Timers stop even if the window ends with an error, so none fires on a closed window.
    $window.Add_ContentRendered({ Restore-AfGuiWindow -Window $window })
    try { [void]$window.ShowDialog() }
    finally { $themeTimer.Stop(); $state.ScanTimer.Stop(); $state.TaskTimer.Stop() }
}
