BeforeAll {
    . "$PSScriptRoot/GraphTestHelpers.ps1"
    $script:module = Start-GraphTest
}

AfterAll { Stop-GraphTest -Module $module }

Describe 'Reading <Kind> relationships' -ForEach @(
    @{ Kind = 'Dependency'; Other = 'Supersedence' }
    @{ Kind = 'Supersedence'; Other = 'Dependency' }
) {
    BeforeEach {
        $script:graph = Reset-GraphTest -Module $module
        # Windows PowerShell does not supply a singleton PSCustomObject with
        # an implicit Count. Reproduce that behavior on every test host.
        $script:item = [pscustomobject]@{ '@odata.type' = "#microsoft.graph.mobileApp$Kind"; id = 'one'; Count = $null }
        $script:second = [pscustomobject]@{ '@odata.type' = "#microsoft.graph.mobileApp$Kind"; id = 'two' }
        $script:different = [pscustomobject]@{ '@odata.type' = "#microsoft.graph.mobileApp$Other"; id = 'other' }
    }

    AfterEach { $graph.Responses.Count | Should -Be 0 }

    It 'returns the matching rows from <Case>' -ForEach @(
        @{ Case = 'an empty list'; Expected = '' }
        @{ Case = 'a single row'; Expected = 'one' }
        @{ Case = 'another type'; Expected = '' }
        @{ Case = 'mixed types'; Expected = 'one' }
        @{ Case = 'multiple matches'; Expected = 'one,two' }
    ) {
        $rows = @(
            switch ($Case) {
                'a single row' { $item }
                'another type' { $different }
                'mixed types' { $different; $item }
                'multiple matches' { $item; $different; $second }
            }
        )
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'app' })
        $graph.Responses.Enqueue([pscustomobject]@{ value = $rows })
        $script:command = "Get-IntuneWin32App$Kind"
        $result = & $command -ID 'app'
        ($result.id -join ',') | Should -BeExactly $Expected
        if ($Expected -eq 'one') { ($result -is [array]) | Should -BeFalse }
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET'
    }

    It 'recognizes one relationship in the existence check without changing module exports' {
        foreach ($row in $item, $different) {
            $graph.Responses.Enqueue([pscustomobject]@{ value = @($row) })
            $found = & $module { param($Type) Get-IntuneWin32AppRelationship -ID 'app' -Type $Type } $Kind
            $found | Should -Be ($row.id -eq 'one')
        }
    }
}

Describe '<Verb> <Kind> relationships' -ForEach @(
    @{ Verb = 'Add'; Kind = 'Dependency'; Retain = 'Supersedence' }
    @{ Verb = 'Remove'; Kind = 'Dependency'; Retain = 'Supersedence' }
    @{ Verb = 'Add'; Kind = 'Supersedence'; Retain = 'Dependency' }
    @{ Verb = 'Remove'; Kind = 'Supersedence'; Retain = 'Dependency' }
) {
    BeforeEach {
        $script:graph = Reset-GraphTest -Module $module
        $script:command = "$Verb-IntuneWin32App$Kind"
        $options = @{ ID = 'app' }
        if ($Verb -eq 'Add') {
            $options[$Kind] = @([ordered]@{ '@odata.type' = "#microsoft.graph.mobileApp$Kind"; targetId = 'new' })
        }
        $script:app = [pscustomobject]@{ id = 'app' }
        $script:keep = [pscustomobject]@{
            '@odata.type' = "#microsoft.graph.mobileApp$Retain"
            id = 'one'
            targetId = 'keep'
            Count = $null
        }
        $script:old = [pscustomobject]@{ '@odata.type' = "#microsoft.graph.mobileApp$Kind"; targetId = 'old'; id = 'old' }
        $script:next = 'https://graph.microsoft.com/Beta/deviceAppManagement/mobileApps/app/relationships?page=2'
    }

    AfterEach { $graph.Responses.Count | Should -Be 0 }

    It 'preserves the opposite type in the posted array for <Case>' -ForEach @(
        @{ Case = 'a single relationship'; Retained = 'keep' }
        @{ Case = 'one remaining match'; Retained = 'keep' }
        @{ Case = 'two pages'; Retained = 'keep,also' }
        @{ Case = 'no relationships'; Retained = '' }
        @{ Case = 'a recovered read'; Retained = 'keep' }
    ) {
        $graph.Responses.Enqueue($app)
        switch ($Case) {
            'a single relationship' { $graph.Responses.Enqueue([pscustomobject]@{ value = @($keep) }) }
            'one remaining match' { $graph.Responses.Enqueue([pscustomobject]@{ value = @($old, $keep) }) }
            'two pages' {
                $also = [pscustomobject]@{ '@odata.type' = $keep.'@odata.type'; id = 'two'; targetId = 'also' }
                $graph.Responses.Enqueue([pscustomobject]@{ value = @($keep); '@odata.nextLink' = $next; '@odata.count' = 2 })
                $graph.Responses.Enqueue([pscustomobject]@{ value = @($also) })
            }
            'no relationships' { $graph.Responses.Enqueue([pscustomobject]@{ value = @() }) }
            'a recovered read' {
                $graph.Responses.Enqueue((New-GraphTestFailure -Status 503))
                $graph.Responses.Enqueue([pscustomobject]@{ value = @($keep) })
            }
        }
        $graph.Responses.Enqueue('')
        & $command @options 3>$null

        $writes = @($graph.Requests | Where-Object { $_.Method -ne 'GET' })
        $writes.Count | Should -Be 1
        $writes[0].Method | Should -Be 'POST'
        $writes[0].Uri | Should -Match '/mobileApps/app/updateRelationships$'
        $body = ConvertFrom-Json -InputObject $writes[0].Body
        ($body.relationships -is [array]) | Should -BeTrue
        $targets = @($body.relationships | Where-Object { $_.'@odata.type' -eq $keep.'@odata.type' })
        ($targets.targetId -join ',') | Should -BeExactly $Retained
        $expected = @(
            if ($Verb -eq 'Add') { 'new' }
            if ($Retained) { $Retained }
        )
        ($body.relationships.targetId -join ',') | Should -BeExactly ($expected -join ',')
    }

    It 'does not submit an update after <Problem>' -ForEach @(
        @{ Problem = 'a different app ID' }
        @{ Problem = 'a different app type' }
        @{ Problem = 'one app in a collection' }
        @{ Problem = 'a denied first page' }
        @{ Problem = 'a denied continuation' }
        @{ Problem = 'a malformed response' }
        @{ Problem = 'a null row' }
        @{ Problem = 'a false row' }
        @{ Problem = 'a missing target ID' }
        @{ Problem = 'a duplicate relationship ID' }
        @{ Problem = 'a changed count' }
        @{ Problem = 'a missing row' }
        @{ Problem = 'an unexpected relationship type' }
        @{ Problem = 'a continuation to another resource' }
        @{ Problem = 'a repeated link' }
    ) {
        if ($Problem -eq 'a different app ID') { $app.id = 'different' }
        if ($Problem -eq 'a different app type') { $app | Add-Member -NotePropertyName '@odata.type' -NotePropertyValue '#microsoft.graph.iosLobApp' }
        if ($Problem -eq 'one app in a collection') { $app = [pscustomobject]@{ value = @($app) } }
        $graph.Responses.Enqueue($app)
        switch ($Problem) {
            'a denied first page' { $graph.Responses.Enqueue((New-GraphTestFailure -Status 403)) }
            'a denied continuation' {
                $graph.Responses.Enqueue([pscustomobject]@{ value = @($old); '@odata.nextLink' = $next })
                $graph.Responses.Enqueue((New-GraphTestFailure -Status 403))
            }
            'a malformed response' { $graph.Responses.Enqueue([pscustomobject]@{ value = $null }) }
            'a null row' { $graph.Responses.Enqueue([pscustomobject]@{ value = @($null) }) }
            'a false row' { $graph.Responses.Enqueue([pscustomobject]@{ value = @($false) }) }
            'a missing target ID' {
                $keep.targetId = $null
                $graph.Responses.Enqueue([pscustomobject]@{ value = @($keep) })
            }
            'a duplicate relationship ID' { $graph.Responses.Enqueue([pscustomobject]@{ value = @($keep, $keep) }) }
            'a changed count' {
                $graph.Responses.Enqueue([pscustomobject]@{ value = @($old); '@odata.nextLink' = $next; '@odata.count' = 2 })
                $graph.Responses.Enqueue([pscustomobject]@{ value = @($keep); '@odata.count' = 3 })
            }
            'a missing row' { $graph.Responses.Enqueue([pscustomobject]@{ value = @($old); '@odata.count' = 2 }) }
            'an unexpected relationship type' {
                $keep.'@odata.type' = '#microsoft.graph.unknown'
                $graph.Responses.Enqueue([pscustomobject]@{ value = @($old, $keep) })
            }
            'a continuation to another resource' {
                $graph.Responses.Enqueue([pscustomobject]@{ value = @($old); '@odata.nextLink' = $next.Replace('/app/', '/other/') })
            }
            'a repeated link' {
                $graph.Responses.Enqueue([pscustomobject]@{ value = @($old); '@odata.nextLink' = $next })
                $graph.Responses.Enqueue([pscustomobject]@{ value = @($keep); '@odata.nextLink' = $next })
            }
        }
        $expectedReads = $graph.Responses.Count
        & $command @options -WarningVariable warnings 3>$null
        $warnings | Should -Not -BeNullOrEmpty
        $graph.Requests.Count | Should -Be $expectedReads
        @($graph.Requests | Where-Object { $_.Method -ne 'GET' }).Count | Should -Be 0
    }

    It 'does not submit an update during a preview' {
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($keep) })
        & $command @options -WhatIf
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET'
    }
}
