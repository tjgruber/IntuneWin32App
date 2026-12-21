function Resolve-AzCopyPath {
    # Strict creation needs an installed executable before the first write.
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $application = Get-Command -Name azcopy -CommandType Application -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if (-not $application.Path) {
        throw 'Install AzCopy on PATH or omit UseAzCopy to use the native transfer.'
    }
    return $application.Path
}
