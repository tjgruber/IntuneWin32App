function New-AuthenticationHeader {
    <#
    .SYNOPSIS
        Construct a required header hash-table based on the access token from Get-AccessToken function.

    .DESCRIPTION
        Construct a required header hash-table based on the access token from Get-AccessToken function.

    .PARAMETER AccessToken
        Pass the AuthenticationResult object returned from Get-AccessToken cmdlet.

    .PARAMETER RefreshClientID
        For a strict sign-in or refresh, validate the issued token and retain
        the client ID needed for future silent renewals.

    .NOTES
        Author:      Nickolaj Andersen
        Contact:     @NickolajA
        Created:     2021-04-08
        Updated:     2026-12-16

        Version history:
        1.0.0 - (2021-04-08) Script created
        1.0.1 - (2021-09-08) Fixed issue reported by Paul DeArment Jr where the local date time set for ExpiresOn should be UTC to not cause any time related issues
        1.0.2 - (2024-05-29) Updated to support access tokens from New-ClientCredentialsAccessToken function (thanks to @tjgruber)
        1.0.3 - (2026-12-16) Validate newly issued tokens and retain client identity for strict refresh.
    #>

    param(
        [Parameter(Mandatory = $true, HelpMessage = "Pass the AuthenticationResult object returned from Get-AccessToken cmdlet.")]
        [ValidateNotNullOrEmpty()]
        $AccessToken,

        [ValidateNotNullOrEmpty()]
        [string]$RefreshClientID
    )
    Process {
        if ($PSBoundParameters.ContainsKey('RefreshClientID')) {
            if ($AccessToken.access_token -isnot [string] -or $AccessToken.access_token -notmatch '\A\S+\z' -or
                $null -eq $AccessToken.ExpiresOn -or [DateTimeOffset]$AccessToken.ExpiresOn -le [DateTimeOffset]::UtcNow) {
                throw (Get-GraphErrorRecord -ErrorId GraphAuthenticationFailed)
            }
            if ($AccessToken.RefreshToken) {
                $AccessToken | Add-Member -NotePropertyName client_id -NotePropertyValue $RefreshClientID -Force
            }
        }

        # Construct default header parameters
        $AuthenticationHeader = @{
            "Content-Type"  = "application/json"
            "Authorization" = "Bearer $($AccessToken.access_token)"
        }

        # Check if ExpiresOn property is available
        if ($AccessToken.PSObject.Properties["ExpiresOn"]) {
            $AuthenticationHeader["ExpiresOn"] = $AccessToken.ExpiresOn.ToUniversalTime()
        }
        else {
            Write-Warning "The access token does not contain an ExpiresOn property. The ExpiresOn field in the authentication header will not be set."
        }

        # Handle return value
        return $AuthenticationHeader
    }
}
