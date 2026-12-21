BeforeAll {
    . "$PSScriptRoot/GraphTestHelpers.ps1"
    $script:module = Start-GraphTest
}

AfterAll { Stop-GraphTest -Module $module }

Describe 'App identity before <Command> in <Mode> mode' -ForEach @(
    foreach ($modeName in 'default', 'strict') {
        @{ Command = 'Set-IntuneWin32App'; Mode = $modeName; Options = @{ Description = 'New' } }
        @{ Command = 'Add-IntuneWin32AppAssignmentGroup'; Mode = $modeName; Options = @{ Include = $true; GroupID = 'group'; Intent = 'required' } }
        @{ Command = 'Add-IntuneWin32AppAssignmentAllUsers'; Mode = $modeName; Options = @{ Intent = 'required' } }
        @{ Command = 'Add-IntuneWin32AppAssignmentAllDevices'; Mode = $modeName; Options = @{ Intent = 'required' } }
    }
) {
    BeforeEach {
        $script:graph = Reset-GraphTest -Module $module
        $script:app = [pscustomobject]@{ id = 'app'; '@odata.type' = '#microsoft.graph.win32LobApp' }
    }

    It 'stops before the app lookup for an invalid resource ID' {
        if ($Mode -eq 'strict') {
            { & $Command -ID 'app/other' @Options -StrictGraph } | Should -Throw
        }
        else {
            $result = & $Command -ID 'app/other' @Options -WarningVariable warnings 3>$null
            $result | Should -BeNullOrEmpty
            $warnings | Should -Not -BeNullOrEmpty
        }
        $graph.Requests.Count | Should -Be 0
    }

    It 'does not continue after <Problem>' -ForEach @(
        @{ Problem = 'a null body' }
        @{ Problem = 'an empty string' }
        @{ Problem = 'an absent ID' }
        @{ Problem = 'a different ID' }
        @{ Problem = 'a different app type' }
        @{ Problem = 'an error with a matching ID' }
        @{ Problem = 'a collection with one match' }
        @{ Problem = 'a continuation on a single resource' }
        @{ Problem = 'a denied lookup' }
    ) {
        $response = $app
        switch ($Problem) {
            'a null body' { $response = $null }
            'an empty string' { $response = '' }
            'an absent ID' { $app.id = $null }
            'a different ID' { $app.id = 'other' }
            'a different app type' { $app.'@odata.type' = '#microsoft.graph.iosLobApp' }
            'an error with a matching ID' { $response = [pscustomobject]@{ id = 'app'; error = @{ code = 'Failed' } } }
            'a collection with one match' { $response = [pscustomobject]@{ value = @($app) } }
            'a continuation on a single resource' {
                $response = [pscustomobject]@{ id = 'app'; '@odata.nextLink' = 'https://graph.microsoft.com/Beta/deviceAppManagement/mobileApps/app?page=2' }
            }
            'a denied lookup' { $response = New-GraphTestFailure -Status 403 }
        }
        $graph.Responses.Enqueue($response)
        if ($Mode -eq 'strict') {
            { & $Command -ID app @Options -StrictGraph } | Should -Throw
        }
        else {
            $result = & $Command -ID app @Options -WarningVariable warnings 3>$null
            $result | Should -BeNullOrEmpty
            $warnings | Should -Not -BeNullOrEmpty
        }
        ($graph.Requests.Method -join ',') | Should -BeExactly 'GET'
        $graph.Requests[0].Uri | Should -Match '/mobileApps/app$'
    }

    It 'uses the requested ID when the returned casing differs and the type is omitted' {
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'APP' })
        if ($Command -like 'Add-*') {
            $graph.Responses.Enqueue([pscustomobject]@{ value = @() })
            $graph.Responses.Enqueue([pscustomobject]@{ id = 'created' })
        }
        else {
            $graph.Responses.Enqueue([pscustomobject]@{ id = 'app' })
        }

        $null = & $Command -ID app @Options -StrictGraph:($Mode -eq 'strict')
        $expected = if ($Command -like 'Add-*') { 'GET,GET,POST' } else { 'GET,PATCH' }
        ($graph.Requests.Method -join ',') | Should -BeExactly $expected
        foreach ($request in $graph.Requests) {
            $request.Uri -cmatch '/mobileApps/app(/assignments)?$' | Should -BeTrue
        }
    }
}

Describe 'Default read compatibility' {
    It 'continues to expand a collection on an ordinary app read' {
        $graph = Reset-GraphTest -Module $module
        $graph.Responses.Enqueue([pscustomobject]@{ value = @([pscustomobject]@{ id = 'app' }) })
        $result = Get-IntuneWin32App -ID app
        $result.id | Should -BeExactly 'app'
        ($graph.Requests.Method -join ',') | Should -BeExactly 'GET'
    }

    It 'stops the update without exiting the caller loop when the token expires' {
        $graph = Reset-GraphTest -Module $module
        $graph.TokenValid = $false
        $finished = 0
        foreach ($name in 'first', 'second') {
            Set-IntuneWin32App -ID app -Description $name -WarningVariable warnings 3>$null
            ($warnings -join ' ') | Should -Match 'Access token has expired'
            $finished++
        }
        $finished | Should -Be 2
        $graph.Requests.Count | Should -Be 0
    }
}

Describe 'Package update app identity' {
    BeforeEach {
        $script:graph = Reset-GraphTest -Module $module
        $script:package = Join-Path -Path $TestDrive -ChildPath 'Example.intunewin'
        [IO.File]::WriteAllText($package, 'test')
        Mock -ModuleName IntuneWin32App -CommandName Get-IntuneWin32AppMetaData -MockWith {
            [pscustomobject]@{ ApplicationInfo = @{ FileName = 'Example.intunewin' } }
        }
    }

    It 'does not start uploading after <Problem>' -ForEach @(
        @{ Problem = 'a different ID'; App = @{ id = 'other' } }
        @{ Problem = 'a different type'; App = @{ id = 'app'; '@odata.type' = '#microsoft.graph.iosLobApp' } }
        @{ Problem = 'an empty response'; App = '' }
    ) {
        $graph.Responses.Enqueue($App)
        Update-IntuneWin32AppPackageFile -ID app -FilePath $package -WarningVariable warnings 3>$null
        $warnings | Should -Not -BeNullOrEmpty
        ($graph.Requests.Method -join ',') | Should -BeExactly 'GET'
    }

    It 'starts a content version on the requested app after verification' {
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'APP' })
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'content' })
        Mock -ModuleName IntuneWin32App -CommandName Expand-IntuneWin32AppCompressedFile -MockWith { return $null }
        Update-IntuneWin32AppPackageFile -ID app -FilePath $package
        ($graph.Requests.Method -join ',') | Should -BeExactly 'GET,POST'
        $graph.Requests[1].Uri -cmatch '/mobileApps/app/microsoft.graph.win32LobApp/contentVersions$' | Should -BeTrue
    }
}
