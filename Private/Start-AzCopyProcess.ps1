function Start-AzCopyProcess {
    # Start directly so .NET retains the original process handle even when
    # AzCopy exits before Windows PowerShell can look it up by process ID.
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'None')]
    [OutputType([System.Diagnostics.Process])]
    param(
        [Parameter(Mandatory = $true)]
        [System.Diagnostics.ProcessStartInfo]$StartInfo
    )

    if ($PSCmdlet.ShouldProcess($StartInfo.FileName, 'Start AzCopy')) {
        return [System.Diagnostics.Process]::Start($StartInfo)
    }
}
