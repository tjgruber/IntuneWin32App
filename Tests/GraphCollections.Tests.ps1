BeforeAll {
    . "$PSScriptRoot/GraphTestHelpers.ps1"
    $script:module = Start-GraphTest
}

AfterAll { Stop-GraphTest -Module $module }

Describe 'Default app and assignment collection reads' {
    BeforeEach {
        $script:graph = Reset-GraphTest -Module $module
        # A single PSCustomObject has no implicit Count on Windows PowerShell.
        # Give each row a null Count to exercise that behavior on every host.
        $script:apps = @(
            [pscustomobject]@{ id = 'first'; displayName = 'Editor'; Count = $null }
            [pscustomobject]@{ id = 'second'; displayName = 'Viewer'; Count = $null }
        )
        $script:assignments = @(
            [pscustomobject]@{
                id = 'one'
                intent = 'available'
                target = @{ '@odata.type' = '#microsoft.graph.allLicensedUsersAssignmentTarget' }
                Count = $null
            }
            [pscustomobject]@{
                id = 'two'
                intent = 'required'
                target = @{ '@odata.type' = '#microsoft.graph.allDevicesAssignmentTarget' }
                Count = $null
            }
        )
    }

    AfterEach { $graph.Responses.Count | Should -Be 0 }

    It 'lists <Size> app(s) and fetches each detail once' -ForEach @(
        @{ Size = 0; Expected = '' }
        @{ Size = 1; Expected = 'first' }
        @{ Size = 2; Expected = 'first,second' }
    ) {
        $rows = @(for ($i = 0; $i -lt $Size; $i++) { $apps[$i] })
        $graph.Responses.Enqueue([pscustomobject]@{ value = $rows })
        foreach ($app in $rows) { $graph.Responses.Enqueue($app) }

        $result = @(Get-IntuneWin32App)
        $result.Count | Should -Be $Size
        ($result.id -join ',') | Should -BeExactly $Expected
        $graph.Requests.Count | Should -Be ($Size + 1)
    }

    It 'reads <Size> assignment(s) by app ID' -ForEach @(
        @{ Size = 0; Expected = '' }
        @{ Size = 1; Expected = 'available' }
        @{ Size = 2; Expected = 'available,required' }
    ) {
        $graph.Responses.Enqueue($apps[0])
        $rows = @(for ($i = 0; $i -lt $Size; $i++) { $assignments[$i] })
        $graph.Responses.Enqueue([pscustomobject]@{ value = $rows })

        $result = @(Get-IntuneWin32AppAssignment -ID first)
        $result.Count | Should -Be $Size
        ($result.Intent -join ',') | Should -BeExactly $Expected
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET'
    }

    It 'keeps a single display name match from <Size> app(s) in <Command>' -ForEach @(
        @{ Size = 1; Command = 'Get-IntuneWin32App' }
        @{ Size = 2; Command = 'Get-IntuneWin32App' }
        @{ Size = 1; Command = 'Get-IntuneWin32AppAssignment' }
        @{ Size = 2; Command = 'Get-IntuneWin32AppAssignment' }
    ) {
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($apps | Select-Object -First $Size) })
        $graph.Responses.Enqueue($apps[0])
        if ($Command -eq 'Get-IntuneWin32AppAssignment') {
            $graph.Responses.Enqueue([pscustomobject]@{ value = @($assignments[0]) })
        }

        $result = @(& $Command -DisplayName 'Edit')
        $result.Count | Should -Be 1
        $graph.Requests[1].Uri | Should -Match '/mobileApps/first$'
        if ($Command -eq 'Get-IntuneWin32App') {
            $result[0].id | Should -Be 'first'
            $graph.Requests.Count | Should -Be 2
        }
        else {
            $result[0].AppName | Should -Be 'Editor'
            $result[0].Intent | Should -Be 'available'
            $graph.Requests.Count | Should -Be 3
        }
    }

    It 'filters a single app by group and intent with <Size> assignment(s)' -ForEach @(
        @{ Size = 1 }
        @{ Size = 2 }
    ) {
        $assignments[0].target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'group' }
        $assignments[1].target = $assignments[0].target
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($apps[0]) })
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($assignments | Select-Object -First $Size) })
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'group'; displayName = 'Example group' })

        $result = @(Get-IntuneWin32AppAssignment -GroupName 'Example' -Intent available)
        $result.Count | Should -Be 1
        $result[0].GroupName | Should -Be 'Example group'
        $result[0].Intent | Should -Be 'available'
        $graph.Requests.Count | Should -Be 3
        $graph.Requests[2].Uri | Should -Match '/groups/group$'
    }

    It 'returns a scalar for a direct app ID' {
        $graph.Responses.Enqueue($apps[0])
        $result = Get-IntuneWin32App -ID first
        ($result -is [array]) | Should -BeFalse
        $result.id | Should -Be 'first'
        $graph.Requests.Count | Should -Be 1
    }

    It 'returns null and preserves the warning for a missing app ID' {
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 404))
        $result = Get-IntuneWin32App -ID missing -WarningVariable messages 3>$null
        ($null -eq $result) | Should -BeTrue
        $messages[0].Message | Should -Match '404'
        $graph.Requests.Count | Should -Be 1
    }
}
