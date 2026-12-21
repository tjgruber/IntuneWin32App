function Invoke-StrictGraphOperation {
    # Stage all pages before returning any objects. The same app/assignment ID
    # twice can hide a missing item even when the advertised total is correct.
    [CmdletBinding()]
    [OutputType([object], [System.Collections.Generic.List[object]])]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Request,

        [Parameter(Mandatory = $true)]
        [int]$MaxAttempts,

        [switch]$Collection,

        [string]$ExpectedId,

        [switch]$RequireId,

        [int]$MaxPages = 1000,

        [int]$MaxSeconds = 900
    )

    $method = $Request.Method
    $firstUri = [uri]$Request.Uri
    $context = @{
        Method     = $method
        Operation  = Get-GraphRequestOperation -Uri $firstUri
        Page       = 0
        StatusCode = 0
    }
    $pageParams = @{
        Request     = $Request
        MaxAttempts = $MaxAttempts
        Context     = $context
        Timer       = [Diagnostics.Stopwatch]::StartNew()
        MaxSeconds  = $MaxSeconds
    }
    $links = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $ids = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $items = [System.Collections.Generic.List[object]]::new()
    $total = $null
    do {
        $context.Page++
        $context.StatusCode = 0
        if ($context.Page -gt $MaxPages) {
            throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid @context -Detail 'Collection exceeded the page limit.')
        }
        if (-not $links.Add($Request.Uri)) {
            throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid @context -Detail 'Repeated continuation link.')
        }

        $page = Invoke-StrictGraphRequest @pageParams
        $next = $page.'@odata.nextLink'
        if ($method -ne 'GET') {
            # Never follow a continuation with a write verb. Some operations
            # return 204, while creates require an unambiguous resource ID.
            $empty = $null -eq $page -or ($page -is [string] -and $page.Length -eq 0)
            $object = $page -is [System.Collections.IDictionary] -or
                $page.PSObject.BaseObject -is [System.Management.Automation.PSCustomObject]
            if ($null -ne $next -or $null -ne $page.error -or $null -ne $page.value -or
                (-not $empty -and -not $object) -or ($RequireId -and -not (Test-GraphResourceId -Id $page.id))) {
                throw (Get-GraphErrorRecord -ErrorId GraphWriteOutcomeUnknown @context)
            }
            if (-not $empty) { return $page }
            return
        }

        if ($null -ne $page.error -or $page -is [array]) {
            throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid @context)
        }
        if (-not $Collection -and $null -eq $page.value) {
            if ($null -ne $next -or -not (Test-GraphResourceId -Id $page.id) -or
                ($ExpectedId -and $page.id -ne $ExpectedId)) {
                throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid @context -Detail 'Expected one matching resource.')
            }
            return $page
        }

        $Collection = $true
        if ($ExpectedId -or $page.value -isnot [array]) {
            throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid @context -Detail 'Expected a collection envelope.')
        }
        $count = $page.'@odata.count'
        if ($null -ne $count) {
            if (($count -isnot [int] -and $count -isnot [long]) -or $count -lt 0 -or
                ($null -ne $total -and $total -ne $count)) {
                throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid @context -Detail 'Invalid collection count.')
            }
            $total = $count
        }
        foreach ($item in $page.value) {
            if ($item -is [array] -or -not (Test-GraphResourceId -Id $item.id) -or -not $ids.Add($item.id)) {
                throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid @context -Detail 'Missing, invalid or repeated resource ID.')
            }
            $items.Add($item)
        }

        if ($null -ne $next) {
            $uri = $null
            if ($next -isnot [string] -or -not [uri]::TryCreate($next, [UriKind]::Absolute, [ref]$uri) -or
                $uri.Scheme -ne 'https' -or $uri.Authority -ne $firstUri.Authority -or
                $uri.UserInfo -or $uri.Fragment -or $uri.AbsolutePath -ne $firstUri.AbsolutePath) {
                throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid @context -Detail 'Invalid continuation link.')
            }
            $Request.Uri = $next
        }
    } while ($null -ne $next)

    if ($null -ne $total -and $items.Count -ne $total) {
        throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid @context -Detail 'Collection count mismatch.')
    }
    return $items
}
