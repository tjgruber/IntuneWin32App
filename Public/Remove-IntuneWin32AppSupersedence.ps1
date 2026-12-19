function Remove-IntuneWin32AppSupersedence {
    <#
    .SYNOPSIS
        Remove all supersedence configuration from an existing Win32 application.

    .DESCRIPTION
        Remove all supersedence configuration from an existing Win32 application.

    .PARAMETER ID
        Specify the ID for an existing Win32 application where supersedence configuration will be removed.

    .NOTES
        Author:      Nickolaj Andersen
        Contact:     @NickolajA
        Created:     2021-04-02
        Updated:     2026-12-18

        Version history:
        1.0.0 - (2021-04-02) Function created
        1.0.1 - (2021-08-31) Updated to use new authentication header
        1.0.2 - (2023-09-04) Updated with Test-AccessToken function. Updated to remove supersedence configuration and not include dependency configuration
        1.0.3 - (2024-01-05) Fixed issue reported in #123, where the relationships table was not created correctly due a typo when creating an empty array
        1.0.4 - (2024-03-07) Fixed a bug where the function would not handle empty dependencies correctly
        1.0.5 - (2026-12-18) Keep existing dependency relationships and stop on incomplete reads.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [parameter(Mandatory = $true, HelpMessage = "Specify the ID for an existing Win32 application where supersedence configuration will be removed.")]
        [ValidateNotNullOrEmpty()]
        [string]$ID
    )
    Begin {
        # Ensure required authentication header variable exists
        if (-not (Test-AuthenticationState)) {
            Write-Warning -Message "Authentication token was not found, use Connect-MSIntuneGraph before using this function"; break
        }

        # Set script variable for error action preference
        $ErrorActionPreference = "Stop"
    }
    Process {
        # Retrieve Win32 app by ID from parameter input
        Write-Verbose -Message "Querying for Win32 app using ID: $($ID)"
        $Win32App = Invoke-MSGraphOperation -Get -APIVersion "Beta" -Resource "deviceAppManagement/mobileApps/$($ID)"
        if ($null -ne $Win32App) {
            $Win32AppID = $Win32App.id

            if (-not (Test-GraphResourceId -Id $Win32AppID) -or $Win32AppID -ne $ID) {
                Write-Warning -Message 'Cannot update relationships without a matching app ID.'
                return
            }
            try {
                $retained = @(Get-GraphAppRelationship -AppID $Win32AppID -Type Dependency -ForUpdate)
            }
            catch {
                Write-Warning -Message "Cannot preserve existing dependency relationships. $($_.Exception.Message)"
                return
            }

            $Body = @{ relationships = $retained } | ConvertTo-Json -Depth 10 -Compress
            Write-Verbose -Message "Request body: $Body"

            if (-not $PSCmdlet.ShouldProcess($Win32AppID, 'Remove supersedence relationships')) { return }
            # Attempt to call Graph and remove supersedence configuration for Win32 app
            Invoke-MSGraphOperation -Post -APIVersion "Beta" -Resource "deviceAppManagement/mobileApps/$($Win32AppID)/updateRelationships" -Body $Body
        }
        else {
            Write-Verbose -Message "Query for Win32 app returned an empty result, no apps matching the specified search criteria with ID '$($ID)' was found"
        }
    }
}