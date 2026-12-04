# Writes a scan result to disk: AF-<pc id>-<run>-scan.json for tools and later runs,
# and -scan.html for the person at the PC. Both are redacted by default (Core/Redaction.ps1).

# Fixes the menu can run, so the report says where to find them.
$script:AfFixMenuLabels = @{
    'FIX-SFC'          = 'main menu 2, Repair system files: S'
    'FIX-DISM-RESTORE' = 'main menu 2, Repair system files: R'
    'FIX-SPOOLER'      = 'main menu 6, Printers: R'
}

function ConvertTo-AfReportModel {
    [CmdletBinding()]
    param([Parameter(Mandatory)] $Result, [Parameter(Mandatory)] $Redactor)

    $r = $Redactor

    [pscustomobject]@{
        schemaVersion  = 1
        runId          = $Result.RunId
        startedAt      = $Result.StartedAt.ToString('o')
        finishedAt     = $Result.FinishedAt.ToString('o')
        days           = $Result.Days
        redacted       = [bool]$Redactor.Enabled
        machine        = [pscustomobject]@{
            pcId         = Get-AfPcId
            computerName = Protect-AfText -Redactor $r -Text $Result.Machine.ComputerName
            os           = $Result.Machine.OS
            powerShell   = $Result.Machine.PowerShell
            isAdmin      = $Result.Machine.IsAdmin
        }
        stabilityIndex = $Result.StabilityIndex
        evidenceCount  = $Result.EvidenceCount
        steps          = @($Result.Steps | ForEach-Object {
                [pscustomobject]@{ id = $_.Id; name = $_.Name; status = $_.Status; seconds = $_.Seconds; count = $_.Count; summary = Protect-AfText -Redactor $r -Text $_.Summary }
            })
        findings       = @($Result.Findings | ForEach-Object {
                [pscustomobject]@{
                    signatureId = $_.SignatureId
                    title       = $_.Title
                    category    = $_.Category
                    severity    = $_.Severity
                    count       = $_.Count
                    firstSeen   = $_.FirstSeen.ToString('o')
                    lastSeen    = $_.LastSeen.ToString('o')
                    explanation = Protect-AfText -Redactor $r -Text $_.Explanation
                    fixes       = @($_.Fixes)
                    evidence    = @($_.Evidence | ForEach-Object {
                            [pscustomobject]@{
                                time = $_.TimeCreated.ToString('o'); source = $_.Source; provider = $_.Provider
                                eventId = $_.EventId; message = Protect-AfText -Redactor $r -Text $_.Message; path = Protect-AfText -Redactor $r -Text $_.Path
                            }
                        })
                }
            })
    }
}

function ConvertTo-AfHtml {
    param([string] $Text)
    return [System.Net.WebUtility]::HtmlEncode([string]$Text)
}

function ConvertTo-AfHtmlText {
    # Escaped text with http(s) links made clickable and line breaks kept. Links are found
    # after escaping, so log text can never add its own HTML; the tool opens nothing itself.
    param([string] $Text)

    $html = ConvertTo-AfHtml (([string]$Text).Trim())
    $html = [regex]::Replace($html, 'https?://[^\s<]+', {
            param($m)
            $url = $m.Value
            $tail = ''
            # Punctuation or an escaped quote right after a link belongs to the sentence.
            $end = [regex]::Match($url, '((&quot;|&#39;|&gt;|[.,;:!?)\]])+)$')
            if ($end.Success) { $tail = $end.Value; $url = $url.Substring(0, $url.Length - $tail.Length) }
            '<a href="{0}" target="_blank" rel="noopener noreferrer">{0}</a>{1}' -f $url, $tail
        })
    return ($html -replace '\r?\n', '<br>')
}

function Get-AfHtmlMessage {
    # A log message in full. A long one starts folded to its opening words and opens on a
    # click (plain <details>, no script), so nothing is ever cut off.
    param([string] $Text, [int] $Fold = 160)

    $text = ([string]$Text).Trim()
    $full = ConvertTo-AfHtmlText $text
    if ($text.Length -le $Fold -and $text -notmatch '\n') { return $full }
    $flat = $text -replace '\s+', ' '
    $cut = $flat.LastIndexOf(' ', [math]::Min($Fold, $flat.Length - 1))
    if ($cut -lt 40) { $cut = [math]::Min($Fold, $flat.Length) }
    $preview = ConvertTo-AfHtml $flat.Substring(0, $cut)
    return ('<details class="msg"><summary><span class="preview">{0}</span> <span class="more">Show more</span></summary><div>{1}</div></details>' -f $preview, $full)
}

function Get-AfReportArt {
    <#
    .SYNOPSIS
        The look's pictures as data: URIs, so the report stays one offline file. A missing
        picture is left out and the report shows text instead. Branded: the Wrench badge and
        the AUTO-FIXER mosaic. Plain: the four-bar mark and the business lockup, black on light
        pages and white on dark ones.
    #>
    [CmdletBinding()]
    param([ValidateSet('Branded', 'Plain')] [string] $Style = 'Branded')

    $dir = Join-Path $script:AfModuleRoot 'Gui\Art'
    $uri = {
        param($name)
        $path = Join-Path $dir $name
        if (-not (Test-Path -LiteralPath $path)) { return $null }
        'data:image/png;base64,' + [Convert]::ToBase64String([IO.File]::ReadAllBytes($path))
    }
    if ($Style -eq 'Plain') {
        return @{ Mark = (& $uri 'logo-plain-black.png'); MarkDark = (& $uri 'logo-plain-white.png')
            Word = (& $uri 'wordmark-plain-black.png'); WordDark = (& $uri 'wordmark-plain-white.png') }
    }
    # One badge for both themes: it sits on its own dark tile, like the console's art tile.
    return @{ Mark = (& $uri 'logo-branded-dark.png'); MarkDark = $null; Word = (& $uri 'wordmark-herd.png'); WordDark = $null }
}

function Get-AfReportPicture {
    # An <img>, with a dark-theme copy when there is one. Empty when the picture is missing.
    param([string] $Light, [string] $Dark, [string] $Class, [string] $Alt)
    if (-not $Light) { return '' }
    $img = '<img class="{0}" src="{1}" alt="{2}">' -f $Class, $Light, $Alt
    if (-not $Dark) { return $img }
    return '<picture><source srcset="{0}" media="(prefers-color-scheme: dark)">{1}</picture>' -f $Dark, $img
}

function Get-AfHtmlReport {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)] $Model,
        # The look from Settings: Branded (Herd of Helpers, Wrench) or Plain (no mascot).
        [ValidateSet('Branded', 'Plain')] [string] $Style = 'Branded'
    )

    $e = { param($t) ConvertTo-AfHtml $t }
    $sb = New-Object System.Text.StringBuilder

    $findingCount = @($Model.findings).Count
    $headline = 'No known problems found in the last {0} days.' -f $Model.days
    if ($findingCount -gt 0) { $headline = '{0} problem(s) found in the last {1} days.' -f $findingCount, $Model.days }
    $redactedHtml = '<strong class="bad">redacted</strong>'
    $alert = ''
    if (-not $Model.redacted) {
        $redactedHtml = '<strong class="bad">NOT redacted</strong>'
        $alert = '<div class="alert">NOT redacted - handle this file with care. It holds real names, serial numbers and addresses.</div>'
    }
    $adminHtml = '<strong class="warn">No</strong>'
    if ($Model.machine.isAdmin) { $adminHtml = '<strong class="ok">Yes</strong>' }
    $stability = 'n/a'
    if ($null -ne $Model.stabilityIndex) { $stability = '{0:N1} / 10' -f $Model.stabilityIndex }

    # Stability gauge (0-10) and the severity strip, the same in both looks.
    $gauge = ''
    if ($null -ne $Model.stabilityIndex) {
        $value = [math]::Max(0.0, [math]::Min(10.0, [double]$Model.stabilityIndex))
        $level = 'bad'
        if ($value -ge 8) { $level = 'ok' } elseif ($value -ge 5) { $level = 'warn' }
        $gauge = ('<div class="gauge" role="img" aria-label="Stability {0:N1} out of 10"><div class="gauge-fill {1}" style="width:{2}%"></div></div>' -f
            $value, $level, [math]::Round($value * 10))
    }
    $strip = New-Object System.Text.StringBuilder
    foreach ($sev in 'Critical', 'High', 'Medium', 'Low', 'Info') {
        $n = @($Model.findings | Where-Object { [string]$_.severity -eq $sev }).Count
        $dim = ''
        if ($n -eq 0) { $dim = ' none' }
        [void]$strip.Append(('<div class="sev {0}{1}"><b>{2}</b><span>{0}</span></div>' -f $sev, $dim, $n))
    }
    $art = Get-AfReportArt -Style $Style
    $word = Get-AfReportPicture -Light $art.Word -Dark $art.WordDark -Class 'wordmark' -Alt 'Auto-Fixer'
    $mark = Get-AfReportPicture -Light $art.Mark -Dark $art.MarkDark -Class 'mark' -Alt ''
    # Plain's lockup already holds the four-bar mark; show the mark alone only without it.
    if ($Style -eq 'Plain' -and $word) { $mark = '' }
    $look = 'af-' + $Style.ToLowerInvariant()
    $footer = 'Auto-Fixer'
    if ($Style -eq 'Branded') { $footer = 'Auto-Fixer &middot; made by the Herd of Helpers' }

    [void]$sb.Append(@"
<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>Auto-Fixer report $(& $e $Model.runId)</title>
<style>
:root { --bg:#fff; --fg:#1d1d1f; --muted:#5f6368; --line:#e0e0e0; --card:#f7f7f8; --zebra:rgba(43,108,176,.05);
  --critical:#b3261e; --high:#d9480f; --medium:#b7791f; --low:#2b6cb0; --info:#5f6368;
  --ok:#2f855a; --warn:#b7791f; --bad:#c53030; --link:#1a5fb4; --alert-bg:#fde8e8; }
/* Edge and Chrome follow the Windows light/dark app setting through this query. */
@media (prefers-color-scheme: dark) { :root { --bg:#151517; --fg:#ececec; --muted:#a0a0a8; --line:#33343a; --card:#1e1f23;
  --zebra:rgba(255,255,255,.04); --critical:#e5534b; --high:#f0883e; --medium:#d29922; --low:#4c8ed9; --info:#8b949e;
  --ok:#57ab5a; --warn:#d29922; --bad:#f47067; --link:#6cb6ff; --alert-bg:#3d1d1d; } }
body { margin:0; background:var(--bg); color:var(--fg); font:15px/1.5 "Segoe UI", system-ui, sans-serif; }
main { max-width:960px; margin:0 auto; padding:24px 16px 48px; }
h1 { font-size:24px; margin:0 0 4px; } h2 { font-size:18px; margin:32px 0 8px; }
.muted { color:var(--muted); } .card { background:var(--card); border:1px solid var(--line); border-radius:8px; padding:16px; margin:12px 0; }
.badge { display:inline-block; padding:2px 8px; border-radius:999px; color:#fff; font-size:12px; font-weight:600; margin-right:8px; }
.Critical { background:var(--critical); } .High { background:var(--high); } .Medium { background:var(--medium); } .Low { background:var(--low); } .Info { background:var(--info); }
table { width:100%; border-collapse:collapse; font-size:13px; } th, td { text-align:left; padding:6px 8px; border-bottom:1px solid var(--line); vertical-align:top; }
code { font-family:Consolas, monospace; font-size:12px; } details summary { cursor:pointer; color:var(--muted); margin-top:8px; }
.Done { color:var(--ok); } .Skipped { color:var(--medium); } .Failed { color:var(--critical); }
.ok { color:var(--ok); } .warn { color:var(--warn); } .bad { color:var(--bad); }
.alert { background:var(--alert-bg); color:var(--bad); border:1px solid var(--bad); border-radius:8px; padding:12px 16px; margin:12px 0; font-weight:600; }
a { color:var(--link); word-break:break-all; } tr:nth-child(even) td { background:var(--zebra); }
details.msg summary { color:inherit; margin:0; } details.msg .more { color:var(--link); font-weight:600; white-space:nowrap; }
details.msg[open] summary .preview { display:none; } details.msg[open] summary .more::after { content:" (show less)"; font-weight:400; }
/* Header, stability gauge and severity strip (both looks). */
.hero { display:flex; align-items:center; gap:16px; margin:0 0 8px; }
.hero h1 { margin:0; } .mark { width:56px; height:56px; display:block; }
.wordmark { height:34px; display:block; margin:0 0 4px; }
.gauge { height:10px; background:var(--line); border-radius:999px; overflow:hidden; margin:10px 0 4px; }
.gauge-fill { height:100%; border-radius:999px; } .gauge-fill.ok { background:var(--ok); } .gauge-fill.warn { background:var(--warn); } .gauge-fill.bad { background:var(--bad); }
.strip { display:grid; grid-template-columns:repeat(5, 1fr); gap:8px; margin:12px 0; }
.sev { border-radius:8px; padding:8px 10px; color:#fff; } .sev b { display:block; font-size:22px; line-height:1.1; } .sev span { font-size:12px; }
.sev.none { opacity:.35; } .foot { margin-top:32px; padding-top:12px; border-top:1px solid var(--line); color:var(--muted); font-size:13px; }
/* Branded: the Herd look. Wrench sits on a dark tile, a warm band leads the page. */
.af-branded .hero { padding:16px; border-radius:12px; background:linear-gradient(120deg, #12343b 0%, #1f5f5b 55%, #c8742a 100%); color:#fff; }
.af-branded .hero .muted { color:#e6efe9; } .af-branded .mark { background:#1e1f23; border-radius:12px; padding:4px; }
.af-branded .card { border-left:4px solid #1f8a83; } .af-branded h2 { color:#1f8a83; }
.af-branded .foot { color:#1f8a83; font-weight:600; }
/* Plain: quiet, professional, no mascot. */
.af-plain .hero { padding:0 0 12px; border-bottom:2px solid var(--fg); }
.af-plain .sev { color:var(--fg); background:var(--card) !important; border:1px solid var(--line); border-top:4px solid; }
.af-plain .sev.Critical { border-top-color:var(--critical); } .af-plain .sev.High { border-top-color:var(--high); } .af-plain .sev.Medium { border-top-color:var(--medium); }
.af-plain .sev.Low { border-top-color:var(--low); } .af-plain .sev.Info { border-top-color:var(--info); }
@media (prefers-color-scheme: dark) { .af-branded h2, .af-branded .foot { color:#5fc9c0; } .af-branded .card { border-left-color:#5fc9c0; } }
/* Paper: white page, colours kept on badges and bars, evidence folded open. */
@media print { :root { --bg:#fff; --fg:#000; --card:#fff; --muted:#444; --line:#bbb; --zebra:transparent; }
  * { -webkit-print-color-adjust:exact; print-color-adjust:exact; } main { max-width:none; padding:0; }
  .card { break-inside:avoid; } details > *:not(summary) { display:block; }
  details::details-content { content-visibility:visible; display:block; } }
</style></head><body class="$look"><main>
<header class="hero">$mark<div>$word<h1>Auto-Fixer report</h1>
<span class="muted">Scan of the last $(& $e $Model.days) days &middot; run $(& $e $Model.runId)</span></div></header>
$alert
<p class="muted">PC id $(& $e $Model.machine.pcId) &middot; $(& $e $Model.machine.computerName) &middot; $(& $e $Model.machine.os) &middot; run $(& $e $Model.runId)</p>
<div class="card"><strong>$(& $e $headline)</strong><br>
<span class="muted">Stability index $(& $e $stability) &middot; $(& $e $Model.evidenceCount) log entries checked &middot; administrator: $adminHtml &middot; sensitive data: $redactedHtml</span>
$gauge</div>
<div class="strip">$($strip.ToString())</div>
<h2>Findings</h2>
"@)

    if ($findingCount -eq 0) {
        [void]$sb.Append('<p class="muted">Nothing matched a known problem signature.</p>')
    }
    foreach ($f in $Model.findings) {
        $fixes = 'Advice only'
        if (@($f.fixes).Count -gt 0) {
            $fixes = (@($f.fixes) | ForEach-Object {
                    $label = '<code>' + (& $e $_) + '</code>'
                    if ($script:AfFixMenuLabels.ContainsKey([string]$_)) { $label += ' (' + (& $e $script:AfFixMenuLabels[[string]$_]) + ')' }
                    $label
                }) -join ', '
        }
        [void]$sb.Append(@"
<div class="card"><span class="badge $(& $e $f.severity)">$(& $e $f.severity)</span><strong>$(& $e $f.title)</strong>
<p>$(ConvertTo-AfHtmlText $f.explanation)</p>
<p class="muted">Suggested fixes: $fixes</p>
<details><summary>Evidence ($(& $e $f.count) entries, newest first)</summary><table><tr><th>Time</th><th>Source</th><th>Event</th><th>Message</th></tr>
"@)
        foreach ($ev in $f.evidence) {
            [void]$sb.Append(('<tr><td>{0}</td><td>{1}</td><td>{2} {3}</td><td>{4}</td></tr>' -f
                    (& $e ([datetime]$ev.time).ToString('yyyy-MM-dd HH:mm')), (& $e $ev.source), (& $e $ev.provider), (& $e $ev.eventId), (Get-AfHtmlMessage $ev.message)))
        }
        [void]$sb.Append('</table></details></div>')
    }

    [void]$sb.Append('<h2>What was checked</h2><table><tr><th>Step</th><th>Result</th><th>Items</th><th>Time</th></tr>')
    foreach ($s in $Model.steps) {
        [void]$sb.Append(('<tr><td>{0}</td><td class="{1}">{1}: {2}</td><td>{3}</td><td>{4} s</td></tr>' -f
                (& $e $s.name), (& $e $s.status), (& $e $s.summary), (& $e $s.count), (& $e $s.seconds)))
    }
    [void]$sb.Append('</table><p class="muted">Auto-Fixer only read logs during this scan. Nothing on this PC was changed.</p>')
    [void]$sb.Append(('<p class="foot">{0}</p></main></body></html>' -f $footer))
    return $sb.ToString()
}

function Export-AutoFixerReport {
    <#
    .SYNOPSIS
        Saves a scan as AF-<pc id>-<run>-scan.json (for tools and the viewer) and -scan.html (for
        the person at the PC) in this PC's folder. Returns Folder, Json and Html paths.
        Sensitive data is redacted unless -IncludeSensitive is given.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] $Result,
        [string] $OutputRoot = (Join-Path $env:ProgramData 'AutoFixer\Runs'),
        # Reuse the on-screen redactor so placeholders match between screen and file.
        $Redactor,
        # Saves real values. Callers must confirm with the technician first (Confirm-AfSaveSensitive).
        [switch] $IncludeSensitive,
        # The look from Settings (Branded or Plain); the saved .json is the same either way.
        [ValidateSet('Branded', 'Plain')] [string] $Style = 'Branded'
    )

    if ($IncludeSensitive) {
        $Redactor = New-AfRedactor -Disabled
    }
    elseif (-not $Redactor -or -not $Redactor.Enabled) {
        $Redactor = New-AfRedactor -Names @($Result.Machine.UserName, $Result.Machine.ComputerName, $Result.Machine.Domain)
    }

    $stem = New-AfLogStem -OutputRoot $OutputRoot -Kind 'scan' -Extension 'json', 'html' -Stamp $Result.RunId
    $saved = [pscustomobject]@{ Folder = (Split-Path $stem -Parent); Json = "$stem.json"; Html = "$stem.html" }
    $model = ConvertTo-AfReportModel -Result $Result -Redactor $Redactor

    $model | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $saved.Json -Encoding UTF8
    Get-AfHtmlReport -Model $model -Style $Style | Set-Content -LiteralPath $saved.Html -Encoding UTF8
    return $saved
}
