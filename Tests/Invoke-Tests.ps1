<#
.SYNOPSIS
    Run all offline tests with an installed Pester version.

.PARAMETER PesterVersion
    Exact Pester version to load in a fresh PowerShell process.

.PARAMETER InventoryPath
    Optional output file for comparing executed test names across hosts.

.EXAMPLE
    ./Tests/Invoke-Tests.ps1 -PesterVersion 5.7.1

.NOTES
    Author: Timothy Gruber
    Created: 2026-12-17
#>

[CmdletBinding()]
param(
    [version]$PesterVersion = '5.7.1',
    [string]$InventoryPath
)

$ErrorActionPreference = 'Stop'
Import-Module -Name Pester -RequiredVersion $PesterVersion -Force
$result = Invoke-Pester -Path $PSScriptRoot -PassThru -Output Normal
if ($result.Result -ne 'Passed' -or $result.TotalCount -lt 1 -or
    $result.PassedCount -ne $result.TotalCount -or $result.FailedCount -or
    $result.SkippedCount -or $result.InconclusiveCount -or $result.NotRunCount -or
    $result.FailedBlocksCount -or $result.FailedContainersCount) {
    throw "Incomplete test run. $($result.PassedCount) of $($result.TotalCount) tests passed."
}

if ($InventoryPath) {
    [string[]]$names = foreach ($test in $result.Passed) {
        "$([IO.Path]::GetFileName($test.ScriptBlock.File)) / $($test.ExpandedPath)"
    }
    [array]::Sort($names, [StringComparer]::Ordinal)
    [IO.File]::WriteAllLines($InventoryPath, $names, [Text.UTF8Encoding]::new($false))
}
