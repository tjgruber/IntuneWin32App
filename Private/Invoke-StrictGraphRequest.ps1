function Invoke-StrictGraphRequest {
    # Retry a single page in isolation. Only an explicit throttling refusal
    # permits another write. The clock is shared across all pages.
    [CmdletBinding()]
    [OutputType([object])]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Request,

        [Parameter(Mandatory = $true)]
        [int]$MaxAttempts,

        [Parameter(Mandatory = $true)]
        [hashtable]$Context,

        [Parameter(Mandatory = $true)]
        [Diagnostics.Stopwatch]$Timer,

        [Parameter(Mandatory = $true)]
        [int]$MaxSeconds,

        [string[]]$WebParameters = (Get-Command -Name Invoke-WebRequest).Parameters.Keys
    )

    # Windows PowerShell can return a redirect without throwing. Inspect
    # StatusCode on the response itself before considering an empty body.
    $options = $Request.Clone()
    $options.UseBasicParsing = $true
    $options.MaximumRedirection = 0
    if ($WebParameters -contains 'MaximumRetryCount') { $options.MaximumRetryCount = 0 }
    if ($WebParameters -contains 'SkipHttpErrorCheck') { $options.SkipHttpErrorCheck = $false }

    $method = $Request.Method
    for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
        $remaining = [Math]::Floor($MaxSeconds - $Timer.Elapsed.TotalSeconds)
        if ($remaining -lt 1) {
            throw (Get-GraphErrorRecord -ErrorId GraphRequestFailed @Context -Detail 'Graph request time limit reached.')
        }
        $options.TimeoutSec = [Math]::Min(120, [int]$remaining)
        if ($WebParameters -contains 'OperationTimeoutSeconds') {
            $options.OperationTimeoutSeconds = $options.TimeoutSec
        }

        $failed = $false
        try {
            $response = Invoke-WebRequest @options
        }
        catch {
            $failed = $true
            $response = $_.Exception.Response
        }

        $status = 0
        if ($response.StatusCode -is [int] -or $response.StatusCode -is [System.Net.HttpStatusCode]) {
            $status = [int]$response.StatusCode
        }
        $Context.StatusCode = $status
        if (-not $failed -and $status -ge 200 -and $status -lt 300) {
            try {
                $content = $response.Content
                if ($content -is [byte[]]) { $content = [Text.Encoding]::UTF8.GetString($content) }
                if ($null -eq $content -or ($content -is [string] -and $content.Length -eq 0)) { return }
                # A one-element JSON array would otherwise be unwrapped by
                # ConvertFrom-Json on older hosts and accepted as an object.
                if ($content -isnot [string] -or $content -notmatch '^\s*\{') { throw 'Expected a JSON object.' }
                $jsonOptions = @{ InputObject = $content; ErrorAction = 'Stop' }
                if ((Get-Command -Name ConvertFrom-Json).Parameters.ContainsKey('DateKind')) {
                    $jsonOptions.DateKind = 'String'
                }
                return ConvertFrom-Json @jsonOptions
            }
            catch {
                # Parser messages can contain raw response data.
                if ($method -eq 'GET') { throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid @Context) }
                throw (Get-GraphErrorRecord -ErrorId GraphWriteOutcomeUnknown @Context)
            }
        }

        if ($method -ne 'GET' -and ($status -lt 400 -or $status -eq 408 -or $status -ge 500)) {
            throw (Get-GraphErrorRecord -ErrorId GraphWriteOutcomeUnknown @Context)
        }

        $delay = $null
        if ($attempt -lt $MaxAttempts) {
            if ($status -eq 429) {
                $delay = Get-GraphRetryAfter -Headers $response.Headers
            }
            elseif ($method -eq 'GET' -and $status -in 502, 503, 504) {
                $delay = [Math]::Min(120.0, [Math]::Pow(2, $attempt) + (Get-Random -Minimum 5 -Maximum 30))
            }
        }
        if ($null -eq $delay -or $Timer.Elapsed.TotalSeconds + $delay + 1 -gt $MaxSeconds) {
            throw (Get-GraphErrorRecord -ErrorId GraphRequestFailed @Context)
        }

        Write-Warning -Message "Graph $method returned HTTP $status. Retrying in $delay seconds (Attempt $attempt of $MaxAttempts)"
        Start-Sleep -Seconds $delay
    }
}
