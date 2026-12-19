function Get-GraphAssignmentForRemoval {
    # Check the whole collection before exposing any IDs to a removal loop.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$AppID,

        [switch]$StrictGraph
    )

    try {
        Get-GraphAssignmentForWrite -AppID $AppID -StrictGraph:$StrictGraph
    }
    catch {
        if ($StrictGraph) { throw }
        # Default callers collect the Graph warning. Discard any partial list.
        Write-Warning -Message $_.Exception.Message
        return
    }
}
