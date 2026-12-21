BeforeAll {
    . "$PSScriptRoot/GraphTestHelpers.ps1"
    $module = Start-GraphTest
}

AfterAll { Stop-GraphTest -Module $module }

Describe 'Default Graph behavior retained for existing scripts' {
    BeforeEach { $graph = Reset-GraphTest -Module $module }

    It 'can create two resources when a gateway loses the first POST response' {
        $graph.Failure = New-GraphTestFailure -Status 504
        $graph.Responses.Enqueue({
            param($request, $state)
            $state.Effects++
            return $state.Failure
        })
        $graph.Responses.Enqueue({
            param($request, $state)
            $state.Effects++
            return [pscustomobject]@{ id = 'second' }
        })
        $result = & $module { Invoke-MSGraphOperation -Post -Resource 'items' -Body '{}' } 3>$null
        $result.id | Should -Be 'second'
        $graph.Requests.Count | Should -Be 2
        $graph.Effects | Should -Be 2
        $graph.Sleeps.Count | Should -Be 1
    }

    It 'misses a duplicate group in the expanded assignment results' {
        $graph.Responses.Enqueue([pscustomobject]@{ value = @([pscustomobject]@{
            id = 'existing'
            intent = 'required'
            target = @{ '@odata.type' = '#microsoft.graph.groupAssignmentTarget'; groupId = 'group' }
        }) })
        $duplicate = & $module {
            $GroupID = 'group'
            Test-IntuneWin32AppAssignment -ID 'app' -Target Group
        }
        $duplicate | Should -BeFalse
        $graph.Requests.Count | Should -Be 1
    }

    It 'returns the first page and a warning when the second page is denied' {
        $graph.Responses.Enqueue([pscustomobject]@{
            value = @([pscustomobject]@{ id = 'first' })
            '@odata.nextLink' = 'https://graph.microsoft.com/v1.0/items?page=2'
        })
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 403))
        $streams = @(& $module { Invoke-MSGraphOperation -Get -Resource 'items' } 3>&1)
        $streams.Count | Should -Be 2
        $streams[0] | Should -BeOfType ([System.Management.Automation.WarningRecord])
        $streams[0].Message | Should -Match '403'
        $streams[1].id | Should -Be 'first'
        $graph.Requests.Count | Should -Be 2
    }

    It 'exits the caller loop on missing authentication' {
        $global:AuthenticationHeader = $null
        $started = 0
        $finished = 0
        foreach ($id in 'first', 'second') {
            $started++
            Get-IntuneWin32App -ID $id 3>$null
            $finished++
        }
        $started | Should -Be 1
        $finished | Should -Be 0
        $graph.Requests.Count | Should -Be 0
    }
}
