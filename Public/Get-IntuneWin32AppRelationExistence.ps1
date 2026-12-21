function Get-IntuneWin32AppRelationship {
    <#
    .SYNOPSIS
        Retrieve any existing supersedence and dependency (relations) configuration from an existing Win32 application.

    .DESCRIPTION
        Retrieve any existing supersedence and dependency (relations) configuration from an existing Win32 application.

    .PARAMETER ID
        Specify the ID for an existing Win32 application to retrieve relation configuration from.

    .PARAMETER Type
        Specify the type of relationship.

    .NOTES
        Author:      Nickolaj Andersen
        Contact:     @NickolajA
        Created:     2021-04-02
        Updated:     2026-12-18

        Version history:
        1.0.0 - (2021-04-02) Function created
        1.0.1 - (2021-08-31) Updated to use new authentication header
        1.0.2 - (2023-09-04) Renamed function, was not named correctly. Added Type parameter and updated with Test-AccessToken.
        1.0.3 - (2023-10-30) Convert from private to public function and rename to Get-IntuneWin32AppRelationship
        1.0.4 - (2026-12-18) Check for a single relationship without relying on a row count property.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [parameter(Mandatory = $true, HelpMessage = "Specify the ID for an existing Win32 application to retrieve relation configuration from.")]
        [ValidateNotNullOrEmpty()]
        [string]$ID,

        [Parameter(Mandatory = $true, HelpMessage = "Specify the type of relationship.")]
        [ValidateSet("Dependency", "Supersedence")]
        [string]$Type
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
        try {
            $matchesByType = @(Get-GraphAppRelationship -AppID $ID -Type $Type)
            return ($matchesByType.Count -gt 0)
        }
        catch [System.Exception] {
            Write-Warning -Message "An error occurred while retrieving relationships configuration for Win32 app: $($ID). Error message: $($_.Exception.Message)"
            # Explicitly return false on error
            return $false
        }
    }
}