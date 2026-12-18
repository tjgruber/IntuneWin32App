function Remove-IntuneWin32AppAssignmentGroup {
    <#
    .SYNOPSIS
        Remove a specific Group based on it's ID from the assignments of a Win32 app.

    .DESCRIPTION
        Remove a specific Group based on it's ID from the assignments of a Win32 app.

    .PARAMETER DisplayName
        Specify the display name for a Win32 application.

    .PARAMETER ID
        Specify the ID for a Win32 application.

    .PARAMETER GroupID
        Specify the ID for a group.

    .PARAMETER StrictGraph
        Stop on authentication errors, failed or incomplete reads, and ambiguous writes.
        For strict removal specify the app by ID.

    .EXAMPLE
        Remove-IntuneWin32AppAssignmentGroup -ID $appId -StrictGraph -GroupID $groupId -WhatIf

    .NOTES
        Author:      Nickolaj Andersen
        Contact:     @NickolajA
        Created:     2023-09-20
        Updated:     2026-12-17

        Version history:
        1.0.0 - (2023-09-20) Function created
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

        [parameter(Mandatory = $true, ParameterSetName = "DisplayName", HelpMessage = "Specify the ID for a group.")]
        [parameter(Mandatory = $true, ParameterSetName = "ID")]
        [ValidateNotNullOrEmpty()]
        [string]$GroupID,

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

        if ($StrictGraph -and -not (Test-GraphResourceId -Id $GroupID)) { throw 'Specify one valid group ID.' }
    }
    Process {
        switch ($PSCmdlet.ParameterSetName) {
            "DisplayName" {
                $Win32MobileApps = Invoke-MSGraphOperation -Get -APIVersion "Beta" -Resource "deviceAppManagement/mobileApps?`$filter=isof('microsoft.graph.win32LobApp')"
                if ($Win32MobileApps -ne $null) {
                    Write-Verbose -Message "Filtering for Win32 apps matching displayName: $($DisplayName)"
                    $Win32MobileApp = $Win32MobileApps | Where-Object { $_.displayName -like $DisplayName }
                    if ($Win32MobileApp -ne $null) {
                        Write-Verbose -Message "Found $($Win32MobileApp.displayName) with ID: $($Win32MobileApp.id)"
                        $Win32AppID = $Win32MobileApp.id
                    }
                    else {
                        Write-Verbose -Message "Query for Win32 app returned an empty result, no apps matching the specified search criteria was found"
                    }
                }
                else {
                    Write-Verbose -Message "Query for Win32 apps returned an empty result, no apps matching type 'win32LobApp' was found in tenant"
                }
            }
            "ID" {
                $Win32AppID = $ID
            }
        }

        # Preserve legacy verbose output unless preview or confirmation is requested.
        $checkAction = $StrictGraph -or $WhatIfPreference -or $ConfirmPreference -in 'Low', 'Medium'
        if ($checkAction -and -not $PSCmdlet.ShouldProcess($Win32AppID, "Remove assignments for group $GroupID")) { return }
        if (-not([string]::IsNullOrEmpty($Win32AppID))) {
            try {
                # Attempt to call Graph and retrieve all assignments for Win32 app
                $Win32AppAssignmentResponse = Invoke-MSGraphOperation -Get -APIVersion "Beta" -Resource "deviceAppManagement/mobileApps/$($Win32AppID)/assignments" -Collection -StrictGraph:$StrictGraph -ErrorAction "Stop"
                if ($StrictGraph) {
                    foreach ($item in $Win32AppAssignmentResponse) { Assert-GraphAssignment -Assignment $item }
                }
                if ($null -ne $Win32AppAssignmentResponse -and ($StrictGraph -or $Win32AppAssignmentResponse.Count -gt 0)) {
                    # Process each assignment for removal
                    foreach ($Win32AppAssignment in $Win32AppAssignmentResponse) {
                        if ($Win32AppAssignment.target.groupId -eq $GroupID) {
                            try {
                                # Remove current assignment
                                Write-Verbose -Message "Attempting to remove Win32 app assignment with ID: $($Win32AppAssignment.id)"
                                $null = Invoke-MSGraphOperation -Delete -StrictGraph:$StrictGraph -APIVersion "Beta" -Resource "deviceAppManagement/mobileApps/$($Win32AppID)/assignments/$($Win32AppAssignment.id)" -ErrorAction "Stop"
                            }
                            catch [System.Exception] {
                                if ($StrictGraph) { throw }
                                Write-Warning -Message "An error occurred while removing assignment ID '$($Win32AppAssignment.id)' for app with ID: $($Win32AppID). Error message: $($_.Exception.Message)"
                            }
                        }
                    }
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