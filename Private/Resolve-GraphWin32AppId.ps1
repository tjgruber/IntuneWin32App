function Resolve-GraphWin32AppId {
    # Display-name removal supports wildcard patterns. Never pass several IDs
    # through string interpolation or use a match from an incomplete read.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$DisplayName,

        [switch]$Win32Only
    )

    $resource = 'deviceAppManagement/mobileApps'
    if ($Win32Only) {
        $resource += '?$filter=isof(''microsoft.graph.win32LobApp'')'
    }
    try {
        $apps = Invoke-MSGraphOperation -Get -APIVersion Beta -Resource $resource -RequireCompleteCollection -ErrorAction Stop
    }
    catch {
        Write-Warning -Message "Cannot resolve the app name. $($_.Exception.Message)"
        return
    }

    $matchingApps = @(
        foreach ($app in $apps) {
            $type = $app.'@odata.type'
            if (($Win32Only -and $null -eq $type) -or ($type -is [string] -and $type -eq '#microsoft.graph.win32LobApp')) {
                if ($app.displayName -is [string] -and $app.displayName -like $DisplayName) { $app }
            }
        }
    )
    if ($matchingApps.Count -ne 1 -or -not (Test-GraphResourceId -Id $matchingApps[0].id)) {
        Write-Warning -Message 'Expected a single matching Win32 app with a valid ID. Specify the app by ID.'
        return
    }

    Write-Verbose -Message "Detected Win32 app with ID: $($matchingApps[0].id)"
    return $matchingApps[0].id
}
