function Test-GraphResourceId {
    # Resource IDs can be opaque (including composite assignment IDs). Require one
    # unescaped path segment, never a collection, query, escape or relative path.
    [CmdletBinding()]
    [OutputType([bool])]
    param($Id)

    return ($Id -is [string] -and $Id -cmatch '\A[A-Za-z0-9._~-]+\z' -and $Id -notin '.', '..', [guid]::Empty.ToString())
}
