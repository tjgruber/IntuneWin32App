function Get-IntuneWin32App {
    <#
    .SYNOPSIS
        Get all or a specific Win32 app by either DisplayName or ID.

    .DESCRIPTION
        Get all or a specific Win32 app by either DisplayName or ID.
        
        Note: When querying by DisplayName, the function queries Graph API's list endpoint which may have 
        eventual consistency delays. Newly created apps may not appear in list queries for several minutes,
        even though they're immediately accessible by direct ID query. This is expected Graph API behavior.

    .PARAMETER DisplayName
        Specify the display name for a Win32 application.

    .PARAMETER ID
        Specify the ID for a Win32 application.

    .PARAMETER StrictGraph
        Stop on authentication errors, failed or incomplete reads, and ambiguous writes.
        Buffer results until all matching app details have been retrieved.

    .EXAMPLE
        Get-IntuneWin32App -ID $appId -StrictGraph

    .NOTES
        Author:      Nickolaj Andersen
        Contact:     @NickolajA
        Created:     2020-01-04
        Updated:     2026-12-18

        Version history:
        1.0.0 - (2020-01-04) Function created
        1.0.1 - (2020-01-20) Updated to load all properties for objects return and support multiple objects returned for wildcard search when specifying display name
        1.0.2 - (2021-04-01) Updated token expired message to a warning instead of verbose output
        1.0.3 - (2021-08-31) Updated to use new authentication header
        1.0.4 - (2023-09-02) Updated to use new Invoke-MSGraphOperation function instead of Invoke-IntuneGraphRequest (fixes issue #78)
        1.0.5 - (2023-09-04) Updated with Test-AccessToken function
        1.0.6 - (2026-12-16) Require complete, matching Graph responses in strict mode.
        1.0.7 - (2026-12-17) Stop before validation and authentication errors can fall through to a request.
        1.0.8 - (2026-12-18) Return single app matches when listing or filtering on Windows PowerShell.
    #>

    [CmdletBinding(SupportsShouldProcess = $true, DefaultParameterSetName = "Default")]
    param(
        [parameter(Mandatory = $true, ParameterSetName = "DisplayName", HelpMessage = "Specify the display name for a Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [string]$DisplayName,

        [parameter(Mandatory = $true, ParameterSetName = "ID", HelpMessage = "Specify the ID for a Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [string]$ID,

        [Parameter()]
        [switch]$StrictGraph
    )
    Begin {
        $ErrorActionPreference = "Stop"

        # Ensure required authentication header variable exists
        if (-not (Test-AuthenticationState -StrictGraph:$StrictGraph)) {
            Write-Warning -Message "Authentication token was not found, use Connect-MSIntuneGraph before using this function"; break
        }
    }
    Process {
        # Keep collection results as arrays. A single PSCustomObject has no implicit Count on Windows PowerShell.
        switch ($PSCmdlet.ParameterSetName) {
            "DisplayName" {
                $Win32AppList = New-Object -TypeName "System.Collections.Generic.List[Object]"
                [object[]]$Win32MobileApps = Get-GraphWin32App -StrictGraph:$StrictGraph
                if ($null -ne $Win32MobileApps -and $Win32MobileApps.Count -gt 0) {
                    Write-Verbose -Message "Retrieved $($Win32MobileApps.Count) total Win32 apps from tenant"
                    if ($StrictGraph) {
                        foreach ($item in $Win32MobileApps) {
                            if ($item.displayName -isnot [string] -or [string]::IsNullOrWhiteSpace($item.displayName)) {
                                throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid -Method GET -Detail 'Missing app display name.')
                            }
                        }
                    }
                    Write-Verbose -Message "Filtering for Win32 apps matching displayName using pattern: *$($DisplayName)*"
                    $Win32MobileApps = $Win32MobileApps | Where-Object { $_.displayName -like "*$($DisplayName)*" }
                    if ($null -ne $Win32MobileApps -and $Win32MobileApps.Count -gt 0) {
                        Write-Verbose -Message "Found $($Win32MobileApps.Count) app(s) matching the display name filter"
                        foreach ($Win32MobileApp in $Win32MobileApps) {
                            $Win32App = Get-GraphWin32App -ID $Win32MobileApp.id -StrictGraph:$StrictGraph
                            $Win32AppList.Add($Win32App)
                        }

                        # Handle return value
                        return $Win32AppList
                    }
                    else {
                        Write-Verbose -Message "Query for Win32 app returned an empty result, no apps matching the specified search criteria was found"
                        Write-Verbose -Message "Note: If searching for a newly created app, Graph API list endpoints may not reflect it immediately due to caching"
                    }
                }
                else {
                    Write-Verbose -Message "Query for Win32 apps returned an empty result, no apps matching type 'win32LobApp' was found in tenant"
                }
                
                # Return empty array for consistency
                return @()
            }
            "ID" {
                $Win32App = Get-GraphWin32App -ID $ID -StrictGraph:$StrictGraph

                # Handle return value - return null if not found
                if ($null -ne $Win32App) {
                    return $Win32App
                }
                else {
                    Write-Verbose -Message "Query for Win32 app with ID '$($ID)' returned an empty result"
                    return $null
                }
            }
            default {
                $Win32AppList = New-Object -TypeName "System.Collections.Generic.List[Object]"
                [object[]]$Win32MobileApps = Get-GraphWin32App -StrictGraph:$StrictGraph
                if ($null -ne $Win32MobileApps -and $Win32MobileApps.Count -gt 0) {
                    foreach ($Win32MobileApp in $Win32MobileApps) {
                        $Win32App = Get-GraphWin32App -ID $Win32MobileApp.id -StrictGraph:$StrictGraph
                        $Win32AppList.Add($Win32App)
                    }

                    # Handle return value
                    return $Win32AppList
                }
                else {
                    Write-Verbose -Message "Query for Win32 apps returned an empty result, no apps matching type 'win32LobApp' was found in tenant"
                }
                
                # Return empty array for consistency
                return @()
            }
        }
    }
}
