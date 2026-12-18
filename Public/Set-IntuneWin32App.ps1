function Set-IntuneWin32App {
    <#
    .SYNOPSIS
        Update an existing Win32 application object in Intune.

    .DESCRIPTION
        Update an existing Win32 application object in Intune, for instance update with a new display name, change the description or app version information.

    .PARAMETER ID
        Specify the ID of the targeted Win32 application where changes will be applied.

    .PARAMETER DisplayName
        Specify a new display name for the Win32 application.

    .PARAMETER Description
        Specify a new description for the Win32 application.

    .PARAMETER Publisher
        Specify a new publisher name for the Win32 application.

    .PARAMETER AppVersion
        Specify a new app version for the Win32 application.

    .PARAMETER Developer
        Specify a new developer name for the Win32 application.

    .PARAMETER Owner
        Specify a new owner property for the Win32 application.

    .PARAMETER Notes
        Specify a new notes property for the Win32 application.

    .PARAMETER InformationURL
        Specify a new information URL for the Win32 application.

    .PARAMETER PrivacyURL
        Specify a new privacy URL for the Win32 application.

    .PARAMETER CompanyPortalFeaturedApp
        Specify whether to have the Win32 application featured in Company Portal or not.

    .PARAMETER AllowAvailableUninstall
        Specify whether to allow the Win32 application to be uninstalled from the Company Portal app when assigned as available.

    .PARAMETER DetectionRule
        Provide an array of a single or multiple OrderedDictionary objects as detection rules that will be used for the Win32 application.

    .PARAMETER CategoryName
        Specify the name of either a single or an array of category names for the Win32 application.

    .PARAMETER Icon
        Provide a Base64 encoded string of the PNG/JPG/JPEG file.

    .PARAMETER InstallCommandLine
        Specify the install command line for the Win32 application.

    .PARAMETER UninstallCommandLine
        Specify the uninstall command line for the Win32 application.

    .PARAMETER RestartBehavior
        Specify the restart behavior for the Win32 application. Supported values are: allow, basedOnReturnCode, suppress or force.

    .PARAMETER MaximumInstallationTimeInMinutes
        Specify the maximum installation time in minutes for the Win32 application (default is 60 minutes, range: 1-1440).

    .PARAMETER RequirementRule
        Provide an OrderedDictionary object as requirement rule that will be used for the Win32 application.

    .PARAMETER AdditionalRequirementRule
        Provide an array of OrderedDictionary objects as additional requirement rule, e.g. for file, registry or script rules, that will be used for the Win32 application.

    .PARAMETER ReturnCode
        Provide an array of a single or multiple hash-tables for the Win32 application with return code information.

    .PARAMETER StrictGraph
        Stop on authentication errors, failed or incomplete reads, and ambiguous writes.
        Require a matching app and a unique result for each requested category.
        Explicit false values clear CompanyPortalFeaturedApp and AllowAvailableUninstall.

    .EXAMPLE
        Set-IntuneWin32App -ID $appId -StrictGraph -Description $description -WhatIf

    .NOTES
        Author:      Nickolaj Andersen
        Contact:     @NickolajA
        Created:     2023-01-25
        Updated:     2026-12-17

        Version history:
        1.0.0 - (2023-01-25) Function created
        1.0.1 - (2023-03-17) Added AllowAvailableUninstall parameter switch.
        1.0.2 - (2023-09-04) Updated with Test-AccessToken function
        1.0.3 - (2026-01-01) Added DetectionRule parameter with comprehensive validation (PR #197)
        1.0.4 - (2026-01-01) Added CategoryName, Icon, Install/Uninstall commands, RestartBehavior, MaximumInstallationTimeInMinutes, RequirementRule, AdditionalRequirementRule, and ReturnCode parameters with validation (PR #202)
        1.0.5 - (2026-12-16) Stop on inconclusive lookups and ambiguous updates in strict mode.
        1.0.6 - (2026-12-17) Honor explicit false settings and stop strict authentication failures.
    #>

    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [parameter(Mandatory = $true, HelpMessage = "Specify the ID of the targeted Win32 application where changes will be applied.")]
        [ValidateNotNullOrEmpty()]
        [string]$ID,

        [parameter(Mandatory = $false, HelpMessage = "Specify a new display name for the Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [string]$DisplayName,

        [parameter(Mandatory = $false, HelpMessage = "Specify a new description for the Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [string]$Description,

        [parameter(Mandatory = $false, HelpMessage = "Specify a new publisher name for the Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [string]$Publisher,

        [parameter(Mandatory = $false, HelpMessage = "Specify a new app version for the Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [string]$AppVersion,

        [parameter(Mandatory = $false, HelpMessage = "Specify a new developer name for the Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [string]$Developer,

        [parameter(Mandatory = $false, HelpMessage = "Specify a new owner property for the Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [string]$Owner,

        [parameter(Mandatory = $false, HelpMessage = "Specify a new notes property for the Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [string]$Notes,

        [parameter(Mandatory = $false, HelpMessage = "Specify a new information URL for the Win32 application.")]
        [ValidatePattern("(http[s]?|[s]?ftp[s]?)(:\/\/)([^\s,]+)")]
        [string]$InformationURL,

        [parameter(Mandatory = $false, HelpMessage = "Specify a new privacy URL for the Win32 application.")]
        [ValidatePattern("(http[s]?|[s]?ftp[s]?)(:\/\/)([^\s,]+)")]
        [string]$PrivacyURL,

        [parameter(Mandatory = $false, HelpMessage = "Specify whether to have the Win32 application featured in Company Portal or not.")]
        [bool]$CompanyPortalFeaturedApp,

        [parameter(Mandatory = $false, HelpMessage = "Specify whether to allow the Win32 application to be uninstalled from the Company Portal app when assigned as available.")]
        [bool]$AllowAvailableUninstall,

        [parameter(Mandatory = $false, HelpMessage = "Provide an array of a single or multiple OrderedDictionary objects as detection rules that will be used for the Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [System.Collections.Specialized.OrderedDictionary[]]$DetectionRule,

        [parameter(Mandatory = $false, HelpMessage = "Specify the name of either a single or an array of category names for the Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [string[]]$CategoryName,

        [parameter(Mandatory = $false, HelpMessage = "Provide a Base64 encoded string of the PNG/JPG/JPEG file.")]
        [ValidateNotNullOrEmpty()]
        [ValidateScript({
            # Validate Base64 string format
            try {
                [Convert]::FromBase64String($_) | Out-Null
                $true
            }
            catch {
                throw "Icon must be a valid Base64 encoded string"
            }
        })]
        [string]$Icon,

        [parameter(Mandatory = $false, HelpMessage = "Specify the install command line for the Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [string]$InstallCommandLine,

        [parameter(Mandatory = $false, HelpMessage = "Specify the uninstall command line for the Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [string]$UninstallCommandLine,

        [parameter(Mandatory = $false, HelpMessage = "Specify the restart behavior for the Win32 application. Supported values are: allow, basedOnReturnCode, suppress or force.")]
        [ValidateSet("allow", "basedOnReturnCode", "suppress", "force")]
        [string]$RestartBehavior,

        [parameter(Mandatory = $false, HelpMessage = "Specify the maximum installation time in minutes for the Win32 application (default is 60 minutes, range: 1-1440).")]
        [ValidateRange(1, 1440)]
        [int]$MaximumInstallationTimeInMinutes,

        [parameter(Mandatory = $false, HelpMessage = "Provide an OrderedDictionary object as requirement rule that will be used for the Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [System.Collections.Specialized.OrderedDictionary]$RequirementRule,

        [parameter(Mandatory = $false, HelpMessage = "Provide an array of OrderedDictionary objects as additional requirement rule, e.g. for file, registry or script rules, that will be used for the Win32 application.")]
        [ValidateNotNullOrEmpty()]
        [System.Collections.Specialized.OrderedDictionary[]]$AdditionalRequirementRule,

        [parameter(Mandatory = $false, HelpMessage = "Provide an array of a single or multiple hash-tables for the Win32 application with return code information.")]
        [ValidateNotNullOrEmpty()]
        [System.Collections.Hashtable[]]$ReturnCode,

        [Parameter()]
        [switch]$StrictGraph
    )
    Begin {
        if ($StrictGraph) { $ErrorActionPreference = 'Stop' }

        # Ensure required authentication header variable exists
        if (-not (Test-AuthenticationState -StrictGraph:$StrictGraph)) {
            Write-Warning -Message "Authentication token was not found, use Connect-MSIntuneGraph before using this function"; break
        }

        # Set script variable for error action preference
        $ErrorActionPreference = "Stop"
    }
    Process {
        # Retrieve Win32 app by ID from parameter input
        Write-Verbose -Message "Querying for Win32 app using ID: $($ID)"
        $Win32App = Get-GraphWin32App -ID $ID -StrictGraph:$StrictGraph
        if ($null -ne $Win32App) {
            $Win32AppID = $Win32App.id

            # Construct required part of request body for PATCH operation
            $Win32AppBody = @{
                "@odata.type" = "#microsoft.graph.win32LobApp"
            }

            # Dynamically extend request body depending on what parameters are passed on the command line
            if ($PSBoundParameters["DisplayName"]) {
                $Win32AppBody.Add("displayName", $DisplayName)
            }
            if ($PSBoundParameters["Description"]) {
                $Win32AppBody.Add("description", $Description)
            }
            if ($PSBoundParameters["Publisher"]) {
                $Win32AppBody.Add("publisher", $Publisher)
            }
            if ($PSBoundParameters["AppVersion"]) {
                $Win32AppBody.Add("displayVersion", $AppVersion)
            }
            if ($PSBoundParameters["Developer"]) {
                $Win32AppBody.Add("developer", $Developer)
            }
            if ($PSBoundParameters["Owner"]) {
                $Win32AppBody.Add("owner", $Owner)
            }
            if ($PSBoundParameters["Notes"]) {
                $Win32AppBody.Add("notes", $Notes)
            }
            if ($PSBoundParameters["InformationURL"]) {
                $Win32AppBody.Add("informationUrl", $InformationURL)
            }
            if ($PSBoundParameters["PrivacyURL"]) {
                $Win32AppBody.Add("privacyInformationUrl", $PrivacyURL)
            }
            if ($PSBoundParameters["CompanyPortalFeaturedApp"] -or ($StrictGraph -and $PSBoundParameters.ContainsKey('CompanyPortalFeaturedApp'))) {
                $Win32AppBody.Add("isFeatured", $CompanyPortalFeaturedApp)
            }
            if ($PSBoundParameters["AllowAvailableUninstall"] -or ($StrictGraph -and $PSBoundParameters.ContainsKey('AllowAvailableUninstall'))) {
                $Win32AppBody.Add("allowAvailableUninstall", $AllowAvailableUninstall)
            }
            if ($PSBoundParameters["CategoryName"]) {
                # Process category names and lookup their IDs
                Write-Verbose -Message "Processing category names"
                $CategoryList = New-Object -TypeName "System.Collections.ArrayList"
                
                foreach ($CategoryNameItem in $CategoryName) {
                    Write-Verbose -Message "Querying for category: $($CategoryNameItem)"
                    try {
                        $encodedName = if ($StrictGraph) {
                            [uri]::EscapeDataString($CategoryNameItem.Replace("'", "''"))
                        }
                        else {
                            [System.Web.HttpUtility]::UrlEncode($CategoryNameItem)
                        }
                        $Category = Invoke-MSGraphOperation -Get -APIVersion "Beta" -Resource "deviceAppManagement/mobileAppCategories?`$filter=displayName eq '$encodedName'" -ErrorAction "Stop" -Collection -StrictGraph:$StrictGraph
                        
                        if ($StrictGraph -and (@($Category).Count -ne 1 -or $Category.displayName -isnot [string] -or $Category.displayName -ne $CategoryNameItem)) {
                            throw "Expected one category named '$CategoryNameItem'."
                        }
                        if ($null -ne $Category) {
                            if ($StrictGraph -or $Category.Count -eq 1) {
                                $PSObject = [PSCustomObject]@{
                                    "@odata.type" = "#microsoft.graph.mobileAppCategory"
                                    id = $Category.id
                                    displayName = $Category.displayName
                                }
                                $CategoryList.Add($PSObject) | Out-Null
                                Write-Verbose -Message "Found category '$($Category.displayName)' with ID: $($Category.id)"
                            }
                            else {
                                Write-Warning -Message "Multiple categories found with name '$($CategoryNameItem)', skipping"
                            }
                        }
                        else {
                            Write-Warning -Message "Could not find category with name '$($CategoryNameItem)'"
                        }
                    }
                    catch {
                        if ($StrictGraph) { throw }
                        Write-Warning -Message "Error querying category '$($CategoryNameItem)': $($_.Exception.Message)"
                    }
                }
                
                if ($CategoryList.Count -ge 1) {
                    Write-Verbose -Message "Adding $($CategoryList.Count) categories to Win32 app body"
                    $Win32AppBody.Add("categories", $CategoryList)
                }
            }
            if ($PSBoundParameters["Icon"]) {
                Write-Verbose -Message "Adding icon to Win32 app body"
                $Win32AppBody.Add("largeIcon", @{
                    "@odata.type" = "#microsoft.graph.mimeContent"
                    "type" = "image/png"
                    "value" = $Icon
                })
            }
            if ($PSBoundParameters["InstallCommandLine"]) {
                $Win32AppBody.Add("installCommandLine", $InstallCommandLine)
            }
            if ($PSBoundParameters["UninstallCommandLine"]) {
                $Win32AppBody.Add("uninstallCommandLine", $UninstallCommandLine)
            }
            if ($PSBoundParameters["RestartBehavior"] -or $PSBoundParameters["MaximumInstallationTimeInMinutes"]) {
                # Build installExperience object
                $InstallExperience = @{}
                if ($PSBoundParameters["RestartBehavior"]) {
                    $InstallExperience.Add("deviceRestartBehavior", $RestartBehavior)
                }
                if ($PSBoundParameters["MaximumInstallationTimeInMinutes"]) {
                    $InstallExperience.Add("maxRunTimeInMinutes", $MaximumInstallationTimeInMinutes)
                }
                $Win32AppBody.Add("installExperience", $InstallExperience)
            }
            if ($PSBoundParameters["RequirementRule"]) {
                Write-Verbose -Message "Validating requirement rule"
                
                # Validate requirement rule is an OrderedDictionary
                if ($RequirementRule -isnot [System.Collections.Specialized.OrderedDictionary]) {
                    $validationMessage = "RequirementRule must be of type OrderedDictionary. Use New-IntuneWin32AppRequirementRule function to create requirement rules."
                    if ($StrictGraph) { throw $validationMessage }
                    Write-Warning -Message $validationMessage
                    break
                }
                
                # Validate @odata.type property exists
                if (-not $RequirementRule.Contains("@odata.type")) {
                    $validationMessage = "RequirementRule is missing required '@odata.type' property."
                    if ($StrictGraph) { throw $validationMessage }
                    Write-Warning -Message $validationMessage
                    break
                }
                
                Write-Verbose -Message "Adding requirement rule to Win32 app body"
                
                # If there's already a minimumSupportedOperatingSystem in the body, preserve it
                if (-not $Win32AppBody.ContainsKey("minimumSupportedOperatingSystem")) {
                    # Extract OS requirement from rule if present
                    if ($RequirementRule.ContainsKey("minimumSupportedOperatingSystem")) {
                        $Win32AppBody.Add("minimumSupportedOperatingSystem", $RequirementRule["minimumSupportedOperatingSystem"])
                    }
                }
                
                # Add additional requirement properties
                if ($RequirementRule.ContainsKey("minimumFreeDiskSpaceInMB") -and $RequirementRule["minimumFreeDiskSpaceInMB"] -ne $null) {
                    $Win32AppBody.Add("minimumFreeDiskSpaceInMB", $RequirementRule["minimumFreeDiskSpaceInMB"])
                }
                if ($RequirementRule.ContainsKey("minimumMemoryInMB") -and $RequirementRule["minimumMemoryInMB"] -ne $null) {
                    $Win32AppBody.Add("minimumMemoryInMB", $RequirementRule["minimumMemoryInMB"])
                }
                if ($RequirementRule.ContainsKey("minimumNumberOfProcessors") -and $RequirementRule["minimumNumberOfProcessors"] -ne $null) {
                    $Win32AppBody.Add("minimumNumberOfProcessors", $RequirementRule["minimumNumberOfProcessors"])
                }
                if ($RequirementRule.ContainsKey("minimumCpuSpeedInMHz") -and $RequirementRule["minimumCpuSpeedInMHz"] -ne $null) {
                    $Win32AppBody.Add("minimumCpuSpeedInMHz", $RequirementRule["minimumCpuSpeedInMHz"])
                }
            }
            if ($PSBoundParameters["AdditionalRequirementRule"]) {
                Write-Verbose -Message "Processing additional requirement rules"
                
                # Validate each additional requirement rule
                foreach ($Rule in $AdditionalRequirementRule) {
                    if ($Rule -isnot [System.Collections.Specialized.OrderedDictionary]) {
                        $validationMessage = "AdditionalRequirementRule must contain OrderedDictionary objects. Use New-IntuneWin32AppRequirementRule* functions."
                        if ($StrictGraph) { throw $validationMessage }
                        Write-Warning -Message $validationMessage
                        break
                    }
                    
                    if (-not $Rule.Contains("@odata.type")) {
                        $validationMessage = "AdditionalRequirementRule is missing required '@odata.type' property."
                        if ($StrictGraph) { throw $validationMessage }
                        Write-Warning -Message $validationMessage
                        break
                    }
                }
                
                Write-Verbose -Message "Adding $($AdditionalRequirementRule.Count) additional requirement rules to Win32 app body"
                $Win32AppBody.Add("requirementRules", $AdditionalRequirementRule)
            }
            if ($PSBoundParameters["ReturnCode"]) {
                Write-Verbose -Message "Processing return codes"
                
                # Retrieve default return codes
                $DefaultReturnCodes = Get-IntuneWin32AppDefaultReturnCode
                
                # Validate and add custom return codes
                foreach ($ReturnCodeItem in $ReturnCode) {
                    # Validate return code structure
                    if (-not $ReturnCodeItem.ContainsKey("returnCode")) {
                        $validationMessage = "ReturnCode object missing required 'returnCode' property"
                        if ($StrictGraph) { throw $validationMessage }
                        Write-Warning -Message $validationMessage
                        break
                    }
                    if (-not $ReturnCodeItem.ContainsKey("type")) {
                        $validationMessage = "ReturnCode object missing required 'type' property"
                        if ($StrictGraph) { throw $validationMessage }
                        Write-Warning -Message $validationMessage
                        break
                    }
                    
                    # Validate return code type
                    $ValidReturnCodeTypes = @("failed", "success", "softReboot", "hardReboot", "retry")
                    if ($ReturnCodeItem["type"] -notin $ValidReturnCodeTypes) {
                        $validationMessage = "Invalid return code type: $($ReturnCodeItem['type']). Valid types are: $($ValidReturnCodeTypes -join ', ')"
                        if ($StrictGraph) { throw $validationMessage }
                        Write-Warning -Message $validationMessage
                        break
                    }
                    
                    $DefaultReturnCodes += $ReturnCodeItem
                }
                
                Write-Verbose -Message "Adding $($DefaultReturnCodes.Count) return codes to Win32 app body"
                $Win32AppBody.Add("returnCodes", $DefaultReturnCodes)
            }
            if ($PSBoundParameters["DetectionRule"]) {
                # Validate detection rule objects
                Write-Verbose -Message "Validating detection rule objects"
                
                # Define valid detection rule types
                $ValidDetectionTypes = @(
                    "#microsoft.graph.win32LobAppFileSystemDetection",
                    "#microsoft.graph.win32LobAppRegistryDetection",
                    "#microsoft.graph.win32LobAppProductCodeDetection",
                    "#microsoft.graph.win32LobAppPowerShellScriptDetection"
                )
                
                # Validate each detection rule
                foreach ($Rule in $DetectionRule) {
                    # Check if rule is an OrderedDictionary
                    if ($Rule -isnot [System.Collections.Specialized.OrderedDictionary]) {
                        $validationMessage = "Detection rule must be of type OrderedDictionary. Use New-IntuneWin32AppDetectionRule* functions to create detection rules."
                        if ($StrictGraph) { throw $validationMessage }
                        Write-Warning -Message $validationMessage
                        break
                    }
                    
                    # Check if rule has @odata.type property
                    if (-not $Rule.Contains("@odata.type")) {
                        $validationMessage = "Detection rule is missing required '@odata.type' property. Use New-IntuneWin32AppDetectionRule* functions to create detection rules."
                        if ($StrictGraph) { throw $validationMessage }
                        Write-Warning -Message $validationMessage
                        break
                    }
                    
                    # Validate @odata.type value
                    if ($Rule["@odata.type"] -notin $ValidDetectionTypes) {
                        $validationMessage = "Invalid detection rule type: $($Rule['@odata.type']). Valid types are: $($ValidDetectionTypes -join ', ')"
                        if ($StrictGraph) { throw $validationMessage }
                        Write-Warning -Message $validationMessage
                        break
                    }
                }
                
                # Validate that correct detection rules have been passed on command line, only 1 PowerShell script based detection rule is allowed
                if (($DetectionRule.'@odata.type' -contains "#microsoft.graph.win32LobAppPowerShellScriptDetection") -and (@($DetectionRule).'@odata.type'.Count -gt 1)) {
                    $validationMessage = "Multiple PowerShell Script detection rules were detected, this is not a supported configuration"
                    if ($StrictGraph) { throw $validationMessage }
                    Write-Warning -Message $validationMessage
                    break
                }
                
                # Add detection rules to Win32 app body object
                Write-Verbose -Message "Detection rule objects passed validation checks, attempting to add to existing Win32 app body"
                $Win32AppBody.Add("detectionRules", $DetectionRule)
            }

            try {
                # Preserve legacy verbose output unless preview or confirmation is requested.
                $checkAction = $StrictGraph -or $WhatIfPreference -or $ConfirmPreference -in 'Low', 'Medium'
                if ($checkAction -and -not $PSCmdlet.ShouldProcess($Win32AppID, 'Update Win32 app')) { return }
                # Attempt to call Graph and update Win32 app
                $Win32AppResponse = Invoke-MSGraphOperation -Patch -APIVersion "Beta" -Resource "deviceAppManagement/mobileApps/$($Win32AppID)" -Body ($Win32AppBody | ConvertTo-Json -Depth 3) -ErrorAction "Stop" -StrictGraph:$StrictGraph
                if ($StrictGraph -and $null -ne $Win32AppResponse) {
                    $type = $Win32AppResponse.'@odata.type'
                    $wrongType = $null -ne $type -and ($type -isnot [string] -or $type -ne '#microsoft.graph.win32LobApp')
                    if ($wrongType -or $Win32AppResponse.id -isnot [string] -or $Win32AppResponse.id -ne $Win32AppID) {
                        throw (Get-GraphErrorRecord -ErrorId GraphWriteOutcomeUnknown -Method PATCH -Detail 'Unexpected app in the update response.')
                    }
                }
                Write-Verbose -Message "Successfully updated Win32 app object with ID: $($Win32AppID)"
                
                # Return the updated app object
                return $Win32AppResponse
            }
            catch [System.Exception] {
                if ($StrictGraph) { throw }
                Write-Warning -Message "An error occurred while update Win32 app object. Error message: $($_.Exception.Message)"
                throw
            }
        }
        else {
            Write-Verbose -Message "Query for Win32 app returned an empty result, no apps matching the specified search criteria with ID '$($ID)' was found"
        }
    }
}