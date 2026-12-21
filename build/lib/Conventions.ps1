<#
.SYNOPSIS
    Validators for Conventional Commits headers and Conventional Branch names.

.DESCRIPTION
    Every rule comes from src/data/Conventions.psd1. Each validator returns
    the list of violations; an empty result means the value is valid.
#>

function Get-ConventionalCommitViolation {
    <#
    .SYNOPSIS
        Lists the ways a commit header (or pull-request title) breaks the conventions.

    .PARAMETER Header
        First line of the commit message, or the pull-request title.

    .PARAMETER Rules
        Hashtable imported from src/data/Conventions.psd1.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Header,

        [Parameter(Mandatory)]
        [hashtable]$Rules
    )

    $commitRules = $Rules.Commit
    $allowedTypes = @($commitRules.Types.Keys | Sort-Object)

    if ($Header.Length -gt $commitRules.MaxHeaderLength) {
        "is $($Header.Length) characters long; the limit is $($commitRules.MaxHeaderLength)"
    }

    $match = [regex]::Match($Header, $commitRules.HeaderPattern)
    if (-not $match.Success) {
        "does not follow '<type>[(<scope>)][!]: <description>' (for example 'fix(remote): handle missing origin')"
        return
    }

    $type = $match.Groups['type'].Value
    if ($allowedTypes -notcontains $type) {
        "type '$type' is not one of: $($allowedTypes -join ', ')"
    }

    # PowerShell's -match ignores case; the rules are lowercase-only, so every
    # pattern check here must be case-sensitive (-cnotmatch).
    $scopeGroup = $match.Groups['scope']
    if ($scopeGroup.Success -and $scopeGroup.Value -cnotmatch $commitRules.ScopePattern) {
        "scope '$($scopeGroup.Value)' must be lowercase words separated by '-', '.' or '/'"
    }
}

function Get-ConventionalBranchViolation {
    <#
    .SYNOPSIS
        Lists the ways a branch name breaks Conventional Branch 1.1.0.

    .PARAMETER Name
        Branch name without 'refs/heads/'.

    .PARAMETER Rules
        Hashtable imported from src/data/Conventions.psd1.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Name,

        [Parameter(Mandatory)]
        [hashtable]$Rules
    )

    $branchRules = $Rules.Branch

    if ($branchRules.Trunk -ccontains $Name) {
        return
    }
    foreach ($prefix in $branchRules.ExemptPrefixes) {
        if ($Name.StartsWith($prefix, [StringComparison]::Ordinal)) {
            return
        }
    }

    $slash = $Name.IndexOf('/')
    if ($slash -lt 1) {
        "does not follow '<type>/<description>' (for example 'feature/add-gitlab-groups')"
        return
    }

    $type = $Name.Substring(0, $slash)
    $description = $Name.Substring($slash + 1)

    if ($branchRules.Types -cnotcontains $type) {
        "type '$type' is not one of: $($branchRules.Types -join ', ')"
    }
    if ($description -cnotmatch $branchRules.DescriptionPattern) {
        "description '$description' must use only lowercase letters, digits, '-' and '.', with no doubled, adjacent, leading or trailing separators"
    }
}
