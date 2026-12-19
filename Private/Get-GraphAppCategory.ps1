function Get-GraphAppCategory {
    # Escape the OData literal before encoding its value as URI data. A literal
    # plus sign stays encoded even when legacy requests use '+' for spaces.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$DisplayName,

        [switch]$ForWrite,

        [switch]$StrictGraph
    )

    $names = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $ids = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $resolved = foreach ($name in $DisplayName) {
        if (-not $names.Add($name)) { continue }
        if ($ForWrite) { Write-Verbose -Message "Querying for specified Category: $name" }
        $encoded = [uri]::EscapeDataString($name.Replace("'", "''")).Replace("'", '%27')
        if (-not $StrictGraph) { $encoded = $encoded.Replace('%20', '+') }
        $request = @{
            APIVersion                = 'Beta'
            Resource                  = "deviceAppManagement/mobileAppCategories?`$filter=displayName eq '$encoded'"
            Collection                = $true
            RequireCompleteCollection = $ForWrite
            StrictGraph               = $StrictGraph
            ErrorAction               = 'Stop'
        }
        try {
            $rows = @(Invoke-MSGraphOperation -Get @request)
        }
        catch {
            if ($StrictGraph -or -not $ForWrite) { throw }
            throw "Category lookup ended before every name was resolved. $($_.Exception.Message)"
        }
        if ($ForWrite) {
            if ($rows.Count -ne 1 -or $rows[0].displayName -isnot [string] -or $rows[0].displayName -ne $name -or
                -not (Test-GraphResourceId -Id $rows[0].id) -or -not $ids.Add($rows[0].id)) {
                throw "Expected one matching category with a distinct ID for '$name'."
            }
        }
        $rows
    }
    # Never return a subset if a lookup exits the loop early.
    if ($ForWrite -and $names.Count -ne $ids.Count) {
        throw 'Category lookup ended before every name was resolved.'
    }
    return $resolved
}
