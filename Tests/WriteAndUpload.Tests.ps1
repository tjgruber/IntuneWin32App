BeforeAll {
    . "$PSScriptRoot/GraphTestHelpers.ps1"
    $script:module = Start-GraphTest
}

AfterAll { Stop-GraphTest -Module $module }

Describe 'Graph responses without a body' {
    BeforeEach { $script:graph = Reset-GraphTest -Module $module }

    It 'completes a default <Verb> once when the response is <Shape>' -ForEach @(
        foreach ($method in 'POST', 'PUT', 'PATCH', 'DELETE') {
            @{ Verb = $method; Shape = 'null'; Response = $null }
            @{ Verb = $method; Shape = 'an empty string'; Response = '' }
        }
    ) {
        $options = @{ Resource = 'items/item'; $Verb = $true }
        if ($Verb -ne 'DELETE') { $options.Body = '{}' }
        $graph.Responses.Enqueue($Response)

        $result = @(& $module { param($arguments) Invoke-MSGraphOperation @arguments } $options 3>&1)

        ($graph.Requests.Method -join ',') | Should -Be $Verb
        $graph.Sleeps.Count | Should -Be 0
        if ($null -eq $Response) {
            $result.Count | Should -Be 0
        }
        else {
            # Keep the empty string returned by the default transport.
            $result.Count | Should -Be 1
            $result[0] | Should -BeOfType ([string])
            $result[0].Length | Should -Be 0
        }
    }

    It 'does not replay a relationship update after a null response' {
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'app' })
        $graph.Responses.Enqueue([pscustomobject]@{ value = @() })
        $graph.Responses.Enqueue($null)
        $result = @(Remove-IntuneWin32AppDependency -ID 'app' 3>&1)
        $result.Count | Should -Be 0
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET,POST'
        $graph.Requests[2].Uri | Should -Match '/mobileApps/app/updateRelationships$'
    }

    It 'refuses a relationship update when the collection read returns <Shape>' -ForEach @(
        @{ Shape = 'null'; Response = $null }
        @{ Shape = 'an empty string'; Response = '' }
    ) {
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'app' })
        $graph.Responses.Enqueue($Response)
        Remove-IntuneWin32AppDependency -ID 'app' -WarningVariable warnings 3>$null
        ($warnings -join ',') | Should -Match 'Cannot preserve existing supersedence relationships'
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET'
    }
}

Describe 'Upload file lifetime in <Mode> mode' -ForEach @(
    @{ Mode = 'default'; Strict = $false }
    @{ Mode = 'strict'; Strict = $true }
) {
    It 'releases the package immediately after <Outcome>' -ForEach @(
        @{ Outcome = 'success'; Chunks = 1; Commits = 1; Failure = '' }
        @{ Outcome = 'exhausted chunk retries'; Chunks = 8; Commits = 0; Failure = 'Failed to upload chunk' }
        @{ Outcome = 'exhausted finalization retries'; Chunks = 1; Commits = 8; Failure = 'Failed to finalize upload' }
    ) {
        $graph = Reset-GraphTest -Module $module
        $file = Join-Path -Path $TestDrive -ChildPath 'Sample package.intunewin'
        [IO.File]::WriteAllText($file, 'one chunk')
        $options = @{
            StorageUri    = 'https://storage.invalid/file?test=1'
            FilePath      = $file
            Resource      = 'items/item'
            StrictGraph   = $Strict
            ErrorAction   = 'Stop'
            WarningAction = 'SilentlyContinue'
        }

        # Capture the real reader's stream during the first simulated PUT. Keeping
        # it reachable rules out a pass caused by garbage collection on any host.
        & $module {
            param($chunkAttempts, $commitAttempts)
            $script:GraphTest.FailChunk = $chunkAttempts -gt 1
            $script:GraphTest.Responses.Enqueue({
                param($request, $state)
                if ($request.Method -ne 'PUT') { throw 'Expected a chunk upload.' }
                $state.Stream = $BinaryReader.BaseStream
                $state.WasReadable = $state.Stream.CanRead
                if ($state.FailChunk) { throw 'Simulated chunk failure' }
                return [pscustomobject]@{ StatusCode = 201 }
            })
            for ($i = 1; $i -lt $chunkAttempts; $i++) {
                $script:GraphTest.Responses.Enqueue([Exception]::new('Simulated chunk failure'))
            }
            for ($i = 0; $i -lt $commitAttempts; $i++) {
                if ($commitAttempts -eq 1) { $script:GraphTest.Responses.Enqueue('') }
                else { $script:GraphTest.Responses.Enqueue([Exception]::new('Simulated finalization failure')) }
            }
        } $Chunks $Commits

        $caught = $null
        try {
            try { $null = & $module { param($arguments) Invoke-AzureStorageBlobUpload @arguments } $options }
            catch { $caught = $_ }

            $graph.WasReadable | Should -BeTrue
            $graph.Stream.CanRead | Should -BeFalse
            $exclusive = [IO.File]::Open($file, 'Open', 'ReadWrite', 'None')
            $exclusive.Dispose()
            if ($Failure) { $caught.Exception.Message | Should -Match $Failure }
            else { $caught | Should -BeNullOrEmpty }
            $graph.Responses.Count | Should -Be 0
            $graph.Requests.Count | Should -Be ($Chunks + $Commits)
            @($graph.Requests | Where-Object { $_.Uri -match 'comp=block&' }).Count | Should -Be $Chunks
            @($graph.Requests | Where-Object { $_.Uri -match 'comp=blocklist$' }).Count | Should -Be $Commits
        }
        finally {
            # Do not leave a locked test file behind if the disposal assertion fails.
            if ($graph.Stream) { $graph.Stream.Dispose() }
        }
    }
}
