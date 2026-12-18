BeforeAll {
    . "$PSScriptRoot/GraphTestHelpers.ps1"
    $module = Start-GraphTest
}

AfterAll { Stop-GraphTest -Module $module }

Describe 'Assignment settings for <Target>' -ForEach @(
    @{ Target = 'Group'; Options = @{ Include = $true; GroupID = 'group' } }
    @{ Target = 'AllUsers'; Options = @{} }
    @{ Target = 'AllDevices'; Options = @{} }
) {
    BeforeEach {
        $graph = Reset-GraphTest -Module $module
        $command = "Add-IntuneWin32AppAssignment$Target"
        $app = [pscustomobject]@{
            id = 'app'
            supersededAppCount = 1
            installExperience = @{ deviceRestartBehavior = 'basedOnReturnCode' }
        }
        $graph.Responses.Enqueue($app)
        $graph.Responses.Enqueue([pscustomobject]@{ value = @() })
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'new' })
    }

    It 'requires a grace period for <Name> in strict mode' -ForEach @(
        @{ Name = 'RestartGracePeriod' }
        @{ Name = 'RestartCountDownDisplay' }
        @{ Name = 'RestartNotificationSnooze' }
    ) {
        $settings = @{ $Name = 20 }
        { & $command @Options -ID app -Intent required -StrictGraph @settings } |
            Should -Throw -ExpectedMessage '*EnableRestartGracePeriod*'
        $graph.Requests.Count | Should -Be 0
    }

    It 'sends restart and notification settings with the requested device-local clock fields' {
        $settings = @{
            EnableRestartGracePeriod = $true
            RestartGracePeriod       = 120
            RestartCountDownDisplay  = 20
            Notification             = 'hideAll'
            UseLocalTime             = $true
            AvailableTime            = [datetime]::new(2020, 2, 29, 0, 5, 0)
            DeadlineTime             = [datetime]::new(2020, 2, 29, 23, 0, 0).AddTicks(1234567)
        }
        $null = & $command @Options -ID app -Intent required -StrictGraph @settings
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET,POST'
        $json = $graph.Requests[2].Body
        $json | Should -Match '"startDateTime"\s*:\s*"2020-02-29T00:05:00\.000Z"'
        $json | Should -Match '"deadlineDateTime"\s*:\s*"2020-02-29T23:00:00\.1234567Z"'
        $sent = (ConvertFrom-Json -InputObject $json).settings
        $sent.installTimeSettings.useLocalTime | Should -BeTrue
        $sent.notifications | Should -Be 'hideAll'
        $sent.restartSettings.gracePeriodInMinutes | Should -Be 120
        $sent.restartSettings.countdownDisplayBeforeRestartInMinutes | Should -Be 20
        $json | Should -Match '"restartNotificationSnoozeDurationInMinutes"\s*:\s*null'
    }

    It 'rejects <Kind> <Name> in strict device-local mode before reading Graph' -ForEach @(
        @{ Kind = 'Local'; Name = 'DeadlineTime' }
        @{ Kind = 'Utc'; Name = 'DeadlineTime' }
        @{ Kind = 'Local'; Name = 'AvailableTime' }
        @{ Kind = 'Utc'; Name = 'AvailableTime' }
    ) {
        $settings = @{ $Name = [datetime]::SpecifyKind([datetime]::new(2020, 2, 29), $Kind) }
        { & $command @Options -ID app -Intent required -StrictGraph -UseLocalTime $true @settings } |
            Should -Throw -ExpectedMessage "*$Name*Unspecified*"
        $graph.Requests.Count | Should -Be 0
    }

    It 'keeps the UTC instant across an offset and day boundary' {
        $deadline = '2020-03-01T01:00:00.6543210+02:00'
        $null = & $command @Options -ID app -Intent required -StrictGraph -DeadlineTime $deadline -UseLocalTime $false
        $json = $graph.Requests[2].Body
        $json | Should -Match '"deadlineDateTime"\s*:\s*"2020-02-29T23:00:00\.6543210Z"'
        $json | Should -Match '"useLocalTime"\s*:\s*false'
    }

    It 'rejects a strict local time setting without a date' {
        { & $command @Options -ID app -Intent required -StrictGraph -UseLocalTime $true } |
            Should -Throw -ExpectedMessage '*AvailableTime or DeadlineTime*'
        $graph.Requests.Count | Should -Be 0
    }

    It 'stops before writing if the superseded app count is <Case>' -ForEach @(
        @{ Case = 'zero'; Value = 0 }
        @{ Case = 'unknown'; Value = $null }
        @{ Case = 'invalid'; Value = 'many' }
    ) {
        $app.supersededAppCount = $Value
        { & $command @Options -ID app -Intent available -StrictGraph -AutoUpdateSupersededApps enabled } |
            Should -Throw -ExpectedMessage '*AutoUpdateSupersededApps*'
        ($graph.Requests.Method -join ',') | Should -Be 'GET'
    }

    It 'sends an explicit auto-update setting on a superseding app' {
        $null = & $command @Options -ID app -Intent available -StrictGraph -AutoUpdateSupersededApps enabled
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET,POST'
        $body = ConvertFrom-Json -InputObject $graph.Requests[2].Body
        $body.settings.autoUpdateSettings.autoUpdateSupersededAppsState | Should -Be 'enabled'
    }

    It 'keeps legacy handling for an unsupported optional setting and local dates' {
        $app.supersededAppCount = 0
        $settings = @{
            DeadlineTime             = [datetime]::SpecifyKind([datetime]::new(2099, 6, 1, 18, 0, 0), 'Local')
            UseLocalTime             = $true
            AutoUpdateSupersededApps = 'enabled'
            RestartGracePeriod       = 120
        }
        $null = & $command @Options -ID app -Intent available @settings
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET,POST'
        $body = ConvertFrom-Json -InputObject $graph.Requests[2].Body
        $body.settings.installTimeSettings.useLocalTime | Should -BeTrue
        $body.settings.autoUpdateSettings | Should -BeNullOrEmpty
        $body.settings.restartSettings | Should -BeNullOrEmpty
    }
}

Describe 'Assignment time readback' {
    BeforeEach {
        $graph = Reset-GraphTest -Module $module
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'app' })
        $times = [pscustomobject]@{
            useLocalTime     = $false
            startDateTime    = $null
            deadlineDateTime = $null
        }
        $assignment = [pscustomobject]@{
            id       = 'assignment'
            intent   = 'required'
            target   = @{ '@odata.type' = '#microsoft.graph.allDevicesAssignmentTarget' }
            settings = @{ installTimeSettings = $times }
        }
        $graph.Responses.Enqueue([pscustomobject]@{ value = @($assignment) })
    }

    It 'reads a strict <Case> deadline with fractional seconds' -ForEach @(
        @{ Case = 'UTC'; DeviceLocal = $false; Timestamp = '2020-02-29T23:00:00.1234567Z' }
        @{ Case = 'day-crossing offset'; DeviceLocal = $false; Timestamp = '2020-03-01T01:00:00.1234567+02:00' }
        @{ Case = 'device-local'; DeviceLocal = $true; Timestamp = '2020-02-29T23:00:00.1234567Z' }
    ) {
        $times.useLocalTime = $DeviceLocal
        $times.deadlineDateTime = $Timestamp
        $result = Get-IntuneWin32AppAssignment -ID app -StrictGraph
        ($graph.Requests.Method -join ',') | Should -Be 'GET,GET'
        $result.InstallTimeSettings.useLocalTime | Should -Be $DeviceLocal
        $result.InstallTimeSettings.startDateTime | Should -BeNullOrEmpty

        $deadline = $result.InstallTimeSettings.deadlineDateTime
        $culture = [Globalization.CultureInfo]::InvariantCulture
        if ($PSVersionTable.PSVersion.Major -eq 5 -or $PSVersionTable.PSVersion -ge [version]'7.5') {
            $deadline | Should -BeOfType ([string])
            $deadline | Should -BeExactly $Timestamp
            $value = [DateTimeOffset]::Parse($deadline, $culture)
        }
        else {
            $deadline | Should -BeOfType ([datetime])
            $value = [DateTimeOffset]$deadline
        }
        $clock = if ($DeviceLocal) { $value.DateTime } else { $value.UtcDateTime }
        $clock.ToString('yyyy-MM-dd HH:mm:ss.fffffff', $culture) | Should -BeExactly '2020-02-29 23:00:00.1234567'
    }

    It 'preserves the date types returned by the default transport' {
        $times.startDateTime = [datetime]::new(2020, 2, 29, 0, 5, 0, [DateTimeKind]::Utc)
        $times.deadlineDateTime = '2020-03-01T01:00:00.1234567+02:00'
        $result = Get-IntuneWin32AppAssignment -ID app
        $result.InstallTimeSettings.startDateTime | Should -BeOfType ([datetime])
        $result.InstallTimeSettings.startDateTime | Should -Be $times.startDateTime
        $result.InstallTimeSettings.deadlineDateTime | Should -BeOfType ([string])
        $result.InstallTimeSettings.deadlineDateTime | Should -BeExactly $times.deadlineDateTime
    }
}

Describe 'Set-IntuneWin32App optional booleans' {
    BeforeEach {
        $graph = Reset-GraphTest -Module $module
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'app' })
        $graph.Responses.Enqueue([pscustomobject]@{ id = 'app' })
    }

    It 'sends explicit false booleans as JSON in strict mode' {
        $null = Set-IntuneWin32App -ID app -StrictGraph -CompanyPortalFeaturedApp $false -AllowAvailableUninstall $false
        ($graph.Requests.Method -join ',') | Should -Be 'GET,PATCH'
        $graph.Requests[1].Body | Should -Match '"isFeatured"\s*:\s*false'
        $graph.Requests[1].Body | Should -Match '"allowAvailableUninstall"\s*:\s*false'
    }

    It 'leaves an unbound setting out of strict PATCH' {
        $null = Set-IntuneWin32App -ID app -StrictGraph -AllowAvailableUninstall $true
        $graph.Requests[1].Body | Should -Match '"allowAvailableUninstall"\s*:\s*true'
        $graph.Requests[1].Body | Should -Not -Match '"isFeatured"'
    }

    It 'preserves the default omission of false booleans' {
        $null = Set-IntuneWin32App -ID app -Description 'Example' -CompanyPortalFeaturedApp $false -AllowAvailableUninstall $false
        $graph.Requests[1].Body | Should -Not -Match '"isFeatured"|"allowAvailableUninstall"'
    }
}
