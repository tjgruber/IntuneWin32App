BeforeAll {
    . "$PSScriptRoot/GraphTestHelpers.ps1"
    $script:module = Start-GraphTest

    # A real local package lets both create paths reach the category check.
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $filePath = Join-Path -Path $TestDrive -ChildPath 'Example.intunewin'
    $zip = [IO.Compression.ZipFile]::Open($filePath, 'Create')
    try {
        $entries = @{
            'IntuneWinPackage/Contents/Payload.intunewin' = 'payload'
            'IntuneWinPackage/Metadata/Detection.xml' = @'
<ApplicationInfo>
  <FileName>Payload.intunewin</FileName>
  <SetupFile>Setup.exe</SetupFile>
  <UnencryptedContentSize>7</UnencryptedContentSize>
  <EncryptionInfo>
    <EncryptionKey>sample</EncryptionKey><MacKey>sample</MacKey>
    <InitializationVector>sample</InitializationVector><Mac>sample</Mac>
    <FileDigest>sample</FileDigest><FileDigestAlgorithm>SHA256</FileDigestAlgorithm>
  </EncryptionInfo>
</ApplicationInfo>
'@
        }
        foreach ($entry in $entries.GetEnumerator()) {
            $writer = [IO.StreamWriter]::new($zip.CreateEntry($entry.Key).Open())
            try { $writer.Write($entry.Value) }
            finally { $writer.Dispose() }
        }
    }
    finally { $zip.Dispose() }
    $script:create = @{
        FilePath             = $filePath
        DisplayName          = 'Editor'
        Description          = 'Example app'
        Publisher            = 'Example'
        InstallExperience    = 'system'
        RestartBehavior      = 'suppress'
        DetectionRule        = [ordered]@{ '@odata.type' = '#microsoft.graph.win32LobAppFileSystemDetection' }
        InstallCommandLine   = 'Setup.exe'
        UninstallCommandLine = 'Setup.exe /uninstall'
    }

    # Keep the source ASCII so that Windows PowerShell reads it without a BOM.
    $script:special = "O'Brien + R&D Caf$([char]0xE9)"
    $script:category = [pscustomobject]@{ displayName = $special; id = 'tools' }
    $script:nextCategory = [pscustomobject]@{ displayName = 'Other'; id = 'other' }
    $script:app = [pscustomobject]@{ id = 'app'; '@odata.type' = '#microsoft.graph.win32LobApp' }
}

AfterAll { Stop-GraphTest -Module $module }

Describe 'Category filters' {
    It 'escapes the OData literal and preserves the original name in the result' {
        $graph = Reset-GraphTest -Module $module
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($category) })
        $result = Get-IntuneWin32AppCategory -DisplayName $special
        $result.DisplayName | Should -BeExactly $special
        $graph.Requests.Count | Should -Be 1
        $graph.Requests[0].Uri | Should -Match "O%27%27Brien[+]%2B[+]R%26D[+]Caf%C3%A9"
    }
}

Describe 'Category resolution for <Command> in <Mode> mode' -ForEach @(
    @{ Command = 'Add-IntuneWin32App'; Mode = 'default' }
    @{ Command = 'Add-IntuneWin32App'; Mode = 'strict' }
    @{ Command = 'Set-IntuneWin32App'; Mode = 'default' }
    @{ Command = 'Set-IntuneWin32App'; Mode = 'strict' }
) {
    BeforeEach {
        $script:graph = Reset-GraphTest -Module $module
        if ($Command -eq 'Add-IntuneWin32App') {
            $script:options = $create.Clone()
        }
        else {
            $script:options = @{ ID = 'app'; Description = 'Another description' }
            $graph.Responses.Enqueue($app)
        }
        if ($Mode -eq 'strict') { $options.StrictGraph = $true }
        $options.CategoryName = @($special, 'Other')
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($category) })
    }

    AfterEach { $graph.Responses.Count | Should -Be 0 }

    It 'submits both verified IDs once and keeps special characters in the filter' {
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($nextCategory) })
        $graph.Responses.Enqueue($app)
        if ($Command -eq 'Add-IntuneWin32App') {
            $graph.Responses.Enqueue('')
            $graph.Responses.Enqueue('')
            # End the fixture after both category references, before content upload.
            $graph.Responses.Enqueue((New-GraphTestFailure -Status 403))
            if ($Mode -eq 'strict') {
                { & $Command @options } | Should -Throw -ErrorId 'GraphRequestFailed*'
            }
            else {
                $null = & $Command @options 3>$null
            }
            ($graph.Requests.Method -join ',') | Should -BeExactly 'GET,GET,POST,POST,POST,POST'
            ($graph.Requests[3].Body | ConvertFrom-Json).'@odata.id' | Should -Match '/mobileAppCategories/tools$'
            ($graph.Requests[4].Body | ConvertFrom-Json).'@odata.id' | Should -Match '/mobileAppCategories/other$'
            $graph.Requests[5].Uri | Should -Match '/contentVersions$'
        }
        else {
            $null = & $Command @options
            ($graph.Requests.Method -join ',') | Should -BeExactly 'GET,GET,GET,PATCH'
        }
        $reads = @($graph.Requests | Where-Object { $_.Uri -match '/mobileAppCategories[?]' })
        $reads.Count | Should -Be 2
        $uri = [uri]::UnescapeDataString($reads[0].Uri.Replace('+', ' '))
        $uri.EndsWith("displayName eq 'O''Brien + R&D Caf$([char]0xE9)'") | Should -BeTrue
        $write = $graph.Requests | Where-Object { $_.Method -ne 'GET' } | Select-Object -First 1
        $body = $write.Body | ConvertFrom-Json
        ($body.categories.id -join ',') | Should -BeExactly 'tools,other'
    }

    It 'does not submit a partial list after a temporary authentication failure' {
        # Fail only the second category lookup. A later write would be allowed.
        $probe = @{ Interrupted = $false }
        Mock -ModuleName IntuneWin32App -CommandName Test-AccessToken -MockWith {
            if (-not $probe.Interrupted -and $graph.Responses.Count -eq 0) {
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
            ($warnings -join ' ') | Should -Match 'Category lookup ended'
        }
        $probe.Interrupted | Should -BeTrue
        @($graph.Requests | Where-Object { $_.Method -ne 'GET' }).Count | Should -Be 0
    }

    It 'sends no writes when the second lookup has <Problem>' -ForEach @(
        @{ Problem = 'a missing result' }
        @{ Problem = 'two matches' }
        @{ Problem = 'a mismatched display name' }
        @{ Problem = 'an invalid ID' }
        @{ Problem = 'a reused ID' }
        @{ Problem = 'a denied response' }
        @{ Problem = 'a denied continuation' }
    ) {
        $page = [pscustomobject]@{ value = @($nextCategory) }
        switch ($Problem) {
            'a missing result' { $page.value = @() }
            'two matches' { $page.value += [pscustomobject]@{ displayName = 'Other'; id = 'another' } }
            'a mismatched display name' { $page.value = @([pscustomobject]@{ displayName = 'Wrong'; id = 'wrong' }) }
            'an invalid ID' { $page.value = @([pscustomobject]@{ displayName = 'Other'; id = 'bad/id' }) }
            'a reused ID' { $page.value = @([pscustomobject]@{ displayName = 'Other'; id = 'tools' }) }
            'a denied response' { $page = New-GraphTestFailure -Status 403 }
            'a denied continuation' {
                $link = 'https://graph.microsoft.com/Beta/deviceAppManagement/mobileAppCategories?page=2'
                $page | Add-Member -NotePropertyName '@odata.nextLink' -NotePropertyValue $link
                $graph.Responses.Enqueue($page)
                $page = New-GraphTestFailure -Status 403
            }
        }
        $graph.Responses.Enqueue($page)
        $expected = $graph.Responses.Count
        if ($Mode -eq 'strict') {
            { & $Command @options -ErrorAction SilentlyContinue } | Should -Throw
        }
        else {
            $result = & $Command @options -WarningVariable warnings 3>$null
            $result | Should -BeNullOrEmpty
            $warnings | Should -Not -BeNullOrEmpty
        }
        $graph.Requests.Count | Should -Be $expected
        @($graph.Requests | Where-Object { $_.Method -ne 'GET' }).Count | Should -Be 0
    }
}
