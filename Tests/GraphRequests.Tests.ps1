BeforeAll {
    . "$PSScriptRoot/GraphTestHelpers.ps1"
    $module = Start-GraphTest
}

AfterAll { Stop-GraphTest -Module $module }

Describe 'Strict Graph writes' {
    BeforeEach { $graph = Reset-GraphTest -Module $module }

    It 'never replays an applied <Verb> after <Failure>' -ForEach @(
        foreach ($verb in 'POST', 'PATCH', 'PUT', 'DELETE') {
            foreach ($fault in 408, 500, 502, 503, 504, 'timeout', 'disconnect') {
                @{ Verb = $verb; Failure = $fault }
            }
        }
    ) {
        $argsForWrite = @{ Resource = 'items'; StrictGraph = $true; $Verb = $true }
        if ($Verb -ne 'DELETE') { $argsForWrite.Body = '{}' }
        $graph.Failure = switch ($Failure) {
            'timeout' { [TimeoutException]::new('Timed out') }
            'disconnect' { [System.Net.WebException]::new('Connection reset') }
            default { New-GraphTestFailure -Status $Failure }
        }
        $graph.Responses.Enqueue({
            param($request, $state)
            $state.Effects++
            return $state.Failure
        })
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'applied' })
        $failureRecord = $null
        try { & $module { param($options) Invoke-MSGraphOperation @options } $argsForWrite }
        catch { $failureRecord = $_ }

        $failureRecord.FullyQualifiedErrorId | Should -Be 'GraphWriteOutcomeUnknown'
        $failureRecord.Exception.Data['Method'] | Should -Be $Verb
        $expectedStatus = if ($Failure -is [int]) { $Failure } else { 0 }
        $failureRecord.Exception.Data['StatusCode'] | Should -Be $expectedStatus
        $graph.Requests.Count | Should -Be 1
        $graph.Requests[0].Method | Should -Be $Verb
        $graph.Requests[0].MaxRedirects | Should -Be 0
        if ($PSVersionTable.PSVersion.Major -ge 7) { $graph.Requests[0].MaxRetries | Should -Be 0 }
        $graph.Sleeps.Count | Should -Be 0

        # Read back state after uncertainty. A matching read needs no further write.
        $result = & $module { Invoke-MSGraphOperation -Get -Resource 'items/applied' -StrictGraph }
        $result.id | Should -Be 'applied'
        $graph.Requests[1].Method | Should -Be 'GET'
        $graph.Effects | Should -Be 1
    }

    It 'retries a throttled <Verb> only after the requested delay' -ForEach @(
        @{ Verb = 'POST' }
        @{ Verb = 'PATCH' }
        @{ Verb = 'PUT' }
        @{ Verb = 'DELETE' }
        @{ Verb = 'GET' }
    ) {
        $options = @{ Resource = 'items'; StrictGraph = $true; $Verb = $true }
        if ($Verb -notin 'DELETE', 'GET') { $options.Body = '{"name":"example"}' }
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 429 -Headers @{ 'Retry-After' = '7' }))
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'ok' })
        $result = & $module { param($options) Invoke-MSGraphOperation @options } $options 3>$null

        $result.id | Should -Be 'ok'
        $graph.Sleeps.Count | Should -Be 1
        $graph.Sleeps[0] | Should -Be 7
        $graph.Requests.Count | Should -Be 2
        $graph.Requests[1].Uri | Should -BeExactly $graph.Requests[0].Uri
        $graph.Requests[1].Body | Should -BeExactly $graph.Requests[0].Body
        $graph.Requests[1].Method | Should -Be $Verb
    }

    It 'supports typed HTTP headers and a delta of zero' {
        Add-Type -AssemblyName System.Net.Http
        $response = [System.Net.Http.HttpResponseMessage]::new()
        try {
            $response.Headers.RetryAfter = [System.Net.Http.Headers.RetryConditionHeaderValue]::new([TimeSpan]::Zero)
            $graph.Responses.Enqueue((New-GraphTestFailure -Status 429 -Headers $response.Headers))
            $graph.Responses.Enqueue($null)
            Remove-IntuneWin32App -ID 'app' -StrictGraph 3>$null
            $graph.Requests.Count | Should -Be 2
            $graph.Sleeps.Count | Should -Be 1
            $graph.Sleeps[0] | Should -Be 0
        }
        finally { $response.Dispose() }
    }

    It 'handles an HTTP date delivered through a WebHeaderCollection' {
        $headers = [System.Net.WebHeaderCollection]::new()
        $headers['Retry-After'] = [DateTimeOffset]::UtcNow.AddSeconds(90).ToString('r')
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 429 -Headers $headers))
        $graph.Responses.Enqueue($null)
        Remove-IntuneWin32App -ID 'app' -StrictGraph 3>$null
        $graph.Requests.Count | Should -Be 2
        $graph.Sleeps[0] | Should -BeGreaterThan 75
        $graph.Sleeps[0] | Should -BeLessThan 91
    }

    It 'stops at the first ambiguous response after a refused request' {
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 429 -Headers @{ 'Retry-After' = '3' }))
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 503))
        { Remove-IntuneWin32App -ID 'app' -StrictGraph 3>$null } | Should -Throw -ErrorId GraphWriteOutcomeUnknown
        $graph.Requests.Count | Should -Be 2
        $graph.Sleeps.Count | Should -Be 1
    }

    It 'does not retry a refusal with <Case>' -ForEach @(
        @{ Case = 'denied access'; Status = 403; Headers = @{} }
        @{ Case = 'missing delay'; Status = 429; Headers = @{} }
        @{ Case = 'bad date'; Status = 429; Headers = @{ 'Retry-After' = 'soon' } }
        @{ Case = 'negative delay'; Status = 429; Headers = @{ 'Retry-After' = '-2' } }
        @{ Case = 'overflow'; Status = 429; Headers = @{ 'Retry-After' = '99999999999' } }
    ) {
        $graph.Responses.Enqueue((New-GraphTestFailure -Status $Status -Headers $Headers))
        { Remove-IntuneWin32App -ID 'app' -StrictGraph } | Should -Throw -ErrorId GraphRequestFailed
        $graph.Requests.Count | Should -Be 1
        $graph.Sleeps.Count | Should -Be 0
    }

    It 'terminates after ten explicit throttling refusals' {
        1..10 | ForEach-Object {
            $graph.Responses.Enqueue((New-GraphTestFailure -Status 429 -Headers @{ 'Retry-After' = '5' }))
        }
        { Remove-IntuneWin32App -ID 'app' -StrictGraph 3>$null } | Should -Throw -ErrorId GraphRequestFailed
        $graph.Requests.Count | Should -Be 10
        $graph.Sleeps.Count | Should -Be 9
    }

    It 'treats <Case> after a write as an unknown outcome' -ForEach @(
        @{ Case = 'a nonempty text body'; Response = '<html>Sign in</html>' }
        @{ Case = 'a collection'; Response = @{ value = @() } }
        @{ Case = 'an error object'; Response = @{ error = @{ code = 'Denied' } } }
    ) {
        $graph.Responses.Enqueue($Response)
        { Remove-IntuneWin32AppAssignmentById -AppID app -AssignmentID assignment } | Should -Throw -ErrorId GraphWriteOutcomeUnknown
        $graph.Requests.Count | Should -Be 1
    }

    It 'does not follow a write response with another write' {
        $graph.Responses.Enqueue([pscustomobject]@{ '@odata.nextLink' = 'https://graph.microsoft.com/beta/items?page=2' })
        { Remove-IntuneWin32App -ID 'app' -StrictGraph } | Should -Throw -ErrorId GraphWriteOutcomeUnknown
        $graph.Requests.Count | Should -Be 1
    }

    It 'surfaces a nested PATCH timeout through Set and does not replay the request' {
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'app' })
        $graph.Responses.Enqueue([TimeoutException]::new('Response lost'))
        { Set-IntuneWin32App -ID 'app' -Description 'Example' -StrictGraph } | Should -Throw -ErrorId GraphWriteOutcomeUnknown
        ($graph.Requests.Method -join ',') | Should -Be 'GET,PATCH'
    }

    It 'does not emit an app with a conflicting <Field> returned by PATCH' -ForEach @(
        @{ Field = 'ID'; Response = @{ id = 'other' } }
        @{ Field = 'type'; Response = @{ id = 'app'; '@odata.type' = '#microsoft.graph.iosStoreApp' } }
    ) {
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'app' })
        $graph.Responses.Enqueue([pscustomobject]$Response)
        { Set-IntuneWin32App -ID app -Description 'Example' -StrictGraph } | Should -Throw -ErrorId GraphWriteOutcomeUnknown
        ($graph.Requests.Method -join ',') | Should -Be 'GET,PATCH'
    }

    It 'accepts a matching PATCH response or an empty body for <Case>' -ForEach @(
        @{ Case = 'a returned app'; HasBody = $true }
        @{ Case = 'no content'; HasBody = $false }
    ) {
        $app = [pscustomobject]@{ id = 'app' }
        $graph.Responses.Enqueue($app)
        if ($HasBody) { $graph.Responses.Enqueue($app) }
        else { $graph.Responses.Enqueue('') }
        $response = Set-IntuneWin32App -ID app -Description 'Example' -StrictGraph
        if ($HasBody) { $response.id | Should -Be 'app' }
        else { $response | Should -BeNullOrEmpty }
        ($graph.Requests.Method -join ',') | Should -Be 'GET,PATCH'
    }

    It 'does not PATCH after an inconclusive category lookup' {
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'app' })
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 403))
        { Set-IntuneWin32App -ID 'app' -CategoryName 'Example' -StrictGraph } | Should -Throw -ErrorId GraphRequestFailed
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET'
    }
}

Describe 'Strict Graph reads' {
    BeforeEach {
        $graph = Reset-GraphTest -Module $module
        $first = [pscustomobject]@{ id = 'first'; displayName = 'First app' }
        $second = [pscustomobject]@{ id = 'second'; displayName = 'Second app' }
        $page = [pscustomobject]@{
            value = @($first)
            '@odata.nextLink' = 'https://graph.microsoft.com/beta/deviceAppManagement/mobileApps?page=2'
        }
    }

    It 'retries a <Status> on the same page and returns all results once, in order' -ForEach @(
        @{ Status = 502 }
        @{ Status = 503 }
        @{ Status = 504 }
    ) {
        $graph.Responses.Enqueue($page)
        $graph.Responses.Enqueue((New-GraphTestFailure -Status $Status))
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($second) })
        $graph.Responses.Enqueue($first)
        $graph.Responses.Enqueue($second)
        $apps = @(Get-IntuneWin32App -StrictGraph 3>$null)
        ($apps.id -join ',') | Should -Be 'first,second'
        $graph.Requests.Count | Should -Be 5
        $graph.Requests[2].Uri | Should -BeExactly $page.'@odata.nextLink'
        $graph.Sleeps.Count | Should -Be 1
    }

    It 'returns nothing for a valid empty collection' {
        $graph.Responses.Enqueue([pscustomobject]@{ value = @(); '@odata.count' = 0 })
        @(Get-IntuneWin32App -StrictGraph).Count | Should -Be 0
        $graph.Requests.Count | Should -Be 1
    }

    It 'never emits partial output after <Case>' -ForEach @(
        @{ Case = 'a denied second page'; Attempts = 2 }
        @{ Case = 'exhausted retries'; Attempts = 11 }
        @{ Case = 'a repeated page'; Attempts = 2 }
        @{ Case = 'a malformed last page'; Attempts = 2 }
        @{ Case = 'a duplicate ID'; Attempts = 2 }
        @{ Case = 'a failed app detail lookup'; Attempts = 4 }
    ) {
        $graph.Responses.Enqueue($page)
        switch ($Case) {
            'a denied second page' { $graph.Responses.Enqueue((New-GraphTestFailure -Status 403)) }
            'exhausted retries' { 1..10 | ForEach-Object { $graph.Responses.Enqueue((New-GraphTestFailure -Status 503)) } }
            'a repeated page' { $graph.Responses.Enqueue([pscustomobject]@{ value = @(); '@odata.nextLink' = $page.'@odata.nextLink' }) }
            'a malformed last page' { $graph.Responses.Enqueue($second) }
            'a duplicate ID' { $graph.Responses.Enqueue([pscustomobject]@{ value = @($first) }) }
            'a failed app detail lookup' {
                $graph.Responses.Enqueue([pscustomobject]@{ value = @($second) })
                $graph.Responses.Enqueue($first)
                $graph.Responses.Enqueue((New-GraphTestFailure -Status 404))
            }
        }
        $received = [System.Collections.Generic.List[object]]::new()
        $caught = $null
        try { Get-IntuneWin32App -StrictGraph 3>$null | ForEach-Object { $received.Add($_) } }
        catch { $caught = $_ }
        $received.Count | Should -Be 0
        $caught.FullyQualifiedErrorId | Should -Match '^Graph(RequestFailed|ResponseInvalid)'
        $graph.Requests.Count | Should -Be $Attempts
        if ($Attempts -eq 11) { $graph.Sleeps.Count | Should -Be 9 }
    }

    It 'rejects <Case> before following links or making more requests' -ForEach @(
        @{ Case = 'no response'; PageData = $null }
        @{ Case = 'an unwrapped item'; PageData = @{ id = 'item' } }
        @{ Case = 'a null result'; PageData = @{ value = $null } }
        @{ Case = 'an incomplete count'; PageData = @{ value = @(); '@odata.count' = 1 } }
        @{ Case = 'an item without ID'; PageData = @{ value = @(@{}) } }
        @{ Case = 'a blank link'; PageData = @{ value = @(); '@odata.nextLink' = ' ' } }
        @{ Case = 'an external link'; PageData = @{ value = @(); '@odata.nextLink' = 'https://example.invalid/items' } }
        @{ Case = 'an unrelated collection'; PageData = @{ value = @(); '@odata.nextLink' = 'https://graph.microsoft.com/beta/users' } }
        @{ Case = 'an insecure link'; PageData = @{ value = @(); '@odata.nextLink' = 'http://graph.microsoft.com/beta/deviceAppManagement/mobileApps' } }
    ) {
        $graph.Responses.Enqueue([pscustomobject]$PageData)
        { Get-IntuneWin32App -StrictGraph } | Should -Throw -ErrorId GraphResponseInvalid
        $graph.Requests.Count | Should -Be 1
    }

    It 'does not infer absence from a missing display name in <Command>' -ForEach @(
        @{ Command = 'Get-IntuneWin32App' }
        @{ Command = 'Get-IntuneWin32AppAssignment' }
    ) {
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($first, [pscustomobject]@{ id = 'unknown' }) })
        { & $Command -StrictGraph -DisplayName 'Missing' } | Should -Throw -ErrorId GraphResponseInvalid
        $graph.Requests.Count | Should -Be 1
    }

    It 'reports the status of a failed by-ID read, including 404' {
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 404))
        $caught = $null
        try { Get-IntuneWin32App -ID first -StrictGraph }
        catch { $caught = $_ }
        $caught.FullyQualifiedErrorId | Should -Be GraphRequestFailed
        $caught.Exception.Data['StatusCode'] | Should -Be 404
    }

    It 'rejects a different app ID on a by-ID lookup' {
        $graph.Responses.Enqueue($second)
        { Get-IntuneWin32App -ID first -StrictGraph } | Should -Throw -ErrorId GraphResponseInvalid
    }

    It 'does not change the next default call in the same session' {
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 403))
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 403))
        { Get-IntuneWin32App -StrictGraph } | Should -Throw -ErrorId GraphRequestFailed
        $warnings = @()
        $legacy = Get-IntuneWin32App -WarningVariable warnings 3>$null
        $legacy | Should -BeNullOrEmpty
        $warnings.Count | Should -Be 1
    }
}

Describe 'Authentication boundaries' {
    BeforeEach { $graph = Reset-GraphTest -Module $module }

    It 'lets the caller handle <Case> and continue to the next app' -ForEach @(
        @{ Case = 'missing header' }
        @{ Case = 'empty bearer token' }
        @{ Case = 'missing tenant' }
        @{ Case = 'expired token' }
        @{ Case = 'refresh failure' }
    ) {
        switch ($Case) {
            'missing header' { $global:AuthenticationHeader = $null }
            'empty bearer token' { $global:AuthenticationHeader.Authorization = 'Bearer ' }
            'missing tenant' { $global:AccessTokenTenantID = '' }
            'expired token' { $graph.TokenValid = $false }
            'refresh failure' {
                $graph.TokenValid = $false
                $global:AccessToken | Add-Member -NotePropertyName RefreshToken -NotePropertyValue 'example'
                $graph.Responses.Enqueue((New-GraphTestFailure -Status 400))
            }
        }
        $results = foreach ($id in 'first', 'second') {
            try { (Get-IntuneWin32App -ID $id -StrictGraph).id }
            catch {
                $_.FullyQualifiedErrorId
                $graph = Reset-GraphTest -Module $module
                $graph.Responses.Enqueue([pscustomobject]@{ id = 'second' })
            }
        }
        ($results -join ',') | Should -Be 'GraphAuthenticationFailed,second'
        $graph.Requests.Count | Should -Be 1
    }

    It 'rejects a failed <Case> without reusing the previous sign-in' -ForEach @(
        @{ Case = 'client sign-in' }
        @{ Case = 'explicit refresh' }
        @{ Case = 'refresh for another tenant' }
    ) {
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 401))
        $options = @{ TenantID = 'example.invalid'; ClientID = 'example'; StrictGraph = $true }
        if ($Case -eq 'client sign-in') { $options.ClientSecret = 'example' }
        else {
            $options.Refresh = $true
            $global:AccessToken | Add-Member -NotePropertyName RefreshToken -NotePropertyValue 'example'
            if ($Case -like '*another tenant') { $options.TenantID = 'other.invalid' }
        }

        { Connect-MSIntuneGraph @options } | Should -Throw -ErrorId GraphAuthenticationFailed
        { Remove-IntuneWin32App -ID app -StrictGraph } | Should -Throw -ErrorId GraphAuthenticationFailed
        $global:AuthenticationHeader | Should -BeNullOrEmpty
        $global:AccessToken | Should -BeNullOrEmpty
        if ($Case -like '*another tenant') { $graph.Requests.Count | Should -Be 0 }
        else { ($graph.Requests.Method -join ',') | Should -Be 'POST' }
    }

    It 'returns a usable header for a strict client credentials sign-in' {
        $graph.Responses.Enqueue([pscustomobject]@{ access_token = 'issued'; expires_in = 3600 })
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'app' })
        $header = Connect-MSIntuneGraph -TenantID 'example.invalid' -ClientID example -ClientSecret example -StrictGraph
        $header.Authorization | Should -Be 'Bearer issued'
        (Get-IntuneWin32App -ID app -StrictGraph).id | Should -Be 'app'
        $graph.Requests[1].Headers.Authorization | Should -Be 'Bearer issued'
    }

    It 'refuses an expired refresh response before writing' {
        $graph.TokenValid = $false
        $global:AccessToken | Add-Member -NotePropertyName RefreshToken -NotePropertyValue 'example'
        $graph.Responses.Enqueue([pscustomobject]@{ access_token = 'expired'; expires_in = 0; refresh_token = 'mock' })
        { Remove-IntuneWin32App -ID app -StrictGraph } | Should -Throw -ErrorId GraphAuthenticationFailed
        ($graph.Requests.Method -join ',') | Should -Be 'POST'
    }

    It 'retains the client binding through consecutive explicit refresh calls' {
        $global:AccessToken | Add-Member -NotePropertyName RefreshToken -NotePropertyValue 'first'
        foreach ($refresh in 'second', 'third') {
            $graph.Responses.Enqueue([pscustomobject]@{
                access_token = 'renewed'
                expires_in = 3600
                refresh_token = $refresh
                scope = 'offline_access'
            })
            $result = Connect-MSIntuneGraph -TenantID 'example.invalid' -ClientID 'example' -Refresh -StrictGraph
            $result.Authorization | Should -Be 'Bearer renewed'
        }
        $graph.Requests.Count | Should -Be 2
        $graph.Requests[1].Body.refresh_token | Should -Be 'second'
    }

    It 'refreshes a token silently before retrying authentication' {
        $graph.TokenValid = $false
        $global:AccessToken | Add-Member -NotePropertyName RefreshToken -NotePropertyValue 'example'
        $graph.Responses.Enqueue([pscustomobject]@{
            access_token = 'renewed'
            expires_in = 3600
            refresh_token = 'refreshed'
            scope = 'offline_access'
        })
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'app' })
        (Get-IntuneWin32App -ID app -StrictGraph).id | Should -Be 'app'
        $graph.Requests.Count | Should -Be 2
        $graph.Requests[1].Headers.Authorization | Should -BeExactly 'Bearer renewed'
        $global:AccessToken.client_id | Should -BeExactly 'example'
    }
}
