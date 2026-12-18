function Remove-IntuneWin32AppAssignment {
    <#
    .SYNOPSIS
        Remove all assignments for a Win32 app.

    .DESCRIPTION
        This is a bulk operation. Use Remove-IntuneWin32AppAssignmentById for one assignment.
        Calls that omit both AllAssignments and StrictGraph retain the original bulk behavior.

    .PARAMETER DisplayName
        Specify the display name for a Win32 application.

    .PARAMETER ID
        Specify the ID for a Win32 application.

    .PARAMETER AllAssignments
        Explicitly select bulk removal by app ID. Enables strict Graph handling.

    .PARAMETER StrictGraph
        Stop on authentication errors, failed or incomplete reads, and ambiguous writes.
        When specifying this option, also supply ID and AllAssignments.

    .EXAMPLE
        Remove-IntuneWin32AppAssignment -ID $appId -AllAssignments -WhatIf

    .NOTES
        Author:      Nickolaj Andersen
        Contact:     @NickolajA
        Created:     2020-04-29
        Updated:     2026-12-17

        Version history:
        1.0.0 - (2020-04-29) Function created
        1.0.1 - (2021-04-01) Updated token expired message to a warning instead of verbose output
        1.0.2 - (2021-08-31) Updated to use new authentication header
        1.0.3 - (2023-09-04) Updated with Test-AccessToken function
        1.0.4 - (2026-02-04) Fixed issue causing incorrect behavior when empty assignments list is returned (@tjgruber)
        1.0.5 - (2026-12-16) Require explicit bulk scope for strict callers and honor WhatIf.
        1.0.6 - (2026-12-17) Stop before validation and authentication errors can fall through to a request.
    #>

    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [parameter(Mandatory = $true, ParameterSetName = "DisplayName", HelpMessage = "Specify the display name for a Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [string]$DisplayName,

        [parameter(Mandatory = $true, ParameterSetName = "ID", HelpMessage = "Specify the ID for a Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [string]$ID,

        [Parameter(ParameterSetName = 'ID')]
        [switch]$AllAssignments,

        [Parameter()]
        [switch]$StrictGraph
    )
    Begin {
        $ErrorActionPreference = "Stop"

        # Only the legacy signature implies bulk deletion. A false switch in a
        # splatted argument list must never fall back to that signature.
        if ($PSBoundParameters.ContainsKey('StrictGraph') -or $PSBoundParameters.ContainsKey('AllAssignments')) {
            if (-not $AllAssignments) {
                throw 'For bulk removal specify -AllAssignments. For a single assignment use Remove-IntuneWin32AppAssignmentById.'
            }
            $StrictGraph = $true
        }

        # Ensure required authentication header variable exists
        if (-not (Test-AuthenticationState -StrictGraph:$StrictGraph)) {
            Write-Warning -Message "Authentication token was not found, use Connect-MSIntuneGraph before using this function"; break
        }

        if ($StrictGraph -and ($PSCmdlet.ParameterSetName -ne 'ID' -or -not (Test-GraphResourceId -Id $ID))) {
            throw 'Strict removal requires one valid app ID.'
        }
    }
    Process {
        switch ($PSCmdlet.ParameterSetName) {
            "DisplayName" {
                $MobileApps = Invoke-MSGraphOperation -Get -APIVersion "Beta" -Resource "deviceAppManagement/mobileApps"
                if ($MobileApps.Count -ge 1) {
                    $Win32MobileApps = $MobileApps | Where-Object { $_.'@odata.type' -like "#microsoft.graph.win32LobApp" }
                    if ($null -ne $Win32MobileApps -and $Win32MobileApps.Count -gt 0) {
                        $Win32App = $Win32MobileApps | Where-Object { $_.displayName -like $DisplayName }
                        if ($null -ne $Win32App) {
                            Write-Verbose -Message "Detected Win32 app with ID: $($Win32App.id)"
                            $Win32AppID = $Win32App.id
                        }
                        else {
                            Write-Warning -Message "Query for Win32 apps returned empty a result, no apps matching the specified search criteria was found"
                        }
                    }
                    else {
                        Write-Warning -Message "Query for Win32 apps returned empty a result, no apps matching type 'win32LobApp' was found in tenant"
                    }
                }
                else {
                    Write-Warning -Message "Query for mobileApps resources returned empty"
                }
            }
            "ID" {
                $Win32AppID = $ID
            }
        }

        if (-not([string]::IsNullOrEmpty($Win32AppID))) {
            # Preserve legacy verbose output unless preview or confirmation is requested.
            $checkAction = $StrictGraph -or $WhatIfPreference -or $ConfirmPreference -in 'Low', 'Medium'
            if ($checkAction -and -not $PSCmdlet.ShouldProcess($Win32AppID, 'Remove all assignments')) { return }
            try {
                # Attempt to call Graph and retrieve all assignments for Win32 app
                $Win32AppAssignments = @(Invoke-MSGraphOperation -Get -APIVersion "Beta" -Resource "deviceAppManagement/mobileApps/$($Win32AppID)/assignments" -Collection -StrictGraph:$StrictGraph -ErrorAction Stop)
                if ($null -ne $Win32AppAssignments -and $Win32AppAssignments.Count -gt 0) {
                    Write-Verbose -Message "Count of assignments for Win32 app before attempted removal process: $(($Win32AppAssignments | Measure-Object).Count)"

                    if ($StrictGraph) {
                        foreach ($item in $Win32AppAssignments) { Assert-GraphAssignment -Assignment $item }
                    }

                    # Process each assignment for removal
                    foreach ($Win32AppAssignment in $Win32AppAssignments) {
                        Write-Verbose -Message "Attempting to remove Win32 app assignment with ID: $($Win32AppAssignment.id)"

                        try {
                            # Remove current assignment
                            $null = Invoke-MSGraphOperation -Delete -StrictGraph:$StrictGraph -APIVersion "Beta" -Resource "deviceAppManagement/mobileApps/$($Win32AppID)/assignments/$($Win32AppAssignment.id)" -ErrorAction Stop
                        }
                        catch [System.Exception] {
                            if ($StrictGraph) { throw }
                            Write-Warning -Message "An error occurred while deleting Win32 app assignments for app with ID: $($Win32AppID). Error message: $($_.Exception.Message)"
                        }
                    }

                    # Calculate amount of remaining assignments after attempted removal process
                    $Win32AppAssignments = @(Invoke-MSGraphOperation -Get -APIVersion "Beta" -Resource "deviceAppManagement/mobileApps/$($Win32AppID)/assignments" -Collection -StrictGraph:$StrictGraph -ErrorAction Stop)
                    if ($StrictGraph -and $Win32AppAssignments.Count -gt 0) {
                        throw 'Assignments remain after removal. Verify the current state before retrying.'
                    }
                    Write-Verbose -Message "Count of assignments for Win32 app after attempted removal process: $(($Win32AppAssignments | Measure-Object).Count)"
                }
                else {
                    Write-Verbose -Message "Unable to locate any instances for removal, Win32 app does not have any existing assignments"
                }
            }
            catch [System.Exception] {
                if ($StrictGraph) { throw }
                Write-Warning -Message "An error occurred while retrieving Win32 app assignments for app with ID: $($Win32AppID). Error message: $($_.Exception.Message)"
            }
        }
        else {
            Write-Warning -Message "Unable to determine the Win32 app identification for assignment"
        }
    }
}