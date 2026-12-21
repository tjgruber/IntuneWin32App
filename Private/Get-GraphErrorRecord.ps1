function Get-GraphErrorRecord {
    # Keep classification stable across wrappers. Do not include tokens, request
    # bodies, continuation URLs or raw service/transport messages in the error.
    [CmdletBinding()]
    [OutputType([System.Management.Automation.ErrorRecord])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('GraphAuthenticationFailed', 'GraphWriteOutcomeUnknown', 'GraphRequestFailed', 'GraphResponseInvalid')]
        [string]$ErrorId,

        [string]$Method,

        [int]$StatusCode,

        [string]$Operation,

        [int]$Page,

        [string]$Detail
    )

    $category = [System.Management.Automation.ErrorCategory]::InvalidOperation
    $status = if ($StatusCode) { " (HTTP $StatusCode)" }
    $message = switch ($ErrorId) {
        'GraphAuthenticationFailed' {
            $category = [System.Management.Automation.ErrorCategory]::AuthenticationError
            'Graph authentication failed. Reconnect using Connect-MSIntuneGraph.'
        }
        'GraphWriteOutcomeUnknown' {
            "Graph $Method outcome unknown$status. Read back the resource before considering another write."
        }
        'GraphRequestFailed' {
            "Graph $Method request failed$status."
        }
        'GraphResponseInvalid' {
            $category = [System.Management.Automation.ErrorCategory]::InvalidData
            'Graph returned an incomplete or invalid response.'
        }
    }
    if ($Detail) { $message += " $Detail" }
    $exception = [System.InvalidOperationException]::new($message)
    $exception.Data['StatusCode'] = $StatusCode
    $exception.Data['Method'] = $Method
    if ($Operation) { $exception.Data['Operation'] = $Operation }
    if ($Page) { $exception.Data['Page'] = $Page }
    return [System.Management.Automation.ErrorRecord]::new($exception, $ErrorId, $category, $null)
}
