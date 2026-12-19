function Add-IntuneWin32AppSupersedence {
    <#
    .SYNOPSIS
        Add supersedence configuration to an existing Win32 application.

    .DESCRIPTION
        Add supersedence configuration to an existing Win32 application.

    .PARAMETER ID
        Specify the ID for an existing Win32 application where supersedence will be configured.

    .PARAMETER Supersedence
        Provide an array of a single or multiple OrderedDictionary objects created with New-IntuneWin32AppSupersedence function.

    .NOTES
        Author:      Nickolaj Andersen
        Contact:     @NickolajA
        Created:     2021-04-01
        Updated:     2026-12-18

        Version history:
        1.0.0 - (2021-04-01) Function created
        1.0.1 - (2021-08-31) Updated to use new authentication header
        1.0.1 - (2023-09-04) Fixed adding a dependency to not overwrite existing supersedence rules, reported in PR #105 (thank you pvorselaars). Updated with Test-AccessToken function
        1.0.2 - (2024-01-05) Fixed a object property construction issue when creating the relationships table #122
        1.0.3 - (2026-12-18) Keep existing dependency relationships and stop on incomplete reads.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [parameter(Mandatory = $true, HelpMessage = "Specify the ID for an existing Win32 application where supersedence will be configured.")]
        [ValidateNotNullOrEmpty()]
        [string]$ID,
        
        [parameter(Mandatory = $true, HelpMessage = "Provide an array of a single or multiple OrderedDictionary objects created with New-IntuneWin32AppSupersedence function.")]
        [ValidateNotNullOrEmpty()]
        [System.Collections.Specialized.OrderedDictionary[]]$Supersedence
    )
    Begin {
        # Ensure required authentication header variable exists
        if (-not (Test-AuthenticationState)) {
            Write-Warning -Message "Authentication token was not found, use Connect-MSIntuneGraph before using this function"; break
        }

        # Set script variable for error action preference
        $ErrorActionPreference = "Stop"

        # Validate maximum number of supersedence configuration tables
        if ($Supersedence.Count -gt 10) {
            Write-Warning -Message "Maximum allowed number of supersedence objects '10' detected, actual count passed as input: $($Supersedence.Count)"; break
        }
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

            # Validate that the target Win32 app where supersedence is to be configured, is not passed in $Supersedence variable to prevent target app superseding itself
            if ($Win32AppID -notin $Supersedence.targetId) {
                $Win32AppRelationshipsTable = [ordered]@{
                    "relationships" = @($Supersedence) + $retained
                }

                try {
                    if (-not $PSCmdlet.ShouldProcess($Win32AppID, 'Add supersedence relationships')) { return }
                    # Attempt to call Graph and configure supersedence for Win32 app
                    Invoke-MSGraphOperation -Post -APIVersion "Beta" -Resource "deviceAppManagement/mobileApps/$($Win32AppID)/updateRelationships" -Body ($Win32AppRelationshipsTable | ConvertTo-Json -Depth 10) -ErrorAction Stop
                }
                catch [System.Exception] {
                    Write-Warning -Message "An error occurred while configuring supersedence for Win32 app: $($Win32AppID). Error message: $($_.Exception.Message)"
                }
            }
            else {
                $SupersedenceItems = -join@($Supersedence.targetId, ", ")
                Write-Warning -Message "A Win32 app cannot be used to supersede itself, please specify a valid array or single object for supersedence"
                Write-Warning -Message "Win32 app with ID '$($Win32AppID)' is set as parent for supersedence configuration, and was also found in child items: $($SupersedenceItems)"
            }
        }
        else {
            Write-Verbose -Message "Query for Win32 app returned an empty result, no apps matching the specified search criteria with ID '$($ID)' was found"
        }
    }
}