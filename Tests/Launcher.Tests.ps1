# AutoFix.bat is the launcher people double-click. cmd.exe misreads batch files
# with Unix line endings, and a bare "powershell.exe" could be any program on PATH.

Describe 'AutoFix.bat launcher' {
    BeforeAll { $script:Path = Join-Path $PSScriptRoot '..\AutoFix.bat' }

    It 'uses Windows line endings only' {
        $bytes = [System.IO.File]::ReadAllBytes($script:Path)
        $text = [System.Text.Encoding]::ASCII.GetString($bytes)
        ([regex]::Matches($text, '(?<!\r)\n')).Count | Should -Be 0
        ([regex]::Matches($text, '\r\n')).Count | Should -BeGreaterThan 10
    }

    It 'starts the built-in Windows PowerShell by full path' {
        $text = Get-Content -Raw -LiteralPath $script:Path
        $text | Should -Match ([regex]::Escape('%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe'))
        $text | Should -Match ([regex]::Escape('-ExecutionPolicy Bypass -File "%~dp0Start-AutoFixer.ps1"'))
    }

    It 'asks for administrator rights only once' {
        $text = Get-Content -Raw -LiteralPath $script:Path
        ([regex]::Matches($text, '-Verb RunAs')).Count | Should -Be 1
        $text | Should -Match '--elevated'
    }

    It 'opens the menu for people and skips it in CI' {
        $text = Get-Content -Raw -LiteralPath $script:Path
        $text | Should -Match 'set "ARGS=-Open"'
        $text | Should -Match 'if defined AUTOFIX_CI set "ARGS=-NoMenu"'
    }

    It 'keeps -Plain and NO_COLOR through the administrator prompt (gate 10)' {
        $text = Get-Content -Raw -LiteralPath $script:Path
        $text | Should -Match ([regex]::Escape('if /i "%~1"=="-Plain" set "AF_PLAIN=1"'))
        $text | Should -Match ([regex]::Escape('if defined AF_PLAIN set "AF_PASS=%AF_PASS% -Plain"'))
        $text | Should -Match ([regex]::Escape('if defined NO_COLOR set "AF_PASS=%AF_PASS% --no-color"'))
        $text | Should -Match ([regex]::Escape('if /i "%~1"=="--no-color" set "NO_COLOR=1"'))
        $text | Should -Match ([regex]::Escape('-ArgumentList $env:AF_PASS -Verb RunAs'))
        $text | Should -Match ([regex]::Escape('if defined AF_PLAIN set "ARGS=%ARGS% -Plain"'))
        # The options are read before the admin check, so the elevated copy sees them too.
        $text.IndexOf(':argsdone') | Should -BeLessThan $text.IndexOf('fltmc.exe')
    }

    It 'waits for a key before the admin prompt, except in CI' {
        $text = Get-Content -Raw -LiteralPath $script:Path
        $pause = $text.IndexOf('Press any key to continue. Windows will then ask for administrator rights.')
        $pause | Should -BeGreaterThan 0
        $pause | Should -BeLessThan $text.IndexOf('-Verb RunAs')
        ([regex]::Matches($text, 'if not defined AUTOFIX_CI \(\r\n[^)]*pause >nul')).Count | Should -Be 2
    }
}

Describe 'Start-AutoFixer.ps1 unredacted saves' {
    It 'refuses -SaveSensitive when no one is at the keyboard, and asks Y/N otherwise' {
        $text = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot '..\Start-AutoFixer.ps1')
        $text | Should -Match ([regex]::Escape('if ($SaveSensitive -and -not $interactive) {'))
        $text | Should -Match ([regex]::Escape('-SaveSensitive needs a person at the keyboard. Saved reports hide sensitive data.'))
        $text | Should -Match '(?s)elseif \(\$SaveSensitive\) \{\s+\$includeSensitive = Confirm-AfSaveSensitive'
    }
}
