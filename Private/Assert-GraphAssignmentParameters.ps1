function Assert-GraphAssignmentParameters {
    # Check the caller's explicit values before any strict assignment lookup.
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [System.Collections.IDictionary]$Parameters
    )

    if (-not $Parameters['EnableRestartGracePeriod']) {
        foreach ($name in 'RestartGracePeriod', 'RestartCountDownDisplay', 'RestartNotificationSnooze') {
            if ($Parameters.ContainsKey($name)) {
                throw "$name requires EnableRestartGracePeriod to be true."
            }
        }
    }

    if ($Parameters.ContainsKey('UseLocalTime') -and
        -not $Parameters.ContainsKey('AvailableTime') -and -not $Parameters.ContainsKey('DeadlineTime')) {
        throw 'UseLocalTime requires AvailableTime or DeadlineTime.'
    }

    # Binding an offset timestamp to DateTime can already have shifted the
    # clock fields into the host time zone. A device-local time has no offset.
    if ($Parameters['UseLocalTime']) {
        foreach ($name in 'AvailableTime', 'DeadlineTime') {
            if ($Parameters.ContainsKey($name) -and $Parameters[$name].Kind -ne [DateTimeKind]::Unspecified) {
                throw "$name must have DateTimeKind Unspecified when UseLocalTime is true."
            }
        }
    }
}
