function Test-AuthenticationState {
    <#
    .SYNOPSIS
        Validates that the authentication state is ready for Graph API calls.

    .DESCRIPTION
        Performs a lightweight check to ensure the global authentication variables are properly initialized.
        This function does NOT validate token expiration or perform any refresh operations.
        It only checks that the required global variables exist and are not null/empty.

    .PARAMETER StrictGraph
        Stop the current call if the sign-in state is incomplete.

    .NOTES
        Author:      Nickolaj Andersen
        Contact:     @NickolajA
        Created:     2025-01-18
        Updated:     2026-12-16

        Version history:
        1.0.0 - (2025-01-18) Function created for lightweight authentication state validation
        1.0.1 - (2026-12-16) Reject missing or malformed sign-in state in strict mode.
    #>

    [CmdletBinding()]
    [OutputType([bool])]
    param([switch]$StrictGraph)

    Process {
        $header = $Global:AuthenticationHeader
        $tenant = $Global:AccessTokenTenantID
        $available = $null -ne $header -and $null -ne $Global:AccessToken -and -not [string]::IsNullOrEmpty($tenant)
        if ($StrictGraph -and (-not $available -or [string]::IsNullOrWhiteSpace($tenant) -or
            $header.Authorization -isnot [string] -or $header.Authorization -notmatch '\ABearer +\S+\z')) {
            throw (Get-GraphErrorRecord -ErrorId GraphAuthenticationFailed)
        }
        return $available
    }
}
