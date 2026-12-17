function Invoke-AzureStorageBlobUploadRenew {
    <#
    .SYNOPSIS
        Renew the SAS URI.

    .DESCRIPTION
        Renew the SAS URI.

        This is a modified function that was originally developed by Dave Falkus and is available here:
        https://github.com/microsoftgraph/powershell-intune-samples/blob/master/LOB_Application/Win32_Application_Add.ps1

    .PARAMETER StrictGraph
        Stop on failed or incomplete Graph requests and prevent automatic retries of ambiguous writes.

    .NOTES
        Author:      Nickolaj Andersen
        Contact:     @NickolajA
        Created:     2020-01-04
        Updated:     2026-12-16

        Version history:
        1.0.0 - (2020-01-04) Function created
        1.0.1 - (2021-03-15) Fixed an issue where SAS Uri renewal wasn't working correctly
        1.0.2 - (2024-06-03) Added loop to check the status of the SAS URI renewal
        1.0.3 - (2026-12-16) Propagate strict Graph handling through renewal and readback.
    #>

    param(
        [parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Resource,

        [Parameter()]
        [switch]$StrictGraph
    )
    # The upload helpers already receive a resource rooted at deviceAppManagement.
    $fileResource = "deviceAppManagement/$Resource"
    if ($StrictGraph -and $Resource.StartsWith('deviceAppManagement/')) {
        $fileResource = $Resource
    }
    $fileId = $Resource.Split('/')[-1]
    $null = Invoke-MSGraphOperation -Post -StrictGraph:$StrictGraph -APIVersion "Beta" -Resource "$fileResource/renewUpload" -Body "{}"

    # Loop to wait for the renewal process to complete and check the status
    $attempts = 0
    $maxAttempts = 3
    $waitTime = 5 # seconds

    while ($attempts -lt $maxAttempts) {
        $FilesProcessingRequest = Invoke-MSGraphOperation -Get -StrictGraph:$StrictGraph -ExpectedId $fileId -APIVersion "Beta" -Resource $fileResource
        if ($StrictGraph -and $FilesProcessingRequest.uploadState -isnot [string]) {
            throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid -Method GET -Detail 'Expected a single upload renewal state.')
        }
        if ($FilesProcessingRequest.uploadState -eq "azureStorageUriRenewalSuccess") {
            $uri = $null
            if ($StrictGraph -and ($FilesProcessingRequest.azureStorageUri -isnot [string] -or
                -not [uri]::TryCreate($FilesProcessingRequest.azureStorageUri, [UriKind]::Absolute, [ref]$uri) -or $uri.Scheme -ne 'https')) {
                throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid -Method GET -Detail 'Expected an HTTPS renewal URI.')
            }
            return $FilesProcessingRequest.azureStorageUri
        } elseif ($FilesProcessingRequest.uploadState -eq "azureStorageUriRenewalFailed") {
            throw "SAS Uri renewal failed"
        }
        $attempts++
        Start-Sleep -Seconds $waitTime
    }
    throw "SAS Uri renewal did not complete in the expected time"
}
