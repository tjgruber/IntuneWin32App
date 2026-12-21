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
        $sampleMetadata = @'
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
        $writeTestPackage = {
            param($Path, $Metadata, $Payload = 'payload', $PayloadCount = 1, $MetadataCount = 1)
            $zip = [System.IO.Compression.ZipFile]::Open($Path, 'Create')
            try {
                $entries = @(
                    @{ Name = 'IntuneWinPackage/Metadata/Detection.xml'; Content = $Metadata; Copies = $MetadataCount }
                    @{ Name = 'IntuneWinPackage/Contents/Payload.intunewin'; Content = $Payload; Copies = $PayloadCount }
                )
                foreach ($entry in $entries) {
                    for ($i = 0; $i -lt $entry.Copies; $i++) {
                        $writer = [System.IO.StreamWriter]::new($zip.CreateEntry($entry.Name).Open())
                        try { $writer.Write($entry.Content) }
                        finally { $writer.Dispose() }
                    }
                }
            }
            finally { $zip.Dispose() }
        }
        $archive = Join-Path -Path $TestDrive -ChildPath 'Sample.intunewin'
        & $writeTestPackage -Path $archive -Metadata $sampleMetadata
        $large = Join-Path -Path $TestDrive -ChildPath 'Large.intunewin'
        & $writeTestPackage -Path $large -Metadata $sampleMetadata.Replace('>7<', '>104857600<')

        & $module {
            function script:Start-DownloadFile { throw 'Unexpected download.' }
            function script:Start-Process { throw 'Unexpected external process.' }
            function script:Get-Command {
                [CmdletBinding()]
                param($Name, $CommandType)
                if ($Name -eq 'azcopy') {
                    $script:GraphTest.AzCopyLookups++
                    if ($script:GraphTest.AzCopyPath) {
                        return [pscustomobject]@{ Path = $script:GraphTest.AzCopyPath }
                    }
                    return
                }
                Microsoft.PowerShell.Core\Get-Command @PSBoundParameters
            }
            function script:Start-AzCopyProcess {
                param($StartInfo)
                $script:GraphTest.StartInfo = $StartInfo
                return $script:GraphTest.Process
            }
        }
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
        $app = [pscustomobject]@{ id = '11111111-1111-4111-8111-111111111111'; '@odata.type' = '#microsoft.graph.win32LobApp' }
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

    It 'resolves a bare filename against the current PowerShell location before creating an app' {
        foreach ($step in $steps) { $graph.Responses.Enqueue($step) }
        $params.FilePath = 'Sample.intunewin'
        Push-Location -LiteralPath $TestDrive
        try {
            $result = Add-IntuneWin32App @params -StrictGraph
            $result.id | Should -Be $app.id
        }
        finally { Pop-Location }
        @(Get-ChildItem -LiteralPath $TestDrive -Filter 'Expand_*').Count | Should -Be 0
    }

    It 'uploads from a literal path containing wildcard characters' {
        $directory = [IO.Directory]::CreateDirectory((Join-Path -Path $TestDrive -ChildPath 'Input [1]'))
        $params.FilePath = Join-Path -Path $directory.FullName -ChildPath 'Sample [1].intunewin'
        & $writeTestPackage -Path $params.FilePath -Metadata $sampleMetadata
        foreach ($step in $steps) { $graph.Responses.Enqueue($step) }
        $result = Add-IntuneWin32App @params -StrictGraph
        $result.id | Should -Be $app.id
        ($graph.Requests[2].Body | ConvertFrom-Json).sizeEncrypted | Should -Be 7
        ($graph.Requests[4].Body).Length | Should -Be 7
        @(Get-ChildItem -LiteralPath $directory.FullName -Filter 'Expand_*').Count | Should -Be 0
    }

    It 'rejects <Fault> before sending any request and leaves no extracted files' -ForEach @(
        @{ Fault = 'missing payload'; Options = @{ PayloadCount = 0 } }
        @{ Fault = 'repeated payload'; Options = @{ PayloadCount = 2 } }
        @{ Fault = 'empty payload'; Options = @{ Payload = '' } }
        @{ Fault = 'missing metadata'; Options = @{ MetadataCount = 0 } }
        @{ Fault = 'repeated metadata'; Options = @{ MetadataCount = 2 } }
        @{ Fault = 'invalid XML'; Options = @{}; Replace = '<ApplicationInfo>'; With = '<broken>' }
        @{ Fault = 'invalid size'; Options = @{}; Replace = '>7<'; With = '>invalid<' }
        @{ Fault = 'missing encryption data'; Options = @{}; Replace = '<Mac>sample</Mac>'; With = '' }
        @{ Fault = 'unsafe payload path'; Options = @{}; Replace = 'Payload.intunewin'; With = '../Payload.intunewin' }
    ) {
        $params.FilePath = Join-Path -Path $TestDrive -ChildPath "$Fault.intunewin"
        $metadata = if ($Replace) { $sampleMetadata.Replace($Replace, $With) } else { $sampleMetadata }
        & $writeTestPackage -Path $params.FilePath -Metadata $metadata @Options
        { Add-IntuneWin32App @params -StrictGraph -CreatedAppId $created } | Should -Throw
        $created.Value | Should -BeNullOrEmpty
        $graph.Requests.Count | Should -Be 0
        @(Get-ChildItem -LiteralPath $TestDrive -Filter 'Expand_*').Count | Should -Be 0
        # A failed extraction must also release its archive handle.
        $handle = [IO.File]::Open($params.FilePath, 'Open', 'ReadWrite', 'None')
        $handle.Dispose()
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
        @{ Problem = 'stale app content'; Index = 9; BadResponse = @{ id = '11111111-1111-4111-8111-111111111111'; committedContentVersion = '0' } }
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

    It 'reports the ID on strict post-create errors even when a property expression produces a temporary reference' {
        $holder = @{ id = $null }
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue((New-GraphTestFailure -Status 403))
        $caught = $null
        try { Add-IntuneWin32App @params -StrictGraph -CreatedAppId ([ref]$holder.id) }
        catch { $caught = $_ }
        $caught.FullyQualifiedErrorId | Should -Match '^GraphRequestFailed'
        $caught.Exception.Data['CreatedAppId'] | Should -Be $app.id
        $graph.Requests.Count | Should -Be 2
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

    Context 'Strict AzCopy transfers' {
        BeforeEach {
            $params.FilePath = $large
            $params.UseAzCopy = $true
            $graph.AzCopyPath = Join-Path -Path $TestDrive -ChildPath 'fake azcopy'
            $graph.AzCopyLookups = 0
            $process = [pscustomobject]@{
                HasExited = $true
                ExitCode = 0
                Waits = 0
                Killed = $false
                Disposed = $false
            }
            $process | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value {
                param($Milliseconds)
                $this.Waits++
                if ($Milliseconds -le 0 -or $this.Waits -gt 100) { throw 'Unexpected polling loop.' }
                return $this.HasExited
            }
            $process | Add-Member -MemberType ScriptMethod -Name Kill -Value {
                $this.Killed = $true
                $this.HasExited = $true
            }
            $process | Add-Member -MemberType ScriptMethod -Name Dispose -Value { $this.Disposed = $true }
            $graph.Process = $process
        }

        It 'checks executable availability before creating the app' {
            $graph.AzCopyPath = $null
            { Add-IntuneWin32App @params -StrictGraph -CreatedAppId $created } | Should -Throw -ExpectedMessage '*AzCopy*'
            $graph.AzCopyLookups | Should -Be 1
            $graph.Requests.Count | Should -Be 0
            $created.Value | Should -BeNullOrEmpty
            $graph.StartInfo | Should -BeNullOrEmpty
            @(Get-ChildItem -LiteralPath $TestDrive -Filter 'Expand_*').Count | Should -Be 0
        }

        It 'uses native upload for small packages without needing AzCopy' {
            $params.FilePath = $archive
            $graph.AzCopyPath = $null
            foreach ($step in $steps) { $graph.Responses.Enqueue($step) }
            $result = Add-IntuneWin32App @params -StrictGraph
            $result.id | Should -Be $app.id
            $graph.AzCopyLookups | Should -Be 0
            $graph.StartInfo | Should -BeNullOrEmpty
        }

        It 'checks the original process even if it has already exited' {
            foreach ($step in $steps[0, 1, 2, 3, 6, 7, 8, 9]) { $graph.Responses.Enqueue($step) }
            $result = Add-IntuneWin32App @params -StrictGraph -AzCopyWindowStyle Hidden
            $result.id | Should -Be $app.id
            $graph.AzCopyLookups | Should -Be 1
            $graph.StartInfo.FileName | Should -Be $graph.AzCopyPath
            $graph.StartInfo.UseShellExecute | Should -BeFalse
            $graph.StartInfo.CreateNoWindow | Should -BeTrue
            $process.Waits | Should -Be 1
            $process.Killed | Should -BeFalse
            $process.Disposed | Should -BeTrue
            ($graph.Requests.Method -join ',') | Should -Be 'POST,POST,POST,GET,POST,GET,PATCH,GET'
        }

        It 'refuses to commit after <Problem> without falling back to another upload' -ForEach @(
            @{ Problem = 'a nonzero exit'; Code = 7 }
            @{ Problem = 'an unknown exit'; Code = $null }
        ) {
            $process.ExitCode = $Code
            foreach ($step in $steps[0..3]) { $graph.Responses.Enqueue($step) }
            { Add-IntuneWin32App @params -StrictGraph -CreatedAppId $created } | Should -Throw -ExpectedMessage '*AzCopy*'
            $created.Value | Should -Be $app.id
            $process.Disposed | Should -BeTrue
            $process.Killed | Should -BeFalse
            $graph.Requests.Count | Should -Be 4
        }

        It 'preserves a failed renewal when stopping an unfinished transfer <Outcome>' -ForEach @(
            @{ Outcome = 'succeeds'; FailCleanup = $false }
            @{ Outcome = 'also fails'; FailCleanup = $true }
        ) {
            $process.HasExited = $false
            if ($FailCleanup) {
                $process | Add-Member -MemberType ScriptMethod -Name Kill -Force -Value {
                    $this.Killed = $true
                    throw 'Simulated process failure.'
                }
            }
            foreach ($step in $steps[0..3]) { $graph.Responses.Enqueue($step) }
            $graph.Responses.Enqueue((New-GraphTestFailure -Status 504))
            { Add-IntuneWin32App @params -StrictGraph -CreatedAppId $created 3>$null } |
                Should -Throw -ErrorId 'GraphWriteOutcomeUnknown*'
            $created.Value | Should -Be $app.id
            $process.Killed | Should -BeTrue
            $process.Disposed | Should -BeTrue
            $graph.Requests.Count | Should -Be 5
            $graph.Requests[4].Uri | Should -Match '/renewUpload$'
            @(Get-ChildItem -LiteralPath $TestDrive -Filter 'Expand_*').Count | Should -Be 0
        }
    }
}
