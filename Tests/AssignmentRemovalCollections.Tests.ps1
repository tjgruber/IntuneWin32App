BeforeAll {
    . "$PSScriptRoot/GraphTestHelpers.ps1"
    $script:module = Start-GraphTest
}

AfterAll { Stop-GraphTest -Module $module }

Describe 'Default assignment removal with <Command>' -ForEach @(
    @{ Command = 'Remove-IntuneWin32AppAssignment'; Type = 'groupAssignmentTarget'; Options = @{}; Bulk = $true }
    @{ Command = 'Remove-IntuneWin32AppAssignmentAllUsers'; Type = 'allLicensedUsersAssignmentTarget'; Options = @{}; Bulk = $false }
    @{ Command = 'Remove-IntuneWin32AppAssignmentAllDevices'; Type = 'allDevicesAssignmentTarget'; Options = @{}; Bulk = $false }
    @{ Command = 'Remove-IntuneWin32AppAssignmentGroup'; Type = 'groupAssignmentTarget'; Options = @{ GroupID = 'target' }; Bulk = $false }
) {
    BeforeEach {
        $script:graph = Reset-GraphTest -Module $module
        # Exercise the Windows PowerShell singleton behavior even on newer hosts.
        $script:app = [pscustomobject]@{
            '@odata.type' = '#microsoft.graph.win32LobApp'
            displayName = 'Editor'
            id = 'chosen'
            Count = $null
        }
        $target = @{ '@odata.type' = "#microsoft.graph.$Type" }
        if ($Type -eq 'groupAssignmentTarget') { $target.groupId = 'target' }
        $script:selected = [pscustomobject]@{ id = 'selected'; intent = 'required'; target = $target; Count = $null }
        $script:other = [pscustomobject]@{
            id = 'other'
            intent = 'available'
            target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'other' }
        }
    }

    AfterEach { $graph.Responses.Count | Should -Be 0 }

    It 'resolves a unique wildcard match and deletes the single assignment' {
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($app) })
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($selected) })
        $graph.Responses.Enqueue('')
        if ($Bulk) { $graph.Responses.Enqueue([pscustomobject]@{ value = @() }) }

        & $Command -DisplayName 'Edit*' @Options

        $methods = if ($Bulk) { 'GET,GET,DELETE,GET' } else { 'GET,GET,DELETE' }
        ($graph.Requests.Method -join ',') | Should -Be $methods
        $graph.Requests[1].Uri | Should -Match '/mobileApps/chosen/assignments$'
        $graph.Requests[2].Uri | Should -Match '/mobileApps/chosen/assignments/selected$'
    }

    It 'deletes a single unmodified response object by app ID' {
        $selected.PSObject.Properties.Remove('Count')
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($selected) })
        $graph.Responses.Enqueue('')
        if ($Bulk) { $graph.Responses.Enqueue([pscustomobject]@{ value = @() }) }

        & $Command -ID chosen @Options

        $methods = if ($Bulk) { 'GET,DELETE,GET' } else { 'GET,DELETE' }
        ($graph.Requests.Method -join ',') | Should -Be $methods
        $graph.Requests[1].Uri | Should -Match '/mobileApps/chosen/assignments/selected$'
    }

    It 'keeps the existing scope when filtering other apps and assignment targets' {
        $unrelated = [pscustomobject]@{ id = 'unrelated'; displayName = 'Editor'; '@odata.type' = '#microsoft.graph.iosLobApp' }
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($app, $unrelated) })
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($other, $selected) })
        if ($Bulk) { $graph.Responses.Enqueue('') }
        $graph.Responses.Enqueue('')
        if ($Bulk) { $graph.Responses.Enqueue([pscustomobject]@{ value = @() }) }

        & $Command -DisplayName 'Editor' @Options

        $writes = @($graph.Requests | Where-Object { $_.Method -ne 'GET' })
        if ($Bulk) {
            $writes.Count | Should -Be 2
            $writes[0].Uri | Should -Match '/mobileApps/chosen/assignments/other$'
        }
        else {
            $writes.Count | Should -Be 1
        }
        $writes[-1].Uri | Should -Match '/mobileApps/chosen/assignments/selected$'
    }

    It 'leaves an empty collection alone' {
        $graph.Responses.Enqueue([pscustomobject]@{ value = @() })
        & $Command -ID chosen @Options
        ($graph.Requests.Method -join ',') | Should -Be 'GET'
    }

    It 'resolves the name but makes no changes during preview' {
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($app) })
        & $Command -DisplayName 'Editor' @Options -WhatIf
        ($graph.Requests.Method -join ',') | Should -Be 'GET'
    }

    It 'stops before assignment lookup when <Issue>' -ForEach @(
        @{ Issue = 'the name matches nothing' }
        @{ Issue = 'the name matches two apps' }
        @{ Issue = 'the matching ID is unusable' }
    ) {
        # A caller may already have a value with the same name as the resolved app ID.
        $Win32AppID = 'unrelated'
        $apps = @($app)
        switch ($Issue) {
            'the name matches nothing' { $app.displayName = 'Viewer' }
            'the name matches two apps' {
                $apps += [pscustomobject]@{ id = 'another'; displayName = 'Editor'; '@odata.type' = '#microsoft.graph.win32LobApp' }
            }
            'the matching ID is unusable' { $app.id = 'bad/id' }
        }
        $graph.Responses.Enqueue([pscustomobject]@{ value = $apps })
        & $Command -DisplayName 'Editor' @Options -WarningVariable warnings 3>$null
        $Win32AppID | Should -BeExactly 'unrelated'
        ($warnings -join ',') | Should -Match 'single matching Win32 app'
        ($graph.Requests.Method -join ',') | Should -Be 'GET'
    }

    It 'keeps the original Graph warning when the assignment read is denied' {
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 403))
        & $Command -ID chosen @Options -WarningVariable warnings 3>$null
        @($warnings).Count | Should -Be 1
        $warnings[0].Message | Should -Match "^Graph request failed with status code '403 "
        ($graph.Requests.Method -join ',') | Should -Be 'GET'
    }

    It 'refuses partial results if a later <Page> page fails' -ForEach @(
        @{ Page = 'app' }
        @{ Page = 'assignment' }
    ) {
        $inputs = @{}
        if ($Page -eq 'app') {
            $inputs.DisplayName = 'Editor'
            $row = $app
            $resource = 'deviceAppManagement/mobileApps'
        }
        else {
            $inputs.ID = 'chosen'
            $row = $selected
            $resource = 'deviceAppManagement/mobileApps/chosen/assignments'
        }
        $graph.Responses.Enqueue([pscustomobject]@{
            value = @($row)
            '@odata.nextLink' = "https://graph.microsoft.com/Beta/${resource}?page=2"
        })
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 403))
        & $Command @inputs @Options -WarningVariable warnings 3>$null
        @($warnings).Count | Should -Be 1
        $warnings[0].Message | Should -Match '403'
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET'
    }

    It 'refuses an array of targets even when one element matches' {
        $selected.target = @($selected.target)
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($selected) })
        & $Command -ID chosen @Options -WarningVariable warnings 3>$null
        @($warnings).Count | Should -Be 1
        $warnings[0].Message | Should -Match 'target type'
        ($graph.Requests.Method -join ',') | Should -Be 'GET'
    }

    It 'stops before the first deletion for <Problem>' -ForEach @(
        @{ Problem = 'an all-devices target with a group ID'; TargetType = 'allDevicesAssignmentTarget' }
        @{ Problem = 'an all-users target with a group ID'; TargetType = 'allLicensedUsersAssignmentTarget' }
        @{ Problem = 'an unknown type with a group ID'; TargetType = 'unknownTarget' }
        @{ Problem = 'a missing target type'; TargetType = $null }
        @{ Problem = 'an inclusion without a group ID'; TargetType = 'groupAssignmentTarget' }
        @{ Problem = 'an exclusion without a group ID'; TargetType = 'exclusionGroupAssignmentTarget' }
    ) {
        $other.target.groupId = 'target'
        if ($null -eq $TargetType) {
            $other.target.Remove('@odata.type')
        }
        else {
            $other.target.'@odata.type' = "#microsoft.graph.$TargetType"
            if ($TargetType -like '*groupAssignmentTarget') { $other.target.Remove('groupId') }
        }
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($selected, $other) })
        & $Command -ID chosen @Options -WarningVariable warnings 3>$null
        @($warnings).Count | Should -Be 1
        $warnings[0].Message | Should -Match 'target type|group ID'
        ($graph.Requests.Method -join ',') | Should -Be 'GET'
    }

    It 'stops before the first deletion when an assignment ID is <Issue>' -ForEach @(
        @{ Issue = 'invalid'; OtherID = 'bad/id' }
        @{ Issue = 'duplicated'; OtherID = 'selected' }
    ) {
        $other.id = $OtherID
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($selected, $other) })
        & $Command -ID chosen @Options -WarningVariable warnings 3>$null
        $warnings | Should -Not -BeNullOrEmpty
        ($graph.Requests.Method -join ',') | Should -Be 'GET'
    }
}
