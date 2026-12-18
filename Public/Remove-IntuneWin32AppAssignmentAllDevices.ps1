function Remove-IntuneWin32AppAssignmentAllDevices {
    <#
    .SYNOPSIS
        Remove an 'All Devices' assignment from a Win32 app.

    .DESCRIPTION
        Remove an 'All Devices' assignment from a Win32 app. This will remove the 'All Devices' assignment 
        regardless of the intent (required, available, or uninstall). Since 'All Devices' can only be 
        assigned once across all intents, this function will find and remove whichever intent is currently configured.

    .PARAMETER DisplayName
        Specify the display name for a Win32 application.

    .PARAMETER ID
        Specify the ID for a Win32 application.

    .PARAMETER StrictGraph
        Stop on authentication errors, failed or incomplete reads, and ambiguous writes.
        For strict removal specify the app by ID.

    .EXAMPLE
        Remove-IntuneWin32AppAssignmentAllDevices -ID $appId -StrictGraph -WhatIf

    .NOTES
        Author:      Nickolaj Andersen
        Contact:     @NickolajA
        Created:     2025-12-07
        Updated:     2026-12-17

        Version history:
        1.0.0 - (2025-12-07) Function created
        1.0.1 - (2026-12-16) Add opt-in strict Graph handling and assignment validation.
        1.0.2 - (2026-12-17) Stop before validation and authentication errors can fall through to a request.
    #>

    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [parameter(Mandatory = $true, ParameterSetName = "DisplayName", HelpMessage = "Specify the display name for a Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [string]$DisplayName,

        [parameter(Mandatory = $true, ParameterSetName = "ID", HelpMessage = "Specify the ID for a Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [string]$ID,

        [Parameter()]
        [switch]$StrictGraph
    )
    Begin {
        $ErrorActionPreference = "Stop"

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
                    if ($null -ne $Win32MobileApps -and ($StrictGraph -or $Win32MobileApps.Count -gt 0)) {
                        $Win32App = $Win32MobileApps | Where-Object { $_.displayName -like $DisplayName }
                        if ($null -ne $Win32App) {
                            Write-Verbose -Message "Detected Win32 app with ID: $($Win32App.id)"
                            $Win32AppID = $Win32App.id
                        }
                        else {
                            Write-Verbose -Message "Query for Win32 apps returned empty a result, no apps matching the specified search criteria was found"
                        }
                    }
                    else {
                        Write-Verbose -Message "Query for Win32 apps returned empty a result, no apps matching type 'win32LobApp' was found in tenant"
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

        # Preserve legacy verbose output unless preview or confirmation is requested.
        $checkAction = $StrictGraph -or $WhatIfPreference -or $ConfirmPreference -in 'Low', 'Medium'
        if ($checkAction -and -not $PSCmdlet.ShouldProcess($Win32AppID, "Remove All Devices assignments")) { return }
        if (-not([string]::IsNullOrEmpty($Win32AppID))) {
            try {
                # Attempt to call Graph and retrieve all assignments for Win32 app
                $Win32AppAssignmentResponse = Invoke-MSGraphOperation -Get -APIVersion "Beta" -Resource "deviceAppManagement/mobileApps/$($Win32AppID)/assignments" -Collection -StrictGraph:$StrictGraph -ErrorAction Stop
                if ($StrictGraph) {
                    foreach ($item in $Win32AppAssignmentResponse) { Assert-GraphAssignment -Assignment $item }
                }
                if ($null -ne $Win32AppAssignmentResponse -and ($StrictGraph -or $Win32AppAssignmentResponse.Count -gt 0)) {
                    # Filter for 'All Devices' assignments only
                    $AllDevicesAssignments = $Win32AppAssignmentResponse | Where-Object { $_.target.'@odata.type' -eq "#microsoft.graph.allDevicesAssignmentTarget" }
                    
                    if ($null -ne $AllDevicesAssignments -and ($StrictGraph -or $AllDevicesAssignments.Count -gt 0)) {
                        Write-Verbose -Message "Found $($AllDevicesAssignments.Count) 'All Devices' assignment(s) for removal"
                        
                        # Process each 'All Devices' assignment for removal
                        foreach ($Assignment in $AllDevicesAssignments) {
                            # Determine the intent of the assignment for informative output
                            $AssignmentIntent = $Assignment.intent
                            Write-Verbose -Message "Attempting to remove 'All Devices' assignment with intent '$($AssignmentIntent)' and ID: $($Assignment.id)"
                            
                            try {
                                # Remove current 'All Devices' assignment
                                $null = Invoke-MSGraphOperation -Delete -StrictGraph:$StrictGraph -APIVersion "Beta" -Resource "deviceAppManagement/mobileApps/$($Win32AppID)/assignments/$($Assignment.id)" -ErrorAction Stop
                                Write-Verbose -Message "Successfully removed 'All Devices' assignment with intent '$($AssignmentIntent)' and ID: $($Assignment.id)"
                            }
                            catch [System.Exception] {
                                if ($StrictGraph) { throw }
                                Write-Warning -Message "An error occurred while removing 'All Devices' assignment with intent '$($AssignmentIntent)' and ID '$($Assignment.id)'. Error message: $($_.Exception.Message)"
                            }
                        }
                    }
                    else {
                        Write-Verbose -Message "No 'All Devices' assignments found for Win32 app with ID: $($Win32AppID)"
                    }
                }
                else {
                    Write-Verbose -Message "Win32 app does not have any existing assignments"
                }
            }
            catch [System.Exception] {
                if ($StrictGraph) { throw }
                Write-Warning -Message "An error occurred while retrieving Win32 app assignments for app with ID: $($Win32AppID). Error message: $($_.Exception.Message)"
            }
        }
        else {
            Write-Warning -Message "Unable to determine the Win32 app identification for assignment removal"
        }
    }
}