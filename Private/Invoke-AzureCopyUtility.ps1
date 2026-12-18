function Invoke-AzureCopyUtility {
    <#
    .SYNOPSIS
        Upload and commit .intunewin file into Azure Storage blob container.

    .DESCRIPTION
        Upload and commit .intunewin file into Azure Storage blob container.

    .PARAMETER StorageUri
        Specify the Storage Account Uri.

    .PARAMETER FilePath
        Specify the path to the file for upload.

    .PARAMETER Resource
        Specify the Storage Account files Uri for renewal if process takes a long time.

    .PARAMETER WindowStyle
        Select Hidden or NoNewWindow for the transfer.

    .PARAMETER AzCopyPath
        Use the executable resolved before strict creation.

    .PARAMETER StrictGraph
        Stop on failed or incomplete Graph requests and prevent automatic retries of ambiguous writes.

    .NOTES
        Author:      Nickolaj Andersen
        Contact:     @NickolajA
        Created:     2022-10-02
        Updated:     2026-12-17

        Version history:
        1.0.0 - (2022-10-02) Function created
        1.0.1 - (2023-01-20) Added parameter switch to support scenario explained in issue #64
        1.0.2 - (2026-12-16) Preserve strict Graph errors during transfer.
        1.0.3 - (2026-12-17) Retain the process handle and stop an unfinished strict transfer on failure.
    #>

    param(
        [parameter(Mandatory = $true, HelpMessage = "Specify the Storage Account Uri.")]
        [ValidateNotNullOrEmpty()]
        [string]$StorageUri,

        [parameter(Mandatory = $true, HelpMessage = "Specify the path to the file for upload.")]
        [ValidateNotNullOrEmpty()]
        [string]$FilePath,

        [parameter(Mandatory = $true, HelpMessage = "Specify the Storage Account files Uri for renewal if process takes a long time.")]
        [ValidateNotNullOrEmpty()]
        [string]$Resource,

        [parameter(Mandatory = $true, HelpMessage = "Specify the Storage Account files Uri for renewal if process takes a long time.")]
        [ValidateNotNullOrEmpty()]
        [ValidateSet("Hidden", "NoNewWindow")]
        [string]$WindowStyle,

        [Parameter()]
        [string]$AzCopyPath,

        [Parameter()]
        [switch]$StrictGraph
    )
    Process {
        if ($StrictGraph) {
            $ErrorActionPreference = 'Stop'
            if (-not $AzCopyPath) { throw 'A resolved AzCopy executable is required.' }
            $startInfo = [System.Diagnostics.ProcessStartInfo]::new()
            $startInfo.FileName = $AzCopyPath
            $startInfo.UseShellExecute = $false
            $startInfo.CreateNoWindow = $WindowStyle -eq 'Hidden'
            if ($startInfo.PSObject.Properties['ArgumentList']) {
                foreach ($argument in 'cp', $FilePath, $StorageUri, '--output-type', 'json') {
                    $startInfo.ArgumentList.Add($argument)
                }
            }
            else {
                # Windows PowerShell runs on .NET Framework, without ArgumentList.
                if ($FilePath.Contains('"') -or $StorageUri.Contains('"')) { throw 'Invalid AzCopy argument.' }
                $startInfo.Arguments = 'cp "{0}" "{1}" --output-type json' -f $FilePath, $StorageUri
            }

            $transfer = Start-AzCopyProcess -StartInfo $startInfo
            if ($null -eq $transfer) { throw 'AzCopy did not start.' }
            try {
                # Keep waits short so cancellation can reach the cleanup block.
                $elapsed = 0
                while (-not $transfer.WaitForExit(10000)) {
                    $elapsed += 10
                    if ($elapsed -ge 450 -and -not $transfer.HasExited) {
                        $null = Invoke-AzureStorageBlobUploadRenew -Resource $Resource -StrictGraph
                        $elapsed = 0
                    }
                }
                $exitCode = $transfer.ExitCode
                if ($null -eq $exitCode) { throw 'AzCopy did not report an exit code.' }
                if ($exitCode -ne 0) { throw "AzCopy exited with code $exitCode." }
            }
            finally {
                try {
                    if (-not $transfer.HasExited) {
                        $transfer.Kill()
                        if (-not $transfer.WaitForExit(10000)) { throw 'AzCopy did not stop.' }
                    }
                }
                catch { Write-Warning -Message 'Could not confirm that AzCopy stopped.' -WarningAction Continue }
                try { $transfer.Dispose() }
                catch { Write-Warning -Message 'Could not dispose of the AzCopy process handle.' -WarningAction Continue }
            }
            return
        }

        # Download URL for AzCopy.exe
        $DownloadURL = "https://aka.ms/downloadazcopy-v10-windows"

        # Start the timer for SAS URI renewal
        $SASRenewalTimer = [System.Diagnostics.Stopwatch]::StartNew()

        # Construct expected path to AzCopy utility
        $AzCopyPath = Resolve-Path -Path (Join-Path -Path $env:TEMP -ChildPath "AzCopy\azcopy_windows_amd64*") -ErrorAction "SilentlyContinue" | Select-Object -ExpandProperty "Path"

        if ($null -eq $AzCopyPath) {
            try {
                # Download AzCopy.exe if not present in context temporary folder
                Write-Verbose -Message "Unable to detect AzCopy.exe in specified location, attempting to download to: $($env:TEMP)"
                Start-DownloadFile -URL $DownloadURL -Path $env:TEMP -Name "AzCopy.zip" -ErrorAction "Stop"

                try {
                    # Expand downloaded zip archive
                    $AzCopyExtractedPath = (Join-Path -Path $env:TEMP -ChildPath "AzCopy")
                    Expand-Archive -Path (Join-Path -Path $env:TEMP -ChildPath "AzCopy.zip") -DestinationPath $AzCopyExtractedPath -ErrorAction "Stop"
                }
                catch [System.Exception] {
                    throw "$($MyInvocation.MyCommand): Failed to extract AzCopy.exe with error message: $($_.Exception.Message)"
                }
            }
            catch [System.Exception] {
                throw "$($MyInvocation.MyCommand): Failed to download AzCopy.exe from '$($DownloadURL)' with error message: $($_.Exception.Message)"
            }
        }

        # Attempt to resolve path to AzCopy.exe in extracted content
        $AzCopyPath = Join-Path -Path (Resolve-Path -Path (Join-Path -Path $env:TEMP -ChildPath "AzCopy\azcopy_windows_amd64*") | Select-Object -ExpandProperty "Path") -ChildPath "AzCopy.exe"
        if ($null -ne $AzCopyPath) {
            try {
                # Initiate transfer of content depending on window style parameter
                switch ($WindowStyle) {
                    "Hidden" {
                        $TransferOperation = Start-Process -FilePath $AzCopyPath -ArgumentList "cp `"$($FilePath)`" `"$($StorageUri)`" --output-type `"json`"" -PassThru -WindowStyle "Hidden" -ErrorAction "Stop"
                    }
                    "NoNewWindow" {
                        $TransferOperation = Start-Process -FilePath $AzCopyPath -ArgumentList "cp `"$($FilePath)`" `"$($StorageUri)`" --output-type `"json`"" -PassThru -NoNewWindow -ErrorAction "Stop"
                    }
                }

                do {
                    # Wait for 10 seconds until next loop conditional statement check occurs
                    Start-Sleep -Seconds 10

                    # Ensure the SAS Uri is renewed
                    if ($SASRenewalTimer.ElapsedMilliseconds -ge 450000) {
                        Write-Verbose -Message "SAS Uri renewal is required, attempting to renew"
                        $null = Invoke-AzureStorageBlobUploadRenew -Resource $Resource -StrictGraph:$StrictGraph
                        $SASRenewalTimer.Restart()
                    }
                }
                until ($TransferOperation.HasExited -eq $true)
            }
            catch [System.Exception] {
                throw "$($MyInvocation.MyCommand): AzCopy.exe file transfer failed. Error message: $($_.Exception.Message)"
            }
            finally {
                Write-Verbose -Message "AzCopy.exe file transfer completed"
            }
        }
        else {
            throw "$($MyInvocation.MyCommand): AzCopy.exe could not be found, this transfer method cannot be used"
        }
    }
    End {
        # Stop timer
        if (-not $StrictGraph) { $SASRenewalTimer.Stop() }
    }
}
