function Get-GraphAssignmentForRemoval {
    # Check the whole collection before exposing any IDs to a removal loop.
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
    try {
        $assignments = Invoke-MSGraphOperation -Get @request
    }
    catch {
        if ($StrictGraph) { throw }
        # Default callers collect the Graph warning. Discard any partial list.
        Write-Warning -Message $_.Exception.Message
        return
    }
    $ids = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($assignment in $assignments) {
        if (-not $StrictGraph -and ($assignment -is [array] -or -not (Test-GraphResourceId -Id $assignment.id) -or -not $ids.Add($assignment.id))) {
            throw 'Cannot remove assignments without valid, distinct assignment IDs.'
        }
        Assert-GraphAssignment -Assignment $assignment -TargetOnly:(-not $StrictGraph)
    }
    return $assignments
}
