BeforeAll {
    . "$PSScriptRoot/GraphTestHelpers.ps1"
    $script:module = Start-GraphTest
}

AfterAll { Stop-GraphTest -Module $module }

Describe 'Category collections and app selection' {
    BeforeEach {
        $script:graph = Reset-GraphTest -Module $module
        $script:app = [pscustomobject]@{
            id = 'example'
            displayName = 'Editor'
            '@odata.type' = '#microsoft.graph.win32LobApp'
            Count = $null
        }
        $script:category = [pscustomobject]@{ id = 'tools'; displayName = 'Tools'; Count = $null }
    }
    AfterEach { $graph.Responses.Count | Should -Be 0 }

    It 'returns one category for <Lookup>' -ForEach @(
        @{ Lookup = 'all categories'; Options = @{ List = $true } }
        @{ Lookup = 'a named category'; Options = @{ DisplayName = 'Tools' } }
    ) {
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($category) })
        $result = Get-IntuneWin32AppCategory @Options
        ($result -is [array]) | Should -BeFalse
        $result.ID | Should -Be 'tools'
        $result.DisplayName | Should -Be 'Tools'
    }

    It 'returns <Size> categories without inventing a match' -ForEach @(@{ Size = 0 }, @{ Size = 2 }) {
        $entries = @($category, [pscustomobject]@{ id = 'other'; displayName = 'Other' })
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($entries | Select-Object -First $Size) })
        @(Get-IntuneWin32AppCategory -List).Count | Should -Be $Size
    }

    It 'includes a single category in the update' {
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($category) })
        $graph.Responses.Enqueue($app)
        $null = Set-IntuneWin32App -ID 'example' -CategoryName 'Tools'
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET,PATCH'
        $body = ConvertFrom-Json -InputObject $graph.Requests[2].Body
        ($body.categories -is [array]) | Should -BeTrue
        $body.categories.Count | Should -Be 1
        $body.categories[0].id | Should -BeExactly 'tools'
    }

    It 'removes just the matching Win32 app for <Case>' -ForEach @(
        @{ Case = 'one total app'; IncludeOther = $false }
        @{ Case = 'one Win32 app after filtering'; IncludeOther = $true }
    ) {
        $rows = @($app)
        if ($IncludeOther) {
            $rows += [pscustomobject]@{ id = 'other'; displayName = 'Editor'; '@odata.type' = '#microsoft.graph.iosLobApp' }
        }
        $graph.Responses.Enqueue([pscustomobject]@{ value = $rows })
        $graph.Responses.Enqueue('')
        Remove-IntuneWin32App -DisplayName 'Edit*'
        ($graph.Requests.Method -join ',') | Should -Be 'GET,DELETE'
        $graph.Requests[1].Uri | Should -Match '/mobileApps/example$'
    }

    It 'never deletes an app on <Case>' -ForEach @(
        @{ Case = 'an empty list' }
        @{ Case = 'an ambiguous wildcard' }
        @{ Case = 'an incomplete list' }
        @{ Case = 'a preview' }
    ) {
        $Win32AppID = 'unrelated'
        $rows = @($app)
        switch ($Case) {
            'an empty list' { $rows = @() }
            'an ambiguous wildcard' {
                $rows += [pscustomobject]@{ id = 'other'; displayName = 'Editor Pro'; '@odata.type' = '#microsoft.graph.win32LobApp' }
            }
            'an incomplete list' { $graph.Responses.Enqueue((New-GraphTestFailure -Status 403)) }
        }
        if ($Case -ne 'an incomplete list') { $graph.Responses.Enqueue([pscustomobject]@{ value = $rows }) }
        Remove-IntuneWin32App -DisplayName 'Edit*' -WhatIf:($Case -eq 'a preview') -WarningVariable warnings 3>$null
        if ($Case -eq 'a preview') {
            $warnings | Should -BeNullOrEmpty
        }
        else {
            @($warnings).Count | Should -Be 1
            $warnings[0].Message | Should -Match 'single matching Win32 app|Cannot resolve the app name'
        }
        $Win32AppID | Should -BeExactly 'unrelated'
        ($graph.Requests.Method -join ',') | Should -Be 'GET'
    }
}
