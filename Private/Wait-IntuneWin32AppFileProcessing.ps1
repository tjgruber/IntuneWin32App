function Wait-IntuneWin32AppFileProcessing {
    <#
    .SYNOPSIS
        Wait for contentVersions/files resource processing.

    .DESCRIPTION
        Wait for contentVersions/files resource processing.

    .PARAMETER StrictGraph
        Stop on failed or incomplete Graph requests and prevent automatic retries of ambiguous writes.

    .NOTES
        Author:      Nickolaj Andersen
        Contact:     @NickolajA
        Created:     2020-01-04
        Updated:     2026-12-16

        Version history:
        1.0.0 - (2020-01-04) Function created
        1.0.1 - (2026-12-16) Bound strict polling and verify each file response.
    #>

    param(
        [parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Stage,

        [parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Resource,

        [Parameter()]
        [switch]$StrictGraph
    )

    # Initialize poll counter for progressive backoff
    $PollCount = 0
    $maxPolls = 120
    $fileId = $Resource.Split('/')[-1]

    do {
        $GraphRequest = Invoke-MSGraphOperation -Get -StrictGraph:$StrictGraph -ExpectedId $fileId -APIVersion "Beta" -Resource $Resource
        $state = $GraphRequest.uploadState
        if ($StrictGraph) {
            if ($state -isnot [string]) {
                throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid -Method GET -Detail "Missing upload state while waiting for '$Stage'.")
            }

            # The first read after commit may still show the last completed allocation.
            if ($Stage -eq 'CommitFile' -and $state -in 'azureStorageUriRequestSuccess', 'azureStorageUriRenewalSuccess') {
                $state = 'commitFilePending'
            }
            if ($state -eq "$($Stage)Success") {
                if ($Stage -eq 'AzureStorageUriRequest') {
                    $uri = $null
                    if ($GraphRequest.azureStorageUri -isnot [string] -or
                        -not [uri]::TryCreate($GraphRequest.azureStorageUri, [UriKind]::Absolute, [ref]$uri) -or $uri.Scheme -ne 'https') {
                        throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid -Method GET -Detail 'Expected an HTTPS upload URI.')
                    }
                }
                return $GraphRequest
            }
            if ($state -in "$($Stage)Failed", "$($Stage)TimedOut") { throw "Intune file operation '$Stage' failed or timed out." }
            if ($state -ne "$($Stage)Pending") {
                throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid -Method GET -Detail "Unexpected upload state while waiting for '$Stage'.")
            }
            if ($PollCount + 1 -ge $maxPolls) { throw "Intune file operation '$Stage' is still pending after $maxPolls checks." }
        }

        switch ($state) {
            "$($Stage)Pending" {
                $PollCount++

                # Progressive backoff: 1s for first 5 polls, 3s for next 10 polls, 5s thereafter
                if ($PollCount -le 5) {
                    $WaitSeconds = 1
                }
                elseif ($PollCount -le 15) {
                    $WaitSeconds = 3
                }
                else {
                    $WaitSeconds = 5
                }

                Write-Verbose -Message "Intune service request for operation '$($Stage)' is in pending state (attempt $($PollCount)), waiting $($WaitSeconds) second(s)"
                Start-Sleep -Seconds $WaitSeconds
            }
            "$($Stage)Failed" {
                Write-Warning -Message "Intune service request for operation '$($Stage)' failed"
                return $GraphRequest
            }
            "$($Stage)TimedOut" {
                Write-Warning -Message "Intune service request for operation '$($Stage)' timed out"
                return $GraphRequest
            }
        }
    }
    until ($GraphRequest.uploadState -like "$($Stage)Success")
    Write-Verbose -Message "Intune service request for operation '$($Stage)' was successful with uploadState: $($GraphRequest.uploadState)"

    return $GraphRequest
}