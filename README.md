# Overview
![PowerShell Gallery](https://img.shields.io/powershellgallery/dt/IntuneWin32App)

This module was created to provide means to automate the packaging, creation and publishing of Win32 applications in Microsoft Intune.

Currently the following functions are supported in the module:
- Add-IntuneWin32App
- Add-IntuneWin32AppAssignment
- Add-IntuneWin32AppAssignmentAllDevices
- Add-IntuneWin32AppAssignmentAllUsers
- Add-IntuneWin32AppAssignmentGroup
- Add-IntuneWin32AppDependency
- Add-IntuneWin32AppSupersedence
- Connect-MSIntuneGraph
- Expand-IntuneWin32AppPackage
- Get-IntuneWin32App
- Get-IntuneWin32AppAssignment
- Get-IntuneWin32AppDependency
- Get-IntuneWin32AppMetaData
- Get-IntuneWin32AppSupersedence
- Get-MSIMetaData
- New-IntuneWin32AppDependency
- New-IntuneWin32AppDetectionRule
- New-IntuneWin32AppDetectionRuleFile
- New-IntuneWin32AppDetectionRuleMSI
- New-IntuneWin32AppDetectionRuleRegistry
- New-IntuneWin32AppDetectionRuleScript
- New-IntuneWin32AppIcon
- New-IntuneWin32AppPackage
- New-IntuneWin32AppRequirementRule
- New-IntuneWin32AppRequirementRuleFile
- New-IntuneWin32AppRequirementRuleRegistry
- New-IntuneWin32AppRequirementRuleScript
- New-IntuneWin32AppReturnCode
- New-IntuneWin32AppSupersedence
- Remove-IntuneWin32App
- Remove-IntuneWin32AppAssignment
- Remove-IntuneWin32AppAssignmentAllDevices
- Remove-IntuneWin32AppAssignmentAllUsers
- Remove-IntuneWin32AppAssignmentById
- Remove-IntuneWin32AppAssignmentGroup
- Remove-IntuneWin32AppDependency
- Remove-IntuneWin32AppSupersedence
- Set-IntuneWin32App
- Update-IntuneWin32AppPackageFile

## Installing the module from PSGallery
The IntuneWin32App module is published to the PowerShell Gallery. Install it on your system by running the following in an elevated PowerShell console:
```PowerShell
Install-Module -Name "IntuneWin32App" -AcceptLicense
```

## Module dependencies
As of version 1.5.0, the IntuneWin32App module has **no external dependencies**. The module now uses native OAuth 2.0 implementation for all authentication flows, eliminating the need for MSAL.PS or any other third-party modules.

## Authentication
The IntuneWin32App module uses the `Connect-MSIntuneGraph` function to authenticate with Microsoft Graph API. As of version 1.5.0, the module implements native OAuth 2.0 flows without external dependencies.

### Authentication Requirements
- **TenantID**: Your Entra ID tenant ID or domain (e.g., "name.onmicrosoft.com")
- **ClientID**: Application (client) ID from your Entra ID app registration (required as of v1.5.0)

### Supported Authentication Flows

#### Interactive Authentication (Default)
Uses OAuth 2.0 Authorization Code flow with PKCE. Opens browser for user sign-in:
```PowerShell
Connect-MSIntuneGraph -TenantID "name.onmicrosoft.com" -ClientID "<your-client-id>"
```

#### Device Code Flow
For environments without interactive browser access (e.g., remote sessions, SSH, Windows Terminal):
```PowerShell
Connect-MSIntuneGraph -TenantID "name.onmicrosoft.com" -ClientID "<your-client-id>" -DeviceCode
```
Displays a URL and code for authentication on another device.

#### Client Secret Flow
For unattended automation and CI/CD pipelines:
```PowerShell
$ClientSecret = "<your-client-secret>"
Connect-MSIntuneGraph -TenantID "name.onmicrosoft.com" -ClientID "<your-client-id>" -ClientSecret $ClientSecret
```

#### Custom Scopes
Customize the requested permission scopes if needed:
```PowerShell
$CustomScopes = @("DeviceManagementApps.ReadWrite.All", "offline_access")
Connect-MSIntuneGraph -TenantID "name.onmicrosoft.com" -ClientID "<your-client-id>" -Scopes $CustomScopes
```

### Entra ID App Registration Requirements
Your Entra ID app registration must have:

**Required API Permissions (Delegated):**
- `DeviceManagementApps.ReadWrite.All` - Create, read, update, delete Win32 apps
- `DeviceManagementConfiguration.ReadWrite.All` - Manage Assignments and Filters
- `DeviceManagementRBAC.Read.All` - Read role-based access control
- `Group.Read.All` - Read Entra ID groups (required for group-based assignments)

**Optional API Permissions:**
- `GroupMember.Read.All` - Read group membership (for validation)

**Authentication Configuration:**
- **Redirect URI**: `http://localhost` (for Interactive flow)
- **Public client**: Yes (for Interactive and Device Code flows)
- **Admin consent**: May be required depending on your organization's policies

**Note**: The module automatically requests `offline_access` scope to enable refresh token functionality for long-running sessions.

## Categories

Use the original category names with `-CategoryName`. The module escapes the names in Graph filters, including embedded apostrophes and literal plus signs. Before an app is created or updated, each distinct name must resolve to one matching category with a distinct ID. If a lookup fails, the default command warns and stops the entire operation, including unrelated changes in the same request. Strict calls throw. Check the available names with `Get-IntuneWin32AppCategory -List` before trying again.

## Selecting apps and preserving relationships

Before updating app properties, replacing a package, changing relationships or adding an assignment, the module checks that Graph returned one app with the requested ID. A different app type, an empty response or a collection stops the operation. An omitted type is accepted for compatibility. The write uses the ID you supplied.

Adding an assignment requires a complete list of existing assignments with distinct IDs and recognizable targets. A valid empty list allows the add. A failed or incomplete read stops it. Default calls warn and return. Calls with `-StrictGraph` throw. Default duplicate detection is unchanged. Use `-StrictGraph` to check existing assignments by target and intent across pages.

For removals, prefer the app ID. A display-name pattern must resolve to exactly one Win32 app. If the lookup is incomplete or ambiguous, the command warns and stops. Check the returned app IDs before trying again. Assignment removal checks all assignment IDs and targets before the first delete. A group target must have a valid group ID. All-users and all-devices targets cannot carry a group ID. An unknown target type stops removal.

Adding or removing dependencies submits the updated set of dependencies together with the app's existing supersedence relationships. The same rule applies in reverse when changing supersedence. An incomplete relationship read stops the update. After a warning, verify the current relationships before retrying. The four relationship commands support `-WhatIf` and `-Confirm`. A preview reads the current data without submitting an update.

## Strict Graph requests

Use `-StrictGraph` on each supported call that needs terminating errors and complete results. The option applies to that call and its nested Graph requests. It does not change the defaults for other calls in the session.

| Commands | Behavior with `-StrictGraph` |
| --- | --- |
| `Connect-MSIntuneGraph` | Authentication failures after parameter binding clear sign-in state and throw. An explicit refresh requires the same tenant and client and does not fall back to interactive sign-in. |
| `Get-IntuneWin32App`, `Get-IntuneWin32AppAssignment` | Buffer results through all pages and nested lookups. Reject malformed responses, mismatched IDs, incomplete counts and repeated pages. Strict assignment results include `AppID`, `AssignmentID` and `AutoUpdateSettings`. Resolving group names also requires sufficient group read permissions. |
| `Add-IntuneWin32App`, `Set-IntuneWin32App`, `Remove-IntuneWin32App` | Stop on failed Graph operations. Specify the app ID for removal. |
| Assignment add and remove commands for groups, all users and all devices, plus `Remove-IntuneWin32AppAssignment` | Check target identity and intent before adding. Require a complete read for bulk removals. Specify the app ID for removal and add `-AllAssignments` for app-wide removal. |

Stop if sign-in fails. Authentication state is shared within the runspace. Use a fresh session when changing tenants. Default sign-in failures and parameter binding errors can leave an earlier session available.

The app and assignment commands listed here honor `-WhatIf` and `-Confirm` with or without `-StrictGraph`. A preview can still make read requests.

### Handling failures

Strict Graph requests require an HTTP 2xx response and do not follow redirects. GET requests can retry HTTP 502, 503 and 504. Any method can retry HTTP 429 with a valid `Retry-After` delay or HTTP date. A wait over 120 seconds ends the call. Each request has a timeout of at most 120 seconds. A paged operation allows ten attempts per page, including the initial request, up to 1,000 pages and a shared 15-minute budget for requests and waits. A write with an uncertain outcome is never automatically repeated. The Graph policy is separate from Azure Storage block transfer retries.

| Error ID | Meaning |
| --- | --- |
| `GraphWriteOutcomeUnknown` | A POST, PATCH, PUT or DELETE may have taken effect. Examples include a timeout, lost connection, server error or missing ID on a create. |
| `GraphRequestFailed` | A read failed or a write was refused. Inspect `$_.Exception.Data['StatusCode']` and `$_.Exception.Data['Method']`. A status of zero means there was no HTTP status. |
| `GraphResponseInvalid` | A read returned malformed or incomplete data. |
| `GraphAuthenticationFailed` | The session was missing or unusable, or sign-in or token renewal failed. |

For strict HTTP failures inspect `$_.Exception.Data['Operation']` and `$_.Exception.Data['Page']` alongside the method and status. These fields identify the resource type and one-based page without exposing URLs or tokens. For example, `Group` identifies a related group request and `Assignments` identifies the assignment collection.

After an uncertain write, read the resource and compare its complete state with what you requested. Allow for delayed visibility. Retry only if you can establish that the write was not applied. Stop for reconciliation when you cannot tell. A 404 during pagination or a related group lookup does not establish that the app is missing. Bulk operations can complete some changes before stopping.

### Capturing a created app ID

Supply `-CreatedAppId` with a writable reference to an untyped or string variable to capture the ID immediately after Graph creates the app. Use a plain variable. A reference to a property such as `([ref]$record.id)` can point to a temporary copy. Copy the variable into your record in a `finally` block if needed. The reference is cleared on entry. It remains available if a later category link, upload, commit or read fails. The reference alone does not indicate that the upload succeeded. Initialize the variable before every call in case parameter binding fails. If variable validation rejects the returned ID, retrieve it from `$_.Exception.Data['CreatedAppId']` in the catch block.

```powershell
# Use the same creation parameters as in the examples below.
$createdId = $null
try {
    $app = Add-IntuneWin32App @appParameters -StrictGraph -CreatedAppId ([ref]$createdId)
}
catch {
    if ($createdId) { Write-Warning -Message "Check app $createdId before retrying." }
    throw
}
```

Strict creation checks the archive and extracts the payload before creating an app. With `-UseAzCopy` and content of at least 100 MB, install AzCopy on PATH first. Strict mode checks for the executable before creating the app. Smaller packages use native upload. Default mode retains its existing download and fallback behavior.

Strict creation allows up to 120 checks per file-processing stage and verifies the final committed content version. A delayed read can therefore require reconciliation. A failure during an AzCopy transfer stops the strict call. Supplying only `-CreatedAppId` keeps default request handling, including legacy retries.

### Targeting one assignment

`-FilterID` on a group inclusion enables strict handling and requires an explicit `-FilterMode`. It sends the supplied ID directly. The caller must verify that the ID belongs to the intended filter and tenant. A strict `-FilterName` lookup also requires a mode and exactly one literal, case-insensitive name match. Choose either name or ID. Omitting both sends an unfiltered assignment. Legacy name lookups still support wildcard matching and can proceed without a filter after an unsuccessful lookup.

```powershell
$target = @{
    ID         = $app.id
    GroupID    = $groupId
    Intent     = 'required'
    FilterID   = $filterId
    FilterMode = 'Include'
}
Add-IntuneWin32AppAssignmentGroup -Include @target -StrictGraph

$assignments = @(Get-IntuneWin32AppAssignment -ID $app.id -StrictGraph)
$matchesForRemoval = @($assignments | Where-Object {
    $_.GroupID -eq $groupId -and $_.GroupMode -eq 'Include' -and $_.Intent -eq 'required'
})
if ($matchesForRemoval.Count -ne 1) { throw 'Expected one matching assignment.' }
Remove-IntuneWin32AppAssignmentById -AppID $app.id -AssignmentID $matchesForRemoval[0].AssignmentID -WhatIf
```

Review the selected ID and settings before removing `-WhatIf`. `Remove-IntuneWin32AppAssignmentById` requires both IDs and always uses strict Graph handling. It can only target one assignment. Strict reads reject an inconsistent filter mode and ID before returning assignments or using them for changes.

Strict duplicate detection compares group ID, inclusion or exclusion, and intent. A duplicate produces a warning without another POST. A response with a conflicting intent, target or filter raises `GraphWriteOutcomeUnknown`. Always verify the result by reading it back. Compare the filter and settings separately. Strict assignment adds can carry forward an existing deadline, including a past date. For UTC mode, pass a UTC date or an explicit offset. For device-local time, pass the intended clock fields as a DateTime with unspecified kind and set `-UseLocalTime $true`.

Strict adds reject restart details without an enabled grace period and local-time settings without an availability or deadline time. An explicit auto-update setting requires an available assignment on an app that supersedes another app. Strict updates honor explicitly supplied false values for featured status and available uninstall.

### Reading dates in strict mode

Strict Graph responses preserve ISO 8601 timestamps as strings on Windows PowerShell 5.1 and PowerShell 7.5 or later. On PowerShell 7.0 through 7.4, the built-in JSON parser converts recognized timestamps to `DateTime` values. An explicit offset can become the host's local time. Default calls continue to use `Invoke-RestMethod`.

When comparing `InstallTimeSettings`, check `useLocalTime` first. For UTC assignments, compare the instants in UTC, including fractional seconds. For device-local assignments, compare the clock fields as supplied, even when the timestamp ends in `Z`. Avoid converting those fields to the host's time zone.

### Removing multiple assignments

**`Remove-IntuneWin32AppAssignment` is a bulk command.** Existing calls with only `-ID` or `-DisplayName` still request removal of every assignment on the app. The command now honors `-WhatIf` even for those calls.

For an explicit bulk operation use `Remove-IntuneWin32AppAssignment -ID $app.id -AllAssignments -WhatIf` to preview the scope. `-AllAssignments` enables strict handling. Supplying `-StrictGraph` without `-AllAssignments` stops before the first request. `Remove-IntuneWin32AppAssignmentGroup` removes every assignment for a group, across intents.

## Offline tests

Run the following from the repository root in a fresh PowerShell process with Pester 5.7.1 installed. Use `-PesterVersion 6.3.0` to select that installed version. The runner rejects empty or incomplete results. The tests import the local module and simulate HTTP, token validation, process execution and sleeps. They require no tenant or credentials.

```powershell
./Tests/Invoke-Tests.ps1
```

## Encoding recommendations
When for instance UTF-8 encoding is required, ensure the file is encoded with UTF-8 with BOM, this should address some problems reported in the past where certain characters was not shown correctly in the MEM portal.

Below is a screenshot from Visual Studio Code where the encoding is set accordingly:

![image](https://user-images.githubusercontent.com/14348341/193473947-bf7d615e-c4b1-4335-a62c-7b0b899724e4.png)

## Get existing Win32 apps
Get-IntuneWin32App function can be used to retrieve existing Win32 apps in Microsoft Intune. Retrieving an existing Win32 app could either be done passing the display name of the app, which performs a wildcard search meaning it's not required to specify the full name of the Win32 app. The ID if a specific Win32 app could also be used for this function. Additionally, by not specifying either a display name or an ID, all Win32 apps available will be retrieved. Below are a few examples of how this function could be used:
```PowerShell
# Get all Win32 apps
Get-IntuneWin32App -Verbose

# Get a specific Win32 app by it's display name
Get-IntuneWin32App -DisplayName "7-zip" -Verbose

# Get a specific Win32 app by it's id
Get-IntuneWin32App -ID "<Win32 app ID>" -Verbose
```

## Package application source files into Win32 app package (.intunewin)
Use the New-IntuneWin32AppPackage function in the module to create a content package for a Win32 app. MSI, EXE and script-based applications are supported by this function. This function automatically downloads the IntuneWinAppUtil.exe application that's essentially the engine behind the packaging and encryption process. The utility will be downloaded to the temporary directory of the user running the function, more specifically the location of the environment variable %TEMP%. If required, a custom path to where IntuneWinAppUtil.exe already exists is possible to pass to the function using the IntuneWinAppUtilPath parameter. In the sample below, application source files for 7-Zip including the setup file are specified and being packaged into an .intunewin encrypted file. Package will be exported to the output folder.
```PowerShell
# Package MSI as .intunewin file
$SourceFolder = "C:\Win32Apps\Source\7-Zip"
$SetupFile = "7z1900-x64.msi"
$OutputFolder = "C:\Win32Apps\Output"
New-IntuneWin32AppPackage -SourceFolder $SourceFolder -SetupFile $SetupFile -OutputFolder $OutputFolder -Verbose
```

## Create a new MSI based installation as a Win32 app
Use the New-IntuneWin32AppPackage function to first create the packaged Win32 app content file (.intunewin). Then call the Add-IntuneWin32App function to create a new Win32 app in Microsoft Intune. This function has dependencies for other functions in the module. For instance when passing the detection rule for the Win32 app, you need to use the New-IntuneWin32AppDetectionRule function to create the required input object. Below is an example how the dependent functions in this module can be used together with the Add-IntuneWin32App function to successfully upload a packaged Win32 app content file to Microsoft Intune:
```PowerShell
# Get MSI meta data from .intunewin file
$IntuneWinFile = "C:\Win32Apps\Output\7z1900-x64.intunewin"
$IntuneWinMetaData = Get-IntuneWin32AppMetaData -FilePath $IntuneWinFile

# Create custom display name like 'Name' and 'Version'
$DisplayName = $IntuneWinMetaData.ApplicationInfo.Name + " " + $IntuneWinMetaData.ApplicationInfo.MsiInfo.MsiProductVersion
$Publisher = $IntuneWinMetaData.ApplicationInfo.MsiInfo.MsiPublisher

# Create requirement rule for Intel/AMD platforms and Windows 10 20H2
# Note: Use "AllWithARM64" for universal targeting, or "arm64" for ARM64 only
$RequirementRule = New-IntuneWin32AppRequirementRule -Architecture "x64x86" -MinimumSupportedWindowsRelease "20H2"

# Create MSI detection rule
$DetectionRule = New-IntuneWin32AppDetectionRuleMSI -ProductCode $IntuneWinMetaData.ApplicationInfo.MsiInfo.MsiProductCode -ProductVersionOperator "greaterThanOrEqual" -ProductVersion $IntuneWinMetaData.ApplicationInfo.MsiInfo.MsiProductVersion

# Add new MSI Win32 app
Add-IntuneWin32App -FilePath $IntuneWinFile -DisplayName $DisplayName -Description "Install 7-zip application" -Publisher $Publisher -InstallExperience "system" -RestartBehavior "suppress" -DetectionRule $DetectionRule -RequirementRule $RequirementRule -Verbose
```

## Create a new EXE/script based installation as a Win32 app
Use the New-IntuneWin32AppPackage function to first create the packaged Win32 app content file (.intunewin). Then call the Add-IntuneWin32App much like the example above illustrates for a MSI installation based Win32 app. Apart from the above example, for an EXE/script based Win32 app, a few other parameters are required:
- InstallCommandLine
- UninstallCommandLine

The detection rule is also constructed differently, for example in the below script it's using a PowerShell script as the detection logic. In the example below a Win32 app is created that's essentially a PowerShell script that executes and another PowerShell script used for detection:
```PowerShell
# Get MSI meta data from .intunewin file
$IntuneWinFile = "C:\Win32Apps\Output\Enable-BitLockerEncryption.intunewin"
$IntuneWinMetaData = Get-IntuneWin32AppMetaData -FilePath $IntuneWinFile

# Create custom display name like 'Name' and 'Version'
$DisplayName = "Enable BitLocker Encryption 1.0"

# Create requirement rule for Intel/AMD platforms and Windows 10 20H2
$RequirementRule = New-IntuneWin32AppRequirementRule -Architecture "x64x86" -MinimumSupportedWindowsRelease "20H2"

# Create PowerShell script detection rule
$DetectionScriptFile = "C:\Win32Apps\Output\Get-BitLockerEncryptionDetection.ps1"
$DetectionRule = New-IntuneWin32AppDetectionRuleScript -ScriptFile $DetectionScriptFile -EnforceSignatureCheck $false -RunAs32Bit $false

# Add new EXE Win32 app
$InstallCommandLine = "powershell.exe -ExecutionPolicy Bypass -File .\Enable-BitLockerEncryption.ps1"
$UninstallCommandLine = "cmd.exe /c"
Add-IntuneWin32App -FilePath $IntuneWinFile -DisplayName $DisplayName -Description "Start BitLocker silent encryption" -Publisher "MSEndpointMgr" -InstallExperience "system" -RestartBehavior "suppress" -DetectionRule $DetectionRule -RequirementRule $RequirementRule -ReturnCode $ReturnCode -InstallCommandLine $InstallCommandLine -UninstallCommandLine $UninstallCommandLine -Verbose
```

## Architecture Targeting (New in v1.5.0)
The module now supports comprehensive architecture targeting including ARM64 devices. Use the `-Architecture` parameter in `New-IntuneWin32AppRequirementRule` with the following options:

- **`x64`**: 64-bit Intel/AMD processors only
- **`x86`**: 32-bit Intel/AMD processors only
- **`arm64`**: ARM64 processors only (new in v1.5.0)
- **`x64x86`**: Both 64-bit and 32-bit Intel/AMD processors
- **`AllWithARM64`**: All architectures including ARM64 (universal targeting)

Example for ARM64-compatible deployment:
```PowerShell
# Target all architectures including ARM64 devices
$RequirementRule = New-IntuneWin32AppRequirementRule -Architecture "AllWithARM64" -MinimumSupportedWindowsRelease "W10_21H2"

# Target ARM64 devices only
$RequirementRule = New-IntuneWin32AppRequirementRule -Architecture "arm64" -MinimumSupportedWindowsRelease "W10_21H2"
```

## Updating Win32 Apps Post-Deployment (Enhanced in v1.5.0)
The `Set-IntuneWin32App` function now supports extensive post-deployment modifications:

```PowerShell
# Get existing Win32 app
$Win32App = Get-IntuneWin32App -DisplayName "7-Zip" -Verbose

# Update detection rule
$NewDetectionRule = New-IntuneWin32AppDetectionRuleFile -Path "C:\Program Files\7-Zip" -FileOrFolderName "7z.exe" -FileDetectionType "exists"
Set-IntuneWin32App -ID $Win32App.id -DetectionRule $NewDetectionRule -Verbose

# Update app icon
$IconFile = "C:\Win32Apps\Icons\new-icon.png"
$NewIcon = New-IntuneWin32AppIcon -FilePath $IconFile
Set-IntuneWin32App -ID $Win32App.id -Icon $NewIcon -Verbose

# Update install and uninstall commands
Set-IntuneWin32App -ID $Win32App.id -InstallCommandLine "msiexec /i setup.msi /quiet" -UninstallCommandLine "msiexec /x {GUID} /quiet" -Verbose

# Update requirement rule for ARM64 support
$NewRequirementRule = New-IntuneWin32AppRequirementRule -Architecture "AllWithARM64" -MinimumSupportedWindowsRelease "W10_21H2"
Set-IntuneWin32App -ID $Win32App.id -RequirementRule $NewRequirementRule -Verbose
```

## Selective Assignment Removal (New in v1.5.0)
Remove specific assignment types without affecting others:

```PowerShell
# Get Win32 app
$Win32App = Get-IntuneWin32App -DisplayName "7-Zip" -Verbose

# Remove all 'All Users' assignments (available, required, uninstall)
Remove-IntuneWin32AppAssignmentAllUsers -ID $Win32App.id -Verbose

# Remove all 'All Devices' assignments
Remove-IntuneWin32AppAssignmentAllDevices -ID $Win32App.id -Verbose

# Group assignments remain intact


## Additional parameters for Add-IntuneWin32App function
When creating a Win32 app, additional configuration is possible when using the Add-IntuneWin32App function. It's possible to set the icon for the Win32 app using the Icon parameter. If desired, it's also possible to add custom, in addition to the default, return codes by adding the ReturnCode parameter. Below is an example of how the Add-IntuneWin32App function could be extended with those parameters by using the New-IntuneWin32AppIcon and New-IntuneWin32AppReturnCode functions:

```PowerShell
# Create custom return code
$ReturnCode = New-IntuneWin32AppReturnCode -ReturnCode 1337 -Type "retry"

# Convert image file to icon
$ImageFile = "C:\Win32Apps\Logos\Image.png"
$Icon = New-IntuneWin32AppIcon -FilePath $ImageFile
```

## Create a Win32 app assignment
IntuneWin32App module also supports adding assignments. Since version 1.2.0, functionality for creating an assignment for an existing Win32 app in Microsoft Intune (or one created with the Add-IntuneWin32App function), are aligned with the new functionality released for Win32 apps over the recent service releases of Intune, and includes the following taregeting possibilities:
- All Users
- All Devices
- Specified group

Assignments created with this module doesn't currently support specifying an installation deadline or available time. The assignment will by default be created with the settings for installation deadline and availability configured as 'As soon as possible'. Below is an example of how to add assignments using the module:
### Adding for a group
```PowerShell
# Get a specific Win32 app by it's display name
$Win32App = Get-IntuneWin32App -DisplayName "7-zip" -Verbose

# Add an include assignment for a specific Entra ID group
$GroupID = "<Entra ID group ID>"
Add-IntuneWin32AppAssignmentGroup -Include -ID $Win32App.id -GroupID $GroupID -Intent "available" -Notification "showAll" -Verbose
```
### Adding for all users
```PowerShell
# Get a specific Win32 app by it's display name
$Win32App = Get-IntuneWin32App -DisplayName "7-zip" -Verbose

# Add assignment for all users
Add-IntuneWin32AppAssignmentAllUsers -ID $Win32App.id -Intent "available" -Notification "showAll" -Verbose
```
### Adding for all devices
```PowerShell
# Get a specific Win32 app by it's display name
$Win32App = Get-IntuneWin32App -DisplayName "7-zip" -Verbose

# Add assignment for all devices
Add-IntuneWin32AppAssignmentAllDevices -ID $Win32App.id -Intent "available" -Notification "showAll" -Verbose
```

## Expand
The New-IntuneWin32AppPackage function packages and encrypts a Win32 app content file (.intunewin file). This file can be uncompressed using any decompression tool, e.g. 7-Zip. Inside the file resides a folder structure resides essentially two important files for that's required for the Expand-IntuneWin32AppPackage function. These two files, detection.xml <PackageName>.intunewin, was generated when IntuneWinAppUtil.exe executed. Detection.xml contains the encryption info, more specifically the encryptionKey and initializationVector details. <PackageName>.intunewin is the actual encrypted file, that with the encryptionKey and initializationVector info, can be decrypted. This function can 'expand', meaning to uncompress and decrypt the original Win32 app content file containing the two files already mentioned, but does not support decryption only of the <PackageName>.intunewin file that was already uploaded to Microsoft Intune for a given Win32 app and then later downloaded from the Azure Storage blob associated with that app. This is because Graph API does not expose the encryptionKey and initializationVector data once a Win32 app content file has been uploaded to Microsoft Intune. A request to expose this data in Graph API has been sent to Microsoft, but the future will tell if they decide to fullfil that request. Below is an example of how to use the Expand-IntuneWin32AppPackage function using the full Win32 app content file created either manually with IntuneWinAppUtil.exe or with the New-IntuneWin32AppPackage function:

```PowerShell
# Decode an existing Win32 app content file
$IntuneWinFile = "C:\Win32Apps\Output\7z1900-x64.intunewin"
Expand-IntuneWin32AppPackage -FilePath $IntuneWinFile -Force -Verbose
```

## Full example of packaging and creating a Win32 app
Below is an example that automates the complete process of creating the Win32 app content file, adding a new Win32 app in Microsoft Intune and assigns it to all users.

```PowerShell
# Authenticate to Microsoft Graph
Connect-MSIntuneGraph -TenantID "name.onmicrosoft.com" -ClientID "<your-client-id>"

# Package MSI as .intunewin file
$SourceFolder = "C:\Win32Apps\Source\7-Zip"
$SetupFile = "7z1900-x64.msi"
$OutputFolder = "C:\Win32Apps\Output"
$Win32AppPackage = New-IntuneWin32AppPackage -SourceFolder $SourceFolder -SetupFile $SetupFile -OutputFolder $OutputFolder -Verbose

# Get MSI meta data from .intunewin file
$IntuneWinFile = $Win32AppPackage.Path
$IntuneWinMetaData = Get-IntuneWin32AppMetaData -FilePath $IntuneWinFile

# Create custom display name like 'Name' and 'Version'
$DisplayName = $IntuneWinMetaData.ApplicationInfo.Name + " " + $IntuneWinMetaData.ApplicationInfo.MsiInfo.MsiProductVersion
$Publisher = $IntuneWinMetaData.ApplicationInfo.MsiInfo.MsiPublisher

# Create requirement rule for Intel/AMD platforms and Windows 10 20H2
$RequirementRule = New-IntuneWin32AppRequirementRule -Architecture "x64x86" -MinimumSupportedWindowsRelease "W10_20H2"  
  
# Create MSI detection rule
$DetectionRule = New-IntuneWin32AppDetectionRuleMSI -ProductCode $IntuneWinMetaData.ApplicationInfo.MsiInfo.MsiProductCode -ProductVersionOperator "greaterThanOrEqual" -ProductVersion $IntuneWinMetaData.ApplicationInfo.MsiInfo.MsiProductVersion

# Create custom return code
$ReturnCode = New-IntuneWin32AppReturnCode -ReturnCode 1337 -Type "retry"

# Convert image file to icon
$ImageFile = "C:\Win32Apps\Logos\7-Zip.png"
$Icon = New-IntuneWin32AppIcon -FilePath $ImageFile

# Add new MSI Win32 app
$Win32App = Add-IntuneWin32App -FilePath $IntuneWinFile -DisplayName $DisplayName -Description "Install 7-zip application" -Publisher $Publisher -InstallExperience "system" -RestartBehavior "suppress" -DetectionRule $DetectionRule -RequirementRule $RequirementRule -ReturnCode $ReturnCode -Icon $Icon -Verbose

# Add assignment for all users
Add-IntuneWin32AppAssignmentAllUsers -ID $Win32App.id -Intent "available" -Notification "showAll" -Verbose
```
