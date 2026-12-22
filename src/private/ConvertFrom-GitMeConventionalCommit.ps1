function ConvertFrom-GitMeConventionalCommit {
    <#
    .SYNOPSIS
        Parses git log records into Conventional Commits objects.

    .DESCRIPTION
        Reads the output of 'git log --format=%s%x1f%b%x1e': one record per
        commit, its header and body separated by %x1f and the records by
        %x1e. Each commit is read as a header and a body, never as loose
        lines, with the rules in data/Conventions.psd1:
        - a header that matches Commit.HeaderPattern with a type listed in
          Commit.Types is conventional, and its type decides the bump;
        - a '!' before the colon, or a body line that starts a
          'BREAKING CHANGE:' or 'BREAKING-CHANGE:' footer, makes it breaking
          (major), whatever the header.
        This is the only parser of commit messages: -AutoBump, the build's
        version bump and the changelog all read its objects.

    .PARAMETER Text
        git log output in the format above.

    .PARAMETER Rules
        Conventions, as Get-GitMeConvention returns them.

    .OUTPUTS
        GitMe.ConventionalCommit objects, in log order.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Text,

        [Parameter(Mandatory)]
        [hashtable]$Rules
    )

    $commitRules = $Rules.Commit
    foreach ($record in $Text.Split([char]0x1e)) {
        $fields = $record.Split([char]0x1f)
        $header = $fields[0].Trim()
        if (-not $header) {
            continue
        }
        $body = ''
        if ($fields.Count -gt 1) {
            $body = $fields[1].Trim()
        }

        $type = ''
        $scope = ''
        $description = $header
        $bump = 'none'
        $breaking = $false

        # [regex]::Match is case-sensitive: 'Feat:' is not a feat.
        $match = [regex]::Match($header, $commitRules.HeaderPattern)
        $conventional = $match.Success -and $commitRules.Types.ContainsKey($match.Groups['type'].Value)
        if ($conventional) {
            $type = $match.Groups['type'].Value
            $scope = $match.Groups['scope'].Value
            $description = $match.Groups['description'].Value
            $bump = $commitRules.Types[$type].Bump
            $breaking = $match.Groups['breaking'].Success
        }

        $note = ''
        foreach ($line in ($body -split "`r?`n")) {
            $footer = [regex]::Match($line, $commitRules.BreakingFooterPattern)
            if ($footer.Success) {
                $breaking = $true
                if (-not $note) {
                    $note = $line.Substring($footer.Length).Trim()
                }
            }
        }
        if ($breaking) {
            $bump = 'major'
        }

        [pscustomobject]@{
            PSTypeName     = 'GitMe.ConventionalCommit'
            Header         = $header
            Type           = $type
            Scope          = $scope
            Description    = $description
            Body           = $body
            IsConventional = $conventional
            Breaking       = $breaking
            BreakingNote   = $note
            Bump           = $bump
        }
    }
}
