# Keys are fed from a queue: 'Up', 'Down', 'Enter', 'Escape' or one character.
BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\AutoFixer\AutoFixer.psd1') -Force
    function New-KeyReader([string[]] $Keys) {
        $queue = [System.Collections.Queue]::new()
        foreach ($k in $Keys) { $queue.Enqueue($k) }
        return { $queue.Dequeue() }.GetNewClosure()
    }
}

Describe 'Select-AfMenuItem' {
    BeforeAll { $script:Items = @(@{ Key = '1'; Label = 'One' }, @{ Key = '2'; Label = 'Two' }, @{ Key = 'Q'; Label = 'Quit' }) }

    It 'picks an item by its key, in either case' {
        InModuleScope AutoFixer -Parameters @{ Items = $script:Items; Keys = (New-KeyReader '2'); Q = (New-KeyReader 'q') } {
            param($Items, $Keys, $Q)
            Select-AfMenuItem -Title 'T' -Items $Items -ReadKey $Keys | Should -Be '2'
            Select-AfMenuItem -Title 'T' -Items $Items -ReadKey $Q | Should -Be 'Q'
        }
    }

    It 'moves with the arrow keys, wraps around, and picks with Enter' {
        InModuleScope AutoFixer -Parameters @{ Items = $script:Items; A = (New-KeyReader 'Down', 'Down', 'Enter'); B = (New-KeyReader 'Up', 'Enter') } {
            param($Items, $A, $B)
            Select-AfMenuItem -Title 'T' -Items $Items -ReadKey $A | Should -Be 'Q'
            Select-AfMenuItem -Title 'T' -Items $Items -ReadKey $B | Should -Be 'Q'
        }
    }

    It 'redraws the header with every key, so the screen never shows stale lines' {
        InModuleScope AutoFixer -Parameters @{ Items = $script:Items; Keys = (New-KeyReader 'Down', 'x', 'Enter') } {
            param($Items, $Keys)
            $script:Draws = 0
            Select-AfMenuItem -Title 'T' -Items $Items -Header { $script:Draws++ } -ReadKey $Keys | Should -Be '2'
            $script:Draws | Should -Be 3
        }
    }

    It 'picks an item by its number too, and shows its letter in brackets' {
        InModuleScope AutoFixer -Parameters @{ Keys = (New-KeyReader '2'); Letter = (New-KeyReader 't') } {
            param($Keys, $Letter)
            $items = @(@{ Key = 'S'; Label = '&Scan' }, @{ Key = 'T'; Label = 'Se&ttings' }, @{ Key = 'Q'; Label = '&Quit' })
            $screen = Select-AfMenuItem -Title 'T' -Items $items -ReadKey $Keys 6>&1
            @($screen | Where-Object { $_ -isnot [System.Management.Automation.InformationRecord] }) | Should -Be @('T')
            (@($screen | Where-Object { $_ -is [System.Management.Automation.InformationRecord] }) | ForEach-Object { [string]$_.MessageData }) -join '' | Should -Match '2  Se\(t\)tings'
            Select-AfMenuItem -Title 'T' -Items $items -ReadKey $Letter 6>$null | Should -Be 'T'
        }
    }

    It 'picks the Back item on Esc when the menu has one' {
        InModuleScope AutoFixer -Parameters @{ Items = $script:Items; Keys = (New-KeyReader 'Down', 'Escape') } {
            param($Items, $Keys)
            Select-AfMenuItem -Title 'T' -Items $Items -EscapeKey 'Q' -ReadKey $Keys | Should -Be 'Q'
        }
    }

    It 'ignores unknown keys and keeps waiting' {
        InModuleScope AutoFixer -Parameters @{ Items = $script:Items; Keys = (New-KeyReader 'x', 'Escape', '1') } {
            param($Items, $Keys)
            Select-AfMenuItem -Title 'T' -Items $Items -ReadKey $Keys | Should -Be '1'
        }
    }
}

Describe 'The X key (open the logs folder)' {
    # pc-id.txt goes to the test drive, so the real ProgramData is never touched here.
    BeforeAll {
        InModuleScope AutoFixer -Parameters @{ IdPath = (Join-Path $TestDrive 'ProgramData\AutoFixer\pc-id.txt') } {
            param($IdPath)
            $script:AfSavedIdPath = $script:AfPcIdPath
            $script:AfPcIdPath = $IdPath
            $script:AfPcId = $null
        }
    }
    AfterAll { InModuleScope AutoFixer { $script:AfPcIdPath = $script:AfSavedIdPath; $script:AfPcId = $null } }
    BeforeEach {
        $script:Opened = [System.Collections.ArrayList]::new()
        $opened = $script:Opened
        $script:OpenFolder = { param($p) $null = $opened.Add($p) }.GetNewClosure()
        $script:Runs = Join-Path $TestDrive 'XRuns'
    }
    AfterEach { InModuleScope AutoFixer { $script:AfLogKey = $null } }

    It 'opens the folder from a submenu, in either case, and stays on that screen' {
        InModuleScope AutoFixer -Parameters @{ R = $script:Runs; O = $script:OpenFolder; Keys = (New-KeyReader 'X', 'x', 'b') } {
            param($R, $O, $Keys)
            $script:AfLogKey = @{ OutputRoot = $R; OpenAction = $O }
            $items = @(@{ Key = 'A'; Label = '&A thing' }, @{ Key = 'B'; Label = '&Back' })
            Select-AfMenuItem -Title 'T' -Items $items -ReadKey $Keys 6>$null | Should -Be 'B'
        }
        $script:Opened.Count | Should -Be 2
        $script:Opened[0] | Should -BeLike (Join-Path $script:Runs 'PC-*')
    }

    It 'leaves a menu with its own X item alone' {
        InModuleScope AutoFixer -Parameters @{ R = $script:Runs; O = $script:OpenFolder; Keys = (New-KeyReader 'x') } {
            param($R, $O, $Keys)
            $script:AfLogKey = @{ OutputRoot = $R; OpenAction = $O }
            $items = @(@{ Key = 'X'; Label = 'E&xtra' }, @{ Key = 'B'; Label = '&Back' })
            Select-AfMenuItem -Title 'T' -Items $items -ReadKey $Keys 6>$null | Should -Be 'X'
        }
        $script:Opened.Count | Should -Be 0
    }

    It 'is an unknown key when no main menu is running' {
        InModuleScope AutoFixer -Parameters @{ Keys = (New-KeyReader 'x', 'b') } {
            param($Keys)
            $script:AfLogKey = $null
            Select-AfMenuItem -Title 'T' -Items @(@{ Key = 'B'; Label = '&Back' }) -ReadKey $Keys 6>$null | Should -Be 'B'
        }
    }

    It 'works from the main menu by X, by number 8 and from a submenu, then turns off when the menu closes' {
        $path = Join-Path $TestDrive 'x-settings.json'
        Invoke-AfMainMenu -OpenAction { } -SettingsPath $path -OutputRoot $script:Runs -ScanAction { } -OpenFolderAction $script:OpenFolder `
            -ReadKey (New-KeyReader 'Enter', 'x', '8', 't', 'x', 'b', 'q', 'y') 6>$null
        $script:Opened.Count | Should -Be 3
        InModuleScope AutoFixer { $script:AfLogKey | Should -BeNullOrEmpty }
    }

    It 'shows [X] Logs in the key bar only while the main menu runs' {
        $text = InModuleScope AutoFixer {
            $script:AfLogKey = @{ OutputRoot = 'C:\Runs'; OpenAction = { } }
            $screen = New-AfScreen
            Add-AfFooter -Screen $screen -EscapeLabel 'Back'
            $on = -join $screen.Ch[23]
            $script:AfLogKey = $null
            $screen = New-AfScreen
            Add-AfFooter -Screen $screen -EscapeLabel 'Back'
            $off = -join $screen.Ch[23]
            @($on, $off)
        }
        $text[0] | Should -Match '\[X\]Logs'
        $text[1] | Should -Not -Match '\[X\]'
    }

    It 'is used by no menu item except the main menu one' {
        $hits = @(Get-ChildItem (Join-Path $PSScriptRoot '..\AutoFixer') -Recurse -Filter *.ps1 | Select-String -Pattern "Key = 'X'" -SimpleMatch)
        $hits.Count | Should -Be 1
        $hits[0].Line | Should -Match 'LogFolder = \$true'
    }
}

Describe 'Select-AfMode' {
    It 'is Standard on Enter' {
        InModuleScope AutoFixer -Parameters @{ Keys = (New-KeyReader 'Enter') } {
            param($Keys)
            Select-AfMode -ReadKey $Keys | Should -Be 'Standard'
        }
    }

    It 'is Technician only after the warning is answered with Y' {
        InModuleScope AutoFixer -Parameters @{ Yes = (New-KeyReader '2', 'y'); No = (New-KeyReader '2', 'n'); Lost = (New-KeyReader '2', 'x', 'z') } {
            param($Yes, $No, $Lost)
            Select-AfMode -ReadKey $Yes | Should -Be 'Technician'
            Select-AfMode -ReadKey $No | Should -Be 'Standard'
            Select-AfMode -ReadKey $Lost | Should -Be 'Standard'
        }
    }
}

Describe 'Invoke-AfMainMenu' {
    BeforeEach {
        Remove-Item "$TestDrive\*" -Recurse -Force -ErrorAction SilentlyContinue
        $script:Path = Join-Path $TestDrive 'settings.json'
        $script:Runs = Join-Path $TestDrive 'Runs'
        $script:Calls = [System.Collections.ArrayList]::new()
        $calls = $script:Calls
        $script:Scan = { param($show, $save) $null = $calls.Add("scan show=$show save=$save") }.GetNewClosure()
        $script:Open = { param($p) $null = $calls.Add("open $p") }.GetNewClosure()
    }

    It 'asks for the mode on first launch and saves it' {
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open -ReadKey (New-KeyReader 'Enter', 'q', 'y')
        (Read-AfSettings -Path $script:Path).Mode | Should -Be 'Standard'
        $script:Calls.Count | Should -Be 0
    }

    It 'does not ask for the mode again once it is saved' {
        # Technician (2), Y to the warning, N to the Online offer, then quit.
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open -ReadKey (New-KeyReader '2', 'y', 'n', 'q', 'y')
        (Read-AfSettings -Path $script:Path).Mode | Should -Be 'Technician'
        # Second start: the first key goes straight to the main menu.
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open -ReadKey (New-KeyReader '1', 'Enter', 'q', 'y')
        $script:Calls | Should -Be @('scan show=False save=False')
    }

    It 'says so when there is no report yet, and opens the newest one when there is' {
        # Main menu 7 opens Reports; O opens the saved report in the browser. These are older per-run folders.
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open -ReadKey (New-KeyReader 'Enter', '7', 'o', 'b', 'q', 'y')
        $script:Calls.Count | Should -Be 0

        foreach ($run in '20261024-010000', '20261024-020000') {
            $null = New-Item -ItemType Directory -Path (Join-Path $script:Runs $run) -Force
            Set-Content -Path (Join-Path $script:Runs "$run\report.html") -Value 'x'
            Set-Content -Path (Join-Path $script:Runs "$run\results.json") -Value '{}'
        }
        (Get-Item (Join-Path $script:Runs '20261024-010000\results.json')).LastWriteTime = (Get-Date).AddHours(-1)
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open -ReadKey (New-KeyReader '7', 'o', 'b', 'q', 'y')
        $script:Calls[0] | Should -Match '20261024-020000'
    }

    It 'asks Y/N before an unredacted save, and in Standard turns the setting off after one' {
        # Settings (9) > 3 (save unredacted) > Y > Back, then scan: Y saves real values once.
        # The second scan asks nothing and stays redacted. Each scan waits for a key.
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open `
            -ReadKey (New-KeyReader 'Enter', '9', '3', 'y', 'b', '1', 'y', 'Enter', '1', 'Enter', 'q', 'y')
        (Read-AfSettings -Path $script:Path).SaveSensitive | Should -BeFalse
        $script:Calls | Should -Be @('scan show=False save=True', 'scan show=False save=False')
    }

    It 'in Technician mode keeps the setting on after an unredacted save, and still asks every scan' {
        $tech = [pscustomobject]@{ SchemaVersion = 1; Mode = 'Technician'; ShowSensitive = $false; SaveSensitive = $true; Online = $false; Style = 'Branded'; Theme = 'System' }
        Save-AfSettings -Settings $tech -Path $script:Path
        # Scan: Y saves real values; the second scan asks again (N keeps that one redacted).
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open `
            -ReadKey (New-KeyReader '1', 'y', 'Enter', '1', 'n', 'Enter', 'q', 'y')
        (Read-AfSettings -Path $script:Path).SaveSensitive | Should -BeTrue
        $script:Calls | Should -Be @('scan show=False save=True', 'scan show=False save=False')
    }

    It 'keeps the setting on and the report redacted when the save question gets N' {
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open `
            -ReadKey (New-KeyReader 'Enter', '9', '3', 'y', 'b', '1', 'n', 'Enter', 'q', 'y')
        (Read-AfSettings -Path $script:Path).SaveSensitive | Should -BeTrue
        $script:Calls | Should -Be @('scan show=False save=False')
    }

    It 'turns the on-screen switch on without a prompt' {
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open `
            -ReadKey (New-KeyReader 'Enter', '9', '2', 'b', '1', 'Enter', 'q', 'y')
        $script:Calls | Should -Be @('scan show=True save=False')
    }

    It 'leaves Technician mode without a prompt, but enters it only after Y' {
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open `
            -ReadKey (New-KeyReader 'Enter', '9', '1', 'n', 'b', 'q', 'y')
        (Read-AfSettings -Path $script:Path).Mode | Should -Be 'Standard'
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open `
            -ReadKey (New-KeyReader '9', '1', 'y', 'n', 'b', 'q', 'y')
        (Read-AfSettings -Path $script:Path).Mode | Should -Be 'Technician'
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open `
            -ReadKey (New-KeyReader '9', '1', 'b', 'q', 'y')
        (Read-AfSettings -Path $script:Path).Mode | Should -Be 'Standard'
    }

    It 'offers Online right after Technician is chosen on first launch, off unless Y' {
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open `
            -ReadKey (New-KeyReader '2', 'y', 'y', 'q', 'y') 6>$null
        $s = Read-AfSettings -Path $script:Path
        $s.Mode | Should -Be 'Technician'
        $s.Online | Should -BeTrue

        Remove-Item $script:Path -Force
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open `
            -ReadKey (New-KeyReader '2', 'y', 'Escape', 'q', 'y') 6>$null
        $s = Read-AfSettings -Path $script:Path
        $s.Mode | Should -Be 'Technician'
        $s.Online | Should -BeFalse

        # Standard never sees the offer: the next key goes straight to the main menu.
        Remove-Item $script:Path -Force
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open `
            -ReadKey (New-KeyReader 'Enter', 'q', 'y') 6>$null
        (Read-AfSettings -Path $script:Path).Online | Should -BeFalse
    }

    It 'offers Online when Technician is turned on in Settings, and not when Online is already on' {
        # First launch Standard; Settings (8) > Mode (1) > Y > Y to Online.
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open `
            -ReadKey (New-KeyReader 'Enter', '9', '1', 'y', 'y', 'b', 'q', 'y') 6>$null
        $s = Read-AfSettings -Path $script:Path
        $s.Mode | Should -Be 'Technician'
        $s.Online | Should -BeTrue
        # Back to Standard (no prompt), then Technician again: Online is on, so no second question.
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open `
            -ReadKey (New-KeyReader '9', '1', '1', 'y', 'b', 'q', 'y') 6>$null
        $s = Read-AfSettings -Path $script:Path
        $s.Mode | Should -Be 'Technician'
        $s.Online | Should -BeTrue
        # Standard (1) and Online off (4) with no prompts; then N on the Technician warning
        # asks nothing more and changes nothing.
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open `
            -ReadKey (New-KeyReader '9', '1', '4', '1', 'n', 'b', 'q', 'y') 6>$null
        $s = Read-AfSettings -Path $script:Path
        $s.Mode | Should -Be 'Standard'
        $s.Online | Should -BeFalse
    }

    It 'goes back from Settings and quits from the main menu on Esc' {
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open `
            -ReadKey (New-KeyReader 'Enter', '9', 'Escape', 'Escape', 'y')
        (Read-AfSettings -Path $script:Path).Mode | Should -Be 'Standard'
        $script:Calls.Count | Should -Be 0
    }

    It 'quits from Settings, the first-launch screen and the main menu only after Y' {
        # Settings > Quit > N stays; Settings > Quit > Y ends the whole program.
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open `
            -ReadKey (New-KeyReader 'Enter', 't', 'q', 'n', 'q', 'y')
        (Read-AfSettings -Path $script:Path).Mode | Should -Be 'Standard'
        Remove-Item $script:Path
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open -ReadKey (New-KeyReader 'q', 'y')
        Test-Path $script:Path | Should -BeFalse
        # Main menu > Quit > N (and an Esc at the question) stays; Quit > Y ends.
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $script:Scan -OpenAction $script:Open `
            -ReadKey (New-KeyReader 'Enter', 'q', 'n', 'Escape', 'Escape', 'Escape', 'y')
        $script:Calls.Count | Should -Be 0
    }

    It 'returns to the menu when a scan fails' {
        $boom = { throw 'disk unreadable' }
        Invoke-AfMainMenu -OpenFolderAction { } -SettingsPath $script:Path -OutputRoot $script:Runs -ScanAction $boom -OpenAction $script:Open -ReadKey (New-KeyReader 'Enter', '1', 'Enter', 'q', 'y')
        (Read-AfSettings -Path $script:Path).Mode | Should -Be 'Standard'
    }
}
