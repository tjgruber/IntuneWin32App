function Assert-GraphAssignmentResponse {
    # An ID alone is a receipt, not verification. If Graph returns assignment
    # details, do not emit a contradictory identity as a successful result.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Response,

        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary]$Requested
    )

    $actual = $Response.target
    $expected = $Requested.target
    $intent = $Response.intent
    if ($null -ne $intent -and ($intent -isnot [string] -or $intent -ne $Requested.intent)) {
        throw (Get-GraphErrorRecord -ErrorId GraphWriteOutcomeUnknown -Method POST -Detail 'Unexpected assignment intent.')
    }
    if ($null -eq $actual) { return }

    # An unfiltered target can omit the mode or use "none", and an absent
    # filter ID can be null or an empty string.
    foreach ($field in '@odata.type', 'groupId', 'deviceAndAppManagementAssignmentFilterType', 'deviceAndAppManagementAssignmentFilterId') {
        $value = $actual.$field
        $wanted = $expected.$field
        if ($field -eq 'deviceAndAppManagementAssignmentFilterType' -and $null -eq $value) {
            $value = 'none'
        }
        if ($actual -is [array] -or ($null -ne $value -and $value -isnot [string]) -or
            -not [string]::Equals([string]$value, [string]$wanted, [StringComparison]::OrdinalIgnoreCase)) {
            throw (Get-GraphErrorRecord -ErrorId GraphWriteOutcomeUnknown -Method POST -Detail "Unexpected assignment target field '$field'.")
        }
    }
}
