# SFC and DISM repairs. No real SFC or DISM runs here: the batch gets a fake runner
# that records each command, and keys come from a queue. A queue that runs dry fails
# the test, which proves no extra question was asked.
BeforeDiscovery {
    # -Skip is decided during discovery, before BeforeAll runs.
    $script:OnWindows = [Environment]::OSVersion.Platform -eq 'Win32NT'
}

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\AutoFixer\AutoFixer.psd1') -Force

    function New-KeyReader([string[]] $Keys = @()) {
        $queue = [System.Collections.Queue]::new()
        foreach ($k in $Keys) { $queue.Enqueue($k) }
        return { $queue.Dequeue() }.GetNewClosure()
    }

    function New-FakeRunner([System.Collections.ArrayList] $Calls, [object[]] $Results = @()) {
        $queue = [System.Collections.Queue]::new()
        foreach ($r in $Results) { $queue.Enqueue($r) }
        return {
            param($FilePath, $Arguments)
            $null = $Calls.Add(('{0} {1}' -f ($FilePath -replace '^.*\\', ''), $Arguments))
            if ($queue.Count -gt 0) { return $queue.Dequeue() }
            [pscustomobject]@{ Outcome = 'Completed'; ExitCode = 0; Seconds = 2; Messages = @('The operation completed successfully.') }
        }.GetNewClosure()
    }

    function New-BatchParams([string[]] $Queue, [string] $Mode = 'Standard', [bool] $Online = $false, [string[]] $Keys = @()) {
        @{
            Queue        = $Queue
            Settings     = [pscustomobject]@{ SchemaVersion = 1; Mode = $Mode; ShowSensitive = $false; SaveSensitive = $false; Online = $Online }
            OutputRoot   = $script:Runs
            ReadKey      = (New-KeyReader $Keys)
            IsAdmin      = $true
            Redactor     = (New-AfRedactor -Names 'TESTPC-01', 'alice' -Serials 'SN12345678')
            RunStep      = (New-FakeRunner $script:Calls)
            RestorePoint = $script:PointOk
            Restart      = $script:RestartCall
            IsBusy       = { $false }
            # Never the real registry: a test PC may itself be waiting for a restart.
            PendingRestart = { @() }
            # The real verdict logic on a PC whose DISM matches Windows, so no test depends on the runner.
            SourceCheck  = { param($Online, $LastCode) & (Get-Module AutoFixer) { param($o, $c) [pscustomobject]@{ Findings = @(Get-AfDismSourceVerdict -Os ([pscustomobject]@{ Build = 26100 }) -Dism ([pscustomobject]@{ Build = 26100 }) -LastCode $c -Online $o) } } $Online $LastCode }
        }
    }

    # Returns the run object and everything written to the screen.
    function Invoke-TestBatch([hashtable] $P) {
        $output = InModuleScope AutoFixer -Parameters @{ P = $P } { param($P) Invoke-AfRepairBatch @P 6>&1 }
        [pscustomobject]@{
            Run  = @($output | Where-Object { $_.PSObject.Properties['Steps'] })[0]
            Text = (@($output | Where-Object { $_ -is [System.Management.Automation.InformationRecord] }) | ForEach-Object { [string]$_.MessageData }) -join "`n"
        }
    }
}

Describe 'Repair step details' {
    It 'adds /LimitAccess to RestoreHealth only while the Online switch is off' {
        InModuleScope AutoFixer {
            Get-AfRepairArgumentList -Key 'RESTORE' -Online $false | Should -Be '/Online /Cleanup-Image /RestoreHealth /LimitAccess'
            Get-AfRepairArgumentList -Key 'RESTORE' -Online $true | Should -Be '/Online /Cleanup-Image /RestoreHealth'
            Get-AfRepairArgumentList -Key 'SCAN' -Online $false | Should -Be '/Online /Cleanup-Image /ScanHealth'
            Get-AfRepairArgumentList -Key 'RESTORE' -Online $true -Source 'wim:E:\sources\install.wim:6' | Should -Be '/Online /Cleanup-Image /RestoreHealth /Source:wim:E:\sources\install.wim:6 /LimitAccess'
        }
    }

    It 'reads SFC and DISM percentages, including a comma decimal' {
        InModuleScope AutoFixer {
            Get-AfPercent 'Verification 45% complete.' | Should -Be 45
            Get-AfPercent '[=====        12.5%       ]' | Should -Be 12.5
            Get-AfPercent '[=====        12,5%       ]' | Should -Be 12.5
            Get-AfPercent 'Beginning system scan.' | Should -BeNullOrEmpty
            Get-AfPercent 'Used 250% more' | Should -BeNullOrEmpty
        }
    }

    It 'explains the common exit codes' {
        InModuleScope AutoFixer {
            Get-AfExitText 0 | Should -Be '0 (finished)'
            Get-AfExitText 3010 | Should -Be '3010 (finished, restart needed)'
            Get-AfExitText 740 | Should -Match 'administrator'
            Get-AfExitText -2146498529 | Should -Be '0x800F081F (repair source files could not be found)'
            Get-AfExitText 5 | Should -Be '5 (0x00000005)'
        }
    }

    It 'marks which steps change the PC' {
        InModuleScope AutoFixer {
            @($script:AfRepairSteps.Keys | Where-Object { $script:AfRepairSteps[$_].Changes }) | Should -Be @('SFC', 'RESTORE', 'CLEANUP')
        }
    }

    It 'calls taskkill and shutdown by their full path in System32 or Sysnative' {
        InModuleScope AutoFixer {
            Get-AfSystemToolPath 'taskkill.exe' | Should -Match '^[A-Za-z]:\\.+\\(System32|Sysnative)\\taskkill\.exe$'
        }
        $source = Get-Content (Join-Path $PSScriptRoot '..\AutoFixer\Fixes\SystemFiles.ps1') -Raw
        $source | Should -Not -Match "-FilePath\s+'(taskkill|shutdown)\.exe'"
        $source | Should -Not -Match '&\s*(taskkill|shutdown)(\.exe)?\s'
        $source | Should -Match "Get-AfSystemToolPath 'taskkill\.exe'"
        $source | Should -Match "Get-AfSystemToolPath 'shutdown\.exe'"
    }
}

Describe 'Restore point check' {
    It 'reports how many restore points and shadow copies Windows lists' {
        Mock Get-CimInstance -ModuleName AutoFixer -ParameterFilter { $ClassName -eq 'SystemRestore' } -MockWith {
            [pscustomobject]@{ SequenceNumber = 4; CreationTime = '20261024175700.000000-000' }
            [pscustomobject]@{ SequenceNumber = 3; CreationTime = '20261023080000.000000-000' }
        }
        Mock Get-CimInstance -ModuleName AutoFixer -ParameterFilter { $ClassName -eq 'Win32_ShadowCopy' } -MockWith { [pscustomobject]@{ ID = 'x' } }
        InModuleScope AutoFixer { Get-AfRestorePointSummary } |
            Should -Be 'System Restore lists 2 restore point(s), newest 2026-10-24 17:57 UTC; Windows holds 1 shadow copy snapshot(s).'
    }

    Context 'making a restore point' {
        BeforeEach {
            # Old point 3 is 31 hours old. $script:Listed is how many checks pass before point 4 shows.
            $script:Checks = 0
            Mock Invoke-CimMethod -ModuleName AutoFixer -MockWith { [pscustomobject]@{ ReturnValue = 0 } }
            Mock Get-CimInstance -ModuleName AutoFixer -ParameterFilter { $ClassName -eq 'Win32_ShadowCopy' } -MockWith { }
            Mock Get-CimInstance -ModuleName AutoFixer -ParameterFilter { $ClassName -eq 'SystemRestore' } -MockWith {
                $script:Checks++
                [pscustomobject]@{ SequenceNumber = 3; CreationTime = '20261024180000.000000-000' }
                if ($script:Checks -gt $script:Listed) { [pscustomobject]@{ SequenceNumber = 4; CreationTime = '20261026010000.000000-000' } }
            }
        }

        It 'waits for Windows to list the new point' {
            $script:Listed = 4
            $point = InModuleScope AutoFixer { New-AfRestorePoint -Sleep { } -Now { [datetime]'2026-10-26 01:00' } }
            $point.Ok | Should -BeTrue
            $script:Checks | Should -Be 5
        }

        It 'gives the 24-hour reason only when the newest point is under 24 hours old' {
            $script:Listed = 999
            $point = InModuleScope AutoFixer { New-AfRestorePoint -Sleep { } -Now { [datetime]'2026-10-25 08:00' } }
            $point.Ok | Should -BeFalse
            $point.Reason | Should -Match 'last 24 hours'
        }

        It 'says the point is not listed yet when the newest point is older than 24 hours' {
            $script:Listed = 999
            $point = InModuleScope AutoFixer { New-AfRestorePoint -WaitSeconds 6 -Sleep { } -Now { [datetime]'2026-10-26 01:00' } }
            $point.Ok | Should -BeFalse
            $point.Reason | Should -Not -Match '24 hours'
            $point.Reason | Should -Match 'has not listed a new restore point after 6 seconds'
            $script:Checks | Should -Be 6
        }
    }
}

Describe 'Time estimates and history' {
    BeforeEach {
        Remove-Item "$TestDrive\*" -Recurse -Force -ErrorAction SilentlyContinue
        $script:History = Join-Path $TestDrive 'repair-history.csv'
    }

    It 'uses the step default when there is no history' {
        InModuleScope AutoFixer -Parameters @{ H = $script:History } {
            param($H)
            Get-AfRepairEstimate -Key 'SFC' -HistoryPath $H | Should -Be 900
        }
    }

    It 'averages the last 5 clean runs and ignores failed ones' {
        InModuleScope AutoFixer -Parameters @{ H = $script:History } {
            param($H)
            foreach ($s in 100, 200, 300, 400, 500, 600) { Add-AfRepairHistory -HistoryPath $H -Key 'SFC' -Seconds $s -ExitCode 0 }
            Add-AfRepairHistory -HistoryPath $H -Key 'SFC' -Seconds 9000 -ExitCode 5
            Add-AfRepairHistory -HistoryPath $H -Key 'SCAN' -Seconds 9000 -ExitCode 0
            Get-AfRepairEstimate -Key 'SFC' -HistoryPath $H | Should -Be 400
        }
    }

    It 'stores only the step, seconds, exit code and date' {
        InModuleScope AutoFixer -Parameters @{ H = $script:History } {
            param($H)
            Add-AfRepairHistory -HistoryPath $H -Key 'CHECK' -Seconds 42 -ExitCode 0
            (Get-Content -LiteralPath $H)[0] | Should -Be '"Step","Seconds","ExitCode","Date"'
            Get-Content -LiteralPath $H -Raw | Should -Not -Match ([regex]::Escape([Environment]::MachineName))
        }
    }
}

Describe 'Watchdog and plan questions' {
    It 'stops a stalled step only on S, and keeps waiting otherwise' {
        InModuleScope AutoFixer -Parameters @{ S = (New-KeyReader 's'); W = (New-KeyReader 'W'); Lost = (New-KeyReader 'x', 'Enter') } {
            param($S, $W, $Lost)
            Read-AfStallChoice -ReadKey $S 6>$null | Should -Be 'Stop'
            Read-AfStallChoice -ReadKey $W 6>$null | Should -Be 'Wait'
            Read-AfStallChoice -ReadKey $Lost 6>$null | Should -Be 'Wait'
        }
    }

    It 'starts a Technician plan only on Enter' {
        InModuleScope AutoFixer -Parameters @{ Go = (New-KeyReader 'Enter'); Back = (New-KeyReader 'Escape'); Retry = (New-KeyReader 'x', 'Enter'); Lost = (New-KeyReader 'x', 'y') } {
            param($Go, $Back, $Retry, $Lost)
            Confirm-AfRepairPlan -ReadKey $Go 6>$null | Should -BeTrue
            Confirm-AfRepairPlan -ReadKey $Back 6>$null | Should -BeFalse
            Confirm-AfRepairPlan -ReadKey $Retry 6>$null | Should -BeTrue
            Confirm-AfRepairPlan -ReadKey $Lost 6>$null | Should -BeFalse
        }
    }
}

Describe 'Invoke-AfRepairBatch' {
    BeforeEach {
        Remove-Item "$TestDrive\*" -Recurse -Force -ErrorAction SilentlyContinue
        $script:Runs = Join-Path $TestDrive 'Runs'
        $script:Calls = [System.Collections.ArrayList]::new()
        $script:Points = [System.Collections.ArrayList]::new()
        $script:Restarts = [System.Collections.ArrayList]::new()
        $points = $script:Points
        $restarts = $script:Restarts
        $script:PointOk = { $null = $points.Add('point'); [pscustomobject]@{ Ok = $true; Reason = $null } }.GetNewClosure()
        $script:PointFails = { $null = $points.Add('point'); [pscustomobject]@{ Ok = $false; Reason = 'System Protection is off.' } }.GetNewClosure()
        $script:RestartCall = { $null = $restarts.Add('restart') }.GetNewClosure()
    }

    It 'skips every step without administrator rights' {
        $p = New-BatchParams -Queue 'SFC', 'CHECK'
        $p.IsAdmin = $false
        $out = Invoke-TestBatch $p
        $script:Calls.Count | Should -Be 0
        @($out.Run.Steps | ForEach-Object Tag) | Should -Be @('SKIPPED', 'SKIPPED')
        $out.Text | Should -Match 'Skipped: SFC scan needs administrator rights'
    }

    It 'starts a read-only step without any question' {
        $out = Invoke-TestBatch (New-BatchParams -Queue 'CHECK')
        $script:Calls | Should -Be @('dism.exe /Online /Cleanup-Image /CheckHealth')
        $script:Points.Count | Should -Be 0
        $out.Run.Steps[0].Tag | Should -Be 'OK'
    }

    It 'asks Y/N in Standard mode before a step that changes the PC' {
        $out = Invoke-TestBatch (New-BatchParams -Queue 'SFC' -Keys 'n')
        $script:Calls.Count | Should -Be 0
        $out.Run.Stopped | Should -BeTrue
        $out.Text | Should -Match 'This changes your PC'

        $out = Invoke-TestBatch (New-BatchParams -Queue 'SFC' -Keys 'y', 'y')
        $script:Calls | Should -Be @('sfc.exe /scannow')
        $script:Points.Count | Should -Be 1
    }

    It 'asks before each changing step in Standard mode, and offers the restore point once' {
        Invoke-TestBatch (New-BatchParams -Queue 'SFC', 'CHECK', 'SFC' -Keys 'y', 'y', 'y') | Out-Null
        $script:Calls.Count | Should -Be 3
        $script:Points.Count | Should -Be 1
    }

    It 'asks whether to go on when the restore point fails' {
        $p = New-BatchParams -Queue 'SFC' -Keys 'y', 'y', 'n'
        $p.RestorePoint = $script:PointFails
        $out = Invoke-TestBatch $p
        $script:Calls.Count | Should -Be 0
        $out.Text | Should -Match 'No restore point: System Protection is off'

        $p = New-BatchParams -Queue 'SFC' -Keys 'y', 'y', 'y'
        $p.RestorePoint = $script:PointFails
        Invoke-TestBatch $p | Out-Null
        $script:Calls.Count | Should -Be 1
    }

    It 'warns and goes on in Technician mode when the restore point fails' {
        $p = New-BatchParams -Queue 'SFC' -Mode 'Technician' -Keys 'Enter', 'y'
        $p.RestorePoint = $script:PointFails
        $out = Invoke-TestBatch $p
        $script:Calls | Should -Be @('sfc.exe /scannow')
        $out.Text | Should -Match 'No restore point: System Protection is off'
        $out.Text | Should -Match 'continuing without a restore point \(Technician mode\)'
        $out.Run.Stopped | Should -BeFalse
    }

    It 'skips every step once the window asked it to stop' {
        InModuleScope AutoFixer { $script:AfGuiRun = @{ Answers = @{}; Sync = @{ StopRequested = $true } } }
        try {
            $out = Invoke-TestBatch (New-BatchParams -Queue 'CHECK', 'SCAN' -Mode 'Technician' -Keys 'Enter')
            $script:Calls.Count | Should -Be 0
            $out.Run.Stopped | Should -BeTrue
        }
        finally { InModuleScope AutoFixer { $script:AfGuiRun = $null } }
    }

    It 'shows one plan screen in Technician mode and runs the whole list after Enter' {
        $out = Invoke-TestBatch (New-BatchParams -Queue 'SFC', 'CHECK', 'SCAN', 'RESTORE', 'CLEANUP', 'SFC' -Mode 'Technician' -Keys 'Enter', 'n')
        $script:Calls.Count | Should -Be 6
        $out.Text | Should -Match 'These steps change this PC'
        @($out.Run.Steps | ForEach-Object Tag) | Should -Be @('OK', 'OK', 'OK', 'OK', 'OK', 'OK')
    }

    It 'calls damage REPAIRED, with no stale Next hint, when RestoreHealth and a clean SFC follow' {
        $repairable = [pscustomobject]@{ Outcome = 'Completed'; ExitCode = 0; Seconds = 1; Messages = @('The component store is repairable.', 'The operation completed successfully.') }
        $p = New-BatchParams -Queue 'CHECK', 'SCAN', 'RESTORE', 'SFC' -Mode 'Technician' -Keys 'Enter', 'n'
        $p.RunStep = New-FakeRunner $script:Calls @($repairable, $repairable)
        $out = Invoke-TestBatch $p
        @($out.Run.Steps | ForEach-Object Tag) | Should -Be @('REPAIRED', 'REPAIRED', 'OK', 'OK')
        $out.Text | Should -Not -Match 'Next: R \(DISM RestoreHealth\)'
        Get-Content -LiteralPath $out.Run.LogPath -Raw | Should -Match 'Repaired  : DISM CheckHealth found damage'
        InModuleScope AutoFixer -Parameters @{ Run = $out.Run } {
            param($Run)
            $o = Get-AfGuiTaskOutcome -Kind 'repair' -Result $Run
            $o.Tag | Should -Be 'OK'
            $o.Text | Should -Match '^4 of 4 step\(s\) OK \(DISM found damage and RestoreHealth repaired it\)'
        }
    }

    It 'keeps the damage and its Next hint when no RestoreHealth follows' {
        $repairable = [pscustomobject]@{ Outcome = 'Completed'; ExitCode = 0; Seconds = 1; Messages = @('The component store is repairable.', 'The operation completed successfully.') }
        $p = New-BatchParams -Queue 'CHECK'
        $p.RunStep = New-FakeRunner $script:Calls @($repairable)
        $out = Invoke-TestBatch $p
        $out.Run.Steps[0].Tag | Should -Be 'ISSUES'
        $out.Text | Should -Match 'Next: R \(DISM RestoreHealth\), then S \(SFC\)'
    }

    It 'starts nothing in Technician mode on Esc or a stray key' {
        Invoke-TestBatch (New-BatchParams -Queue 'RESTORE' -Mode 'Technician' -Keys 'Escape') | Out-Null
        Invoke-TestBatch (New-BatchParams -Queue 'CLEANUP' -Mode 'Technician' -Keys 'r', 'c') | Out-Null
        $script:Calls.Count | Should -Be 0
    }

    It 'keeps RestoreHealth local with the Online switch off' {
        $out = Invoke-TestBatch (New-BatchParams -Queue 'RESTORE' -Keys 'y', 'n')
        $script:Calls | Should -Be @('dism.exe /Online /Cleanup-Image /RestoreHealth /LimitAccess')
        $out.Text | Should -Not -Match 'Windows Update'
        $out.Run.Online | Should -BeFalse
    }

    It 'announces Windows Update before RestoreHealth connects, and asks in Standard mode' {
        $out = Invoke-TestBatch (New-BatchParams -Queue 'RESTORE' -Online $true -Keys 'y', 'n', 'y')
        $script:Calls | Should -Be @('dism.exe /Online /Cleanup-Image /RestoreHealth')
        $out.Text | Should -Match 'Connecting to Windows Update \(Microsoft\)'
        $out.Run.Online | Should -BeTrue
        Get-Content -LiteralPath $out.Run.LogPath -Raw | Should -Match 'Internet  : Windows Update \(Microsoft\)'

        $script:Calls.Clear()
        Invoke-TestBatch (New-BatchParams -Queue 'RESTORE' -Online $true -Keys 'y', 'n', 'n') | Out-Null
        $script:Calls | Should -Be @('dism.exe /Online /Cleanup-Image /RestoreHealth /LimitAccess')
    }

    It 'announces Windows Update in Technician mode without asking again' {
        $out = Invoke-TestBatch (New-BatchParams -Queue 'RESTORE' -Mode 'Technician' -Online $true -Keys 'Enter', 'n')
        $script:Calls | Should -Be @('dism.exe /Online /Cleanup-Image /RestoreHealth')
        $out.Text | Should -Match 'Connecting to Windows Update \(Microsoft\)'
    }

    It 'explains how to go online when RestoreHealth has no local source' {
        $p = New-BatchParams -Queue 'RESTORE' -Keys 'y', 'n'
        $p.RunStep = New-FakeRunner $script:Calls @([pscustomobject]@{ Outcome = 'Completed'; ExitCode = -2146498529; Seconds = 5; Messages = @('Error: 0x800f081f') })
        $out = Invoke-TestBatch $p
        $out.Run.Steps[0].Tag | Should -Be 'FAILED'
        $out.Text | Should -Match 'Go online when a step needs it'
    }

    It 'says a policy blocks the source when RestoreHealth fails with 0x800F0954' {
        $p = New-BatchParams -Queue 'RESTORE' -Mode 'Technician' -Online $true -Keys 'Enter', 'n'
        $p.RunStep = New-FakeRunner $script:Calls @([pscustomobject]@{ Outcome = 'Completed'; ExitCode = -2146498220; Seconds = 5; Messages = @('Error: 0x800f0954') })
        $out = Invoke-TestBatch $p
        $out.Text | Should -Match 'blocked, often by WSUS or Group Policy'
        $out.Text | Should -Match 'allow repairs from Windows Update'
    }

    It 'asks before going on after RestoreHealth fails, and skips the rest on N' {
        $p = New-BatchParams -Queue 'RESTORE', 'CLEANUP', 'SFC' -Mode 'Technician' -Online $true -Keys 'Enter', 'n', 'n'
        $p.RunStep = New-FakeRunner $script:Calls @([pscustomobject]@{ Outcome = 'Completed'; ExitCode = -2146498283; Seconds = 5; Messages = @('Error: 0x800f0915') })
        $out = Invoke-TestBatch $p
        $script:Calls | Should -Be @('dism.exe /Online /Cleanup-Image /RestoreHealth')
        $out.Text | Should -Match 'run R on its own'
        @($out.Run.Steps | ForEach-Object { $_.Tag }) | Should -Be @('FAILED', 'SKIPPED', 'SKIPPED')
        $out.Run.Stopped | Should -BeTrue
    }

    It 'runs the remaining steps after a failed RestoreHealth only on Y' {
        $p = New-BatchParams -Queue 'RESTORE', 'CLEANUP' -Mode 'Technician' -Online $true -Keys 'Enter', 'n', 'y'
        $p.RunStep = New-FakeRunner $script:Calls @([pscustomobject]@{ Outcome = 'Completed'; ExitCode = -2146498283; Seconds = 5; Messages = @('Error: 0x800f0915') })
        $null = Invoke-TestBatch $p
        $script:Calls | Should -Be @('dism.exe /Online /Cleanup-Image /RestoreHealth', 'dism.exe /Online /Cleanup-Image /StartComponentCleanup')
    }

    It 'warns before RestoreHealth when DISM does not match the Windows build' {
        $p = New-BatchParams -Queue 'RESTORE' -Keys 'y', 'n'
        $p.SourceCheck = { param($Online, $LastCode) & (Get-Module AutoFixer) { param($o, $c) [pscustomobject]@{ Findings = @(Get-AfDismSourceVerdict -Os ([pscustomobject]@{ Build = 26100 }) -Dism ([pscustomobject]@{ Build = 22621 }) -LastCode $c -Online $o) } } $Online $LastCode }
        $out = Invoke-TestBatch $p
        $out.Text | Should -Match 'DISM is build 22621 but Windows is build 26100'
        $script:Calls | Should -Be @('dism.exe /Online /Cleanup-Image /RestoreHealth /LimitAccess')
    }

    It 'uses a checked Windows image as the source and does not go online' {
        $p = New-BatchParams -Queue 'RESTORE' -Online $true -Keys 'y', 'n'
        $p.Source = 'wim:E:\sources\install.wim:6'
        $out = Invoke-TestBatch $p
        $script:Calls | Should -Be @('dism.exe /Online /Cleanup-Image /RestoreHealth /Source:wim:E:\sources\install.wim:6 /LimitAccess')
        $out.Text | Should -Not -Match 'Connecting to Windows Update'
        $out.Run.Online | Should -BeFalse
    }

    It 'writes a redacted log in this PC''s folder, named with the PC id and UTC time' {
        $p = New-BatchParams -Queue 'CHECK'
        $p.RunStep = New-FakeRunner $script:Calls @([pscustomobject]@{ Outcome = 'Completed'; ExitCode = 0; Seconds = 5; Messages = @('Error on TESTPC-01 for alice, serial SN12345678.', 'No component store corruption detected.') })
        $out = Invoke-TestBatch $p
        $log = $out.Run.LogPath
        $log | Should -BeLike (Join-Path $script:Runs '*')
        $id = InModuleScope AutoFixer { Get-AfPcId }
        Split-Path (Split-Path $log -Parent) -Leaf | Should -BeExactly "PC-$id"
        Split-Path $log -Leaf | Should -Match ('^AF-{0}-\d{{8}}-\d{{6}}Z-repair\.log$' -f $id)
        $text = Get-Content -LiteralPath $log -Raw
        $text | Should -Match "PC id     : $id"
        $text | Should -Not -Match 'TESTPC-01|alice|SN12345678'
        $text | Should -Match 'Exit code : 0 \(finished\)'
        $text | Should -Match '<NAME-\d>'
        $out.Text | Should -Not -Match 'TESTPC-01|alice|SN12345678'
        Get-Content -LiteralPath (Join-Path (Split-Path $log -Parent) 'repair-history.csv') -Raw | Should -Not -Match 'TESTPC-01|alice'
    }

    It 'skips the remaining steps after a step is stopped at the watchdog' {
        $p = New-BatchParams -Queue 'CHECK', 'SCAN'
        $p.RunStep = New-FakeRunner $script:Calls @([pscustomobject]@{ Outcome = 'Stopped'; ExitCode = $null; Seconds = 600; Messages = @() })
        $out = Invoke-TestBatch $p
        $script:Calls.Count | Should -Be 1
        @($out.Run.Steps | ForEach-Object Tag) | Should -Be @('STOPPED', 'SKIPPED')
        $out.Run.Stopped | Should -BeTrue
    }

    It 'does not call SFC OK when it could not fix every file, even with exit code 0' {
        $p = New-BatchParams -Queue 'SFC', 'CHECK' -Keys 'y', 'n'
        $p.RunStep = New-FakeRunner $script:Calls @(
            [pscustomobject]@{ Outcome = 'Completed'; ExitCode = 0; Seconds = 69; Messages = @('Windows Resource Protection found corrupt files but was unable to fix some of them.') },
            [pscustomobject]@{ Outcome = 'Completed'; ExitCode = 0; Seconds = 1; Messages = @('The component store is repairable.', 'The operation completed successfully.') })
        $out = Invoke-TestBatch $p
        @($out.Run.Steps | ForEach-Object Tag) | Should -Be @('ISSUES', 'ISSUES')
        $out.Text | Should -Match 'Next: R \(DISM RestoreHealth\), then S \(SFC\) again'
        Get-Content -LiteralPath $out.Run.LogPath -Raw | Should -Match 'Outcome   : ISSUES'
    }

    It 'offers a restart after SFC repairs files' {
        $p = New-BatchParams -Queue 'SFC' -Keys 'y', 'n', 'n'
        $p.RunStep = New-FakeRunner $script:Calls @([pscustomobject]@{ Outcome = 'Completed'; ExitCode = 0; Seconds = 600; Messages = @('Windows Resource Protection found corrupt files and successfully repaired them.') })
        $out = Invoke-TestBatch $p
        $out.Run.RestartNeeded | Should -BeTrue
        $out.Run.Steps[0].Tag | Should -Be 'OK'
    }

    It 'warns when another SFC or DISM is already running' {
        $p = New-BatchParams -Queue 'CHECK'
        $p.IsBusy = { $true }
        (Invoke-TestBatch $p).Text | Should -Match 'Another SFC or DISM is already running'
    }

    It 'offers a restart only when a step needs one' {
        $restart = [pscustomobject]@{ Outcome = 'Completed'; ExitCode = 3010; Seconds = 5; Messages = @('The restore operation completed successfully.') }
        $p = New-BatchParams -Queue 'RESTORE' -Keys 'y', 'n', 'y'
        $p.RunStep = New-FakeRunner $script:Calls @($restart)
        Invoke-TestBatch $p | Out-Null
        $script:Restarts.Count | Should -Be 1

        $p = New-BatchParams -Queue 'RESTORE' -Mode 'Technician' -Keys 'Enter', 'n', 'x'
        $p.RunStep = New-FakeRunner $script:Calls @($restart)
        Invoke-TestBatch $p | Out-Null
        $script:Restarts.Count | Should -Be 1

        Invoke-TestBatch (New-BatchParams -Queue 'CHECK') | Out-Null
        $script:Restarts.Count | Should -Be 1
    }
}

Describe 'Repair results, hints and restarts (2026-11-13 log review)' {
    It 'joins SFC''s wrapped lines back into whole sentences' {
        InModuleScope AutoFixer {
            $lines = @('Beginning system scan.  This process will take some time.',
                'There is a system repair pending which requires reboot to complete.  Restart',
                'Windows and run sfc again.')
            $text = Get-AfResultText -Messages $lines
            $text | Should -Match '^There is a system repair pending which requires reboot to complete\. Restart Windows and run sfc again\.$'
        }
    }

    It 'keeps DISM''s own reason after an error code' {
        InModuleScope AutoFixer {
            $text = Get-AfResultText -Messages @('Deployment Image Servicing and Management tool', 'Version: 10.0.26100.1', 'Error: 87', '', 'The restorehealth option is unknown.', 'The DISM log file can be found at C:\Windows\Logs\DISM\dism.log')
            $text | Should -Match 'Error: 87 The restorehealth option is unknown\.'
        }
    }

    It 'calls a pending SFC repair FAILED with a restart first' {
        InModuleScope AutoFixer {
            $f = Get-AfStepFinding -Key 'SFC' -ExitCode 1 -Messages @('There is a system repair pending which requires reboot to complete.  Restart', 'Windows and run sfc again.')
            $f.Tag | Should -Be 'FAILED'
            $f.Restart | Should -BeTrue
            $f.Hint | Should -Match 'Restart Windows first, then run S again'
        }
    }

    It 'explains 0x800F0806 as a pending restart, from the text or the exit code' {
        InModuleScope AutoFixer {
            (Get-AfStepFinding -Key 'CLEANUP' -Messages @('Error: 0x800f0806')).Hint | Should -Match 'waiting for a restart.*run C again'
            $f = Get-AfStepFinding -Key 'CLEANUP' -ExitCode -2146498554 -Messages @()
            $f.Restart | Should -BeTrue
            Get-AfExitText -Code -2146498554 | Should -Be '0x800F0806 (changes are waiting for a restart)'
        }
    }

    It 'gives exit 87 a next step' {
        InModuleScope AutoFixer {
            $f = Get-AfStepFinding -Key 'RESTORE' -ExitCode 87 -Messages @('Error: 87')
            $f.Tag | Should -Be 'FAILED'
            $f.Hint | Should -Match 'error 87.*run R on its own.*Fix problems using Windows Update'
        }
    }

    It 'drops a hint once the steps it names finished OK later, and narrows it to S when only R ran' {
        InModuleScope AutoFixer {
            $hint = [pscustomobject]@{ Text = 'DISM found damage it can repair. Next: R (DISM RestoreHealth), then S (SFC).'; After = 0; Settles = @('RESTORE', 'SFC') }
            $step = { param($Key, $Tag) [pscustomobject]@{ Key = $Key; Tag = $Tag } }
            @(Select-AfOpenHint -Hints $hint -Steps (& $step 'SCAN' 'ISSUES'), (& $step 'RESTORE' 'OK'), (& $step 'SFC' 'OK')).Count | Should -Be 0
            Select-AfOpenHint -Hints $hint -Steps (& $step 'SCAN' 'ISSUES'), (& $step 'RESTORE' 'OK'), (& $step 'SFC' 'FAILED') | Should -Be 'RestoreHealth finished. Next: S (SFC) to check the files again.'
            Select-AfOpenHint -Hints $hint -Steps (& $step 'SCAN' 'ISSUES'), (& $step 'RESTORE' 'FAILED') | Should -Be $hint.Text
            # An OK step BEFORE the hint does not settle it.
            $late = [pscustomobject]@{ Text = 'x'; After = 2; Settles = @('SFC') }
            Select-AfOpenHint -Hints $late -Steps (& $step 'SFC' 'OK'), (& $step 'CHECK' 'OK'), (& $step 'SCAN' 'ISSUES') | Should -Be 'x'
        }
    }

    It 'reads the two restart-pending flags without changing anything' {
        InModuleScope AutoFixer {
            @(Test-AfRestartPending -KeyExists { param($Path) $false }).Count | Should -Be 0
            Test-AfRestartPending -KeyExists { param($Path) $Path -match 'RebootPending$' } | Should -Be 'Windows servicing'
            @(Test-AfRestartPending -KeyExists { param($Path) throw 'no access' }).Count | Should -Be 0
        }
    }
}

Describe 'Repair log, replayed from the 2026-11-11 and 11-12 test logs' {
    BeforeEach {
        Remove-Item "$TestDrive\*" -Recurse -Force -ErrorAction SilentlyContinue
        $script:Runs = Join-Path $TestDrive 'Runs'
        $script:Calls = [System.Collections.ArrayList]::new()
        $script:Restarts = [System.Collections.ArrayList]::new()
        $restarts = $script:Restarts
        $script:PointOk = { [pscustomobject]@{ Ok = $true; Reason = $null } }
        $script:RestartCall = { $null = $restarts.Add('restart') }.GetNewClosure()
        $script:Ok = { param($Text) [pscustomobject]@{ Outcome = 'Completed'; ExitCode = 0; Seconds = 5; Messages = @($Text, 'The operation completed successfully.') } }
    }

    It 'leaves no stale "Next step" after R and S both worked' {
        $p = New-BatchParams -Queue 'SCAN', 'RESTORE', 'SFC' -Keys 'y', 'n', 'y'
        $p.RunStep = New-FakeRunner $script:Calls @((& $script:Ok 'The component store is repairable.'), (& $script:Ok 'The restore operation completed successfully.'),
            [pscustomobject]@{ Outcome = 'Completed'; ExitCode = 0; Seconds = 60; Messages = @('Windows Resource Protection did not find any integrity violations.') })
        $out = Invoke-TestBatch $p
        # The damage SCAN found was fixed by R with a clean S after it, so it reads REPAIRED.
        @($out.Run.Steps | ForEach-Object Tag) | Should -Be @('REPAIRED', 'OK', 'OK')
        Get-Content -LiteralPath $out.Run.LogPath -Raw | Should -Not -Match 'Next step'
    }

    It 'RS7DEY: names the pending restart, keeps whole sentences and offers the restart' {
        $sfcPending = [pscustomobject]@{ Outcome = 'Completed'; ExitCode = 1; Seconds = 1; Messages = @('There is a system repair pending which requires reboot to complete.  Restart', 'Windows and run sfc again.') }
        $p = New-BatchParams -Queue 'SFC', 'CHECK', 'SCAN', 'RESTORE', 'CLEANUP', 'SFC' -Mode 'Technician' -Online $true -Keys 'Enter', 'n', 'x'
        $p.RunStep = New-FakeRunner $script:Calls @($sfcPending, (& $script:Ok 'No component store corruption detected.'), (& $script:Ok 'The component store is repairable.'),
            (& $script:Ok 'The restore operation completed successfully.'),
            [pscustomobject]@{ Outcome = 'Completed'; ExitCode = -2146498554; Seconds = 1; Messages = @('Error: 0x800f0806') }, $sfcPending)
        $out = Invoke-TestBatch $p
        @($out.Run.Steps | ForEach-Object Tag) | Should -Be @('FAILED', 'OK', 'ISSUES', 'OK', 'FAILED', 'FAILED')
        $out.Run.RestartNeeded | Should -BeTrue
        $out.Text | Should -Match 'Windows needs a restart'
        $log = Get-Content -LiteralPath $out.Run.LogPath -Raw
        $log | Should -Match 'Result    : There is a system repair pending which requires reboot to complete\. Restart Windows and run sfc again\.'
        $log | Should -Match 'Exit code : 0x800F0806 \(changes are waiting for a restart\)'
        $log | Should -Match 'Next step : Windows has changes waiting for a restart \(0x800F0806\)\. Restart Windows, then run C again\.'
        $log | Should -Match 'Next step : A Windows repair is waiting for a restart'
        $log | Should -Match 'Next step : RestoreHealth finished\. Next: S'
        $log | Should -Not -Match 'Next: R \(DISM RestoreHealth\)'
    }

    It 'RREQZX: keeps DISM''s reason for exit 87 and logs the question where the run waited' {
        $p = New-BatchParams -Queue 'RESTORE', 'CLEANUP' -Mode 'Technician' -Online $true -Keys 'Enter', 'n', 'n'
        $p.RunStep = New-FakeRunner $script:Calls @([pscustomobject]@{ Outcome = 'Completed'; ExitCode = 87; Seconds = 10; Messages = @('Error: 87', 'The restorehealth option is unknown.') })
        $out = Invoke-TestBatch $p
        $log = Get-Content -LiteralPath $out.Run.LogPath -Raw
        $log | Should -Match 'Result    : Error: 87 The restorehealth option is unknown\.'
        $log | Should -Match 'Question  : Run the remaining steps anyway\?\s+Answer    : No'
        $log | Should -Match 'Next step : DISM refused the command \(error 87\)'
        $log | Should -Match 'Run end   :'
    }

    It 'writes the step line before the step runs, and closes the log when the run breaks' {
        $p = New-BatchParams -Queue 'CHECK'
        $p.RunStep = { param($FilePath, $Arguments) throw 'boom' }
        { Invoke-TestBatch $p } | Should -Throw
        $log = @(Get-ChildItem -LiteralPath $script:Runs -Recurse -Filter '*-repair.log')[0].FullName
        $text = Get-Content -LiteralPath $log -Raw
        $text | Should -Match '\[1/1\] dism\.exe /Online /Cleanup-Image /CheckHealth\s+Started   : \d\d:\d\d:\d\d UTC'
        $text | Should -Match 'Error     : boom'
        $text | Should -Match 'Stopped   : the run ended early during step 1 of 1 \(DISM CheckHealth\)'
        $text | Should -Match 'Run end   :'
    }

    It 'asks to restart first when Windows is waiting for one, and runs nothing on Y' {
        $p = New-BatchParams -Queue 'CHECK' -Keys 'y'
        $p.PendingRestart = { 'Windows servicing' }
        $out = Invoke-TestBatch $p
        $script:Calls.Count | Should -Be 0
        $script:Restarts.Count | Should -Be 1
        $out.Text | Should -Match 'Windows is waiting for a restart \(Windows servicing\)'
        @($out.Run.Steps | ForEach-Object Tag) | Should -Be @('SKIPPED')
        $log = Get-Content -LiteralPath $out.Run.LogPath -Raw
        $log | Should -Match 'Check     : Windows is waiting for a restart'
        $log | Should -Match 'Run end   :'
        $log | Should -Not -Match 'Stopped   :'
    }

    It 'runs anyway on N when Windows is waiting for a restart' {
        $p = New-BatchParams -Queue 'CHECK' -Keys 'n'
        $p.PendingRestart = { 'Windows Update' }
        $out = Invoke-TestBatch $p
        $script:Calls | Should -Be @('dism.exe /Online /Cleanup-Image /CheckHealth')
        $script:Restarts.Count | Should -Be 0
        Get-Content -LiteralPath $out.Run.LogPath -Raw | Should -Match 'Question  : Restart Windows first\?\s+Answer    : No'
    }
}

Describe 'Invoke-AfRepairProcess' {
    BeforeAll { $script:Shell = Join-Path $env:windir 'System32\WindowsPowerShell\v1.0\powershell.exe' }

    It 'reads output and percentages and returns the exit code' -Skip:(-not $script:OnWindows) {
        InModuleScope AutoFixer -Parameters @{ Shell = $script:Shell } {
            param($Shell)
            $seen = [System.Collections.ArrayList]::new()
            $r = Invoke-AfRepairProcess -FilePath $Shell -Arguments '-NoProfile -Command "Write-Output ''Verification 50% complete.''; Write-Output ''done here''; exit 3"' `
                -OnProgress { param($Percent) $null = $seen.Add($Percent) }
            $r.Outcome | Should -Be 'Completed'
            $r.ExitCode | Should -Be 3
            $r.Messages | Should -Contain 'done here'
            $r.Messages | Should -Not -Contain 'Verification 50% complete.'
        }
    }

    It 'is never asked to stop in the console' {
        InModuleScope AutoFixer { Test-AfStopRequested | Should -BeFalse }
    }

    It 'ends the tool at once when the window asks it to stop' -Skip:(-not $script:OnWindows) {
        InModuleScope AutoFixer -Parameters @{ Shell = $script:Shell } {
            param($Shell)
            $script:AfGuiRun = @{ Answers = @{}; Sync = [hashtable]::Synchronized(@{ StopRequested = $false }) }
            try {
                $sync = $script:AfGuiRun.Sync
                $watch = [Diagnostics.Stopwatch]::StartNew()
                $r = Invoke-AfRepairProcess -FilePath $Shell -Arguments '-NoProfile -Command "Start-Sleep -Seconds 60"' `
                    -ProbeSeconds 1 -ActivityProbe { 'same' } -OnProgress { param($Percent, $Known, $Elapsed) if ($Elapsed -ge 2) { $sync.StopRequested = $true } }
                $r.Outcome | Should -Be 'Stopped'
                $r.StoppedBy | Should -Be 'user'
                $watch.Elapsed.TotalSeconds | Should -BeLessThan 30
            }
            finally { $script:AfGuiRun = $null }
        }
    }

    It 'asks at a stall, keeps waiting on W, and stops the process only on S' -Skip:(-not $script:OnWindows) {
        InModuleScope AutoFixer -Parameters @{ Shell = $script:Shell } {
            param($Shell)
            $answers = [System.Collections.Queue]::new(@('Wait', 'Stop'))
            $asked = [System.Collections.ArrayList]::new()
            $watch = [Diagnostics.Stopwatch]::StartNew()
            $r = Invoke-AfRepairProcess -FilePath $Shell -Arguments '-NoProfile -Command "Start-Sleep -Seconds 60"' `
                -StallSeconds 2 -ProbeSeconds 1 -ActivityProbe { 'same' } -OnStall { $null = $asked.Add(1); $answers.Dequeue() }
            $r.Outcome | Should -Be 'Stopped'
            $r.ExitCode | Should -BeNullOrEmpty
            $asked.Count | Should -Be 2
            $watch.Elapsed.TotalSeconds | Should -BeLessThan 30
        }
    }
}

Describe 'Repair menu' {
    BeforeEach {
        $script:Batches = [System.Collections.ArrayList]::new()
        $batches = $script:Batches
        $script:Batch = { param([string[]] $Queue) $null = $batches.Add($Queue -join ',') }.GetNewClosure()
        $script:Settings = [pscustomobject]@{ SchemaVersion = 1; Mode = 'Standard'; ShowSensitive = $false; SaveSensitive = $false; Online = $false }
    }

    It 'runs one step by its letter and the full list with A (A first, SFC fifth)' {
        InModuleScope AutoFixer -Parameters @{ S = $script:Settings; Root = (Join-Path $TestDrive 'Runs'); B = $script:Batch; Keys = (New-KeyReader 'k', 'Enter', 'A', 'Enter', 'Down', 'Down', 'Down', 'Down', 'Enter', 'Enter', 'b') } {
            param($S, $Root, $B, $Keys)
            Invoke-AfRepairMenu -Settings $S -OutputRoot $Root -RunBatch $B -ReadKey $Keys 6>$null
        }
        $script:Batches | Should -Be @('CHECK', 'SFC,CHECK,SCAN,RESTORE,CLEANUP,SFC', 'SFC')
    }

    It 'runs RestoreHealth with the source the DISM version and source screen returns' {
        $batches = $script:Batches
        $b = { param([string[]] $Queue, [string] $Source) $null = $batches.Add(('{0}|{1}' -f ($Queue -join ','), $Source)) }.GetNewClosure()
        InModuleScope AutoFixer -Parameters @{ S = $script:Settings; Root = (Join-Path $TestDrive 'Runs'); B = $b; Keys = (New-KeyReader 'v', 'Enter', 'v', 'Enter', 'b') } {
            param($S, $Root, $B, $Keys)
            $answers = [System.Collections.Queue]::new(@('wim:E:\sources\install.wim:6', $null))
            $screen = { $answers.Dequeue() }.GetNewClosure()
            Invoke-AfRepairMenu -Settings $S -OutputRoot $Root -RunBatch $B -ReadKey $Keys -SourceScreen $screen 6>$null
        }
        $script:Batches | Should -Be @('RESTORE|wim:E:\sources\install.wim:6')
    }

    It 'quits the whole program from the repair menu only after Y' {
        InModuleScope AutoFixer -Parameters @{ S = $script:Settings; Root = (Join-Path $TestDrive 'Runs'); B = $script:Batch; Keys = (New-KeyReader 'q', 'n', 'q', 'y') } {
            param($S, $Root, $B, $Keys)
            $script:AfQuitRequested = $false
            Invoke-AfRepairMenu -Settings $S -OutputRoot $Root -RunBatch $B -ReadKey $Keys 6>$null
            $script:AfQuitRequested | Should -BeTrue
        }
        $script:Batches.Count | Should -Be 0
    }

    It 'goes back on Esc, the same as B' {
        InModuleScope AutoFixer -Parameters @{ S = $script:Settings; Root = (Join-Path $TestDrive 'Runs'); B = $script:Batch; Keys = (New-KeyReader 'Down', 'Escape') } {
            param($S, $Root, $B, $Keys)
            Invoke-AfRepairMenu -Settings $S -OutputRoot $Root -RunBatch $B -ReadKey $Keys 6>$null
        }
        $script:Batches.Count | Should -Be 0
    }

    It 'opens from main menu item 3 with the saved settings' {
        $seen = [System.Collections.ArrayList]::new()
        Invoke-AfMainMenu -OpenFolderAction { } -OpenAction { } -SettingsPath (Join-Path $TestDrive 'settings.json') -OutputRoot (Join-Path $TestDrive 'Runs') -ScanAction { } `
            -RepairAction { param($Settings) $null = $seen.Add($Settings.Mode) }.GetNewClosure() -ReadKey (New-KeyReader 'Enter', '3', 'q', 'y') 6>$null
        $seen | Should -Be @('Standard')
    }
}

Describe 'Online switch in Settings' {
    BeforeEach { Remove-Item "$TestDrive\*" -Recurse -Force -ErrorAction SilentlyContinue }

    It 'turns on only after Y, and off without a prompt' {
        $path = Join-Path $TestDrive 'settings.json'
        $runs = Join-Path $TestDrive 'Runs'
        Invoke-AfMainMenu -OpenFolderAction { } -OpenAction { } -SettingsPath $path -OutputRoot $runs -ScanAction { } -ReadKey (New-KeyReader 'Enter', '9', '3', 'n', 'b', 'q', 'y') 6>$null
        (Read-AfSettings -Path $path).Online | Should -BeFalse
        Invoke-AfMainMenu -OpenFolderAction { } -OpenAction { } -SettingsPath $path -OutputRoot $runs -ScanAction { } -ReadKey (New-KeyReader '9', '3', 'y', 'b', 'q', 'y') 6>$null
        (Read-AfSettings -Path $path).Online | Should -BeTrue
        Invoke-AfMainMenu -OpenFolderAction { } -OpenAction { } -SettingsPath $path -OutputRoot $runs -ScanAction { } -ReadKey (New-KeyReader '9', '3', 'b', 'q', 'y') 6>$null
        (Read-AfSettings -Path $path).Online | Should -BeFalse
    }
}
