function Resolve-IntuneAssignmentFilter {
    <#
    .SYNOPSIS
        Resolve an assignment filter by exact name.

    .DESCRIPTION
        Require a complete list and a single, case-insensitive name match
        with a usable ID before a filtered assignment can be written.

    .PARAMETER FilterName
        Display name to match literally, including any wildcard characters.

    .EXAMPLE
        Resolve-IntuneAssignmentFilter -FilterName 'Windows devices'
    #>

    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$FilterName
    )

    if ([string]::IsNullOrWhiteSpace($FilterName)) {
        throw 'FilterName cannot be blank.'
    }

    $filters = Invoke-MSGraphOperation -Get -APIVersion 'Beta' -Resource 'deviceManagement/assignmentFilters' -Collection -StrictGraph
    $match = $null
    foreach ($filter in $filters) {
        if ($filter.displayName -isnot [string] -or [string]::IsNullOrWhiteSpace($filter.displayName)) {
            throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid -Method GET -Detail 'Assignment filter without a valid display name.')
        }
        if ([string]::Equals($filter.displayName, $FilterName, [StringComparison]::OrdinalIgnoreCase)) {
            if ($null -ne $match) {
                throw "Multiple assignment filters match '$FilterName'."
            }
            $match = $filter
        }
    }
    if ($null -eq $match) {
        throw "Could not find assignment filter '$FilterName'."
    }
    return $match
}
