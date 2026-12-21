# Should -Throw installs a handler around the command under test. Run the
# command in a separate pipeline without that handler or any enclosing try.
Describe 'Strict validation with suppressed errors' {
    BeforeAll {
        $helper = Join-Path -Path $PSScriptRoot -ChildPath 'GraphTestHelpers.ps1'
        $archive = Join-Path -Path $TestDrive -ChildPath 'Example.intunewin'
        [IO.File]::WriteAllText($archive, 'Validation must run before the archive is read.')
        $probe = {
            param($Helper, $TestCase, $State)
            . $Helper
            $module = Start-GraphTest
            $graph = Reset-GraphTest -Module $module
            $State.Graph = $graph
            if ($TestCase.SignedOut) { $global:AuthenticationHeader = $null }
            $options = $TestCase.Options.Clone()
            if ($TestCase.Command -eq 'Add-IntuneWin32App') {
                if ($TestCase.BadReference) {
                    [int]$id = 1
                    $options.CreatedAppId = [ref]$id
                }
                $options.FilePath = $State.Archive
                $options.DisplayName = 'Example'
                $options.Description = 'Example'
                $options.Publisher = 'Example'
                $options.InstallExperience = 'system'
                $options.RestartBehavior = 'suppress'
                $options.DetectionRule = [ordered]@{ '@odata.type' = '#microsoft.graph.win32LobAppFileSystemDetection' }
                $options.InstallCommandLine = 'Setup.exe'
                $options.UninstallCommandLine = 'Setup.exe /uninstall'
            }
            $ErrorActionPreference = 'SilentlyContinue'
            if ($TestCase.Action) { $options.ErrorAction = $TestCase.Action }
            & $TestCase.Command @options
            $State.Continued = $true
        }
    }

    It 'stops <Command> on <Case> before any request' -ForEach @(
        @{ Command = 'Remove-IntuneWin32AppAssignment'; Case = 'missing bulk scope'; Options = @{ ID = 'app'; StrictGraph = $true }; Action = 'SilentlyContinue' }
        @{ Command = 'Remove-IntuneWin32AppAssignment'; Case = 'false strict switch'; Options = @{ ID = 'app'; StrictGraph = $false }; Action = 'Ignore' }
        @{ Command = 'Remove-IntuneWin32AppAssignment'; Case = 'false bulk switch'; Options = @{ ID = 'app'; AllAssignments = $false } }
        @{ Command = 'Remove-IntuneWin32AppAssignment'; Case = 'invalid implicit strict ID'; Options = @{ ID = 'bad/id'; AllAssignments = $true } }
        @{ Command = 'Remove-IntuneWin32App'; Case = 'invalid ID'; Options = @{ ID = 'bad/id'; StrictGraph = $true }; Action = 'SilentlyContinue' }
        @{ Command = 'Remove-IntuneWin32AppAssignmentGroup'; Case = 'invalid group'; Options = @{ ID = 'app'; GroupID = 'bad/id'; StrictGraph = $true } }
        @{ Command = 'Remove-IntuneWin32AppAssignmentById'; Case = 'invalid assignment'; Options = @{ AppID = 'app'; AssignmentID = 'bad/id' }; Action = 'Ignore' }
        @{ Command = 'Remove-IntuneWin32AppAssignmentAllDevices'; Case = 'invalid ID'; Options = @{ ID = 'bad/id'; StrictGraph = $true } }
        @{ Command = 'Remove-IntuneWin32AppAssignmentAllUsers'; Case = 'invalid ID'; Options = @{ ID = 'bad/id'; StrictGraph = $true } }
        @{ Command = 'Get-IntuneWin32App'; Case = 'invalid ID'; Options = @{ ID = 'bad/id'; StrictGraph = $true } }
        @{ Command = 'Get-IntuneWin32AppAssignment'; Case = 'invalid ID'; Options = @{ ID = 'bad/id'; StrictGraph = $true } }
        @{ Command = 'Get-IntuneWin32App'; Case = 'missing authentication'; Options = @{ ID = 'app'; StrictGraph = $true }; SignedOut = $true; Action = 'SilentlyContinue' }
        @{ Command = 'Get-IntuneWin32AppAssignment'; Case = 'missing authentication'; Options = @{ ID = 'app'; StrictGraph = $true }; SignedOut = $true }
        @{ Command = 'Set-IntuneWin32App'; Case = 'missing authentication'; Options = @{ ID = 'app'; Description = 'Example'; StrictGraph = $true }; SignedOut = $true }
        @{ Command = 'Add-IntuneWin32AppAssignmentGroup'; Case = 'conflicting filters'; Options = @{ ID = 'app'; Include = $true; GroupID = 'group'; Intent = 'required'; FilterID = 'filter'; FilterName = 'Example'; FilterMode = 'Include'; StrictGraph = $false }; Action = 'Ignore' }
        @{ Command = 'Add-IntuneWin32AppAssignmentAllDevices'; Case = 'missing authentication'; Options = @{ ID = 'app'; Intent = 'required'; StrictGraph = $true }; SignedOut = $true }
        @{ Command = 'Add-IntuneWin32AppAssignmentAllUsers'; Case = 'missing authentication'; Options = @{ ID = 'app'; Intent = 'required'; StrictGraph = $true }; SignedOut = $true }
        @{ Command = 'Add-IntuneWin32App'; Case = 'missing authentication'; Options = @{ StrictGraph = $true }; SignedOut = $true; Action = 'Ignore' }
        @{ Command = 'Add-IntuneWin32App'; Case = 'incompatible output variable'; Options = @{}; BadReference = $true; Action = 'SilentlyContinue' }
    ) {
        $state = @{ Archive = $archive; Continued = $false }
        $pipeline = [PowerShell]::Create()
        $failure = $null
        try {
            $null = $pipeline.AddScript($probe.ToString()).AddArgument($helper).AddArgument($_).AddArgument($state)
            try { $null = $pipeline.Invoke() }
            catch { $failure = $_ }
            $state.Graph | Should -Not -BeNullOrEmpty
            $state.Graph.Requests.Count | Should -Be 0
            $state.Continued | Should -BeFalse
            $failure | Should -Not -BeNullOrEmpty
            if ($SignedOut) { $failure.Exception.Message | Should -Match 'Graph authentication failed' }
            elseif ($BadReference) { $failure.Exception.Message | Should -Match 'CreatedAppId' }
            else { $failure.Exception.Message | Should -Match 'bulk|valid|FilterID|Specify' }
        }
        finally {
            $pipeline.Dispose()
        }
    }
}
