function Get-GraphRequestOperation {
    # Report a fixed resource label only. Names, IDs, query data and page
    # tokens must not escape in exceptions, even on an unexpected route.
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory = $true)]
        [uri]$Uri
    )

    $path = $Uri.AbsolutePath.TrimEnd('/') -replace '^/[^/]+/', ''
    switch -Regex ($path) {
        '^deviceAppManagement/mobileApps$'                           { return 'Apps' }
        '^deviceAppManagement/mobileApps/[^/]+$'                     { return 'App' }
        '^deviceAppManagement/mobileApps/[^/]+/assignments$'         { return 'Assignments' }
        '^deviceAppManagement/mobileApps/[^/]+/assignments/[^/]+$'   { return 'Assignment' }
        '^groups/[^/]+$'                                            { return 'Group' }
        '^deviceManagement/assignmentFilters$'                       { return 'Filters' }
        '^deviceManagement/roleScopeTags$'                           { return 'ScopeTags' }
        '^deviceAppManagement/mobileAppCategories$|/categories/\$ref$' { return 'Categories' }
        '/contentVersions$'                                         { return 'ContentVersions' }
        '/files(/[^/]+)?$'                                          { return 'Files' }
        '/commit$'                                                  { return 'Commit' }
        '/renewUpload$'                                             { return 'RenewUpload' }
        default                                                     { return 'Other' }
    }
}
