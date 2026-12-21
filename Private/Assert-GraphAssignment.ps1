function Assert-GraphAssignment {
    # An incomplete identity cannot be safely matched, skipped or removed.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Assignment,

        [switch]$TargetOnly
    )

    $type = $Assignment.target.'@odata.type'
    $groupTypes = '#microsoft.graph.groupAssignmentTarget', '#microsoft.graph.exclusionGroupAssignmentTarget'
    $otherTypes = '#microsoft.graph.allDevicesAssignmentTarget', '#microsoft.graph.allLicensedUsersAssignmentTarget'
    if ($Assignment.target -is [array] -or $type -isnot [string] -or $type -notin ($groupTypes + $otherTypes)) {
        throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid -Method GET -Detail 'Assignment without a valid target type.')
    }
    if ($type -in $groupTypes -and -not (Test-GraphResourceId -Id $Assignment.target.groupId)) {
        throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid -Method GET -Detail 'Group assignment without a valid group ID.')
    }
    if ($type -in $otherTypes -and $null -ne $Assignment.target.groupId) {
        throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid -Method GET -Detail 'Unexpected group ID on a non-group target.')
    }

    # Default assignment changes check target identity. Strict callers also need intent and filter data.
    if ($TargetOnly) { return }
    if ($Assignment.intent -isnot [string] -or $Assignment.intent -notin 'required', 'available', 'uninstall') {
        throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid -Method GET -Detail 'Assignment without a valid intent.')
    }

    # A partially returned filter cannot establish the assignment's audience.
    $mode = $Assignment.target.deviceAndAppManagementAssignmentFilterType
    $filterId = $Assignment.target.deviceAndAppManagementAssignmentFilterId
    if ($null -eq $mode -or ($mode -is [string] -and $mode -eq 'none')) {
        if ($null -eq $filterId -or ($filterId -is [string] -and $filterId.Length -eq 0)) { return }
    }
    elseif ($mode -is [string] -and $mode -in 'include', 'exclude' -and (Test-GraphResourceId -Id $filterId)) {
        return
    }
    throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid -Method GET -Detail 'Inconsistent assignment filter mode and ID.')
}
