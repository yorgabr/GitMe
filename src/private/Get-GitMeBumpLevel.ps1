function Get-GitMeBumpLevel {
    <#
    .SYNOPSIS
        Returns the highest release level among Conventional Commits.

    .DESCRIPTION
        Levels rank none < patch < minor < major. An empty list gives 'none'.

    .PARAMETER Commit
        Objects from ConvertFrom-GitMeConventionalCommit.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Commit
    )

    $order = @('none', 'patch', 'minor', 'major')
    $level = 'none'
    foreach ($item in $Commit) {
        if ($order.IndexOf([string]$item.Bump) -gt $order.IndexOf($level)) {
            $level = [string]$item.Bump
        }
    }
    $level
}
