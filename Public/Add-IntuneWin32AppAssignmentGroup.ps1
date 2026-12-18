function Add-IntuneWin32AppAssignmentGroup {
    <#
    .SYNOPSIS
        Add a group based assignment to a Win32 app.

    .DESCRIPTION
        Add a group based assignment to a Win32 app.

    .PARAMETER Include
        Specify the Group Mode of the assignment to be Include for the Win32 app.

    .PARAMETER Exclude
        Specify the Group Mode of the assignment to be Exclude for the Win32 app.

    .PARAMETER ID
        Specify the ID for a Win32 application.

    .PARAMETER GroupID
        Specify the ID for an Azure AD group.

    .PARAMETER Intent
        Specify the intent of the assignment, either required, available or uninstall.

    .PARAMETER Notification
        Specify the notification setting for the assignment of the Win32 app.

    .PARAMETER AvailableTime
        Specify a date time object for the availability of the assignment.

    .PARAMETER DeadlineTime
        Specify a date time object for the deadline of the assignment.
        StrictGraph sends the absolute deadline even if it has passed, so a change
        to unrelated settings does not require moving an existing deadline.

    .PARAMETER UseLocalTime
        Use device-local time when true, or UTC when false. In strict mode supply
        AvailableTime or DeadlineTime with this option. Device-local dates must be
        DateTime values with Kind Unspecified to preserve the intended clock time.

    .PARAMETER DeliveryOptimizationPriority
        Specify to download content in the background using default value of 'notConfigured', or set to download in foreground using 'foreground'.

    .PARAMETER AutoUpdateSupersededApps
        Specify the automatic update behavior for superseded apps. In strict mode
        the intent must be available and the app must supersede another app.

    .PARAMETER EnableRestartGracePeriod
        Enable a restart grace period. In strict mode, enable this option before
        supplying a grace period, countdown or snooze duration.

    .PARAMETER RestartGracePeriod
        Specify the device restart grace period in minutes.

    .PARAMETER RestartCountDownDisplay
        Specify a count in minutes when the restart count down display box is shown.

    .PARAMETER RestartNotificationSnooze
        Specify a count in minutes for snoozing the restart notification, if not specified the snooze functionality is now allowed.

    .PARAMETER FilterName
        Specify the name of an existing filter. StrictGraph requires exactly
        one literal, case-insensitive match across all pages.

    .PARAMETER FilterMode
        Specify Include or Exclude. Required with FilterID or strict FilterName. Legacy FilterName defaults to Include.

    .PARAMETER FilterID
        Supply a resolved filter ID for a group inclusion. This enables StrictGraph,
        skips the filter name lookup and cannot be combined with FilterName.

    .PARAMETER StrictGraph
        Stop on failed or incomplete requests. Check the group ID, group mode and
        intent for duplicates before writing. Read back the assignment before
        retrying a write with an unknown outcome.

    .EXAMPLE
        Add-IntuneWin32AppAssignmentGroup -Include -ID $app.id -GroupID $group.id -Intent required -FilterID $filter.id -FilterMode Include

    .NOTES
        Author:      Nickolaj Andersen
        Contact:     @NickolajA
        Created:     2020-09-20
        Updated:     2026-12-17

        Version history:
        1.0.0 - (2020-09-20) Function created
        1.0.1 - (2021-04-01) Fixed a warning message text that was referencing an incorrect variable
        1.0.2 - (2021-04-01) Updated token expired message to a warning instead of verbose output
        1.0.3 - (2021-08-31) Updated to use new authentication header
        1.0.4 - (2023-09-04) Updated with Test-AccessToken function
        1.0.5 - (2023-09-20) Updated with FilterName and FilterMode parameters
        1.0.6 - (2026-01-18) Added AutoUpdateSupersededApps parameter for automatic supersedence updates
        1.0.7 - (2026-12-16) Added FilterID and opt-in strict request and duplicate checks.
        1.0.8 - (2026-12-17) Validate strict assignment settings and device-local times before writing.
    #>

    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [parameter(Mandatory = $true, ParameterSetName = "GroupInclude", HelpMessage = "Specify the Group Mode of the assignment to be Include for the Win32 app.")]
        [switch]$Include,

        [parameter(Mandatory = $true, ParameterSetName = "GroupExclude", HelpMessage = "Specify the Group Mode of the assignment to be Exclude for the Win32 app..")]
        [switch]$Exclude,

        [parameter(Mandatory = $true, ParameterSetName = "GroupInclude", HelpMessage = "Specify the ID for a Win32 application.")]
        [parameter(Mandatory = $true, ParameterSetName = "GroupExclude")]
        [ValidateNotNullOrEmpty()]
        [string]$ID,

        [parameter(Mandatory = $true, ParameterSetName = "GroupInclude", HelpMessage = "Specify the ID for an Azure AD group.")]
        [parameter(Mandatory = $true, ParameterSetName = "GroupExclude")]
        [ValidateNotNullOrEmpty()]
        [string]$GroupID,

        [parameter(Mandatory = $true, ParameterSetName = "GroupInclude", HelpMessage = "Specify the intent of the assignment, either required, available or uninstall.")]
        [parameter(Mandatory = $true, ParameterSetName = "GroupExclude")]
        [ValidateNotNullOrEmpty()]
        [ValidateSet("required", "available", "uninstall")]
        [string]$Intent,

        [parameter(Mandatory = $false, ParameterSetName = "GroupInclude", HelpMessage = "Specify the notification setting for the assignment of the Win32 app.")]
        [ValidateNotNullOrEmpty()]
        [ValidateSet("showAll", "showReboot", "hideAll")]
        [string]$Notification = "showAll",

        [parameter(Mandatory = $false, ParameterSetName = "GroupInclude", HelpMessage = "Specify a date time object for the availability of the assignment.")]
        [ValidateNotNullOrEmpty()]
        [datetime]$AvailableTime,

        [parameter(Mandatory = $false, ParameterSetName = "GroupInclude", HelpMessage = "Specify a date time object for the deadline of the assignment.")]
        [ValidateNotNullOrEmpty()]
        [datetime]$DeadlineTime,

        [parameter(Mandatory = $false, ParameterSetName = "GroupInclude", HelpMessage = "Specify to use either UTC of device local time for the assignment, set to 'True' for device local time and 'False' for UTC.")]
        [ValidateNotNullOrEmpty()]
        [bool]$UseLocalTime = $false,

        [parameter(Mandatory = $false, ParameterSetName = "GroupInclude", HelpMessage = "Specify to download content in the background using default value of 'notConfigured', or set to download in foreground using 'foreground'.")]
        [ValidateNotNullOrEmpty()]
        [ValidateSet("notConfigured", "foreground")]
        [string]$DeliveryOptimizationPriority = "notConfigured",

        [parameter(Mandatory = $false, ParameterSetName = "GroupInclude", HelpMessage = "Specify to automatically update superseded app using default value of 'notConfigured'.")]
        [ValidateNotNullOrEmpty()]
        [ValidateSet("notConfigured", "enabled", "unknownFutureValue")]
        [string]$AutoUpdateSupersededApps = "notConfigured",

        [parameter(Mandatory = $false, ParameterSetName = "GroupInclude", HelpMessage = "Specify whether Restart Grace Period functionality for this assignment should be configured, additional parameter input using at least RestartGracePeriod and RestartCountDownDisplay is required.")]
        [ValidateNotNullOrEmpty()]
        [bool]$EnableRestartGracePeriod = $false,

        [parameter(Mandatory = $false, ParameterSetName = "GroupInclude", HelpMessage = "Specify the device restart grace period in minutes.")]
        [ValidateNotNullOrEmpty()]
        [ValidateRange(1, 20160)]
        [int]$RestartGracePeriod = 1440,

        [parameter(Mandatory = $false, ParameterSetName = "GroupInclude", HelpMessage = "Specify a count in minutes when the restart count down display box is shown.")]
        [ValidateNotNullOrEmpty()]
        [ValidateRange(1, 240)]
        [int]$RestartCountDownDisplay = 15,

        [parameter(Mandatory = $false, ParameterSetName = "GroupInclude", HelpMessage = "Specify a count in minutes for snoozing the restart notification, if not specified the snooze functionality is now allowed.")]
        [ValidateNotNullOrEmpty()]
        [ValidateRange(1, 712)]
        [int]$RestartNotificationSnooze = 240,

        [parameter(Mandatory = $false, ParameterSetName = "GroupInclude", HelpMessage = "Specify the name of an existing Filter.")]
        [ValidateNotNullOrEmpty()]
        [string]$FilterName,

        [parameter(Mandatory = $false, ParameterSetName = "GroupInclude", HelpMessage = "Specify the filter mode of the specified Filter, e.g. Include or Exclude.")]
        [ValidateSet("Include", "Exclude")]
        [string]$FilterMode,

        [Parameter(ParameterSetName = 'GroupInclude')]
        [ValidateNotNullOrEmpty()]
        [string]$FilterID,

        [Parameter()]
        [switch]$StrictGraph
    )
    Begin {
        if ($StrictGraph -or $PSBoundParameters.ContainsKey('FilterID')) {
            $ErrorActionPreference = 'Stop'
            $StrictGraph = $true
        }
        if ($PSBoundParameters.ContainsKey('FilterID')) {
            if ($PSBoundParameters.ContainsKey('FilterName')) {
                throw 'Specify either FilterID or FilterName.'
            }
            if (-not $FilterMode -or -not (Test-GraphResourceId -Id $FilterID)) {
                throw 'A valid FilterID and a FilterMode of Include or Exclude are required together.'
            }
        }
        if ($StrictGraph) {
            if (-not $Include -and -not $Exclude) {
                throw 'Specify Include or Exclude.'
            }
            if (-not (Test-GraphResourceId -Id $ID) -or -not (Test-GraphResourceId -Id $GroupID)) {
                throw 'Specify valid app and group IDs.'
            }
            if ($FilterName -and -not $FilterMode) { throw 'Strict filter lookup requires FilterMode.' }
            if ($FilterMode -and -not $FilterName -and -not $FilterID) {
                throw 'FilterMode requires FilterName or FilterID.'
            }
        }

        # Ensure required authentication header variable exists
        if (-not (Test-AuthenticationState -StrictGraph:$StrictGraph)) {
            Write-Warning -Message "Authentication token was not found, use Connect-MSIntuneGraph before using this function"; break
        }

        # Set script variable for error action preference
        $ErrorActionPreference = "Stop"

        # Validate that AutoUpdateSupersededApps is only allowed with Intent equals available
        if ($PSBoundParameters["AutoUpdateSupersededApps"]) {
            if ($PSBoundParameters["Intent"] -ne "available") {
                if ($StrictGraph) { throw 'AutoUpdateSupersededApps requires the available intent.' }
                Write-Warning -Message "Validation failed for parameter input, AutoUpdateSupersededApps is only allowed with Intent equals available."; break
            }
        }

        if ($StrictGraph) {
            Assert-GraphAssignmentParameters -Parameters $PSBoundParameters
        }

        # PowerShell binds offset timestamps as local DateTime values.
        # In UTC mode, recover the instant before comparing or serializing it.
        if ($StrictGraph -and -not $UseLocalTime) {
            if ($AvailableTime.Kind -eq [DateTimeKind]::Local) { $AvailableTime = $AvailableTime.ToUniversalTime() }
            if ($DeadlineTime.Kind -eq [DateTimeKind]::Local) { $DeadlineTime = $DeadlineTime.ToUniversalTime() }
        }
        if ($StrictGraph -and $PSBoundParameters.ContainsKey('AvailableTime') -and
            $PSBoundParameters.ContainsKey('DeadlineTime') -and $DeadlineTime -lt $AvailableTime) {
            throw 'DeadlineTime cannot precede AvailableTime.'
        }

        # Validate that Available parameter input datetime object is in the past if the Deadline parameter is not passed on the command line
        if ($PSBoundParameters["AvailableTime"]) {
            if (-not($PSBoundParameters["DeadlineTime"])) {
                $now = if ($StrictGraph -and -not $UseLocalTime) { [DateTime]::UtcNow } else { Get-Date }
                if ($AvailableTime -gt $now.AddDays(-1)) {
                    if ($StrictGraph) { throw 'AvailableTime must be at least one day in the past when DeadlineTime is omitted.' }
                    Write-Warning -Message "Validation failed for parameter input, available date time needs to be before the current used 'as soon as possible' deadline date and time, with a offset of 1 day"; break
                }
            }
        }

        # Strict callers can preserve an existing absolute deadline on a replacement.
        if (-not $StrictGraph -and $PSBoundParameters["DeadlineTime"]) {
            if (-not($PSBoundParameters["AvailableTime"])) {
                if ($DeadlineTime -lt (Get-Date)) {
                    Write-Warning -Message "Validation failed for parameter input, deadline date time needs to be after the current used 'as soon as possible' available date and time"; break
                }
            }
        }

        # Output warning message that additional required parameters for restart grace period was not specified and default values will be used
        if ($PSBoundParameters["EnableRestartGracePeriod"]) {
            if (-not($PSBoundParameters["RestartGracePeriod"])) {
                Write-Warning -Message "EnableRestartGracePeriod parameter was specified but required parameter RestartGracePeriod was not, using default value of: $($RestartGracePeriod)"
            }

            if (-not($PSBoundParameters["RestartCountDownDisplay"])) {
                Write-Warning -Message "EnableRestartGracePeriod parameter was specified but required parameter RestartCountDownDisplay was not, using default value of: $($RestartCountDownDisplay)"
            }
        }

        # Disable RestartNotificationSnooze functionality and set object to null if not passed on command line
        if (-not($PSBoundParameters["RestartNotificationSnooze"])) {
            [System.Object]$RestartNotificationSnooze = $null
            Write-Verbose -Message "RestartNotificationSnooze parameter was not specified, which means 'Allow user to snooze the restart notification' functionality will be disabled for this assignment"
        }

        # Output warning message that additional required parameters for filter assignment configuration is required
        if ($PSBoundParameters["FilterMode"] -and -not $FilterID) {
            if (-not($PSBoundParameters["FilterName"])) {
                Write-Warning -Message "FilterMode parameter was specified but required parameter FilterName was not, please specify a Filter name to use for this assignment"
            }
        }

        # Output verbose message that default value for FilterMode will be used if FilterName is passed on the command line, but FilterMode is not
        if ($PSBoundParameters["FilterName"]) {
            if (-not($PSBoundParameters["FilterMode"])) {
                Write-Verbose -Message "FilterMode parameter was not specified, using default value of: Include"
                $FilterMode = "Include"
            }
        }
    }
    Process {
        $AssignmentFilter = $null
        if ($FilterID) {
            $AssignmentFilter = @{ id = $FilterID }
            $FilterMode = $FilterMode.ToLowerInvariant()
        }
        elseif ($StrictGraph -and $FilterName) {
            $AssignmentFilter = Resolve-IntuneAssignmentFilter -FilterName $FilterName
            $FilterMode = $FilterMode.ToLowerInvariant()
        }
        elseif ($PSBoundParameters["FilterName"]) {
            # Ensure Filter mode is lowercase
            $FilterMode = $FilterMode.ToLower()

            # Ensure a Filter exist by given name from parameter input
            Write-Verbose -Message "Querying for specified Filter: $($FilterName)"
            $AssignmentFilters = Invoke-MSGraphOperation -Get -APIVersion "Beta" -Resource "deviceManagement/assignmentFilters" -Verbose
            if ($null -ne $AssignmentFilters) {
                $AssignmentFilter = $AssignmentFilters | Where-Object { $_.displayName -like $FilterName }
                if ($null -ne $AssignmentFilter) {
                    Write-Verbose -Message "Found Filter with display name '$($AssignmentFilter.displayName)' and id: $($AssignmentFilter.id)"
                }
                else {
                    Write-Warning -Message "Could not find Filter with display name: '$($FilterName)'"
                }
            }
        }

        # Retrieve Win32 app by ID from parameter input
        Write-Verbose -Message "Querying for Win32 app using ID: $($ID)"
        $Win32App = Get-GraphWin32App -ID $ID -StrictGraph:$StrictGraph
        if ($null -ne $Win32App) {
            $Win32AppID = $Win32App.id

            # Construct target assignment body
            switch ($PSCmdlet.ParameterSetName) {
                "GroupInclude" {
                    $GroupMode = 'Include'
                    $DataType = "#microsoft.graph.groupAssignmentTarget"
                }
                "GroupExclude" {
                    $GroupMode = 'Exclude'
                    $DataType = "#microsoft.graph.exclusionGroupAssignmentTarget"
                }
            }
            $TargetAssignment = @{
                "@odata.type" = $DataType
                "deviceAndAppManagementAssignmentFilterId" = if ($null -ne $AssignmentFilter) { $AssignmentFilter.id } else { $null }
                "deviceAndAppManagementAssignmentFilterType" = if ($null -ne $AssignmentFilter) { $FilterMode } else { "none" }
                "groupId" = $GroupID
            }

            # Construct table for Win32 app assignment body
            $Win32AppAssignmentBody = [ordered]@{
                "@odata.type" = "#microsoft.graph.mobileAppAssignment"
                "intent" = $Intent
                "source" = "direct"
                "target" = $TargetAssignment
            }
            switch ($PSCmdlet.ParameterSetName) {
                "GroupInclude" {
                    $SettingsTable = @{
                        "@odata.type" = "#microsoft.graph.win32LobAppAssignmentSettings"
                        "notifications" = $Notification
                        "restartSettings" = $null
                        "deliveryOptimizationPriority" = $DeliveryOptimizationPriority
                        "installTimeSettings" = $null
                    }
                    $Win32AppAssignmentBody.Add("settings", $SettingsTable)
                }
                "GroupExclude" {
                    $Win32AppAssignmentBody.Add("settings", $null)
                }
            }

            if ($StrictGraph -and $PSBoundParameters.ContainsKey('AutoUpdateSupersededApps')) {
                $count = $Win32App.supersededAppCount
                if (($count -isnot [int] -and $count -isnot [long]) -or $count -le 0) {
                    throw 'AutoUpdateSupersededApps requires an app that supersedes another app.'
                }
            }

            # Amend autoUpdateSettings property if Intent equals available and the app supersedes another app
            if (($Include -or -not $StrictGraph) -and ($Intent -eq "available") -and ($Win32App.supersededAppCount -gt 0)) {
                $Win32AppAssignmentBody.settings.autoUpdateSettings = @{
                    "autoUpdateSupersededAppsState" = $AutoUpdateSupersededApps
                }
            }

            # Amend installTimeSettings property if Available parameter is specified
            if (($PSBoundParameters["AvailableTime"]) -and (-not($PSBoundParameters["DeadlineTime"]))) {
                $Win32AppAssignmentBody.settings.installTimeSettings = @{
                    "useLocalTime" = $UseLocalTime
                    "startDateTime" = (ConvertTo-JSONDate -InputObject $AvailableTime -PreservePrecision:$StrictGraph)
                    "deadlineDateTime" = $null
                }
            }

            # Amend installTimeSettings property if Deadline parameter is specified
            if (($PSBoundParameters["DeadlineTime"]) -and (-not($PSBoundParameters["AvailableTime"]))) {
                $Win32AppAssignmentBody.settings.installTimeSettings = @{
                    "useLocalTime" = $UseLocalTime
                    "startDateTime" = $null
                    "deadlineDateTime" = (ConvertTo-JSONDate -InputObject $DeadlineTime -PreservePrecision:$StrictGraph)
                }
            }

            # Amend installTimeSettings property if Available and Deadline parameter is specified
            if (($PSBoundParameters["AvailableTime"]) -and ($PSBoundParameters["DeadlineTime"])) {
                $Win32AppAssignmentBody.settings.installTimeSettings = @{
                    "useLocalTime" = $UseLocalTime
                    "startDateTime" = (ConvertTo-JSONDate -InputObject $AvailableTime -PreservePrecision:$StrictGraph)
                    "deadlineDateTime" = (ConvertTo-JSONDate -InputObject $DeadlineTime -PreservePrecision:$StrictGraph)
                }
            }

            # Amend restartSettings if app restart behavior is set to baseOnReturnCode and EnableRestartGracePeriod is set to True
            if ($EnableRestartGracePeriod -eq $true) {
                if ($Win32App.installExperience.deviceRestartBehavior -like "basedOnReturnCode") {
                    Write-Verbose -Message "Detected that Win32 app was configured for restart settings, adding parameter inputs to request"

                    $Win32AppAssignmentBody.settings.restartSettings = @{
                        "gracePeriodInMinutes" = $RestartGracePeriod
                        "countdownDisplayBeforeRestartInMinutes" = $RestartCountDownDisplay
                        "restartNotificationSnoozeDurationInMinutes" = $RestartNotificationSnooze
                    }
                }
                else {
                    if ($StrictGraph) { throw 'Restart grace period requires the basedOnReturnCode restart behavior.' }
                    Write-Warning -Message "Win32 app was not configured for restart settings, ensure restart behavior is configured with 'Based on return code'"
                }
            }

            $duplicateParams = @{
                ID          = $Win32AppID
                Target      = 'Group'
                GroupID     = $GroupID
                GroupMode   = $GroupMode
                Intent      = $Intent
                StrictGraph = $StrictGraph
            }
            $DuplicateAssignment = Test-IntuneWin32AppAssignment @duplicateParams
            if ($DuplicateAssignment -eq $false) {
                # Preserve legacy verbose output unless preview or confirmation is requested.
                $checkAction = $StrictGraph -or $WhatIfPreference -or $ConfirmPreference -in 'Low', 'Medium'
                if ($checkAction -and -not $PSCmdlet.ShouldProcess($Win32AppID, "Assign $Intent ($GroupMode group $GroupID)")) { return }
                try {
                    $requestParams = @{
                        APIVersion  = 'Beta'
                        Resource    = "deviceAppManagement/mobileApps/$Win32AppID/assignments"
                        Body        = ConvertTo-Json -InputObject $Win32AppAssignmentBody -Depth 5
                        StrictGraph = $StrictGraph
                        ErrorAction = 'Stop'
                    }
                    $Win32AppAssignmentResponse = Invoke-MSGraphOperation -Post -RequireId @requestParams
                    if ($StrictGraph) {
                        Assert-GraphAssignmentResponse -Response $Win32AppAssignmentResponse -Requested $Win32AppAssignmentBody
                    }
                    if ($Win32AppAssignmentResponse.id) {
                        Write-Verbose -Message "Successfully created Win32 app assignment with ID: $($Win32AppAssignmentResponse.id)"
                        Write-Output -InputObject $Win32AppAssignmentResponse
                    }
                }
                catch [System.Exception] {
                    if ($StrictGraph) { throw }
                    Write-Warning -Message "An error occurred while creating a Win32 app assignment. Error message: $($_.Exception.Message)"
                }
            }
        }
        else {
            Write-Warning -Message "Query for Win32 app returned an empty result, no apps matching the specified search criteria with ID '$($ID)' was found"
        }
    }
}