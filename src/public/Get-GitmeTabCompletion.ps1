function Get-GitmeTabCompletion {
    <#
    .SYNOPSIS
        Returns the list of supported providers for tab-completion scripting.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()
    return @('GitHub', 'GitLab', 'Local')
}