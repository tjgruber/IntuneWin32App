function Get-GraphAppRelationship {
    # updateRelationships replaces the entire list. When preparing a write, never
    # interpret an interrupted read or an unknown relationship as an empty set.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$AppID,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Dependency', 'Supersedence')]
        [string]$Type,

        [switch]$ForUpdate
    )

    $request = @{
        APIVersion                = 'Beta'
        Resource                  = "deviceAppManagement/mobileApps/$AppID/relationships"
        RequireCompleteCollection = $ForUpdate
        ErrorAction               = 'Stop'
    }
    $relationships = Invoke-MSGraphOperation -Get @request
    if ($ForUpdate) {
        $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    }
    foreach ($relationship in $relationships) {
        $kind = $relationship.'@odata.type'
        if ($ForUpdate) {
            if ($kind -isnot [string] -or $kind -notin '#microsoft.graph.mobileAppDependency', '#microsoft.graph.mobileAppSupersedence') {
                throw 'Cannot preserve an unrecognized app relationship.'
            }
            if ($null -ne $relationship.id -and ($relationship.id -isnot [string] -or
                [string]::IsNullOrWhiteSpace($relationship.id) -or -not $seen.Add($relationship.id))) {
                throw 'Invalid or duplicate relationship ID.'
            }
            if ($kind -eq "#microsoft.graph.mobileApp$Type" -and -not (Test-GraphResourceId -Id $relationship.targetId)) {
                throw 'Cannot preserve a relationship without a valid target ID.'
            }
        }
        if ($kind -eq "#microsoft.graph.mobileApp$Type") {
            $relationship
        }
    }
}
