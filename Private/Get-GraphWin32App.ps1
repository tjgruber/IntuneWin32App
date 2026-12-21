function Get-GraphWin32App {
    # The mobileApps endpoint also serves other platforms. Do not act on a
    # matching ID when Graph explicitly identifies a different app type.
    [CmdletBinding()]
    param(
        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]$ID,

        [switch]$ForWrite,

        [switch]$StrictGraph
    )

    $request = @{
        APIVersion  = 'Beta'
        StrictGraph = $StrictGraph
        ErrorAction = 'Stop'
    }
    if ($PSBoundParameters.ContainsKey('ID')) {
        $request.Resource = "deviceAppManagement/mobileApps/$ID"
        $request.ExpectedId = $ID
        $request.RequireSingleResource = $ForWrite
    }
    elseif ($ForWrite) {
        throw 'An app ID is required before a write.'
    }
    else {
        $request.Resource = 'deviceAppManagement/mobileApps?$filter=isof(''microsoft.graph.win32LobApp'')'
        $request.Collection = $true
    }

    try {
        $apps = Invoke-MSGraphOperation -Get @request
        if ($StrictGraph -or $ForWrite) {
            foreach ($app in $apps) {
                $type = $app.'@odata.type'
                if ($null -ne $type -and ($type -isnot [string] -or $type -ne '#microsoft.graph.win32LobApp')) {
                    throw (Get-GraphErrorRecord -ErrorId GraphResponseInvalid -Method GET -Detail 'Expected a Win32 app.')
                }
            }
        }
        return $apps
    }
    catch {
        if ($StrictGraph -or -not $ForWrite) { throw }
        Write-Warning -Message $_.Exception.Message
    }
}
