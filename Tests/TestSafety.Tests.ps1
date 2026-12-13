# Tests run on real PCs (BEASTLY, test VMs), not only in CI. A menu test that
# reaches the logs folder or a report with the default opener starts a real File
# Explorer or browser window on that PC, pointed at a Pester TestDrive folder that
# is deleted when the run ends ("Location is not available"). This check makes
# every test pass a fake opener, so that can't happen again.

Describe 'Tests never open real windows' {
    It 'passes a fake opener to every menu call that can open Explorer or a browser' {
        $needs = @{
            'Invoke-AfMainMenu'   = @('OpenFolderAction', 'OpenAction')
            'Invoke-AfReportMenu' = @('OpenAction')
            'Open-AfLogFolder'    = @('OpenAction')
        }
        $missing = foreach ($file in Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.ps1') {
            $tokens = $null
            $errors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors)
            $calls = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true)
            foreach ($call in $calls) {
                $name = $call.GetCommandName()
                if (-not $name -or -not $needs.ContainsKey($name)) { continue }
                $given = @($call.CommandElements | Where-Object { $_ -is [System.Management.Automation.Language.CommandParameterAst] } | ForEach-Object { $_.ParameterName })
                foreach ($p in $needs[$name]) {
                    if ($given -notcontains $p) { '{0}:{1} {2} has no -{3}' -f $file.Name, $call.Extent.StartLineNumber, $name, $p }
                }
            }
        }
        @($missing) | Should -BeNullOrEmpty
    }
}
