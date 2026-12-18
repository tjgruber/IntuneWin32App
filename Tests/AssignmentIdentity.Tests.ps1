BeforeAll {
    . "$PSScriptRoot/GraphTestHelpers.ps1"
    $module = Start-GraphTest
}

AfterAll { Stop-GraphTest -Module $module }

Describe 'Read and remove assignments' {
    BeforeEach {
        $graph = Reset-GraphTest -Module $module
        $app = [pscustomobject]@{ id = 'app'; displayName = 'Example' }
        $group = [pscustomobject]@{ id = 'group'; displayName = 'Example group' }
        $required = [pscustomobject]@{
            id = 'group_0_0'
            intent = 'required'
            target = @{ '@odata.type' = '#microsoft.graph.exclusionGroupAssignmentTarget'; groupId = 'group' }
        }
        $available = [pscustomobject]@{
            id = 'group_0_1'
            intent = 'available'
            target = @{ '@odata.type' = '#microsoft.graph.exclusionGroupAssignmentTarget'; groupId = 'group' }
        }
        $graph.Page = [pscustomobject]@{ value = @($required, $available) }
    }

    It 'preserves the second intent after <Result> for an exact deletion' -ForEach @(
        @{ Result = 'an empty response' }
        @{ Result = 'an applied delete followed by 504' }
    ) {
        foreach ($response in $app, $graph.Page, $group, $group) { $graph.Responses.Enqueue($response) }
        $before = @(Get-IntuneWin32AppAssignment -ID $app.id -StrictGraph)
        $before.Count | Should -Be 2
        ($before.AssignmentID -join ',') | Should -Be 'group_0_0,group_0_1'
        ($before.GroupMode -join ',') | Should -Be 'Exclude,Exclude'
        ($before.Intent -join ',') | Should -Be 'required,available'
        $selected = $before | Where-Object { $_.Intent -eq 'required' }

        if ($Result -like '*504') { $graph.Failure = New-GraphTestFailure -Status 504 }
        $graph.Responses.Enqueue({
            param($request, $state)
            $deletedId = $request.Uri.Split('/')[-1]
            $state.Page.value = @($state.Page.value | Where-Object { $_.id -ne $deletedId })
            $state.Effects++
            return $state.Failure
        })
        $caught = $null
        try {
            Remove-IntuneWin32AppAssignmentById -AppID $selected.AppID -AssignmentID $selected.AssignmentID
        }
        catch { $caught = $_ }
        if ($graph.Failure) { $caught.FullyQualifiedErrorId | Should -Be 'GraphWriteOutcomeUnknown' }
        else { $caught | Should -BeNullOrEmpty }

        foreach ($response in $app, $graph.Page, $group) { $graph.Responses.Enqueue($response) }
        $after = @(Get-IntuneWin32AppAssignment -ID $app.id -StrictGraph)
        $after.Count | Should -Be 1
        $after[0].AssignmentID | Should -Be 'group_0_1'
        $after[0].Intent | Should -Be 'available'
        $after[0].GroupID | Should -Be 'group'
        $graph.Requests[4].Uri | Should -Match '/mobileApps/app/assignments/group_0_0$'
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET,GET,GET,DELETE,GET,GET,GET'
        $graph.Effects | Should -Be 1
    }

    It 'retains the default projection and group-wide removal' {
        foreach ($response in $app, $graph.Page, $group, $group) { $graph.Responses.Enqueue($response) }
        $before = @(Get-IntuneWin32AppAssignment -ID $app.id)
        $before[0].PSObject.Properties.Name | Should -Not -Contain 'AssignmentID'
        $before[0].PSObject.Properties.Name | Should -Not -Contain 'AppID'
        $graph.Responses.Enqueue($graph.Page)
        $graph.Responses.Enqueue('')
        $graph.Responses.Enqueue('')
        Remove-IntuneWin32AppAssignmentGroup -ID $app.id -GroupID $group.id
        $graph.Requests[5].Uri | Should -Match '/assignments/group_0_0$'
        $graph.Requests[6].Uri | Should -Match '/assignments/group_0_1$'
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET,GET,GET,GET,DELETE,DELETE'
    }

    It 'exposes only a mandatory app and assignment pair for exact deletion' {
        $command = Get-Command -Name Remove-IntuneWin32AppAssignmentById -Module IntuneWin32App
        $command.ParameterSets.Count | Should -Be 1
        $mandatory = @($command.ParameterSets[0].Parameters | Where-Object { $_.IsMandatory })
        $mandatory.Count | Should -Be 2
        $mandatory.Name | Should -Contain 'AppID'
        $mandatory.Name | Should -Contain 'AssignmentID'
        $command.Parameters.ContainsKey('AllAssignments') | Should -BeFalse
        $command.Parameters.ContainsKey('DisplayName') | Should -BeFalse
    }

    It 'rejects <Case> on the bulk command before any request' -ForEach @(
        @{ Case = 'a missing scope'; Options = @{ ID = 'app'; StrictGraph = $true } }
        @{ Case = 'a false bulk switch'; Options = @{ ID = 'app'; AllAssignments = $false } }
        @{ Case = 'a false strict switch without scope'; Options = @{ ID = 'app'; StrictGraph = $false } }
        @{ Case = 'an explicitly declined scope'; Options = @{ ID = 'app'; StrictGraph = $true; AllAssignments = $false } }
        @{ Case = 'a bulk request by name'; Options = @{ DisplayName = 'Example'; AllAssignments = $true } }
        @{ Case = 'an exact selector'; Options = @{ ID = 'app'; AssignmentID = 'group_0_0' } }
        @{ Case = 'conflicting selectors'; Options = @{ ID = 'app'; AssignmentID = 'group_0_0'; AllAssignments = $true } }
    ) {
        { Remove-IntuneWin32AppAssignment @Options } | Should -Throw
        $graph.Requests.Count | Should -Be 0
    }

    It 'honors WhatIf for <Case> bulk deletion' -ForEach @(
        @{ Case = 'default'; Options = @{ ID = 'app' } }
        @{ Case = 'explicit'; Options = @{ ID = 'app'; AllAssignments = $true } }
    ) {
        $graph.Responses.Enqueue($graph.Page)
        Remove-IntuneWin32AppAssignment @Options -WhatIf
        $graph.Requests.Count | Should -Be 0
    }

    It 'removes all assignments when requested by <Case> callers' -ForEach @(
        @{ Case = 'legacy'; Options = @{ ID = 'app' } }
        @{ Case = 'strict'; Options = @{ ID = 'app'; StrictGraph = $true; AllAssignments = $true } }
    ) {
        $graph.Responses.Enqueue($graph.Page)
        $graph.Responses.Enqueue('')
        $graph.Responses.Enqueue('')
        $graph.Responses.Enqueue([pscustomobject]@{ value = @() })
        Remove-IntuneWin32AppAssignment @Options
        ($graph.Requests.Method -join ',') | Should -Be 'GET,DELETE,DELETE,GET'
    }

    It 'rejects <Case> before any request and never falls back to bulk removal' -ForEach @(
        @{ Case = 'blank ID'; Options = @{ AppID = 'app'; AssignmentID = ' ' } }
        @{ Case = 'null ID'; Options = @{ AppID = 'app'; AssignmentID = $null } }
        @{ Case = 'multiple IDs'; Options = @{ AppID = 'app'; AssignmentID = @('one','two') } }
        @{ Case = 'a relative segment'; Options = @{ AppID = 'app'; AssignmentID = '..' } }
        @{ Case = 'a path'; Options = @{ AppID = 'app'; AssignmentID = 'a/b' } }
        @{ Case = 'a query'; Options = @{ AppID = 'app'; AssignmentID = 'a?b' } }
        @{ Case = 'an encoded path'; Options = @{ AppID = 'app'; AssignmentID = 'a%2fb' } }
        @{ Case = 'an invalid app ID'; Options = @{ AppID = 'app#'; AssignmentID = 'a' } }
        @{ Case = 'a display name'; Options = @{ DisplayName = 'Example'; AssignmentID = 'a' } }
    ) {
        { Remove-IntuneWin32AppAssignmentById @Options } | Should -Throw
        $graph.Requests.Count | Should -Be 0
    }

    It 'respects WhatIf for exact deletion' {
        Remove-IntuneWin32AppAssignmentById -AppID app -AssignmentID group_0_0 -WhatIf
        $graph.Requests.Count | Should -Be 0
    }

    It 'stops on a failed group lookup without any partial success for <Scope>' -ForEach @(
        @{ Scope = 'app'; Options = @{ ID = 'app' } }
        @{ Scope = 'group name'; Options = @{ GroupName = 'Example' } }
    ) {
        if ($Scope -eq 'app') { $graph.Responses.Enqueue($app) }
        else { $graph.Responses.Enqueue([pscustomobject]@{ value = @($app) }) }
        $graph.Responses.Enqueue($graph.Page)
        $graph.Responses.Enqueue($group)
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 403))
        $output = [System.Collections.Generic.List[object]]::new()
        { Get-IntuneWin32AppAssignment @Options -StrictGraph | ForEach-Object { $output.Add($_) } } |
            Should -Throw -ErrorId GraphRequestFailed
        $graph.Requests.Count | Should -Be 4
        $output.Count | Should -Be 0
    }

    It 'returns assignment and app ID when filtering by group and intent' {
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($app) })
        $graph.Responses.Enqueue($graph.Page)
        $graph.Responses.Enqueue($group)
        $results = @(Get-IntuneWin32AppAssignment -GroupName 'Example' -Intent available -StrictGraph)
        $results.Count | Should -Be 1
        $results[0].AppID | Should -Be 'app'
        $results[0].AssignmentID | Should -Be 'group_0_1'
        $graph.Requests.Count | Should -Be 3
    }

    It 'returns auto-update settings in strict reads by <Scope>' -ForEach @(
        @{ Scope = 'app'; Options = @{ ID = 'app' } }
        @{ Scope = 'group'; Options = @{ GroupName = 'Example'; Intent = 'available' } }
    ) {
        $available.target.'@odata.type' = '#microsoft.graph.groupAssignmentTarget'
        $settings = @{ autoUpdateSettings = @{ autoUpdateSupersededAppsState = 'enabled' } }
        $available | Add-Member -NotePropertyName settings -NotePropertyValue $settings
        if ($Scope -eq 'app') { $graph.Responses.Enqueue($app) }
        else { $graph.Responses.Enqueue([pscustomobject]@{ value = @($app) }) }
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($available) })
        $graph.Responses.Enqueue($group)
        $result = Get-IntuneWin32AppAssignment @Options -StrictGraph
        $result.AutoUpdateSettings.autoUpdateSupersededAppsState | Should -Be 'enabled'
    }

    It 'rejects <Case> on a strict read before resolving names' -ForEach @(
        @{ Case = 'missing filter ID'; Mode = 'include'; Filter = $null }
        @{ Case = 'blank filter ID'; Mode = 'exclude'; Filter = ' ' }
        @{ Case = 'multiple filter IDs'; Mode = 'include'; Filter = @('first', 'second') }
        @{ Case = 'missing mode'; Mode = $null; Filter = 'filter' }
        @{ Case = 'unrecognized mode'; Mode = 'unknown'; Filter = 'filter' }
        @{ Case = 'multiple modes'; Mode = @('include', 'exclude'); Filter = 'filter' }
        @{ Case = 'contradictory mode'; Mode = 'none'; Filter = 'filter' }
    ) {
        $available.target.deviceAndAppManagementAssignmentFilterType = $Mode
        $available.target.deviceAndAppManagementAssignmentFilterId = $Filter
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue($graph.Page)
        { Get-IntuneWin32AppAssignment -ID app -StrictGraph } | Should -Throw -ErrorId GraphResponseInvalid
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET'
    }

    It 'accepts a valid <Mode> filter pair' -ForEach @(
        @{ Mode = 'none'; Filter = $null }
        @{ Mode = 'none'; Filter = '' }
        @{ Mode = 'include'; Filter = 'filter-1' }
        @{ Mode = 'exclude'; Filter = 'filter-2' }
    ) {
        $available.target.'@odata.type' = '#microsoft.graph.groupAssignmentTarget'
        $available.target.deviceAndAppManagementAssignmentFilterType = $Mode
        $available.target.deviceAndAppManagementAssignmentFilterId = $Filter
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($available) })
        $graph.Responses.Enqueue($group)
        $result = Get-IntuneWin32AppAssignment -ID app -StrictGraph
        $result.FilterType | Should -Be $Mode
        $result.FilterID | Should -Be $Filter
    }

    It 'sends no DELETE or POST when the second assignment has an incomplete filter' {
        $available.target.deviceAndAppManagementAssignmentFilterType = 'include'
        $graph.Responses.Enqueue($graph.Page)
        { Remove-IntuneWin32AppAssignment -ID app -AllAssignments } | Should -Throw -ErrorId GraphResponseInvalid
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue($graph.Page)
        { Add-IntuneWin32AppAssignmentGroup -ID app -Include -GroupID other -Intent required -StrictGraph } |
            Should -Throw -ErrorId GraphResponseInvalid
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET,GET'
    }

    It 'stops before mutation on <Fault> in a later assignment' -ForEach @(
        @{ Fault = 'missing ID' }
        @{ Fault = 'incorrect intent' }
        @{ Fault = 'incorrect target type' }
        @{ Fault = 'array target' }
        @{ Fault = 'array record' }
        @{ Fault = 'denied later page' }
    ) {
        switch ($Fault) {
            'missing ID' { $available.id = $null }
            'incorrect intent' { $available.intent = 'available ' }
            'incorrect target type' { $available.target.'@odata.type' = '#microsoft.graph.unknownGroupAssignmentTarget' }
            'array target' { $available.target = @($available.target) }
            'array record' { $graph.Page.value[1] = @($available) }
            'denied later page' {
                $next = 'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/app/assignments?page=2'
                $graph.Page | Add-Member -NotePropertyName '@odata.nextLink' -NotePropertyValue $next
            }
        }
        $graph.Responses.Enqueue($graph.Page)
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 403))
        { Remove-IntuneWin32AppAssignmentGroup -ID app -GroupID group -StrictGraph } | Should -Throw
        ($graph.Requests.Method -join ',') | Should -Match '^GET(,GET)?$'
    }

    It 'stops bulk removal at the first unknown DELETE' {
        $graph.Responses.Enqueue($graph.Page)
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 504))
        { Remove-IntuneWin32AppAssignment -ID app -AllAssignments } | Should -Throw -ErrorId GraphWriteOutcomeUnknown
        ($graph.Requests.Method -join ',') | Should -Be 'GET,DELETE'
    }

    It 'fails rather than reporting successful bulk removal when readback still has a target' {
        $graph.Responses.Enqueue($graph.Page)
        $graph.Responses.Enqueue($null)
        $graph.Responses.Enqueue($null)
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($required) })
        { Remove-IntuneWin32AppAssignment -ID app -StrictGraph -AllAssignments } | Should -Throw -ExpectedMessage '*remain*'
        ($graph.Requests.Method -join ',') | Should -Be 'GET,DELETE,DELETE,GET'
    }

    It 'handles single-item responses even when their Count property is zero' {
        $app | Add-Member -NotePropertyName Count -NotePropertyValue 0
        $required | Add-Member -NotePropertyName Count -NotePropertyValue 0
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($app) })
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($required) })
        $graph.Responses.Enqueue($group)
        $result = Get-IntuneWin32AppAssignment -DisplayName Example -StrictGraph
        $result.AssignmentID | Should -Be 'group_0_0'
    }
}

Describe 'Broad assignment targets' -ForEach @(
    @{ Target = 'AllUsers'; Type = '#microsoft.graph.allLicensedUsersAssignmentTarget' }
    @{ Target = 'AllDevices'; Type = '#microsoft.graph.allDevicesAssignmentTarget' }
) {
    BeforeEach {
        $graph = Reset-GraphTest -Module $module
        $add = "Add-IntuneWin32AppAssignment$Target"
        $remove = "Remove-IntuneWin32AppAssignment$Target"
        $app = [pscustomobject]@{ id = 'app' }
        $existing = [pscustomobject]@{
            id = 'target'
            intent = 'required'
            target = @{ '@odata.type' = $Type }
        }
        $page = [pscustomobject]@{ value = @($existing) }
    }

    It 'suppresses an existing <Target> assignment' {
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue($page)
        $result = & $add -ID app -Intent required -StrictGraph -WarningVariable warnings 3>$null
        $result | Should -BeNullOrEmpty
        ($warnings -join ',') | Should -Match 'already exists'
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET'
    }

    It 'stops <Target> when no requested filter matches' {
        $graph.Responses.Enqueue([pscustomobject]@{ value = @() })
        { & $add -ID app -Intent required -StrictGraph -FilterName Example -FilterMode Exclude } | Should -Throw
        ($graph.Requests.Method -join ',') | Should -Be 'GET'
    }

    It 'propagates an ambiguous <Target> add' {
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue([pscustomobject]@{ value = @() })
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 502))
        { & $add -ID app -Intent required -StrictGraph } | Should -Throw -ErrorId GraphWriteOutcomeUnknown
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET,POST'
    }

    It 'propagates an ambiguous <Target> removal even with a single assignment' {
        $existing | Add-Member -NotePropertyName Count -NotePropertyValue 0
        $graph.Responses.Enqueue($page)
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 502))
        { & $remove -ID app -StrictGraph } | Should -Throw -ErrorId GraphWriteOutcomeUnknown
        ($graph.Requests.Method -join ',') | Should -Be 'GET,DELETE'
    }
}

Describe 'Preview and time validation across public commands' {
    BeforeEach {
        $graph = Reset-GraphTest -Module $module
        $app = [pscustomobject]@{ id = 'app' }
        $empty = [pscustomobject]@{ value = @() }
    }

    It 'does not mutate assignments or apps during a default <Command> preview' -ForEach @(
        @{ Command = 'Add-IntuneWin32AppAssignmentGroup'; Options = @{ Include = $true; GroupID = 'group'; Intent = 'required' } }
        @{ Command = 'Add-IntuneWin32AppAssignmentAllUsers'; Options = @{ Intent = 'required' } }
        @{ Command = 'Add-IntuneWin32AppAssignmentAllDevices'; Options = @{ Intent = 'required' } }
        @{ Command = 'Set-IntuneWin32App'; Options = @{ Description = 'New' } }
        @{ Command = 'Remove-IntuneWin32App'; Options = @{} }
        @{ Command = 'Remove-IntuneWin32AppAssignmentGroup'; Options = @{ GroupID = 'group' } }
        @{ Command = 'Remove-IntuneWin32AppAssignmentAllUsers'; Options = @{} }
        @{ Command = 'Remove-IntuneWin32AppAssignmentAllDevices'; Options = @{} }
    ) {
        if ($Command -like 'Remove-*') {
            $graph.Responses.Enqueue([pscustomobject]@{ value = @(
                [pscustomobject]@{ id = 'a'; target = @{ groupId = 'group'; '@odata.type' = '#microsoft.graph.groupAssignmentTarget' } }
                [pscustomobject]@{ id = 'b'; target = @{ '@odata.type' = '#microsoft.graph.allLicensedUsersAssignmentTarget' } }
                [pscustomobject]@{ id = 'c'; target = @{ '@odata.type' = '#microsoft.graph.allDevicesAssignmentTarget' } }
            ) })
        }
        else {
            $graph.Responses.Enqueue($app)
            $graph.Responses.Enqueue($empty)
        }
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'unexpected' })
        $null = & $Command -ID app @Options -WhatIf
        @($graph.Requests | Where-Object { $_.Method -ne 'GET' }).Count | Should -Be 0
    }

    It 'rejects a different app type before <Command> can continue' -ForEach @(
        @{ Command = 'Get-IntuneWin32App'; Options = @{} }
        @{ Command = 'Get-IntuneWin32AppAssignment'; Options = @{} }
        @{ Command = 'Set-IntuneWin32App'; Options = @{ Description = 'Updated' } }
        @{ Command = 'Add-IntuneWin32AppAssignmentGroup'; Options = @{ Include = $true; GroupID = 'group'; Intent = 'required' } }
        @{ Command = 'Add-IntuneWin32AppAssignmentAllUsers'; Options = @{ Intent = 'required' } }
        @{ Command = 'Add-IntuneWin32AppAssignmentAllDevices'; Options = @{ Intent = 'required' } }
    ) {
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'app'; '@odata.type' = '#microsoft.graph.iosStoreApp' })
        $graph.Responses.Enqueue($empty)
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'unexpected' })
        { & $Command -ID app -StrictGraph @Options } | Should -Throw -ErrorId GraphResponseInvalid
        ($graph.Requests.Method -join ',') | Should -Be 'GET'
    }

    It 'rejects a contradictory <Target> assignment response without retrying the POST' -ForEach @(
        @{ Target = 'Group'; Options = @{ Include = $true; GroupID = 'group' } }
        @{ Target = 'AllUsers'; Options = @{} }
        @{ Target = 'AllDevices'; Options = @{} }
    ) {
        $command = "Add-IntuneWin32AppAssignment$Target"
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue($empty)
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'other'; intent = 'uninstall' })
        { & $command @Options -ID app -Intent required -StrictGraph } | Should -Throw -ErrorId GraphWriteOutcomeUnknown
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET,POST'
    }

    It 'uses the UTC cutoff for <Target> availability in UTC mode' -ForEach @(
        @{ Target = 'Group'; Options = @{ Include = $true; GroupID = 'group' } }
        @{ Target = 'AllUsers'; Options = @{} }
        @{ Target = 'AllDevices'; Options = @{} }
    ) {
        $command = "Add-IntuneWin32AppAssignment$Target"
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue($empty)
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'new' })
        $valid = [datetime]::UtcNow.AddHours(-26)
        $result = & $command @Options -ID app -Intent required -StrictGraph -AvailableTime $valid -UseLocalTime $false
        $result.id | Should -Be 'new'
        $recent = [datetime]::UtcNow.AddHours(-22)
        { & $command @Options -ID app -Intent required -StrictGraph -AvailableTime $recent -UseLocalTime $false } |
            Should -Throw -ExpectedMessage '*AvailableTime*'
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET,POST'
    }
}
