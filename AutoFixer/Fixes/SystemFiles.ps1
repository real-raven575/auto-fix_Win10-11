# SFC and DISM repairs, ported from raven575's SFC + DISM Repair Tool v1.1
# (reference/sfc-dism-v1.1). Changes from v1.1, measured against the project rules:
#   - logs stay on this PC, under the run folder, and go through the redactor
#   - no computer or user name in logs, log file names or the history file
#   - RestoreHealth uses Windows Update only with the Online switch on, and says so first
#   - a restore point is offered before the first step that changes the PC
#   - the stall watchdog asks before it stops a step; it never stops one on its own
#   - taskkill.exe and shutdown.exe are called by their full path
#   - a step that changes the PC never starts from one stray key

$script:AfRepairSteps = [ordered]@{
    CHECK   = @{ Letter = 'K'; Name = 'DISM CheckHealth'; Menu = 'DISM Chec&kHealth'; Exe = 'dism.exe'; Args = '/Online /Cleanup-Image /CheckHealth'; DefaultMin = 1; Changes = $false
        What = 'Reads whether Windows has already marked its component store as damaged.' }
    SCAN    = @{ Letter = 'N'; Name = 'DISM ScanHealth'; Menu = 'DISM Sca&nHealth'; Exe = 'dism.exe'; Args = '/Online /Cleanup-Image /ScanHealth'; DefaultMin = 10; Changes = $false
        What = 'Checks the whole component store for damage. Reads only.' }
    SFC     = @{ Letter = 'S'; Name = 'SFC scan'; Menu = '&SFC scan'; Exe = 'sfc.exe'; Args = '/scannow'; DefaultMin = 15; Changes = $true
        What = 'Checks every protected Windows file and replaces damaged ones with clean copies.' }
    RESTORE = @{ Letter = 'R'; Name = 'DISM RestoreHealth'; Menu = 'DISM &RestoreHealth'; Exe = 'dism.exe'; Args = '/Online /Cleanup-Image /RestoreHealth'; DefaultMin = 20; Changes = $true
        What = 'Repairs the component store that SFC copies its clean files from.' }
    CLEANUP = @{ Letter = 'C'; Name = 'DISM ComponentCleanup'; Menu = 'DISM Component&Cleanup'; Exe = 'dism.exe'; Args = '/Online /Cleanup-Image /StartComponentCleanup'; DefaultMin = 15; Changes = $true
        What = 'Removes older, replaced versions of Windows components to free space. They cannot be brought back.' }
}
$script:AfRunAll = @('SFC', 'CHECK', 'SCAN', 'RESTORE', 'CLEANUP', 'SFC')
$script:AfStallMinutes = 10
$script:AfHistoryRunsToAverage = 5
# Shown before RestoreHealth connects. Windows Update is the only approved destination (raven575, 2026-10-24).
$script:AfWindowsUpdateNotice = 'Connecting to Windows Update (Microsoft) to download clean copies of damaged system files.'

function Get-AfStepFinding {
    <#
    .SYNOPSIS
        Reads what SFC or DISM said. Both can exit 0 and still report damage, so a
        clean exit code alone is not "OK". Returns Tag, Hint, Restart and Settles
        (the steps that make the hint out of date once they finish OK later in the
        same run), or nothing.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Key,
        [AllowEmptyCollection()] [string[]] $Messages = @(),
        $ExitCode = $null
    )

    $text = $Messages -join ' '
    $letter = $script:AfRepairSteps[$Key].Letter
    $finding = { param($Tag, $Restart, $Hint, [string[]] $Settles) [pscustomobject]@{ Tag = $Tag; Restart = $Restart; Hint = $Hint; Settles = $Settles } }
    if ($Key -eq 'SFC') {
        # SFC wraps this over two lines: "...requires reboot to complete.  Restart" / "Windows and run sfc again."
        if ($text -match 'system repair pending|requires (a )?reboot') {
            return (& $finding 'FAILED' $true 'A Windows repair is waiting for a restart. Restart Windows first, then run S again.' @('SFC'))
        }
        if ($text -match 'found corrupt files but was unable to fix') {
            return (& $finding 'ISSUES' $false 'SFC could not fix every damaged file. Next: R (DISM RestoreHealth), then S (SFC) again.' @('RESTORE', 'SFC'))
        }
        if ($text -match 'could not perform the requested operation') {
            return (& $finding 'FAILED' $false 'SFC could not run. Restart Windows and try S again.' @('SFC'))
        }
        if ($text -match 'found corrupt files and successfully repaired') {
            return (& $finding 'OK' $true $null @())
        }
        return $null
    }
    # 0x800F0806 (CBS_E_PENDING): servicing has changes waiting for a restart.
    if ($text -match '0x800f0806' -or $ExitCode -eq -2146498554) {
        return (& $finding 'FAILED' $true ('Windows has changes waiting for a restart (0x800F0806). Restart Windows, then run {0} again.' -f $letter) @($Key))
    }
    if ($ExitCode -eq 87) {
        return (& $finding 'FAILED' $false ('DISM refused the command (error 87). Restart Windows, then run {0} on its own. If it fails again, use Settings > System > Recovery > "Fix problems using Windows Update"; it reinstalls this build and keeps files and apps.' -f $letter) @($Key))
    }
    if ($text -match 'component store cannot be repaired') {
        return (& $finding 'FAILED' $false 'DISM says the component store cannot be repaired here. An in-place repair install of Windows is the usual next step.' @())
    }
    if ($Key -in 'CHECK', 'SCAN' -and $text -match 'component store is repairable') {
        return (& $finding 'ISSUES' $false 'DISM found damage it can repair. Next: R (DISM RestoreHealth), then S (SFC).' @('RESTORE', 'SFC'))
    }
    return $null
}

function Get-AfResultText {
    <#
    .SYNOPSIS
        The one or two sentences of SFC or DISM output worth keeping in the log.
        Both tools wrap long sentences over several lines, so the lines are joined
        back into sentences first; otherwise only the tail of a sentence is kept.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowEmptyCollection()] [string[]] $Messages = @())

    $text = (($Messages | Where-Object { $_ }) -join ' ') -replace '\s+', ' '
    if (-not $text.Trim()) { return '' }
    $sentences = @($text.Trim() -split '(?<=[.!?])\s+' | Where-Object { $_ })
    $wanted = 'Windows Resource Protection|operation completed|component store|repairable|corrupt|Error|pending|restart|reboot|parameter|option is unknown|not recognized'
    $kept = @($sentences | Where-Object { $_ -match $wanted } | Select-Object -Last 2)
    if ($kept.Count -eq 0) { $kept = @($sentences[$sentences.Count - 1]) }
    return ($kept -join ' ')
}

function Select-AfOpenHint {
    <#
    .SYNOPSIS
        Drops "Next step" hints that a later step in the same run already took care
        of. Each hint has Text, After (its step's place in the run) and Settles (step
        keys). A hint is out of date once every step in Settles finished OK after it.
        When RestoreHealth worked but SFC has not run since, only S is left to do.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [AllowEmptyCollection()] [object[]] $Hints = @(),
        [AllowEmptyCollection()] [object[]] $Steps = @()
    )

    $open = New-Object System.Collections.Generic.List[string]
    foreach ($hint in $Hints) {
        $settles = @($hint.Settles | Where-Object { $_ })
        $text = $hint.Text
        if ($settles.Count -gt 0) {
            $okLater = @(for ($k = [int]$hint.After + 1; $k -lt $Steps.Count; $k++) { if ($Steps[$k].Tag -eq 'OK') { $Steps[$k].Key } })
            $left = @($settles | Where-Object { $okLater -notcontains $_ })
            if ($left.Count -eq 0) { continue }
            if ($left.Count -lt $settles.Count -and $left.Count -eq 1 -and $left[0] -eq 'SFC') {
                $text = 'RestoreHealth finished. Next: S (SFC) to check the files again.'
            }
        }
        if (-not $open.Contains($text)) { $open.Add($text) }
    }
    return $open.ToArray()
}

function Test-AfRestartPending {
    <#
    .SYNOPSIS
        Read-only: the two flags Windows sets when servicing or Windows Update is
        waiting for a restart. SFC and DISM often fail until the PC restarts.
        Returns the names of the flags that are set.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param([scriptblock] $KeyExists = { param($Path) Test-Path -LiteralPath $Path })

    $flags = [ordered]@{
        'Windows servicing' = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'
        'Windows Update'    = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
    }
    $set = @(foreach ($name in $flags.Keys) {
        $exists = $false
        try { $exists = [bool](& $KeyExists $flags[$name]) } catch { Write-Verbose ('Could not read {0}.' -f $flags[$name]) }
        if ($exists) { $name }
    })
    return $set
}

function Get-AfSystemToolPath {
    # A 32-bit PowerShell on 64-bit Windows must use Sysnative, or SFC fails to start its service.
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [string] $Name)

    $windows = $env:windir
    if (-not $windows) { $windows = 'C:\Windows' }
    $folder = 'System32'
    if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) { $folder = 'Sysnative' }
    return ('{0}\{1}\{2}' -f $windows.TrimEnd('\'), $folder, $Name)
}

function Get-AfRepairArgumentList {
    # Without the Online switch, RestoreHealth uses only the files already on this PC.
    # A Source (such as wim:E:\sources\install.wim:6) always comes with /LimitAccess.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] [string] $Key,
        [bool] $Online,
        [string] $Source
    )

    $arguments = $script:AfRepairSteps[$Key].Args
    if ($Key -eq 'RESTORE' -and $Source) { return ('{0} /Source:{1} /LimitAccess' -f $arguments, $Source) }
    if ($Key -eq 'RESTORE' -and -not $Online) { $arguments += ' /LimitAccess' }
    return $arguments
}

function Get-AfPercent {
    # SFC prints "Verification 45% complete."  DISM prints "[=====   45.0%   ]" (some locales use 45,0%).
    [CmdletBinding()]
    param([AllowEmptyString()] [string] $Text)

    $found = [regex]::Matches($Text, '(\d{1,3}(?:[.,]\d+)?)\s*%')
    if ($found.Count -eq 0) { return $null }
    $value = [double]::Parse($found[$found.Count - 1].Groups[1].Value.Replace(',', '.'), [Globalization.CultureInfo]::InvariantCulture)
    if ($value -gt 100) { return $null }
    return $value
}

function Get-AfExitText {
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)] [int] $Code)

    $hex = '0x{0:X8}' -f $Code
    switch ($hex) {
        '0x00000000' { return '0 (finished)' }
        '0x00000057' { return '87 (bad parameter)' }
        '0x000002E4' { return '740 (needs administrator rights)' }
        '0x00000BC2' { return '3010 (finished, restart needed)' }
        '0x800F0806' { return "$hex (changes are waiting for a restart)" }
        '0x800F081F' { return "$hex (repair source files could not be found)" }
        '0x800F0906' { return "$hex (could not download repair source files)" }
        '0x800F0915' { return "$hex (repair content not found anywhere, not even on Windows Update)" }
        '0x800F0954' { return "$hex (repair source blocked, often WSUS or Group Policy)" }
    }
    return "$Code ($hex)"
}

function Format-AfSpan {
    param([double] $Seconds)
    if ($Seconds -lt 0) { $Seconds = 0 }
    $span = [TimeSpan]::FromSeconds([math]::Round($Seconds))
    return ('{0:00}:{1:00}:{2:00}' -f [math]::Floor($span.TotalHours), $span.Minutes, $span.Seconds)
}

function Format-AfApprox {
    param([double] $Seconds)
    $minutes = [math]::Max(1, [math]::Round($Seconds / 60))
    if ($minutes -lt 60) { return "~$minutes min" }
    return ('~{0} h {1} min' -f [math]::Floor($minutes / 60), ($minutes % 60))
}

function Get-AfRepairEstimate {
    # The average of the last 5 clean runs on this PC, or the default for the step.
    [CmdletBinding()]
    [OutputType([double])]
    param(
        [Parameter(Mandatory)] [string] $Key,
        [Parameter(Mandatory)] [string] $HistoryPath,
        # For steps outside the SFC and DISM list, such as TRIM or Disk Cleanup.
        [double] $DefaultSeconds = 60
    )

    $default = $DefaultSeconds
    if ($script:AfRepairSteps.Contains($Key)) { $default = [double]($script:AfRepairSteps[$Key].DefaultMin * 60) }
    if (-not (Test-Path -LiteralPath $HistoryPath)) { return $default }
    try {
        $rows = @(Import-Csv -LiteralPath $HistoryPath | Where-Object { $_.Step -eq $Key -and [int]$_.ExitCode -eq 0 })
        if ($rows.Count -eq 0) { return $default }
        $recent = $rows | Select-Object -Last $script:AfHistoryRunsToAverage
        return [double][math]::Max(30, [math]::Round(($recent | ForEach-Object { [double]$_.Seconds } | Measure-Object -Average).Average))
    }
    catch { return $default }
}

function Add-AfRepairHistory {
    # Only the step, its time and its exit code: nothing that names the PC or the user.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $HistoryPath,
        [Parameter(Mandatory)] [string] $Key,
        [Parameter(Mandatory)] [double] $Seconds,
        [Parameter(Mandatory)] [int] $ExitCode
    )

    try {
        [pscustomobject]@{ Step = $Key; Seconds = [math]::Round($Seconds); ExitCode = $ExitCode; Date = (Get-Date).ToUniversalTime().ToString('s') + 'Z' } |
            Export-Csv -LiteralPath $HistoryPath -Append -NoTypeInformation -Encoding UTF8
    }
    catch { Write-Verbose ('Could not update the time history: {0}' -f $_.Exception.Message) }
}

function Get-AfActivitySignature {
    # Log sizes and write times plus CPU seconds of the servicing processes. If this
    # changes, Windows is still working even when SFC or DISM prints nothing.
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $windows = $env:windir
    if (-not $windows) { $windows = 'C:\Windows' }
    $parts = @()
    foreach ($file in (Join-Path $windows 'Logs\CBS\CBS.log'), (Join-Path $windows 'Logs\DISM\dism.log')) {
        $item = Get-Item -LiteralPath $file -ErrorAction SilentlyContinue
        if ($item) { $parts += '{0}:{1}' -f $item.Length, $item.LastWriteTimeUtc.Ticks }
    }
    $cpuMs = 0
    foreach ($process in @(Get-Process -Name 'TiWorker', 'TrustedInstaller', 'DismHost', 'sfc', 'dism' -ErrorAction SilentlyContinue)) {
        try { $cpuMs += $process.TotalProcessorTime.TotalMilliseconds } catch { Write-Verbose 'No CPU time for this process.' }
    }
    $parts += [math]::Floor($cpuMs / 1000)
    return ($parts -join '|')
}

function Stop-AfProcessTree {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [int] $ProcessId)

    Start-Process -FilePath (Get-AfSystemToolPath 'taskkill.exe') -ArgumentList "/PID $ProcessId /T /F" -WindowStyle Hidden -Wait
}

function Set-AfStayAwake {
    # Keeps the PC from sleeping while a step runs (ES_CONTINUOUS + ES_SYSTEM_REQUIRED).
    [CmdletBinding()]
    param([bool] $On)

    try {
        if (-not ('AutoFixer.Power' -as [type])) {
            Add-Type -Namespace AutoFixer -Name Power -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint esFlags);'
        }
        if ($On) { [void][AutoFixer.Power]::SetThreadExecutionState([uint32]2147483649) }
        else { [void][AutoFixer.Power]::SetThreadExecutionState([uint32]2147483648) }
    }
    catch { Write-Verbose 'Could not change the sleep setting.' }
}

function Read-AfStallChoice {
    # The watchdog's question. Returns 'Stop' or 'Wait'; anything unclear keeps waiting.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [int] $Minutes = $script:AfStallMinutes,
        [scriptblock] $ReadKey = { Read-AfMenuKey }
    )

    Write-Host ''
    Write-Host ('  No output and no Windows servicing activity for {0} minutes.' -f $Minutes) -ForegroundColor Yellow
    Write-Host '  The step may still be working. S = stop this step, W = keep waiting. ' -ForegroundColor Yellow -NoNewline
    for ($attempt = 1; $attempt -le 2; $attempt++) {
        $key = [string](& $ReadKey)
        if ($key -eq 'S') { Write-Host 'S'; return 'Stop' }
        if ($key -eq 'W') { Write-Host 'W'; return 'Wait' }
        Write-Host ''
        if ($attempt -eq 1) { Write-Host '  Command unknown. Press S or W to continue. ' -ForegroundColor Yellow -NoNewline }
    }
    Write-Host '  Command unknown again. Keeping the step running.' -ForegroundColor Yellow
    return 'Wait'
}

function Invoke-AfRepairProcess {
    <#
    .SYNOPSIS
        Runs one SFC or DISM command, reads its output as it comes, and reports
        progress. Returns Outcome (Completed or Stopped), ExitCode, Seconds and Messages.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $FilePath,
        [Parameter(Mandatory)] [AllowEmptyString()] [string] $Arguments,
        [double] $EstimatedSeconds = 60,
        [int] $StallSeconds = ($script:AfStallMinutes * 60),
        [int] $ProbeSeconds = 15,
        # Called as: & $OnProgress $percent $percentKnown $elapsedSeconds $secondsLeft $quietSeconds
        [scriptblock] $OnProgress = { },
        # Called with each line of output that is not a percentage.
        [scriptblock] $OnMessage = { },
        # Called with the quiet seconds once the step looks stalled; returns 'Stop' or 'Wait'.
        [scriptblock] $OnStall = { 'Wait' },
        [scriptblock] $ActivityProbe = { Get-AfActivitySignature }
    )

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $psi.Arguments = $Arguments
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true

    $start = Get-Date
    $lastOutput = $start
    $lastActivity = $start
    $signature = & $ActivityProbe
    $nextProbe = $start.AddSeconds($ProbeSeconds)
    $percent = $null
    $pending = ''
    $messages = New-Object System.Collections.Generic.List[string]
    $endOfOutput = $false
    $exitSeen = $null
    $outcome = 'Completed'
    $stoppedBy = $null
    $process = $null

    try {
        $process = [System.Diagnostics.Process]::Start($psi)
        $errorTask = $process.StandardError.ReadToEndAsync()
        $stream = $process.StandardOutput.BaseStream
        $buffer = New-Object byte[] 4096
        $readTask = $stream.ReadAsync($buffer, 0, $buffer.Length)

        while ($true) {
            if (-not $endOfOutput) {
                if ($readTask.Wait(500)) {
                    $count = $readTask.Result
                    if ($count -le 0) { $endOfOutput = $true }
                    else {
                        $lastOutput = Get-Date
                        # SFC writes UTF-16 when redirected; dropping the zero bytes makes both tools readable.
                        $pending += [Text.Encoding]::Default.GetString($buffer, 0, $count).Replace("`0", '')
                        $segments = $pending -split "[\r\n]"
                        $pending = $segments[$segments.Count - 1]
                        for ($i = 0; $i -lt $segments.Count - 1; $i++) {
                            $line = $segments[$i].Trim()
                            if (-not $line) { continue }
                            $found = Get-AfPercent $line
                            if ($null -ne $found) { $percent = $found }
                            else { $messages.Add($line); & $OnMessage $line }
                        }
                        $found = Get-AfPercent $pending
                        if ($null -ne $found) { $percent = $found }
                        if ($pending.Length -gt 2000) { $pending = $pending.Substring($pending.Length - 500) }
                        $readTask = $stream.ReadAsync($buffer, 0, $buffer.Length)
                    }
                }
            }
            else { Start-Sleep -Milliseconds 300 }

            $now = Get-Date
            if ($process.HasExited) {
                if ($null -eq $exitSeen) { $exitSeen = $now }
                if ($endOfOutput -or ($now - $exitSeen).TotalSeconds -ge 5) { break }
            }

            # The window's Stop button: end the tool and its children, as a stall stop does.
            if (Test-AfStopRequested) {
                $outcome = 'Stopped'
                $stoppedBy = 'user'
                Stop-AfProcessTree -ProcessId $process.Id
                break
            }

            if ($now -ge $nextProbe) {
                $newSignature = & $ActivityProbe
                if ($newSignature -ne $signature) { $signature = $newSignature; $lastActivity = $now }
                $nextProbe = $now.AddSeconds($ProbeSeconds)
            }

            # Stalled means no output AND no servicing activity. The user decides what happens.
            $quiet = [math]::Min(($now - $lastOutput).TotalSeconds, ($now - $lastActivity).TotalSeconds)
            if ($quiet -ge $StallSeconds) {
                if ((& $OnStall $quiet) -eq 'Stop') {
                    $outcome = 'Stopped'
                    $stoppedBy = 'stall'
                    Stop-AfProcessTree -ProcessId $process.Id
                    break
                }
                $lastOutput = Get-Date
                $lastActivity = $lastOutput
                $quiet = 0
            }

            $elapsed = ($now - $start).TotalSeconds
            $known = $null -ne $percent
            if ($known) {
                $stepPercent = $percent
                if ($percent -ge 5) { $left = $elapsed * (100 - $percent) / $percent } else { $left = $EstimatedSeconds - $elapsed }
            }
            else {
                $stepPercent = [math]::Min(95, 100 * $elapsed / [math]::Max(1, $EstimatedSeconds))
                $left = $EstimatedSeconds - $elapsed
            }
            & $OnProgress $stepPercent $known $elapsed ([math]::Max(0, $left)) $quiet
        }

        if ($outcome -eq 'Completed') {
            $process.WaitForExit()
            if ($errorTask.Wait(2000)) {
                foreach ($line in ($errorTask.Result.Replace("`0", '') -split "[\r\n]+")) {
                    if ($line.Trim()) { $messages.Add($line.Trim()); & $OnMessage $line.Trim() }
                }
            }
        }
    }
    finally {
        # Ctrl+C or any error: never leave the command running in the background.
        if ($process -and -not $process.HasExited) { Stop-AfProcessTree -ProcessId $process.Id }
    }

    $exitCode = $null
    if ($outcome -eq 'Completed') { $exitCode = $process.ExitCode }
    $end = Get-Date
    [pscustomobject]@{ Outcome = $outcome; ExitCode = $exitCode; Seconds = ($end - $start).TotalSeconds; Messages = $messages.ToArray(); StoppedBy = $stoppedBy }
}

function Get-AfRestorePointSummary {
    # A second look, read-only: what System Restore lists, and the Volume Shadow Copy
    # snapshots that hold restore points, so a skipped point can be checked.
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $points = @(Get-CimInstance -Namespace root/default -ClassName SystemRestore -ErrorAction SilentlyContinue)
    $text = 'System Restore lists {0} restore point(s)' -f $points.Count
    $times = @(foreach ($p in $points) {
            try { [datetime]::ParseExact(([string]$p.CreationTime).Substring(0, 14), 'yyyyMMddHHmmss', [Globalization.CultureInfo]::InvariantCulture) }
            catch { Write-Verbose 'Unreadable restore point time.' }
        })
    if ($times.Count -gt 0) { $text += ', newest {0} UTC' -f ($times | Sort-Object | Select-Object -Last 1).ToString('yyyy-MM-dd HH:mm') }
    $shadows = @(Get-CimInstance -ClassName Win32_ShadowCopy -ErrorAction SilentlyContinue)
    return ('{0}; Windows holds {1} shadow copy snapshot(s).' -f $text, $shadows.Count)
}

function Get-AfNewestRestorePoint {
    # The newest point System Restore lists: its sequence number and its time in UTC.
    [CmdletBinding()]
    param()

    $newest = @(Get-CimInstance -Namespace root/default -ClassName SystemRestore -ErrorAction SilentlyContinue) |
        Sort-Object { [int64]$_.SequenceNumber } | Select-Object -Last 1
    if ($null -eq $newest) { return $null }
    $time = $null
    try { $time = [datetime]::ParseExact(([string]$newest.CreationTime).Substring(0, 14), 'yyyyMMddHHmmss', [Globalization.CultureInfo]::InvariantCulture) }
    catch { Write-Verbose 'Unreadable restore point time.' }
    return [pscustomobject]@{ Sequence = [int64]$newest.SequenceNumber; TimeUtc = $time }
}

function New-AfRestorePoint {
    <#
    .SYNOPSIS
        Asks Windows for a restore point. Returns Ok and, when it fails, the reason.
        It never turns System Protection on.
    .DESCRIPTION
        Windows can take a few seconds to list a new point, so this checks again for
        up to WaitSeconds. The 24-hour reason is given only when the newest point
        really is less than 24 hours old.
    #>
    [CmdletBinding()]
    param(
        [string] $Description = 'Auto-Fixer: before SFC and DISM repairs',
        [int] $WaitSeconds = 30,
        [scriptblock] $Sleep = { param($Seconds) Start-Sleep -Seconds $Seconds },
        [scriptblock] $Now = { [datetime]::UtcNow }
    )

    try {
        $before = Get-AfNewestRestorePoint
        $arguments = @{ Description = $Description; RestorePointType = [uint32]12; EventType = [uint32]100 }
        $result = Invoke-CimMethod -Namespace root/default -ClassName SystemRestore -MethodName CreateRestorePoint -Arguments $arguments -ErrorAction Stop
        if ($result.ReturnValue -ne 0) {
            return [pscustomobject]@{ Ok = $false; Reason = ('Windows could not make a restore point (code {0}). System Protection may be off for drive C:.' -f $result.ReturnValue) }
        }
        $isNew = { param($Point) $null -ne $Point -and ($null -eq $before -or $Point.Sequence -ne $before.Sequence) }
        $after = Get-AfNewestRestorePoint
        for ($waited = 0; $waited -lt $WaitSeconds -and -not (& $isNew $after); $waited += 2) {
            & $Sleep 2
            $after = Get-AfNewestRestorePoint
        }
        if (& $isNew $after) { return [pscustomobject]@{ Ok = $true; Reason = $null } }
        if ($null -eq $after) {
            return [pscustomobject]@{ Ok = $false; Reason = ('Windows reported success but there is no restore point. System Protection may be off for drive C:. {0}' -f (Get-AfRestorePointSummary)) }
        }
        if ($null -ne $after.TimeUtc -and ((& $Now) - $after.TimeUtc).TotalHours -lt 24) {
            return [pscustomobject]@{ Ok = $false; Reason = ('Windows skipped it because a restore point was already made in the last 24 hours. {0}' -f (Get-AfRestorePointSummary)) }
        }
        return [pscustomobject]@{ Ok = $false; Reason = ('Windows accepted the request but has not listed a new restore point after {0} seconds. Check System Restore before you rely on it. {1}' -f $WaitSeconds, (Get-AfRestorePointSummary)) }
    }
    catch {
        return [pscustomobject]@{ Ok = $false; Reason = ('System Protection is off or not available: {0}' -f $_.Exception.Message) }
    }
}

function Invoke-AfRestart {
    <#
    .SYNOPSIS
        Restarts after a live countdown. R restarts at once; C, Esc or any other key
        cancels, so a stray key can never restart the PC early (raven575 2026-10-30).
        Windows, the keyboard and the clock are injected for the tests.
    #>
    [CmdletBinding()]
    param(
        [int] $DelaySeconds = 60,
        [string] $Reason = 'Auto-Fixer finished its repairs.',
        # Runs shutdown.exe with these arguments and returns its exit code.
        [scriptblock] $Shutdown = { param([string[]] $Arguments) & (Get-AfSystemToolPath 'shutdown.exe') @Arguments | Out-Host; $LASTEXITCODE },
        # Returns the key pressed since the last call ('Escape' or the character), or nothing.
        [scriptblock] $PollKey = {
            try {
                if ([Console]::KeyAvailable) {
                    $info = [Console]::ReadKey($true)
                    if ($info.Key -eq 'Escape') { 'Escape' } else { [string]$info.KeyChar }
                }
            }
            catch { Write-Verbose 'No console keys to read.' }
        },
        [scriptblock] $Now = { Get-Date },
        [scriptblock] $Sleep = { Start-Sleep -Milliseconds 200 }
    )

    $code = & $Shutdown @('/r', '/t', [string]$DelaySeconds, '/c', "$Reason Windows restarts in $DelaySeconds seconds.")
    if ($code -ne 0) { Write-Host ('  Windows did not accept the restart (exit code {0}).' -f $code) -ForegroundColor Red; return }
    try { while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) } } catch { Write-Verbose 'No console keys to clear.' }
    Write-Host '  R = restart now    C or Esc = cancel (any other key cancels too)' -ForegroundColor White
    $deadline = (& $Now).AddSeconds($DelaySeconds)
    $shown = -1
    while ($true) {
        $left = [int][math]::Ceiling(($deadline - (& $Now)).TotalSeconds)
        if ($left -le 0) { break }
        if ($left -ne $shown) { Write-Host ("`r  RESTARTING in {0,2} seconds " -f $left) -ForegroundColor Yellow -NoNewline; $shown = $left }
        $key = [string](& $PollKey)
        if ($key) {
            Write-Host ''
            $null = & $Shutdown @('/a')
            if ($key -ieq 'R') {
                Write-Host '  Restarting now.' -ForegroundColor Yellow
                $null = & $Shutdown @('/r', '/t', '0')
            }
            else { Write-Host '  Restart cancelled.' -ForegroundColor Green }
            return
        }
        & $Sleep
    }
    Write-Host ''
}

function Test-AfRepairBusy {
    [CmdletBinding()]
    [OutputType([bool])]
    param()
    return (@(Get-Process -Name 'sfc', 'dism' -ErrorAction SilentlyContinue).Count -gt 0)
}

function Confirm-AfRepairPlan {
    # Technician mode: one plan screen for the whole run. Enter starts, Esc goes back.
    [CmdletBinding()]
    [OutputType([bool])]
    param([scriptblock] $ReadKey = { Read-AfMenuKey })

    # The window shows the plan in its own "Are you sure?" dialog first.
    if ($script:AfGuiRun -and $script:AfGuiRun.Answers -and $script:AfGuiRun.Answers.ContainsKey('Plan')) { return [bool]$script:AfGuiRun.Answers['Plan'] }
    Write-Host ''
    Write-Host '  Enter = start, Esc = back. ' -ForegroundColor White -NoNewline
    for ($attempt = 1; $attempt -le 2; $attempt++) {
        $key = [string](& $ReadKey)
        if ($key -eq 'Enter') { Write-Host ''; return $true }
        if ($key -eq 'Escape') { Write-Host ''; return $false }
        Write-Host ''
        if ($attempt -eq 1) { Write-Host '  Command unknown. Press Enter to start or Esc to go back. ' -ForegroundColor Yellow -NoNewline }
    }
    Write-Host '  Command unknown again. Going back, nothing was changed.' -ForegroundColor Yellow
    return $false
}

function Invoke-AfRepairBatch {
    <#
    .SYNOPSIS
        Runs SFC and DISM steps in order, with the confirms, restore point and
        announcements the mode needs, and writes a redacted AF-<pc id>-<time>-repair.log.
    #>
    [CmdletBinding()]
    param(
        # Step keys in order, such as SFC, CHECK, SCAN, RESTORE, CLEANUP.
        [Parameter(Mandatory)] [string[]] $Queue,
        [Parameter(Mandatory)] [pscustomobject] $Settings,
        [Parameter(Mandatory)] [string] $OutputRoot,
        [scriptblock] $ReadKey = { Read-AfMenuKey },
        [bool] $IsAdmin = (Test-AfIsAdmin),
        $Redactor = (New-AfRedactor),
        # Runs one command; gets FilePath, Arguments, EstimatedSeconds, OnProgress, OnMessage and OnStall by name.
        [scriptblock] $RunStep = { param($FilePath, $Arguments, $EstimatedSeconds, $OnProgress, $OnMessage, $OnStall) Invoke-AfRepairProcess @PSBoundParameters },
        [scriptblock] $RestorePoint = { New-AfRestorePoint },
        [scriptblock] $Restart = { Invoke-AfRestart },
        [scriptblock] $IsBusy = { Test-AfRepairBusy },
        # Read-only: the names of the Windows "restart pending" flags that are set.
        [scriptblock] $PendingRestart = { Test-AfRestartPending },
        # A local repair source for RestoreHealth, from the DISM version and source screen.
        [string] $Source,
        # The read-only DISM version and source check; gets Online and LastCode by name.
        [scriptblock] $SourceCheck = { param($Online, $LastCode) Get-AfDismSourceCheck -Online $Online -LastCode $LastCode }
    )

    $technician = $Settings.Mode -eq 'Technician'
    $results = New-Object System.Collections.Generic.List[object]
    $run = [pscustomobject]@{ Steps = $results; LogPath = $null; RestartNeeded = $false; Stopped = $false; Online = $false; Hints = @() }
    $addSkipped = {
        param([int] $From, [string] $Why)
        for ($j = $From; $j -lt $Queue.Count; $j++) {
            $results.Add([pscustomobject]@{ Key = $Queue[$j]; Name = $script:AfRepairSteps[$Queue[$j]].Name; Tag = 'SKIPPED'; Seconds = 0; ExitCode = $null; Result = $Why })
        }
    }

    Write-Host ''
    Write-Host '  Repair system files (SFC and DISM)' -ForegroundColor Cyan
    if (-not $IsAdmin) {
        foreach ($key in $Queue) { Write-Host ('  Skipped: {0} needs administrator rights.' -f $script:AfRepairSteps[$key].Name) -ForegroundColor Yellow }
        Write-Host '  Start Auto-Fixer with AutoFix.bat and say Yes to the Windows prompt.' -ForegroundColor DarkGray
        & $addSkipped 0 'Needs administrator rights'
        return $run
    }

    $historyPath = Get-AfHistoryPath -OutputRoot $OutputRoot
    $estimates = @(foreach ($key in $Queue) { Get-AfRepairEstimate -Key $key -HistoryPath $historyPath })
    $totalEstimate = ($estimates | Measure-Object -Sum).Sum
    $changing = @($Queue | Where-Object { $script:AfRepairSteps[$_].Changes })

    Write-Host ('  {0} step(s), expected {1}. Order: {2}' -f $Queue.Count, (Format-AfApprox $totalEstimate), (@($Queue | ForEach-Object { $script:AfRepairSteps[$_].Name }) -join ' > ')) -ForegroundColor DarkGray
    if ($technician -and $changing.Count -gt 0) {
        Write-Host ''
        Write-Host '  These steps change this PC:' -ForegroundColor White
        foreach ($key in ($changing | Select-Object -Unique)) { Write-Host ('    {0}: {1}' -f $script:AfRepairSteps[$key].Name, $script:AfRepairSteps[$key].What) }
        if ($Queue -contains 'RESTORE' -and $Settings.Online) { Write-Host ('    RestoreHealth may connect to Windows Update (Microsoft).') }
        if (-not (Confirm-AfRepairPlan -ReadKey $ReadKey)) {
            & $addSkipped 0 'Not started'
            $run.Stopped = $true
            return $run
        }
    }
    if (& $IsBusy) { Write-Host '  Another SFC or DISM is already running. Running two at once usually makes one wait or fail.' -ForegroundColor Yellow }

    $run.LogPath = '{0}.log' -f (New-AfLogStem -OutputRoot $OutputRoot -Kind 'repair' -Extension 'log')
    $historyPath = Get-AfHistoryPath -OutputRoot $OutputRoot -Prepare
    $logPath = $run.LogPath
    $log = { param([string] $Text) Add-Content -LiteralPath $logPath -Value (Protect-AfText -Redactor $Redactor -Text $Text) -Encoding UTF8 }

    $windows = 'unknown'
    try { $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop; $windows = '{0} (build {1})' -f $os.Caption, $os.BuildNumber } catch { Write-Verbose 'No Windows version.' }
    $batchStart = Get-Date
    & $log ('Auto-Fixer {0} repair log' -f $script:AfVersion)
    & $log ('PC id     : {0}' -f (Get-AfPcId))
    & $log ('Windows   : {0}' -f $windows)
    & $log ('Mode      : {0}; Online switch {1}' -f $Settings.Mode, @{ $true = 'on'; $false = 'off' }[[bool]$Settings.Online])
    & $log ('Run start : {0} UTC' -f $batchStart.ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss'))
    & $log ('Plan      : {0} step(s), expected {1}' -f $Queue.Count, (Format-AfSpan $totalEstimate))
    & $log ('-' * 60)

    # Each hint remembers its step and the steps that would settle it (Select-AfOpenHint).
    $hints = New-Object System.Collections.Generic.List[object]
    $addHint = { param([string] $Text, [string[]] $Settles = @()) if ($Text) { $hints.Add([pscustomobject]@{ Text = $Text; After = $i; Settles = $Settles }) } }
    # Every question goes in the log before it is asked, so a log that ends on one shows
    # the window was closed there; the answer follows once it comes.
    $askYesNo = {
        param([string] $Prompt)
        & $log ('Question  : {0}' -f $Prompt)
        $answer = Read-AfYesNo -Prompt $Prompt -ReadKey $ReadKey
        & $log ('Answer    : {0}' -f @{ $true = 'Yes'; $false = 'No' }[$answer -eq $true])
        $answer
    }
    $finished = $false
    $current = 'the start of the run'
    # Damage a check found, held back until we know whether RestoreHealth fixed it later in this run.
    $found = New-Object System.Collections.Generic.List[object]
    $askedRestorePoint = $false
    $doneEstimate = 0.0
    $i = 0
    # Like the progress block below, these find $progressView by name while a step runs.
    $progressView = $null
    $onMessage = { param($Line) Write-AfProgressText -View $progressView -Text ('        {0}' -f (Protect-AfText -Redactor $Redactor -Text $Line)) }
    # The question needs the screen, so the panel steps aside; the next tick draws it again.
    $onStall = { Close-AfProgressView -View $progressView; Read-AfStallChoice -ReadKey $ReadKey }

    Set-AfStayAwake $true
    try {
        $pending = @(& $PendingRestart)
        if ($pending.Count -gt 0) {
            Write-Host ''
            Write-Host ('  Windows is waiting for a restart ({0}). SFC and DISM often fail until it restarts.' -f ($pending -join ', ')) -ForegroundColor Yellow
            & $log ('Check     : Windows is waiting for a restart ({0})' -f ($pending -join ', '))
            if ((& $askYesNo 'Restart Windows first?') -eq $true) {
                & $log 'Restart   : chosen before the first step; no steps run'
                $run.Stopped = $true
                $finished = $true
                & $addSkipped 0 'Restart first'
                & $Restart
                return $run
            }
        }

        for ($i = 0; $i -lt $Queue.Count; $i++) {
            $key = $Queue[$i]
            $step = $script:AfRepairSteps[$key]
            $current = 'step {0} of {1} ({2})' -f ($i + 1), $Queue.Count, $step.Name
            if (Test-AfStopRequested) {
                & $log ('Stopped by the user before {0}; remaining steps skipped.' -f $step.Name)
                $run.Stopped = $true
                break
            }

            if ($step.Changes) {
                if (-not $technician) {
                    Write-Host ''
                    Write-Host ('  Next: {0}, {1}' -f $step.Name, (Format-AfApprox $estimates[$i])) -ForegroundColor White
                    Write-Host ('  This changes your PC: {0}' -f $step.What)
                    if ((& $askYesNo ('Start {0}?' -f $step.Name)) -ne $true) {
                        & $log ('Stopped by the user before {0}; remaining steps skipped.' -f $step.Name)
                        $run.Stopped = $true
                        break
                    }
                }
                if (-not $askedRestorePoint) {
                    $askedRestorePoint = $true
                    Write-Host ''
                    if ((& $askYesNo 'Create a restore point first?') -eq $true) {
                        Write-Host '  Creating a restore point...' -ForegroundColor DarkGray
                        $point = & $RestorePoint
                        if ($point.Ok) {
                            Write-Host '  Restore point created.' -ForegroundColor Green
                            & $log 'Restore point: created'
                        }
                        else {
                            Write-Host ('  No restore point: {0}' -f $point.Reason) -ForegroundColor Yellow
                            & $log ('Restore point: not created. {0}' -f $point.Reason)
                            if ($technician) {
                                # raven575 (2026-11-18): warn, but never stop the Tech from going on.
                                Write-Host '  WARNING: continuing without a restore point (Technician mode).' -ForegroundColor Yellow
                                & $log 'Restore point: continuing without one (Technician mode).'
                            }
                            elseif ((& $askYesNo 'Continue without a restore point?') -ne $true) {
                                & $log 'Stopped by the user: no restore point; remaining steps skipped.'
                                $run.Stopped = $true
                                break
                            }
                        }
                    }
                    else { & $log 'Restore point: declined' }
                }
            }

            $online = $false
            if ($key -eq 'RESTORE' -and $Source) {
                Write-Host ''
                Write-Host '  RestoreHealth will read clean files from the Windows image you checked, not from the internet.' -ForegroundColor Cyan
                & $log ('Source    : {0}' -f $Source)
            }
            elseif ($key -eq 'RESTORE' -and $Settings.Online) {
                Write-Host ''
                Write-Host ('  {0}' -f $script:AfWindowsUpdateNotice) -ForegroundColor Cyan
                $online = $true
                if (-not $technician -and (& $askYesNo 'Connect to Windows Update?') -ne $true) {
                    $online = $false
                    Write-Host '  RestoreHealth will use only the files already on this PC.' -ForegroundColor Yellow
                }
            }
            if ($online) { $run.Online = $true; & $log 'Internet  : Windows Update (Microsoft), for RestoreHealth' }

            if ($key -eq 'RESTORE') {
                # Read-only and offline: a DISM that does not match Windows, or a policy that
                # blocks the repair source, is worth knowing before a 20-minute step.
                $check = $null
                try { $check = & $SourceCheck -Online $online -LastCode '' } catch { Write-Verbose 'DISM source check failed.' }
                foreach ($f in @($check.Findings | Where-Object { $_.Level -eq 'WARN' -and $_.Text -notmatch '^0x' })) {
                    Write-Host ('  {0}' -f $f.Text) -ForegroundColor Yellow
                    & $log ('Check     : {0}' -f $f.Text)
                    & $addHint $f.Next
                }
            }

            $arguments = Get-AfRepairArgumentList -Key $key -Online $online -Source $Source
            $after = 0.0
            for ($j = $i + 1; $j -lt $estimates.Count; $j++) { $after += $estimates[$j] }
            $estimate = $estimates[$i]
            $index = $i + 1
            # The progress block runs inside Invoke-AfRepairProcess and finds these by name,
            # so they carry a prefix that the runner's own variables never use.
            $progressDone = $doneEstimate
            $progressAfter = $after
            $progressName = 'Step {0} of {1}: {2}' -f $index, $Queue.Count, $step.Name
            $progressEstimate = $estimate
            $onProgress = {
                param($Percent, $Known, $Elapsed, $Left, $Quiet)
                $overall = [math]::Min(100, 100 * ($progressDone + $progressEstimate * $Percent / 100) / [math]::Max(1, $totalEstimate))
                $label = '{0:0.0}%' -f $Percent
                if (-not $Known) { $label = '~{0:0}%, estimated by time' -f $Percent }
                $lines = @(
                    ('{0} ({1})' -f $progressName, $label)
                    ('All steps: elapsed {0} | about {1} left' -f (Format-AfSpan ((Get-Date) - $batchStart).TotalSeconds), (Format-AfSpan ($Left + $progressAfter)))
                    ('This step: {0} | quiet for {1} (asks at {2} min)' -f (Format-AfSpan $Elapsed), (Format-AfSpan $Quiet), $script:AfStallMinutes)
                )
                Update-AfProgressView -View $progressView -Lines $lines -Percent $overall
            }

            $filePath = Get-AfSystemToolPath $step.Exe
            Write-Host ''
            Write-Host (' [{0}/{1}] {2} {3}' -f $index, $Queue.Count, $step.Exe.Replace('.exe', ''), $arguments) -ForegroundColor Cyan
            Write-Host ('        started {0} UTC, expected {1}' -f (Get-Date).ToUniversalTime().ToString('HH:mm:ss'), (Format-AfApprox $estimate)) -ForegroundColor DarkGray

            # Written before the step runs, so a log that stops here shows what was running.
            & $log ('[{0}/{1}] {2} {3}' -f $index, $Queue.Count, $step.Exe, $arguments)
            & $log ('  Started   : {0} UTC' -f (Get-Date).ToUniversalTime().ToString('HH:mm:ss'))
            $progressView = Open-AfProgressView -Title 'Repairing system files' -Mode $Settings.Mode
            $r = & $RunStep -FilePath $filePath -Arguments $arguments -EstimatedSeconds $estimate -OnProgress $onProgress -OnMessage $onMessage -OnStall $onStall
            Close-AfProgressView -View $progressView
            $progressView = $null

            $messages = @($r.Messages)
            $result = Get-AfResultText -Messages $messages
            if ($r.Outcome -eq 'Stopped') {
                $tag = 'STOPPED'
                $result = 'Stopped by the user after the watchdog saw no activity.'
                if ($r.StoppedBy -eq 'user') {
                    $result = 'Stopped with the Stop button. Windows keeps what it already fixed; run it again later to finish.'
                    if (-not $step.Changes) { $result = 'Stopped with the Stop button. This step only reads, so nothing was changed.' }
                }
            }
            elseif ($r.ExitCode -eq 0 -or $r.ExitCode -eq 3010) { $tag = 'OK' }
            else { $tag = 'FAILED' }
            # SFC and DISM can exit 0 and still report a problem, so their words decide too.
            # A failed step keeps FAILED but still gets its plain reason and next step.
            $finding = $null
            if ($tag -ne 'STOPPED') { $finding = Get-AfStepFinding -Key $key -Messages $messages -ExitCode $r.ExitCode }
            if ($finding) {
                if ($tag -eq 'OK') { $tag = $finding.Tag }
                & $addHint $finding.Hint $finding.Settles
                if ($tag -eq 'ISSUES') { $found.Add([pscustomobject]@{ Index = $results.Count }) }
                if ($finding.Restart) { $run.RestartNeeded = $true }
            }
            if ($tag -eq 'OK' -and ($r.ExitCode -eq 3010 -or $result -match 'restart|reboot')) { $run.RestartNeeded = $true }

            & $log ('  Expected  : {0}' -f (Format-AfSpan $estimate))
            & $log ('  Actual    : {0}' -f (Format-AfSpan $r.Seconds))
            if ($null -ne $r.ExitCode) { & $log ('  Exit code : {0}' -f (Get-AfExitText $r.ExitCode)) }
            & $log ('  Outcome   : {0}' -f $tag)
            if ($result) { & $log ('  Result    : {0}' -f $result) }
            & $log ''
            $results.Add([pscustomobject]@{ Key = $key; Name = $step.Name; Tag = $tag; Seconds = $r.Seconds; ExitCode = $r.ExitCode; Result = $result })

            if ($null -ne $r.ExitCode) { Add-AfRepairHistory -HistoryPath $historyPath -Key $key -Seconds $r.Seconds -ExitCode $r.ExitCode }
            if ($key -eq 'RESTORE' -and $tag -eq 'FAILED' -and $null -ne $r.ExitCode) {
                # Says why RestoreHealth failed (source missing, blocked, restart pending) and what next.
                $why = $null
                try { $why = & $SourceCheck -Online $online -LastCode ('0x{0:X8}' -f $r.ExitCode) } catch { Write-Verbose 'DISM source check failed.' }
                foreach ($f in @($why.Findings | Where-Object { $_.Text -match '^0x' })) {
                    Write-Host ('  {0}' -f $f.Text) -ForegroundColor Yellow
                    & $log ('Why       : {0}' -f $f.Text)
                    & $addHint $f.Next @('RESTORE')
                }
            }
            if ($key -eq 'RESTORE' -and $tag -eq 'FAILED' -and $i -lt $Queue.Count - 1) {
                # After a failed RestoreHealth, Cleanup and SFC often fail too (error 87, "could not
                # start the repair service") while servicing recovers. R on its own after a restart works better.
                Write-Host '  The next steps often fail too right after this. Best: restart Windows, then run R on its own.' -ForegroundColor Yellow
                if ((& $askYesNo 'Run the remaining steps anyway?') -ne $true) {
                    & $log 'Stopped by the user after RestoreHealth failed; remaining steps skipped.'
                    $run.Stopped = $true
                    $i++
                    break
                }
            }
            if ($r.Outcome -eq 'Stopped') {
                & $log 'Remaining steps skipped after a stopped step.'
                $run.Stopped = $true
                $i++
                break
            }
            $doneEstimate += $estimate
        }
        # Damage found early in the run and then fixed by RestoreHealth with a clean SFC after it
        # is REPAIRED, not a problem; Select-AfOpenHint drops its "Next: R, then S" hint.
        $restoreOk = -1
        for ($n = 0; $n -lt $results.Count; $n++) { if ($results[$n].Key -eq 'RESTORE' -and $results[$n].Tag -eq 'OK') { $restoreOk = $n } }
        $sfcAfter = $restoreOk -ge 0 -and @($results | Select-Object -Skip ($restoreOk + 1) | Where-Object { $_.Key -eq 'SFC' -and $_.Tag -eq 'OK' }).Count -gt 0
        foreach ($f in $found) {
            if ($sfcAfter -and $f.Index -lt $restoreOk) {
                $results[$f.Index].Tag = 'REPAIRED'
                $results[$f.Index].Result = ('{0} RestoreHealth repaired it later in this run, and SFC then came back clean.' -f $results[$f.Index].Result).Trim()
                & $log ('Repaired  : {0} found damage; RestoreHealth fixed it later in this run.' -f $results[$f.Index].Name)
            }
        }
        $finished = $true
    }
    catch {
        & $log ('Error     : {0}' -f $_.Exception.Message)
        throw
    }
    finally {
        Set-AfStayAwake $false
        Close-AfProgressView -View $progressView
        # Ctrl+C or an error skips everything after this block, so the log is closed here.
        # Closing the window with X can end PowerShell before this runs; the log then ends
        # on the last "Started" or "Question" line, which shows where.
        if (-not $finished) { & $log ('Stopped   : the run ended early during {0} (Ctrl+C, an error, or the window was closed).' -f $current) }
        $batchEnd = Get-Date
        & $log ('-' * 60)
        & $log ('Run end   : {0} UTC' -f $batchEnd.ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss'))
        & $log ('Total     : expected {0}, actual {1}' -f (Format-AfSpan $totalEstimate), (Format-AfSpan ($batchEnd - $batchStart).TotalSeconds))
    }
    if ($i -lt $Queue.Count) { & $addSkipped $i 'Not run' }

    Write-Host ''
    Write-Host '  Summary' -ForegroundColor White
    $colors = @{ OK = 'Green'; REPAIRED = 'Green'; ISSUES = 'Red'; FAILED = 'Red'; STOPPED = 'Yellow'; SKIPPED = 'Yellow' }
    foreach ($s in $results) {
        $exitText = ''
        if ($null -ne $s.ExitCode) { $exitText = 'exit ' + (Get-AfExitText $s.ExitCode) }
        Write-Host ('  {0,-8}{1,-24}{2}  {3}' -f $s.Tag, $s.Name, (Format-AfSpan $s.Seconds), $exitText) -ForegroundColor $colors[$s.Tag]
    }
    # The window shows these as Recommended next buttons; hints a later step already settled are dropped.
    $run.Hints = @(Select-AfOpenHint -Hints $hints.ToArray() -Steps $results.ToArray())
    foreach ($hint in $run.Hints) {
        Write-Host ('  {0}' -f $hint) -ForegroundColor Yellow
        & $log ('Next step : {0}' -f $hint)
    }
    Write-Host ('  Log: {0}' -f (Protect-AfText -Redactor $Redactor -Text $run.LogPath)) -ForegroundColor DarkGray

    if ($run.RestartNeeded -and -not $run.Stopped) {
        Write-Host ''
        Write-Host '  Windows needs a restart to finish these repairs.' -ForegroundColor Yellow
        $restartNow = $false
        if ($technician) {
            Write-Host '  R = restart now, any other key = later. ' -NoNewline
            $restartNow = ([string](& $ReadKey)) -eq 'R'
            Write-Host ''
        }
        else { $restartNow = (Read-AfYesNo -Prompt 'Restart now?' -ReadKey $ReadKey) -eq $true }
        if ($restartNow) { & $log 'Restart   : started by the user'; & $Restart }
    }
    return $run
}

function Invoke-AfRepairMenu {
    # The SFC and DISM screen, opened from the main menu.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Settings', Justification = 'Used by the header and the default RunBatch script blocks.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [pscustomobject] $Settings,
        [Parameter(Mandatory)] [string] $OutputRoot,
        [scriptblock] $ReadKey = { Read-AfMenuKey },
        # Called with the queue of step keys (and a RestoreHealth source, if any); the default runs them.
        [scriptblock] $RunBatch = { param([string[]] $Queue, [string] $Source) $null = Invoke-AfRepairBatch -Queue $Queue -Settings $Settings -OutputRoot $OutputRoot -ReadKey $ReadKey -Source $Source },
        # The DISM version and source screen; returns a /Source value or nothing.
        [scriptblock] $SourceScreen = { Invoke-AfDismSourceScreen -Settings $Settings -ReadKey $ReadKey }
    )

    $historyPath = Get-AfHistoryPath -OutputRoot $OutputRoot
    $byLetter = @{}
    foreach ($key in $script:AfRepairSteps.Keys) { $byLetter[$script:AfRepairSteps[$key].Letter] = $key }
    $header = {
        Show-AfBanner -Mode $Settings.Mode
        Write-Host ''
        Write-Host '  Repair system files. Read-only steps start on one key; steps that change' -ForegroundColor White
        Write-Host '  your PC show what they change first. Needs administrator rights.' -ForegroundColor White
    }
    $info = @('Repair system files. Read-only steps start on one key; steps that change your PC show what they change first. Needs administrator rights.')
    while ($true) {
        # Run all first (the usual choice), then the read-only checks, then the steps that
        # change the PC in the order Run all uses them. The three-line summary leaves room
        # for two dividers in the 14-row box; the kind column marks read-only steps.
        $allSeconds = 0.0
        foreach ($key in $script:AfRunAll) { $allSeconds += Get-AfRepairEstimate -Key $key -HistoryPath $historyPath }
        $items = @(@{ Key = 'A'; Label = ('{0,-29}{1,-16}{2}' -f 'Run &all (SFC, 4 DISM, SFC)', 'changes the PC', (Format-AfApprox $allSeconds)); Divider = $true })
        foreach ($key in 'CHECK', 'SCAN', 'V', 'SFC', 'RESTORE', 'CLEANUP') {
            if ($key -eq 'V') {
                $items += @{ Key = 'V'; Label = ('{0,-29}{1,-16}{2}' -f 'DISM &version and source', 'read-only', (Format-AfApprox 10)) }
                continue
            }
            $step = $script:AfRepairSteps[$key]
            $kind = 'read-only'
            if ($step.Changes) { $kind = 'changes the PC' }
            $items += @{ Key = $step.Letter; Label = ('{0,-29}{1,-16}{2}' -f $step.Menu, $kind, (Format-AfApprox (Get-AfRepairEstimate -Key $key -HistoryPath $historyPath))) }
        }
        $items[-1].Divider = $true
        $items += @{ Key = 'B'; Label = '&Back' }
        $items += @{ Key = 'Q'; Label = '&Quit' }

        $choice = Select-AfMenuItem -Title 'Repair system files' -Items $items -Header $header -Info $info -Mode $Settings.Mode -EscapeKey 'B' -ReadKey $ReadKey
        if ($choice -eq 'B') { return }
        if ($choice -eq 'Q') {
            if (Confirm-AfQuit -ReadKey $ReadKey) { $script:AfQuitRequested = $true; return }
            continue
        }
        $queue = @($script:AfRunAll)
        if ($choice -ne 'A') { $queue = @($byLetter[$choice]) }
        try {
            if ($choice -eq 'V') {
                $source = & $SourceScreen
                if ($source) { & $RunBatch @('RESTORE') $source }
            }
            else { & $RunBatch $queue }
        }
        catch { Write-Host ('  The repair stopped: {0}' -f $_.Exception.Message) -ForegroundColor Red }
        Write-Host ''
        Write-Host '  Press any key to return to the repair menu.' -ForegroundColor DarkGray
        $null = & $ReadKey
    }
}
