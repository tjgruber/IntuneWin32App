BeforeAll {
    . "$PSScriptRoot/GraphTestHelpers.ps1"
    $script:module = Start-GraphTest
}

AfterAll { Stop-GraphTest -Module $module }

Describe 'Assignment reads before <Command> in <Mode> mode' -ForEach @(
    foreach ($modeName in 'default', 'strict') {
        @{ Command = 'Add-IntuneWin32AppAssignmentGroup'; Mode = $modeName }
        @{ Command = 'Add-IntuneWin32AppAssignmentAllUsers'; Mode = $modeName }
        @{ Command = 'Add-IntuneWin32AppAssignmentAllDevices'; Mode = $modeName }
    }
) {
    BeforeEach {
        $script:graph = Reset-GraphTest -Module $module
        $script:options = @{ ID = 'app'; Intent = 'required' }
        if ($Command -eq 'Add-IntuneWin32AppAssignmentGroup') {
            $options.Include = $true
            $options.GroupID = 'chosen'
        }
        if ($Mode -eq 'strict') { $options.StrictGraph = $true }
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'app'; '@odata.type' = '#microsoft.graph.win32LobApp' })
        $script:other = [pscustomobject]@{
            id = 'existing'
            intent = 'required'
            target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'other' }
        }
        $script:nextPage = 'https://graph.microsoft.com/Beta/deviceAppManagement/mobileApps/app/assignments?page=2'
        $script:firstPage = [pscustomobject]@{ value = @($other); '@odata.nextLink' = $nextPage }
    }

    AfterEach { $graph.Responses.Count | Should -Be 0 }

    It 'does not write after <Problem>' -ForEach @(
        @{ Problem = 'a null body' }
        @{ Problem = 'an empty string' }
        @{ Problem = 'a denied first page' }
        @{ Problem = 'a denied second page' }
        @{ Problem = 'a non-array value' }
        @{ Problem = 'a missing assignment ID' }
        @{ Problem = 'a missing target' }
        @{ Problem = 'a repeated ID across pages' }
        @{ Problem = 'a count mismatch' }
        @{ Problem = 'a continuation for another app' }
    ) {
        $page = [pscustomobject]@{ value = @($other) }
        switch ($Problem) {
            'a null body' { $page = $null }
            'an empty string' { $page = '' }
            'a denied first page' { $page = New-GraphTestFailure -Status 403 }
            'a denied second page' {
                $graph.Responses.Enqueue($firstPage)
                $page = New-GraphTestFailure -Status 403
            }
            'a non-array value' { $page.value = $other }
            'a missing assignment ID' { $other.id = $null }
            'a missing target' { $other.target = $null }
            'a repeated ID across pages' { $graph.Responses.Enqueue($firstPage) }
            'a count mismatch' { $page = [pscustomobject]@{ value = @(); '@odata.count' = 1 } }
            'a continuation for another app' {
                $page = $firstPage
                $page.'@odata.nextLink' = $nextPage.Replace('/app/', '/other/')
            }
        }
        $graph.Responses.Enqueue($page)
        $requests = if ($graph.Responses.Count -eq 3) { 'GET,GET,GET' } else { 'GET,GET' }

        if ($Mode -eq 'strict') {
            $errorId = if ($Problem -like 'a denied*') { 'GraphRequestFailed' } else { 'GraphResponseInvalid' }
            { & $Command @options } | Should -Throw -ErrorId $errorId
        }
        else {
            $result = @(& $Command @options -WarningVariable warnings 3>$null)
            $result.Count | Should -Be 0
            $warnings | Should -Not -BeNullOrEmpty
            if ($Problem -like 'a denied*') { ($warnings -join ' ') | Should -Match '403' }
        }
        ($graph.Requests.Method -join ',') | Should -BeExactly $requests
        $graph.Requests[1].Uri | Should -Match '/mobileApps/app/assignments$'
    }

    It 'stops when authentication is lost only during the assignment read' {
        $probe = @{ Interrupted = $false }
        Mock -ModuleName IntuneWin32App -CommandName Test-AccessToken -MockWith {
            if (-not $probe.Interrupted -and $graph.Requests.Count -eq 1) {
                $probe.Interrupted = $true
                return $false
            }
            return $true
        }
        if ($Mode -eq 'strict') {
            { & $Command @options } | Should -Throw -ErrorId 'GraphAuthenticationFailed*'
        }
        else {
            & $Command @options -WarningVariable warnings 3>$null
            ($warnings -join ' ') | Should -Match 'Access token has expired'
        }
        $probe.Interrupted | Should -BeTrue
        ($graph.Requests.Method -join ',') | Should -BeExactly 'GET'
    }

    It 'posts once after reading <Collection>' -ForEach @(
        @{ Collection = 'an empty collection'; Paged = $false; Methods = 'GET,GET,POST' }
        @{ Collection = 'an unrelated assignment and a final empty page'; Paged = $true; Methods = 'GET,GET,GET,POST' }
    ) {
        if ($Paged) { $graph.Responses.Enqueue($firstPage) }
        $graph.Responses.Enqueue([pscustomobject]@{ value = @() })
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'created' })

        $result = & $Command @options

        $result.id | Should -BeExactly 'created'
        ($graph.Requests.Method -join ',') | Should -BeExactly $Methods
        if ($Paged) { $graph.Requests[2].Uri | Should -BeExactly $nextPage }
        $graph.Requests[-1].Uri | Should -Match '/mobileApps/app/assignments$'
    }
}
