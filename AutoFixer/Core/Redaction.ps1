# Sensitive data is redacted in every output (screen, saved scans and logs)
# unless the technician turns that off. Values are "scrambled" into stable
# placeholders such as <IP-1> or <EMAIL-2>: the same value gets the same
# placeholder within a run, so evidence can still be compared, but the real
# value cannot be recovered. The mapping is never written anywhere.

# Applied in this order: these patterns, then known names, then profile paths.
# Patterns go first so a name inside an email address does not break the match;
# profile paths go last so C:\Users\<name> reuses the name's placeholder.
# MAC comes before IPv6 because both use colons.
# A Tailscale name (device.tailnet.ts.net) is hidden up to .ts.net, so the
# reader still sees it was Tailscale. IPv4 skips a number that follows the word
# "version" (e.g. "Version : 3.1.20.4"), which is an app version, not an address.
$script:AfRedactionRules = @(
    @{ Kind = 'KEY'; Pattern = '\b[A-Z0-9]{5}(?:-[A-Z0-9]{5}){4}\b' }
    @{ Kind = 'EMAIL'; Pattern = '\b[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b' }
    @{ Kind = 'HOST'; Pattern = '(?i)\b[a-z0-9-]+(?:\.[a-z0-9-]+)*(?=\.ts\.net\b)' }
    @{ Kind = 'SID'; Pattern = '\bS-1-5-21(?:-\d+){3,4}\b' }
    @{ Kind = 'MAC'; Pattern = '\b[0-9A-Fa-f]{2}(?:[:-][0-9A-Fa-f]{2}){5}\b' }
    @{ Kind = 'IP'; Pattern = '(?<!(?i:version)[\s:=]{0,8})\b(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)\b' }
    @{ Kind = 'IP'; Pattern = '(?i)\b(?:[0-9a-f]{1,4}:){7}[0-9a-f]{1,4}\b|(?i)\bfe80::[0-9a-f:%]+' }
)

# \\server\share left after the known names: both parts are hidden, and a part that is
# already a placeholder (such as <IP-1> or <NAME-2>) is kept. Skips \\?\ and \\.\ device
# paths. A share name with spaces is only hidden up to the first space here, so callers
# add full printer and share paths as names (Add-AfRedactionName) whenever they know them.
$script:AfUncRule = '(?<=(?<![\\])\\\\)(?<server><[A-Z]+-\d+>|[A-Za-z0-9][^\\/\s"''<>]*)\\(?<share><[A-Z]+-\d+>|[^\\/\s"''<>]+)'

# Windows built-in account and group words. They are never hidden as names: when
# Auto-Fixer runs as the SYSTEM account the "user name" is SYSTEM, and hiding it would
# turn "System Restore" into "<NAME-3> Restore".
$script:AfNameStopList = @(
    'SYSTEM', 'NT AUTHORITY', 'AUTHORITY', 'LOCAL SERVICE', 'NETWORK SERVICE', 'LocalSystem',
    'Administrator', 'Administrators', 'Admin', 'Guest', 'User', 'Users', 'Public', 'Default',
    'DefaultAccount', 'WDAGUtilityAccount', 'WORKGROUP', 'Everyone', 'BUILTIN'
)

function Test-AfRedactableName {
    # True when a value is worth hiding as a name: longer than 2 characters and not a
    # Windows built-in word from the stop-list (compared without case).
    param([AllowNull()] [AllowEmptyString()] [string] $Name)
    if (-not $Name -or $Name.Trim().Length -le 2) { return $false }
    # 'NT AUTHORITY\SYSTEM' is skipped too: every part of it is a built-in word.
    $pieces = @($Name -split '[\\@/]' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    return (@($pieces | Where-Object { $script:AfNameStopList -notcontains $_ }).Count -gt 0)
}

# C:\Users\<name>\... - the profile folder name is usually a user's name.
$script:AfProfileRule = @{ Kind = 'USER'; Pattern = '(?i)(?<=\b[A-Z]:\\Users\\)(?!<|Public\b|Default\b|All Users\b)[^\\/\s"''<>]+' }

# Placeholder serials that makers ship instead of a real one; never worth hiding.
$script:AfJunkSerialPattern = '(?i)^(?:0+|to be filled.*|default string|system serial number|not specified|none|n/a|chassis serial number|base board serial number|\s*)$'

function Get-AfMachineSerial {
    <#
    .SYNOPSIS
        This PC's serial numbers: the BIOS serial (the service tag on Dell, Lenovo
        and HP), the motherboard serial and each disk's serial. Read-only.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    if (-not $IsWindows -and $PSVersionTable.PSEdition -eq 'Core') { return @() }
    $sources = @(
        @{ Class = 'Win32_BIOS'; Property = 'SerialNumber' }
        @{ Class = 'Win32_BaseBoard'; Property = 'SerialNumber' }
        @{ Class = 'Win32_DiskDrive'; Property = 'SerialNumber' }
    )
    $serials = foreach ($source in $sources) {
        try {
            Get-CimInstance -ClassName $source.Class -ErrorAction Stop |
                ForEach-Object { ([string]$_.($source.Property)).Trim() }
        }
        catch { Write-Verbose ('Could not read {0}: {1}' -f $source.Class, $_.Exception.Message) }
    }
    return @($serials | Where-Object { $_ -and $_.Length -gt 3 -and $_ -notmatch $script:AfJunkSerialPattern } | Sort-Object -Unique)
}

function New-AfRedactor {
    <#
    .SYNOPSIS
        Creates the redactor for one run. -Disabled passes text through unchanged.
    #>
    [CmdletBinding()]
    param(
        # Exact values to hide: by default this PC's user, machine and domain names.
        [string[]] $Names = @([Environment]::UserName, [Environment]::MachineName, [Environment]::UserDomainName),
        # Serial numbers and service tags to hide: by default this PC's own.
        [string[]] $Serials = @(Get-AfMachineSerial),
        [switch] $Disabled
    )

    # Short names (2 characters or fewer) and built-in words such as SYSTEM would wreck
    # normal text, so they are skipped.
    $known = @($Names | Where-Object { Test-AfRedactableName $_ } | Sort-Object -Unique | Sort-Object Length -Descending)
    $serialList = @($Serials | Where-Object { $_ -and $_.Length -gt 3 -and $_ -notmatch $script:AfJunkSerialPattern } |
            Sort-Object -Unique | Sort-Object Length -Descending)
    [pscustomobject]@{
        PSTypeName = 'AutoFixer.Redactor'
        Enabled    = -not $Disabled
        Names      = $known
        Serials    = $serialList
        Map        = @{}
        Counters   = @{}
    }
}

function Add-AfRedactionName {
    <#
    .SYNOPSIS
        Adds names found during a run (servers, domains, accounts) to the redactor.
        Each name is also hidden by its parts: 'fs01.contoso.local' adds 'fs01', and
        'CONTOSO\jdoe' adds 'CONTOSO' and 'jdoe'. A \\server\share path is the exception:
        it is hidden only as a path (whole, and as \\server), never by its bare parts, so a
        share called 'printer' or 'HP' never blanks those words in Auto-Fixer's own text or
        in file names. Other \\server\share mentions are caught by the UNC rule.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Redactor,
        [string[]] $Names = @()
    )

    $parts = foreach ($name in $Names) {
        if (-not $name) { continue }
        $name
        if ($name -match '^\\\\(?<server>[^\\/\s]+)') { '\\' + $Matches.server; continue }
        foreach ($piece in ($name -split '[\\@/]')) { $piece; ($piece -split '\.')[0] }
    }
    $Redactor.Names = @(@($Redactor.Names) + @($parts) | Where-Object { Test-AfRedactableName $_ } | Sort-Object -Unique | Sort-Object Length -Descending)
}

function Get-AfRedactionToken {
    param([Parameter(Mandatory)] $Redactor, [Parameter(Mandatory)] [string] $Kind, [Parameter(Mandatory)] [string] $Value)

    $key = '{0}|{1}' -f $Kind, $Value.ToLowerInvariant()
    if (-not $Redactor.Map.ContainsKey($key)) {
        $next = 1
        if ($Redactor.Counters.ContainsKey($Kind)) { $next = $Redactor.Counters[$Kind] + 1 }
        $Redactor.Counters[$Kind] = $next
        $Redactor.Map[$key] = '<{0}-{1}>' -f $Kind, $next
    }
    return $Redactor.Map[$key]
}

function Invoke-AfRedactionRule {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Redactor', Justification = 'Used inside the MatchEvaluator script block.')]
    param($Redactor, [hashtable] $Rule, [string] $Text)
    $kind = $Rule.Kind
    $evaluator = [System.Text.RegularExpressions.MatchEvaluator] {
        param($m)
        Get-AfRedactionToken -Redactor $Redactor -Kind $kind -Value $m.Value
    }
    return [regex]::Replace($Text, $Rule.Pattern, $evaluator)
}

function Protect-AfText {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] [AllowNull()] $Redactor,
        [AllowNull()] [AllowEmptyString()] [string] $Text
    )

    if (-not $Text -or $null -eq $Redactor -or -not $Redactor.Enabled) { return $Text }

    foreach ($rule in $script:AfRedactionRules) {
        $Text = Invoke-AfRedactionRule -Redactor $Redactor -Rule $rule -Text $Text
    }
    # Serials only match as a whole word, so a short service tag can't eat part of another value.
    foreach ($serial in @($Redactor.Serials)) {
        $token = Get-AfRedactionToken -Redactor $Redactor -Kind 'SERIAL' -Value $serial
        $Text = [regex]::Replace($Text, '(?<![A-Za-z0-9])' + [regex]::Escape($serial) + '(?![A-Za-z0-9])', $token, 'IgnoreCase')
    }
    foreach ($name in $Redactor.Names) {
        $token = Get-AfRedactionToken -Redactor $Redactor -Kind 'NAME' -Value $name
        $Text = [regex]::Replace($Text, [regex]::Escape($name), $token, 'IgnoreCase')
    }
    $uncEvaluator = [System.Text.RegularExpressions.MatchEvaluator] {
        param($m)
        $server = $m.Groups['server'].Value
        $share = $m.Groups['share'].Value
        if ($server -notlike '<*') { $server = Get-AfRedactionToken -Redactor $Redactor -Kind 'HOST' -Value $server }
        if ($share -notlike '<*') { $share = Get-AfRedactionToken -Redactor $Redactor -Kind 'SHARE' -Value $share }
        '{0}\{1}' -f $server, $share
    }
    $Text = [regex]::Replace($Text, $script:AfUncRule, $uncEvaluator)
    $Text = Invoke-AfRedactionRule -Redactor $Redactor -Rule $script:AfProfileRule -Text $Text
    return $Text
}

# Set only inside the window's background runs (Gui\Window.ps1): the answers the user already
# gave in the window's "Are you sure?" dialog, by prompt text. A prompt with no answer here
# still goes to -ReadKey, which the window sets to say N, so anything unexpected is a No.
$script:AfGuiRun = $null

function Test-AfStopRequested {
    # True once the window's Stop button was pressed (and confirmed) for the task that is
    # running. Always false in the console.
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    [bool]($script:AfGuiRun -and $script:AfGuiRun.Sync -and $script:AfGuiRun.Sync.StopRequested)
}

function Read-AfYesNo {
    <#
    .SYNOPSIS
        One-key "Are you sure?": Y returns $true, N or Esc returns $false. Any other key
        shows "Command unknown. Press Y or N to continue."; a second unknown key
        returns $null, which callers treat as "cancel, nothing done".
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Prompt,
        # Returns one key as a [char]. Tests pass their own; the default reads the keyboard.
        [scriptblock] $ReadKey = { Read-AfKey }
    )

    if ($script:AfGuiRun -and $script:AfGuiRun.Answers -and $script:AfGuiRun.Answers.ContainsKey($Prompt)) {
        $answer = [bool]$script:AfGuiRun.Answers[$Prompt]
        Write-Host ('  {0} [Y/N] {1} (answered in the window)' -f $Prompt, @{ $true = 'Y'; $false = 'N' }[$answer])
        return $answer
    }
    Write-Host ('  {0} [Y/N] ' -f $Prompt) -NoNewline
    for ($attempt = 1; $attempt -le 2; $attempt++) {
        $key = [string](& $ReadKey)
        if ($key -eq 'Y') { Write-Host 'Y'; return $true }
        if ($key -eq 'N') { Write-Host 'N'; return $false }
        # Esc backs out the same way it does in the menus.
        if ($key -eq 'Escape' -or $key -eq [string][char]27) { Write-Host 'Esc'; return $false }
        Write-Host ''
        if ($attempt -eq 1) { Write-Host '  Command unknown. Press Y or N to continue. ' -ForegroundColor Yellow -NoNewline }
    }
    Write-Host '  Command unknown again. Going back, nothing was changed.' -ForegroundColor Yellow
    return $null
}

function Read-AfKey {
    # One key press without Enter. Falls back to the first typed character where the
    # console can't read single keys (for example the PowerShell ISE).
    try { return [Console]::ReadKey($true).KeyChar }
    catch {
        $line = [string](Read-Host)
        if ($line) { return $line[0] }
        return [char]0
    }
}

function Get-AfRedactionLabel {
    <#
    .SYNOPSIS
        One wording for where sensitive data is hidden, from both privacy switches:
        Show sensitive data on screen, and Save reports without redaction.
        Banner is the console strip value, Status the window's bottom bar text.
    #>
    [CmdletBinding()]
    param([bool] $ShowSensitive, [bool] $SaveSensitive)

    $banner = 'ON'
    $status = 'redacted'
    if ($ShowSensitive -and $SaveSensitive) { $banner = 'OFF'; $status = 'shown on screen; reports NOT redacted' }
    elseif ($ShowSensitive) { $banner = 'screen OFF'; $status = 'shown on screen; reports redacted' }
    elseif ($SaveSensitive) { $banner = 'reports OFF'; $status = 'redacted on screen; reports NOT redacted' }
    [pscustomobject]@{ Banner = $banner; Status = $status; AllRedacted = -not ($ShowSensitive -or $SaveSensitive) }
}

function Confirm-AfSaveSensitive {
    <#
    .SYNOPSIS
        The "are you sure?" gate before unredacted data is written to disk.
        Returns $true only when the technician presses Y.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([scriptblock] $ReadKey = { Read-AfKey })

    Write-Host ''
    Write-Host '  WARNING: you are about to SAVE reports WITHOUT redaction.' -ForegroundColor Red
    Write-Host '  User names, PC names, serial numbers, IP and MAC addresses, emails and file' -ForegroundColor Red
    Write-Host '  paths will be readable by anyone who gets the report files.' -ForegroundColor Red
    return ((Read-AfYesNo -Prompt 'Are you sure?' -ReadKey $ReadKey) -eq $true)
}
