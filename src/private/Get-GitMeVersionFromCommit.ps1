function Get-GitMeVersionFromCommit {
    <#
    .SYNOPSIS
        Returns the next MAJOR.MINOR.PATCH version from the Conventional Commits since the latest version tag.

    .DESCRIPTION
        Each commit is read as a header and a body (git log fields separated
        by %x1f, records by %x1e), never as loose lines:
        - the header's type decides the bump, through Commit.Types in
          data/Conventions.psd1 (feat: minor; fix, perf: patch);
        - a '!' before the colon, or a body line that starts a
          'BREAKING CHANGE:' or 'BREAKING-CHANGE:' footer, means major.
        A body line that merely starts with 'feat:', or a sentence that
        mentions "breaking change", changes nothing.

    .PARAMETER CurrentVersion
        Version to bump, as MAJOR.MINOR.PATCH. Anything else throws.

    .PARAMETER GitInvoker
        Runs git; tests replace it.

    .PARAMETER Rules
        Conventions; defaults to Get-GitMeConvention.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [string]$CurrentVersion = '0.1.0',

        [scriptblock]$GitInvoker = {
            param(
                [Parameter(Mandatory = $false)]
                [string[]]$Arguments
            )
            Invoke-GitMeNative -Arguments $Arguments
        },

        [hashtable]$Rules
    )

    if ($CurrentVersion -notmatch '^\d+\.\d+\.\d+$') {
        throw "'$CurrentVersion' is not a MAJOR.MINOR.PATCH version."
    }
    $version = [version]$CurrentVersion

    if (-not $Rules) {
        $Rules = Get-GitMeConvention
    }
    $commitRules = $Rules.Commit

    # Only version tags count. Without any, git exits 128 and prints
    # 'fatal: No names found': that text must never become the log range.
    $describeArgs = @('describe', '--tags', '--abbrev=0', '--match', 'v[0-9]*')
    $latestTagResult = & $GitInvoker $describeArgs

    $latestTag = ''
    if ($latestTagResult.ExitCode -eq 0 -and $latestTagResult.Output) {
        $latestTag = (@($latestTagResult.Output)[0] -as [string]).Trim()
    }

    $range = if ($latestTag) { "$latestTag..HEAD" } else { 'HEAD' }

    $logArgs = @('log', $range, '--format=%s%x1f%b%x1e')
    $log = & $GitInvoker $logArgs
    if ($log.ExitCode -ne 0 -or -not $log.Output) {
        return $CurrentVersion
    }

    $levels = @{ none = 0; patch = 1; minor = 2; major = 3 }
    $bump = 0
    $text = @($log.Output) -join "`n"
    foreach ($record in $text.Split([char]0x1e)) {
        $fields = $record.Split([char]0x1f)
        $header = $fields[0].Trim()
        if (-not $header) {
            continue
        }
        $body = ''
        if ($fields.Count -gt 1) {
            $body = $fields[1]
        }

        $level = 0
        $match = [regex]::Match($header, $commitRules.HeaderPattern)
        if ($match.Success) {
            $type = $commitRules.Types[$match.Groups['type'].Value]
            if ($type) {
                $level = $levels[$type.Bump]
            }
            if ($match.Groups['breaking'].Success) {
                $level = 3
            }
        }
        foreach ($line in ($body -split "`r?`n")) {
            if ($line -cmatch $commitRules.BreakingFooterPattern) {
                $level = 3
            }
        }

        if ($level -gt $bump) {
            $bump = $level
        }
    }

    switch ($bump) {
        3 { return "$($version.Major + 1).0.0" }
        2 { return "$($version.Major).$($version.Minor + 1).0" }
        1 { return "$($version.Major).$($version.Minor).$($version.Build + 1)" }
        default { return $CurrentVersion }
    }
}
