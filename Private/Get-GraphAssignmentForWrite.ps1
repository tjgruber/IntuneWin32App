function Get-GraphAssignmentForWrite {
    # Only a complete, validated list can authorize an assignment change.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$AppID,

        [switch]$StrictGraph
    )

    $request = @{
        APIVersion                = 'Beta'
        Resource                  = "deviceAppManagement/mobileApps/$AppID/assignments"
        Collection                = $true
        StrictGraph               = $StrictGraph
        RequireCompleteCollection = -not $StrictGraph
        ErrorAction               = 'Stop'
    }
    $assignments = Invoke-MSGraphOperation -Get @request
    $ids = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($assignment in $assignments) {
        if (-not $StrictGraph -and ($assignment -is [array] -or -not (Test-GraphResourceId -Id $assignment.id) -or -not $ids.Add($assignment.id))) {
            throw 'Cannot change assignments without valid, distinct assignment IDs.'
        }
        Assert-GraphAssignment -Assignment $assignment -TargetOnly:(-not $StrictGraph)
    }
    return $assignments
}
