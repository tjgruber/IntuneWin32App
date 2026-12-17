BeforeAll {
    . "$PSScriptRoot/GraphTestHelpers.ps1"
    $module = Start-GraphTest
}

AfterAll {
    Stop-GraphTest -Module $module
}

Describe 'Add-IntuneWin32App create and upload' {
    BeforeAll {
        # Exercise both archive readers and the native upload with a single synthetic block.
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $archive = Join-Path -Path $TestDrive -ChildPath 'Sample.intunewin'
        $zip = [System.IO.Compression.ZipFile]::Open($archive, 'Create')
        try {
            $entries = @{
                'IntuneWinPackage/Metadata/Detection.xml' = @'
<ApplicationInfo>
  <FileName>Payload.intunewin</FileName>
  <SetupFile>Setup.exe</SetupFile>
  <UnencryptedContentSize>7</UnencryptedContentSize>
  <EncryptionInfo>
    <EncryptionKey>sample</EncryptionKey>
    <MacKey>sample</MacKey>
    <InitializationVector>sample</InitializationVector>
    <Mac>sample</Mac>
    <FileDigest>sample</FileDigest>
    <FileDigestAlgorithm>SHA256</FileDigestAlgorithm>
  </EncryptionInfo>
</ApplicationInfo>
'@
                'IntuneWinPackage/Contents/Payload.intunewin' = 'payload'
            }
            foreach ($entry in $entries.GetEnumerator()) {
                $writer = [System.IO.StreamWriter]::new($zip.CreateEntry($entry.Key).Open())
                try { $writer.Write($entry.Value) }
                finally { $writer.Dispose() }
            }
        }
        finally { $zip.Dispose() }
    }

    BeforeEach {
        $graph = Reset-GraphTest -Module $module
        $created = [ref]'previous-value'
        $params = @{
            FilePath             = $archive
            DisplayName          = 'Example'
            Description          = 'Synthetic package'
            Publisher            = 'Example'
            InstallExperience    = 'system'
            RestartBehavior      = 'suppress'
            DetectionRule        = [ordered]@{ '@odata.type' = '#microsoft.graph.win32LobAppFileSystemDetection' }
            InstallCommandLine   = 'Setup.exe'
            UninstallCommandLine = 'Setup.exe /uninstall'
        }
        $app = [pscustomobject]@{ id = 'a79a8234-ca07-4678-9aff-dcbd8f7a5c5f'; '@odata.type' = '#microsoft.graph.win32LobApp' }
        $steps = @(
            $app
            [pscustomobject]@{ id = '1' }
            [pscustomobject]@{ id = 'file' }
            [pscustomobject]@{ id = 'file'; uploadState = 'azureStorageUriRequestSuccess'; azureStorageUri = 'https://storage.invalid/file?test=1' }
            [pscustomobject]@{ StatusCode = 201 }
            ''
            $null
            [pscustomobject]@{ id = 'file'; uploadState = 'commitFileSuccess' }
            $null
            [pscustomobject]@{ id = $app.id; committedContentVersion = '1' }
        )
    }

    It 'emits only the completed app, retaining the early ID even without verbose output' {
        $steps[5] = 'storage response'
        foreach ($step in $steps) { $graph.Responses.Enqueue($step) }

        $result = @(Add-IntuneWin32App @params -StrictGraph -CreatedAppId $created)
        $result.Count | Should -Be 1
        $result[0].id | Should -Be $app.id
        $result[0].committedContentVersion | Should -Be '1'
        $created.Value | Should -Be $app.id
        ($graph.Requests.Method -join ',') | Should -Be 'POST,POST,POST,GET,PUT,PUT,POST,GET,PATCH,GET'
        ($graph.Requests[8].Body | ConvertFrom-Json).committedContentVersion | Should -Be '1'
    }

    It 'preserves legacy warnings and verbose ID capture on a post-create failure' {
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 403))

        $messages = @(Add-IntuneWin32App @params -Verbose 3>&1 4>&1)
        $warnings = @($messages | Where-Object { $_ -is [System.Management.Automation.WarningRecord] })
        $warnings.Count | Should -Be 1
        $warnings[0].Message | Should -Match 'An error occurred while creating'
        $messages[0].Message | Should -Match '^Attempting to gather additional meta data'
        $messages.Message | Should -Contain "Successfully created Win32 app with ID: $($app.id)"
        @($messages | Where-Object { $_.id }).Count | Should -Be 0
    }

    It 'clears a reused ID and does not repeat a create applied before a lost response' {
        $graph.Failure = New-GraphTestFailure -Status 504
        $graph.Responses.Enqueue({
            param($request, $state)
            $state.Effects++
            return $state.Failure
        })
        { Add-IntuneWin32App @params -StrictGraph -CreatedAppId $created } | Should -Throw -ErrorId 'GraphWriteOutcomeUnknown*'
        $created.Value | Should -BeNullOrEmpty
        $graph.Requests.Count | Should -Be 1
        $graph.Effects | Should -Be 1
    }

    It 'exposes the ID before an attempted category link and preserves its error' {
        $graph.Responses.Enqueue([pscustomobject]@{ value = @([pscustomobject]@{ id = 'category'; displayName = 'Tools' }) })
        $graph.Responses.Enqueue($app)
        $graph.IdReference = $created
        $graph.Failure = New-GraphTestFailure -Status 503
        $graph.Responses.Enqueue({
            param($request, $state)
            $state.IdAtRequest = $state.IdReference.Value
            return $state.Failure
        })

        { Add-IntuneWin32App @params -CategoryName 'Tools' -StrictGraph -CreatedAppId $created } |
            Should -Throw -ErrorId 'GraphWriteOutcomeUnknown*'
        $graph.IdAtRequest | Should -Be $app.id
        $graph.Requests.Count | Should -Be 3
        $graph.Requests[2].Uri | Should -Match '/categories/\$ref$'
        $created.Value | Should -Be $app.id
    }

    It 'terminates on a failed <Operation>, without replay or partial success' -ForEach @(
        @{ Operation = 'content version'; Index = 1; Status = 502; ErrorId = 'GraphWriteOutcomeUnknown*' }
        @{ Operation = 'file creation'; Index = 2; Status = 504; ErrorId = 'GraphWriteOutcomeUnknown*' }
        @{ Operation = 'file status'; Index = 3; Status = 403; ErrorId = 'GraphRequestFailed*' }
        @{ Operation = 'file commit'; Index = 6; Status = 503; ErrorId = 'GraphWriteOutcomeUnknown*' }
        @{ Operation = 'commit status'; Index = 7; Status = 403; ErrorId = 'GraphRequestFailed*' }
        @{ Operation = 'app update'; Index = 8; Status = 504; ErrorId = 'GraphWriteOutcomeUnknown*' }
        @{ Operation = 'app readback'; Index = 9; Status = 403; ErrorId = 'GraphRequestFailed*' }
    ) {
        $steps[$Index] = New-GraphTestFailure -Status $Status
        foreach ($step in $steps) { $graph.Responses.Enqueue($step) }
        $output = [System.Collections.Generic.List[object]]::new()
        { Add-IntuneWin32App @params -StrictGraph -CreatedAppId $created | ForEach-Object { $output.Add($_) } } |
            Should -Throw -ErrorId $ErrorId
        $output.Count | Should -Be 0
        $created.Value | Should -Be $app.id
        $graph.Requests.Count | Should -Be ($Index + 1)
    }

    It 'stops at <Problem> without misidentifying a created app' -ForEach @(
        @{ Problem = 'missing app ID'; Index = 0; BadResponse = @{ '@odata.type' = '#microsoft.graph.win32LobApp' } }
        @{ Problem = 'missing app type'; Index = 0; BadResponse = @{ id = 'app-only' } }
        @{ Problem = 'missing content version ID'; Index = 1; BadResponse = @{ id = '' } }
        @{ Problem = 'missing file ID'; Index = 2; BadResponse = @{ id = ' ' } }
        @{ Problem = 'failed storage allocation'; Index = 3; BadResponse = @{ id = 'file'; uploadState = 'azureStorageUriRequestFailed' } }
        @{ Problem = 'missing upload URI'; Index = 3; BadResponse = @{ id = 'file'; uploadState = 'azureStorageUriRequestSuccess' } }
        @{ Problem = 'invalid upload URI'; Index = 3; BadResponse = @{ id = 'file'; uploadState = 'azureStorageUriRequestSuccess'; azureStorageUri = 'not-a-uri' } }
        @{ Problem = 'commit timeout'; Index = 7; BadResponse = @{ id = 'file'; uploadState = 'commitFileTimedOut' } }
        @{ Problem = 'unexpected commit state'; Index = 7; BadResponse = @{ id = 'file'; uploadState = 'other' } }
        @{ Problem = 'another file'; Index = 7; BadResponse = @{ id = 'different'; uploadState = 'commitFileSuccess' } }
        @{ Problem = 'stale app content'; Index = 9; BadResponse = @{ id = 'a79a8234-ca07-4678-9aff-dcbd8f7a5c5f'; committedContentVersion = '0' } }
        @{ Problem = 'another app'; Index = 9; BadResponse = @{ id = 'different'; committedContentVersion = '1' } }
    ) {
        $steps[$Index] = [pscustomobject]$BadResponse
        foreach ($step in $steps) { $graph.Responses.Enqueue($step) }
        { Add-IntuneWin32App @params -StrictGraph -CreatedAppId $created } | Should -Throw
        $created.Value | Should -Be $steps[0].id
        $graph.Requests.Count | Should -Be ($Index + 1)
    }

    It 'lets callers request an ID without opting in to strict handling' {
        # Empty HTTP bodies are empty strings in the default response path.
        $steps[6] = ''
        $steps[8] = ''
        foreach ($step in $steps) { $graph.Responses.Enqueue($step) }
        $id = $null
        $appResult = Add-IntuneWin32App @params -CreatedAppId ([ref]$id)
        $id | Should -Be $app.id
        $appResult.id | Should -Be $app.id
    }

    It 'suppresses a create requested with WhatIf in <Mode> mode' -ForEach @(
        @{ Mode = 'default'; Options = @{} }
        @{ Mode = 'strict'; Options = @{ StrictGraph = $true } }
    ) {
        $graph.Responses.Enqueue($app)
        Add-IntuneWin32App @params @Options -CreatedAppId $created -WhatIf
        $created.Value | Should -BeNullOrEmpty
        $graph.Requests.Count | Should -Be 0
    }

    It 'rejects a reference that cannot hold a string before sending a create' {
        [Nullable[int]]$number = $null
        $graph.Responses.Enqueue($app)
        { Add-IntuneWin32App @params -StrictGraph -CreatedAppId ([ref]$number) } |
            Should -Throw -ExpectedMessage '*CreatedAppId*'
        $graph.Requests.Count | Should -Be 0
    }

    It 'retains the ID on the error if the reference rejects the value after creation' {
        [ValidateLength(0, 5)][string]$limited = ''
        $graph.Responses.Enqueue($app)
        $caught = $null
        try { Add-IntuneWin32App @params -StrictGraph -CreatedAppId ([ref]$limited) }
        catch { $caught = $_ }
        $caught.Exception.Data['CreatedAppId'] | Should -Be $app.id
        $graph.Requests.Count | Should -Be 1
    }

    It 'stops before creation if the token check fails' {
        $graph.TokenValid = $false
        { Add-IntuneWin32App @params -StrictGraph -CreatedAppId $created } | Should -Throw -ErrorId 'GraphAuthenticationFailed*'
        $created.Value | Should -BeNullOrEmpty
        $graph.Requests.Count | Should -Be 0
    }

    It 'waits through delayed file state transitions without sending another content commit' {
        foreach ($step in $steps[0..6]) { $graph.Responses.Enqueue($step) }
        $graph.Responses.Enqueue($steps[3])
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'file'; uploadState = 'commitFilePending' })
        foreach ($step in $steps[7..9]) { $graph.Responses.Enqueue($step) }

        $result = Add-IntuneWin32App @params -StrictGraph
        $result.id | Should -Be $app.id
        @($graph.Requests | Where-Object { $_.Uri -match '/commit$' }).Count | Should -Be 1
        ($graph.Sleeps -join ',') | Should -Be '2,1,1'
    }

    It 'bounds file polling and cleans up the extracted payload when processing never finishes' {
        foreach ($step in $steps[0..2]) { $graph.Responses.Enqueue($step) }
        $pending = [pscustomobject]@{ id = 'file'; uploadState = 'azureStorageUriRequestPending' }
        for ($poll = 0; $poll -lt 120; $poll++) { $graph.Responses.Enqueue($pending) }

        { Add-IntuneWin32App @params -StrictGraph -CreatedAppId $created } | Should -Throw -ExpectedMessage '*pending*'
        $graph.Requests.Count | Should -Be 123
        $created.Value | Should -Be $app.id
        @(Get-ChildItem -LiteralPath $TestDrive -Filter 'Expand_*').Count | Should -Be 0
    }

    It 'resolves and attaches one matching category and scope tag before uploading' {
        $tag = "Team's tools"
        $category = 'Apps & tools'
        $graph.Responses.Enqueue([pscustomobject]@{ value = @([pscustomobject]@{ id = 'tag'; displayName = $tag }) })
        $graph.Responses.Enqueue([pscustomobject]@{ value = @([pscustomobject]@{ id = 'category'; displayName = $category }) })
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue($null)
        foreach ($step in $steps[1..9]) { $graph.Responses.Enqueue($step) }

        $result = Add-IntuneWin32App @params -StrictGraph -ScopeTagName $tag -CategoryName $category
        $result.id | Should -Be $app.id
        [uri]::UnescapeDataString($graph.Requests[0].Uri) | Should -Match "displayName eq 'Team''s tools'"
        $graph.Requests[1].Uri | Should -Match '%26'
        ($graph.Requests[2].Body | ConvertFrom-Json).roleScopeTagIds | Should -Contain 'tag'
        ($graph.Requests[3].Body | ConvertFrom-Json).'@odata.id' | Should -Match '/mobileAppCategories/category$'
    }

    It 'preserves the ID if authentication fails between the initial POST and content creation' {
        $graph.AppResponse = $app
        $graph.Responses.Enqueue({
            param($request, $state)
            $state.TokenValid = $false
            return $state.AppResponse
        })
        { Add-IntuneWin32App @params -StrictGraph -CreatedAppId $created } | Should -Throw -ErrorId 'GraphAuthenticationFailed*'
        $graph.Requests.Count | Should -Be 1
        $created.Value | Should -Be $app.id
    }

    It 'prevents a create after an inconclusive category lookup' {
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 403))
        { Add-IntuneWin32App @params -CategoryName 'Tools' -StrictGraph -CreatedAppId $created } |
            Should -Throw -ErrorId 'GraphRequestFailed*'
        $created.Value | Should -BeNullOrEmpty
        $graph.Requests.Count | Should -Be 1
        $graph.Requests[0].Method | Should -Be 'GET'
    }

    It 'stops before creation on ambiguous scope tags' {
        $graph.Responses.Enqueue([pscustomobject]@{ value = @(
            [pscustomobject]@{ id = 'first'; displayName = 'Test' }
            [pscustomobject]@{ id = 'second'; displayName = 'Test' }
        ) })
        { Add-IntuneWin32App @params -ScopeTagName 'Test' -StrictGraph } | Should -Throw
        $graph.Requests.Count | Should -Be 1
        $graph.Requests[0].Method | Should -Be 'GET'
    }

    It 'rejects conflicting renewal states before using the URI' {
        $graph.Responses.Enqueue($null)
        $graph.Responses.Enqueue([pscustomobject]@{
            id = 'file'
            azureStorageUri = 'https://storage.invalid/example'
            uploadState = @('azureStorageUriRenewalFailed', 'azureStorageUriRenewalSuccess')
        })
        { & $module { Invoke-AzureStorageBlobUploadRenew -Resource 'deviceAppManagement/mobileApps/example/files/file' -StrictGraph } } |
            Should -Throw -ErrorId GraphResponseInvalid
        ($graph.Requests.Method -join ',') | Should -Be 'POST,GET'
    }

    It 'does not hide a failed renewal read or repeat its POST' {
        $graph.Responses.Enqueue($null)
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 403))
        { & $module { Invoke-AzureStorageBlobUploadRenew -Resource 'deviceAppManagement/mobileApps/example/files/file' -StrictGraph } } |
            Should -Throw -ErrorId 'GraphRequestFailed*'
        ($graph.Requests.Method -join ',') | Should -Be 'POST,GET'
    }

    It 'does not replay a failed upload renewal or duplicate the resource prefix' {
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 504))
        { & $module { Invoke-AzureStorageBlobUploadRenew -Resource 'deviceAppManagement/mobileApps/example/files/file' -StrictGraph } } |
            Should -Throw -ErrorId 'GraphWriteOutcomeUnknown*'
        $graph.Requests.Count | Should -Be 1
        $graph.Requests[0].Uri | Should -Match 'beta/deviceAppManagement/mobileApps/example/files/file/renewUpload$'
    }
}
