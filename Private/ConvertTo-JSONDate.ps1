function ConvertTo-JSONDate {
    <#
    .SYNOPSIS
        Converts a DateTime object to a ISO 8601 date time string properly formatted for usage with Intune Graph API.

    .DESCRIPTION
        Converts a DateTime object to a ISO 8601 date time string properly formatted for usage with Intune Graph API.

    .PARAMETER InputObject
        Specify a DateTime object.

    .PARAMETER PreservePrecision
        Serialize the supplied clock fields and fractional seconds without rebuilding the date in the host time zone.

    .NOTES
        Author:      Nickolaj Andersen
        Contact:     @NickolajA
        Created:     2020-05-03
        Updated:     2026-12-16

        Version history:
        1.0.0 - (2020-05-03) Function created
        1.0.1 - (2026-12-16) Preserve fractional seconds in strict assignments.
    #>

    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [parameter(Mandatory = $true, ValueFromPipeline = $true, HelpMessage = "Specify a DateTime object.")]
        [ValidateNotNullOrEmpty()]
        [datetime]$InputObject,

        [switch]$PreservePrecision
    )
    if ($PreservePrecision) {
        $format = "yyyy-MM-dd'T'HH:mm:ss.fff'Z'"
        if ($InputObject.Ticks % [TimeSpan]::TicksPerMillisecond) {
            $format = "yyyy-MM-dd'T'HH:mm:ss.fffffff'Z'"
        }
        return $InputObject.ToString($format, [Globalization.CultureInfo]::InvariantCulture)
    }

    # Convert input datetime object to ISO 8601
    $DateTimeString = Get-Date -Year $InputObject.Year -Month $InputObject.Month -Day $InputObject.Day -Hour $InputObject.Hour -Minute $InputObject.Minute -Second $InputObject.Second -UFormat '+%Y-%m-%dT%H:%M:%S.000Z'

    # Return converted datetime object as a string
    return $DateTimeString
}
