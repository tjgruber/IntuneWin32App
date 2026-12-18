function Get-GraphRetryAfter {
    # Windows PowerShell exposes WebHeaderCollection. PowerShell Core uses
    # HttpResponseHeaders, whose RetryAfter is a typed date or delta.
    [CmdletBinding()]
    [OutputType([int])]
    param(
        $Headers,

        [DateTimeOffset]$Now = [DateTimeOffset]::UtcNow
    )

    if ($null -eq $Headers) { return }
    if ($Headers -is [System.Collections.IDictionary] -or $Headers -is [System.Net.WebHeaderCollection]) {
        $value = $Headers['Retry-After']
    }
    else {
        $value = $Headers.RetryAfter
    }

    if ($null -eq $value -or @($value).Count -ne 1) { return }
    $text = ([string]$value).Trim()
    if ($text -match '^[0-9]+$') {
        $delay = 0
        if (-not [int]::TryParse($text, [ref]$delay)) { return }
    }
    else {
        $date = [DateTimeOffset]::MinValue
        $culture = [Globalization.CultureInfo]::InvariantCulture
        $styles = [Globalization.DateTimeStyles]::AssumeUniversal
        if (-not [DateTimeOffset]::TryParseExact($text, 'r', $culture, $styles, [ref]$date)) { return }
        $delay = [Math]::Max(1.0, [Math]::Ceiling(($date - $Now).TotalSeconds))
    }

    # Decline a long wait. Shortening it would retry before the service allows it.
    if ($delay -le 120) { return [int]$delay }
}
