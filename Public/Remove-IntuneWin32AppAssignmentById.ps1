function Remove-IntuneWin32AppAssignmentById {
    <#
    .SYNOPSIS
        Remove exactly one Win32 app assignment.

    .DESCRIPTION
        Send a targeted DELETE using the app and assignment IDs from a strict
        assignment read. Both IDs are required. This command always uses strict
        Graph handling and has no group-wide or bulk removal mode.

    .PARAMETER AppID
        Specify the ID of the app that owns the assignment.

    .PARAMETER AssignmentID
        Specify the assignment's own ID from Get-IntuneWin32AppAssignment -StrictGraph.

    .EXAMPLE
        Remove-IntuneWin32AppAssignmentById -AppID $assignment.AppID -AssignmentID $assignment.AssignmentID -WhatIf

    .NOTES
        Author:      Timothy Gruber
        Created:     2026-12-16
        Updated:     2026-12-16

        Version history:
        1.0.0 - (2026-12-16) Added exact assignment removal with strict Graph handling.
    #>

    [CmdletBinding(SupportsShouldProcess = $true, PositionalBinding = $false)]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$AppID,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$AssignmentID
    )

    $ErrorActionPreference = 'Stop'
    if (-not (Test-GraphResourceId -Id $AppID) -or -not (Test-GraphResourceId -Id $AssignmentID)) {
        throw 'Specify one valid app ID and one valid assignment ID.'
    }
    if ($PSCmdlet.ShouldProcess("App $AppID, assignment $AssignmentID", 'Remove assignment')) {
        $resource = "deviceAppManagement/mobileApps/$AppID/assignments/$AssignmentID"
        $null = Invoke-MSGraphOperation -Delete -APIVersion 'Beta' -Resource $resource -StrictGraph
    }
}
