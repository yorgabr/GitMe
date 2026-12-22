function Step-GitMeVersion {
    <#
    .SYNOPSIS
        Increments a MAJOR.MINOR.PATCH version by a release level.

    .DESCRIPTION
        major resets minor and patch, minor resets patch, none returns the
        version unchanged. Anything other than MAJOR.MINOR.PATCH throws:
        guessing a version is never safer than stopping.

    .PARAMETER Version
        Version to increment.

    .PARAMETER Level
        none, patch, minor or major.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$Version,

        [Parameter(Mandatory)]
        [ValidateSet('none', 'patch', 'minor', 'major')]
        [string]$Level
    )

    if ($Version -notmatch '^\d+\.\d+\.\d+$') {
        throw "'$Version' is not a MAJOR.MINOR.PATCH version."
    }
    $current = [version]$Version

    switch ($Level) {
        'major' { "$($current.Major + 1).0.0" }
        'minor' { "$($current.Major).$($current.Minor + 1).0" }
        'patch' { "$($current.Major).$($current.Minor).$($current.Build + 1)" }
        default { $Version }
    }
}
