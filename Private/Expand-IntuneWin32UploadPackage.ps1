function Expand-IntuneWin32UploadPackage {
    # Strict creation reads metadata and payload from the same open archive.
    # Only the named payload is extracted into the caller's new directory.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,

        [Parameter(Mandatory = $true)]
        [string]$Destination
    )

    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop -Verbose:$false
    $archive = [System.IO.Compression.ZipFile]::OpenRead($FilePath)
    try {
        $detection = @($archive.Entries | Where-Object {
            $_.FullName.Replace('\', '/') -eq 'IntuneWinPackage/Metadata/Detection.xml'
        })
        if ($detection.Count -ne 1) { throw 'Expected one Detection.xml in the package metadata.' }

        $stream = $detection[0].Open()
        try {
            $metadata = [xml]::new()
            $metadata.XmlResolver = $null
            $metadata.Load($stream)
        }
        finally { $stream.Dispose() }

        $info = $metadata.ApplicationInfo
        $name = $info.FileName
        if ($name -isnot [string] -or [string]::IsNullOrWhiteSpace($name) -or
            $name -in '.', '..' -or $name -match '[\\/:*?"<>|\[\]]') {
            throw 'Expected a single payload file name in the package metadata.'
        }
        $size = 0L
        if ($info.SetupFile -isnot [string] -or [string]::IsNullOrWhiteSpace($info.SetupFile) -or
            -not [long]::TryParse($info.UnencryptedContentSize, [ref]$size) -or $size -le 0) {
            throw 'Expected a setup file and positive content size in the package metadata.'
        }
        foreach ($key in 'EncryptionKey', 'MacKey', 'InitializationVector', 'Mac', 'FileDigest', 'FileDigestAlgorithm') {
            $value = $info.EncryptionInfo.$key
            if ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value)) {
                throw "Expected one $key in the package encryption metadata."
            }
        }

        $payload = @($archive.Entries | Where-Object {
            $_.FullName.Replace('\', '/') -eq "IntuneWinPackage/Contents/$name"
        })
        if ($payload.Count -ne 1 -or $payload[0].Length -eq 0) {
            throw 'Expected one non-empty payload in the package contents.'
        }
        $path = Join-Path -Path $Destination -ChildPath $name
        [System.IO.Compression.ZipFileExtensions]::ExtractToFile($payload[0], $path, $false)
        return [pscustomobject]@{ Metadata = $metadata; Payload = $path; Size = $size }
    }
    finally { $archive.Dispose() }
}
