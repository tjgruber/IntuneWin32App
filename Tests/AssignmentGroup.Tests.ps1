BeforeAll {
    . "$PSScriptRoot/GraphTestHelpers.ps1"
    $module = Start-GraphTest
}

AfterAll {
    Stop-GraphTest -Module $module
}

Describe 'Add-IntuneWin32AppAssignmentGroup' {
    BeforeEach {
        $graph = Reset-GraphTest -Module $module
        $assignment = @{
            Include = $true
            ID      = 'app-1'
            GroupID = 'group-1'
            Intent  = 'required'
        }
        $app = [pscustomobject]@{ id = 'app-1' }
        $emptyPage = [pscustomobject]@{ value = @() }
        $created = [pscustomobject]@{ id = 'assignment-new' }
        $existing = [pscustomobject]@{
            id     = 'assignment-existing'
            intent = 'required'
            target = [pscustomobject]@{
                '@odata.type' = '#microsoft.graph.groupAssignmentTarget'
                groupId       = 'group-1'
            }
        }
        $filter = [pscustomobject]@{ displayName = 'Windows [1]'; id = 'filter-1' }
    }

    It 'sends a resolved filter with <Mode> mode without looking up any names' -ForEach @(
        @{ Mode = 'Include' }
        @{ Mode = 'Exclude' }
    ) {
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue($emptyPage)
        $graph.Responses.Enqueue($created)
        $result = Add-IntuneWin32AppAssignmentGroup @assignment -FilterID $filter.id -FilterMode $Mode

        $result.id | Should -Be $created.id
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET,POST'
        ($graph.Requests.Uri -join ',') | Should -Not -Match 'assignmentFilters'
        $body = ConvertFrom-Json -InputObject $graph.Requests[2].Body
        $body.target.deviceAndAppManagementAssignmentFilterId | Should -BeExactly $filter.id
        $body.target.deviceAndAppManagementAssignmentFilterType | Should -BeExactly $Mode.ToLowerInvariant()
        $body.target.groupId | Should -Be $assignment.GroupID
        $body.intent | Should -Be $assignment.Intent
    }

    It 'rejects <Case> before making a request' -ForEach @(
        @{ Case = 'name with ID'; Options = @{ FilterID = 'filter-1'; FilterName = 'Windows'; FilterMode = 'Include' } }
        @{ Case = 'missing mode'; Options = @{ FilterID = 'filter-1' } }
        @{ Case = 'missing strict name mode'; Options = @{ FilterName = 'Devices'; StrictGraph = $true } }
        @{ Case = 'deadline before availability'; Options = @{ DeadlineTime = [datetime]'2026-01-01'; AvailableTime = [datetime]'2026-01-02'; StrictGraph = $true } }
        @{ Case = 'empty GUID'; Options = @{ FilterID = [guid]::Empty.ToString(); FilterMode = 'Include' } }
        @{ Case = 'blank ID'; Options = @{ FilterID = '  '; FilterMode = 'Include' } }
        @{ Case = 'invalid mode'; Options = @{ FilterID = 'filter-1'; FilterMode = 'none' } }
        @{ Case = 'mode without a filter'; Options = @{ FilterMode = 'Include'; StrictGraph = $true } }
        @{ Case = 'invalid auto update'; Options = @{ AutoUpdateSupersededApps = 'enabled'; StrictGraph = $true } }
    ) {
        { Add-IntuneWin32AppAssignmentGroup @assignment @Options } | Should -Throw
        $graph.Requests.Count | Should -Be 0
    }

    It 'matches a strict filter name literally and case-insensitively across pages' {
        $graph.Responses.Enqueue([pscustomobject]@{
            value             = @([pscustomobject]@{ displayName = 'Windows 1'; id = 'wrong' })
            '@odata.nextLink' = 'https://graph.microsoft.com/beta/deviceManagement/assignmentFilters?page=2'
        })
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($filter) })
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue($emptyPage)
        $graph.Responses.Enqueue($created)
        $result = Add-IntuneWin32AppAssignmentGroup @assignment -StrictGraph -FilterName 'WINDOWS [1]' -FilterMode Exclude

        $result.id | Should -Be $created.id
        $graph.Requests.Count | Should -Be 5
        $body = ConvertFrom-Json -InputObject $graph.Requests[4].Body
        $body.target.deviceAndAppManagementAssignmentFilterId | Should -Be $filter.id
        $body.target.deviceAndAppManagementAssignmentFilterType | Should -BeExactly 'exclude'
    }

    It 'stops before reading the app when filter resolution is <Case>' -ForEach @(
        @{ Case = 'empty' }
        @{ Case = 'ambiguous' }
        @{ Case = 'missing an ID' }
        @{ Case = 'missing a name' }
        @{ Case = 'incomplete' }
    ) {
        $page = [pscustomobject]@{ value = @($filter) }
        switch ($Case) {
            'empty' { $page.value = @() }
            'ambiguous' { $page.value += [pscustomobject]@{ displayName = $filter.displayName; id = 'filter-2' } }
            'missing an ID' { $filter.id = ' ' }
            'missing a name' { $page.value += [pscustomobject]@{ id = 'filter-2' } }
            'incomplete' { $page | Add-Member -NotePropertyName '@odata.nextLink' -NotePropertyValue 'https://graph.microsoft.com/beta/deviceManagement/assignmentFilters?page=2' }
        }
        $graph.Responses.Enqueue($page)
        if ($Case -eq 'incomplete') { $graph.Responses.Enqueue((New-GraphTestFailure -Status 403)) }

        { Add-IntuneWin32AppAssignmentGroup @assignment -StrictGraph -FilterName $filter.displayName -FilterMode Include } | Should -Throw
        ($graph.Requests.Uri -join ',') | Should -Not -Match 'mobileApps'
        ($graph.Requests.Method -join ',') | Should -Match '^GET(,GET)?$'
    }

    It 'keeps wildcard matching and default Include mode for legacy names' {
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($filter) })
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue($emptyPage)
        $graph.Responses.Enqueue($created)
        $result = Add-IntuneWin32AppAssignmentGroup @assignment -FilterName 'Win*'

        $result.id | Should -Be $created.id
        $body = ConvertFrom-Json -InputObject $graph.Requests[3].Body
        $body.target.deviceAndAppManagementAssignmentFilterId | Should -Be $filter.id
        $body.target.deviceAndAppManagementAssignmentFilterType | Should -BeExactly 'include'
    }

    It 'suppresses a duplicate <Mode> on the last page by group, mode and intent' -ForEach @(
        @{ Mode = 'Include'; TargetType = '#microsoft.graph.groupAssignmentTarget' }
        @{ Mode = 'Exclude'; TargetType = '#microsoft.graph.exclusionGroupAssignmentTarget' }
    ) {
        $assignment.Remove('Include')
        $assignment[$Mode] = $true
        $existing.target.'@odata.type' = $TargetType
        if ($Mode -eq 'Include') {
            $assignment.FilterID = $filter.id
            $assignment.FilterMode = 'Exclude'
        }
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue([pscustomobject]@{
            value             = @()
            '@odata.nextLink' = 'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/app-1/assignments?page=2'
        })
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($existing) })

        $result = Add-IntuneWin32AppAssignmentGroup @assignment -StrictGraph -WarningVariable warnings -WarningAction SilentlyContinue
        $result | Should -BeNullOrEmpty
        ($warnings -join ',') | Should -Match 'assignment-existing'
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET,GET'
    }

    It 'allows a different <Case> on the same app' -ForEach @(
        @{ Case = 'group' }
        @{ Case = 'mode' }
        @{ Case = 'intent' }
    ) {
        switch ($Case) {
            'group' { $existing.target.groupId = 'group-10' }
            'mode' { $existing.target.'@odata.type' = '#microsoft.graph.exclusionGroupAssignmentTarget' }
            'intent' {
                $assignment.Remove('Include')
                $assignment.Exclude = $true
                $existing.target.'@odata.type' = '#microsoft.graph.exclusionGroupAssignmentTarget'
                $existing.intent = 'available'
            }
        }
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($existing) })
        $graph.Responses.Enqueue($created)

        $result = Add-IntuneWin32AppAssignmentGroup @assignment -StrictGraph
        $result.id | Should -Be $created.id
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET,POST'
        $body = ConvertFrom-Json -InputObject $graph.Requests[2].Body
        $body.target.deviceAndAppManagementAssignmentFilterType | Should -BeExactly 'none'
        $body.target.deviceAndAppManagementAssignmentFilterId | Should -BeNullOrEmpty
        if ($Case -eq 'intent') {
            $body.target.'@odata.type' | Should -Be '#microsoft.graph.exclusionGroupAssignmentTarget'
            $body.settings | Should -BeNullOrEmpty
        }
    }

    It 'fails closed when checking duplicates with <Case>' -ForEach @(
        @{ Case = 'missing target' }
        @{ Case = 'missing group ID' }
        @{ Case = 'missing intent' }
        @{ Case = 'denied later page' }
    ) {
        $graph.Responses.Enqueue($app)
        $page = [pscustomobject]@{ value = @($existing) }
        switch ($Case) {
            'missing target' { $existing.target = $null }
            'missing group ID' { $existing.target.groupId = $null }
            'missing intent' { $existing.intent = $null }
            'denied later page' { $page | Add-Member -NotePropertyName '@odata.nextLink' -NotePropertyValue 'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps/app-1/assignments?page=2' }
        }
        $graph.Responses.Enqueue($page)
        if ($Case -eq 'denied later page') { $graph.Responses.Enqueue((New-GraphTestFailure -Status 403)) }

        { Add-IntuneWin32AppAssignmentGroup @assignment -StrictGraph } | Should -Throw
        ($graph.Requests.Method -join ',') | Should -Match '^GET,GET(,GET)?$'
    }

    It 'keeps an existing absolute deadline, restart and delivery settings when writing by filter ID' {
        $assignment.FilterID = $filter.id
        $assignment.FilterMode = 'Include'
        $assignment.Notification = 'hideAll'
        $assignment.DeliveryOptimizationPriority = 'foreground'
        $assignment.DeadlineTime = [datetime]::new(2020, 2, 29, 18, 0, 0, 789)
        $assignment.UseLocalTime = $true
        $assignment.EnableRestartGracePeriod = $true
        $assignment.RestartGracePeriod = 120
        $assignment.RestartCountDownDisplay = 20
        $assignment.RestartNotificationSnooze = 10
        $graph.Responses.Enqueue([pscustomobject]@{ id = $app.id; installExperience = @{ deviceRestartBehavior = 'basedOnReturnCode' } })
        $graph.Responses.Enqueue($emptyPage)
        $graph.Responses.Enqueue($created)

        $result = Add-IntuneWin32AppAssignmentGroup @assignment
        $result.id | Should -Be $created.id
        $json = $graph.Requests[2].Body
        $json | Should -Match '"deadlineDateTime"\s*:\s*"2020-02-29T18:00:00\.789Z"'
        $settings = (ConvertFrom-Json -InputObject $json).settings
        $settings.installTimeSettings.useLocalTime | Should -BeTrue
        $settings.notifications | Should -Be 'hideAll'
        $settings.deliveryOptimizationPriority | Should -Be 'foreground'
        $settings.restartSettings.gracePeriodInMinutes | Should -Be 120
        $settings.restartSettings.countdownDisplayBeforeRestartInMinutes | Should -Be 20
        $settings.restartSettings.restartNotificationSnoozeDurationInMinutes | Should -Be 10
    }

    It 'preserves the UTC instant and fractional seconds across a date boundary' {
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue($emptyPage)
        $graph.Responses.Enqueue($created)
        $assignment.DeadlineTime = '2026-01-02T01:34:56.7891234Z'
        $assignment.UseLocalTime = $false
        $null = Add-IntuneWin32AppAssignmentGroup @assignment -StrictGraph
        $graph.Requests[2].Body | Should -Match '"deadlineDateTime"\s*:\s*"2026-01-02T01:34:56\.7891234Z"'
    }

    It 'does not send a filtered assignment after an inconclusive app lookup' {
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'different-app' })
        { Add-IntuneWin32AppAssignmentGroup @assignment -FilterID 'filter-1' -FilterMode Include } | Should -Throw
        ($graph.Requests.Method -join ',') | Should -Be 'GET'
    }

    It 'respects WhatIf when the intended assignment is missing' {
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue($emptyPage)
        $result = Add-IntuneWin32AppAssignmentGroup @assignment -StrictGraph -WhatIf
        $result | Should -BeNullOrEmpty
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET'
    }

    It 'treats a conflicting <Field> in a filtered POST response as uncertain' -ForEach @(
        @{ Field = 'groupId'; Value = 'another' }
        @{ Field = '@odata.type'; Value = '#microsoft.graph.exclusionGroupAssignmentTarget' }
        @{ Field = 'deviceAndAppManagementAssignmentFilterId'; Value = 'another' }
        @{ Field = 'deviceAndAppManagementAssignmentFilterType'; Value = 'exclude' }
        @{ Field = 'deviceAndAppManagementAssignmentFilterType'; Value = 'none' }
    ) {
        $existing.target | Add-Member -NotePropertyName deviceAndAppManagementAssignmentFilterId -NotePropertyValue $filter.id
        $existing.target | Add-Member -NotePropertyName deviceAndAppManagementAssignmentFilterType -NotePropertyValue 'include'
        $existing.target.$Field = $Value
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue($emptyPage)
        $graph.Responses.Enqueue($existing)
        { Add-IntuneWin32AppAssignmentGroup @assignment -FilterID $filter.id -FilterMode Include } |
            Should -Throw -ErrorId GraphWriteOutcomeUnknown
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET,POST'
    }

    It 'reads back the applied POST after a 504 and suppresses a later duplicate' {
        $graph.Failure = New-GraphTestFailure -Status 504
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue($emptyPage)
        $graph.Responses.Enqueue({
            param($request, $state)
            $item = ConvertFrom-Json -InputObject $request.Body
            $item | Add-Member -NotePropertyName id -NotePropertyValue 'group-1_0_1'
            $state.Stored = [pscustomobject]@{ value = @($item) }
            $state.Effects++
            return $state.Failure
        })
        $assignment.FilterID = $filter.id
        $assignment.FilterMode = 'Include'
        { Add-IntuneWin32AppAssignmentGroup @assignment } | Should -Throw -ErrorId GraphWriteOutcomeUnknown
        $graph.Requests.Count | Should -Be 3

        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue($graph.Stored)
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'group-1'; displayName = 'Example group' })
        $actual = @(Get-IntuneWin32AppAssignment -ID $app.id -StrictGraph)
        $actual.Count | Should -Be 1
        $actual[0].AssignmentID | Should -Be 'group-1_0_1'
        $actual[0].GroupMode | Should -Be 'Include'
        $actual[0].GroupID | Should -Be $assignment.GroupID
        $actual[0].Intent | Should -Be $assignment.Intent
        $actual[0].FilterID | Should -Be $filter.id
        $actual[0].FilterType | Should -Be 'include'
        $actual[0].Notifications | Should -Be 'showAll'

        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue($graph.Stored)
        $duplicate = Add-IntuneWin32AppAssignmentGroup @assignment -WarningVariable warnings 3>$null
        $duplicate | Should -BeNullOrEmpty
        ($warnings -join ',') | Should -Match 'group-1_0_1'
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET,POST,GET,GET,GET,GET,GET'
        $graph.Effects | Should -Be 1
    }

    It 'propagates an unknown assignment outcome once through the filter ID path' {
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue($emptyPage)
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 504))
        $graph.Responses.Enqueue($created)
        $failure = $null
        try {
            Add-IntuneWin32AppAssignmentGroup @assignment -FilterID $filter.id -FilterMode Include -StrictGraph:$false
        }
        catch {
            $failure = $_
        }

        $failure.FullyQualifiedErrorId | Should -BeLike 'GraphWriteOutcomeUnknown*'
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET,POST'
        $graph.Sleeps.Count | Should -Be 0
    }
}
