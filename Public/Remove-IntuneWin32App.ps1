function Remove-IntuneWin32App {
    <#
    .SYNOPSIS
        Remove an existing Win32 app.

    .DESCRIPTION
        Remove an existing Win32 app.

    .PARAMETER DisplayName
        Specify a name or wildcard pattern that matches exactly one Win32 application.

    .PARAMETER ID
        Specify the ID for a Win32 application.

    .PARAMETER StrictGraph
        Stop on authentication errors, failed or incomplete reads, and ambiguous writes.
        For strict removal specify the app by ID.

    .EXAMPLE
        Remove-IntuneWin32App -ID $appId -StrictGraph -WhatIf

    .NOTES
        Author:      Nickolaj Andersen & Christof Van Geendertaelen
        Contact:     @NickolajA & @cvangeendert
        Created:     2021-04-02
        Updated:     2026-12-18

        Version history:
        1.0.0 - (2021-04-02) Function created
        1.0.1 - (2021-08-31) Updated to use new authentication header
        1.0.2 - (2023-09-04) Updated with Test-AccessToken function
        1.0.3 - (2026-12-16) Add strict Graph handling for app removal by ID.
        1.0.4 - (2026-12-17) Stop before validation and authentication errors can fall through to a request.
        1.0.5 - (2026-12-18) Require one unambiguous Win32 app when removing by name.
    #>

    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [parameter(Mandatory = $true, ParameterSetName = "DisplayName", HelpMessage = "Specify a name or wildcard pattern that matches exactly one Win32 application.")]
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

        if ($StrictGraph -and ($PSCmdlet.ParameterSetName -ne 'ID' -or -not (Test-GraphResourceId -Id $ID))) {
            throw 'Strict removal requires one valid app ID.'
        }
    }
    Process {
        switch ($PSCmdlet.ParameterSetName) {
            "DisplayName" {
                $Win32AppID = Resolve-GraphWin32AppId -DisplayName $DisplayName
                if (-not $Win32AppID) { return }
            }
            "ID" {
                $Win32AppID = $ID
            }
        }

        # Preserve legacy verbose output unless preview or confirmation is requested.
        $checkAction = $StrictGraph -or $WhatIfPreference -or $ConfirmPreference -in 'Low', 'Medium'
        if ($checkAction -and -not $PSCmdlet.ShouldProcess($Win32AppID, "Remove Win32 app")) { return }
        if (-not([string]::IsNullOrEmpty($Win32AppID))) {
            try {
                # Attempt to call Graph and delete Win32 app
                $null = Invoke-MSGraphOperation -Delete -StrictGraph:$StrictGraph -APIVersion "Beta" -Resource "deviceAppManagement/mobileApps/$($Win32AppID)" -ErrorAction Stop
            }
            catch [System.Exception] {
                if ($StrictGraph) { throw }
                Write-Warning -Message "An error occurred while deleting Win32 app with ID: $($Win32AppID). Error message: $($_.Exception.Message)"
            }
        }
        else {
            Write-Warning -Message "Unable to determine the Win32 app identification for deletion"
        }
    }
}