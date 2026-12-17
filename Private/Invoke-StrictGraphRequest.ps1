function Invoke-StrictGraphRequest {
    # Retry a single page in isolation. A lost write response is not evidence
    # that the write failed. Only an explicit throttling refusal permits retry.
    [CmdletBinding()]
    [OutputType([object], [object[]])]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Request,

        [Parameter(Mandatory = $true)]
        [int]$MaxAttempts
    )

    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        try {
            $response = Invoke-RestMethod @Request
            return ,$response
        }
        catch {
            $httpResponse = $_.Exception.Response
            $status = [int]$httpResponse.StatusCode
            $method = $Request.Method
            if ($method -ne 'GET' -and ($status -lt 400 -or $status -eq 408 -or $status -ge 500)) {
                throw (Get-GraphErrorRecord -ErrorId GraphWriteOutcomeUnknown -Method $method -StatusCode $status)
            }

            $delay = $null
            if ($attempt -lt $MaxAttempts) {
                if ($status -eq 429) {
                    $delay = Get-GraphRetryAfter -Headers $httpResponse.Headers
                }
                elseif ($method -eq 'GET' -and $status -in 502, 503, 504) {
                    $delay = [Math]::Min(120, [Math]::Pow(2, $attempt)) + (Get-Random -Minimum 5 -Maximum 30)
                }
            }
            if ($null -eq $delay) {
                throw (Get-GraphErrorRecord -ErrorId GraphRequestFailed -Method $method -StatusCode $status)
            }

            Write-Warning -Message "Graph $method returned HTTP $status. Retrying in $delay seconds (Attempt $attempt of $MaxAttempts)"
            Start-Sleep -Seconds $delay
        }
    }
}
