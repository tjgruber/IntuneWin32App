function Test-IntuneWin32AppAssignment {
    <#
    .SYNOPSIS
        Test the presence of an existing assignment type for a Win32 app.

    .DESCRIPTION
        Test the presence of an existing assignment type for a Win32 app.

    .PARAMETER ID
        Specify the ID of the Win32 app.

    .PARAMETER Target
        Specify the target type of the assignment, AllDevices, AllUsers or Group.

    .PARAMETER GroupID
        Specify the target group ID for a group assignment.

    .PARAMETER GroupMode
        Specify Include or Exclude for a group assignment.

    .PARAMETER Intent
        Specify the intent to check on the target.

    .PARAMETER StrictGraph
        Check the expanded assignments by target, group mode and intent.
        Stop when the existing assignments cannot be read conclusively.

    .NOTES
        Author:      Nickolaj Andersen
        Contact:     @NickolajA
        Created:     2020-09-21
        Updated:     2026-12-16

        Version history:
        1.0.0 - (2020-09-21) Function created
        1.0.1 - (2026-12-16) Added opt-in duplicate checks on expanded Graph results.
    #>

    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [parameter(Mandatory = $true, HelpMessage = "Specify the ID of the Win32 app.")]
        [ValidateNotNullOrEmpty()]
        [string]$ID,

        [parameter(Mandatory = $false, HelpMessage = "Specify the target type of the assignment, AllDevices, AllUsers or Group.")]
        [ValidateNotNullOrEmpty()]
        [ValidateSet("AllDevices", "AllUsers", "Group")]
        [string]$Target,

        [Parameter()]
        [string]$GroupID,

        [Parameter()]
        [ValidateSet('Include', 'Exclude')]
        [string]$GroupMode,

        [Parameter()]
        [ValidateSet('required', 'available', 'uninstall')]
        [string]$Intent,

        [Parameter()]
        [switch]$StrictGraph
    )
    Process {
        # Handle initial value for duplicate assignment
        $DuplicateAssignmentDetected = $false

        try {
            Write-Verbose -Message "Retrieving any existing Win32 app assignments to validate existing assignments for duplicate resources"
            $requestParams = @{
                APIVersion  = 'Beta'
                Resource    = "deviceAppManagement/mobileApps/$ID/assignments"
                StrictGraph = $StrictGraph
                ErrorAction = 'Stop'
            }
            $Win32AppAssignments = Invoke-MSGraphOperation -Get -Collection @requestParams
            if ($StrictGraph) {
                if (-not $Target -or -not $Intent) {
                    throw 'Strict duplicate checks require a target and intent.'
                }
                $TargetType = switch ($Target) {
                    'AllDevices' { '#microsoft.graph.allDevicesAssignmentTarget' }
                    'AllUsers' { '#microsoft.graph.allLicensedUsersAssignmentTarget' }
                    'Group' {
                        if (-not $GroupMode -or -not (Test-GraphResourceId -Id $GroupID)) {
                            throw 'Strict group duplicate checks require GroupMode and GroupID.'
                        }
                        if ($GroupMode -eq 'Include') { '#microsoft.graph.groupAssignmentTarget' }
                        else { '#microsoft.graph.exclusionGroupAssignmentTarget' }
                    }
                }

                # Invoke-MSGraphOperation already expands each page into assignment objects.
                foreach ($assignment in $Win32AppAssignments) {
                    Assert-GraphAssignment -Assignment $assignment
                    if ($assignment.target.'@odata.type' -ne $TargetType -or $assignment.intent -ne $Intent) { continue }
                    if ($Target -eq 'Group' -and $assignment.target.groupId -ne $GroupID) { continue }

                    Write-Warning -Message "Assignment '$($assignment.id)' already exists for this target and intent '$Intent'."
                    $DuplicateAssignmentDetected = $true
                }
                return $DuplicateAssignmentDetected
            }

            # Retain the original envelope-based check for callers using legacy behavior.
            $Win32AppAssignmentsCount = ($Win32AppAssignments.value | Measure-Object).Count
            if ($Win32AppAssignmentsCount -ge 1) {
                Write-Verbose -Message "Detected count of '$($Win32AppAssignmentsCount)' existing assignments, processing each item for validation"

                # Define target types for AllDevices and AllUsers
                switch ($Target) {
                    "AllDevices" {
                        $TargetType = "allDevicesAssignmentTarget"
                    }
                    "AllUsers" {
                        $TargetType = "allLicensedUsersAssignmentTarget"
                    }
                }

                # Validate existing target types
                switch ($Target) {
                    "Group" {
                        foreach ($Win32AppAssignment in $Win32AppAssignments.value) {
                            if ($Win32AppAssignment.target.'@odata.type' -eq "#microsoft.graph.groupAssignmentTarget") {
                                if ($Win32AppAssignment.target.groupId -like $GroupID) {
                                    Write-Warning -Message "Win32 app assignment with id '$($Win32AppAssignment.id)' of target type '$($Target)' and GroupID '$($Win32AppAssignment.target.groupId)' already exists, duplicate assignments of this type is not permitted"
                                    $DuplicateAssignmentDetected = $true
                                }
                            }
                        }
                    }
                    default {
                        foreach ($Win32AppAssignment in $Win32AppAssignments.value) {
                            if ($Win32AppAssignment.target.'@odata.type' -match $TargetType) {
                                Write-Warning -Message "Win32 app assignment with id '$($Win32AppAssignment.id)' of target type '$($Target)' already exists, duplicate assignments of this type is not permitted"
                                $DuplicateAssignmentDetected = $true
                            }
                        }
                    }
                }
            }
            else {
                Write-Verbose -Message "Detected count of '$($Win32AppAssignmentsCount)', skipping assignment validation for existence of target type: $($Target)"
            }

            # Handle return value
            if ($DuplicateAssignmentDetected -eq $true) {
                return $true
            }
            else {
                return $false
            }
        }
        catch [System.Exception] {
            if ($StrictGraph) { throw }
            Write-Warning -Message "Failed to validate if Win32 app already has an existing assignment target type of '$($Target)'"
        }
    }
}