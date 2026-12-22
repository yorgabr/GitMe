function Get-GitMeVersionFromCommit {
    <#
    .SYNOPSIS
        Returns the next MAJOR.MINOR.PATCH version from the Conventional Commits since the latest version tag.

    .DESCRIPTION
        The commits come from 'git log --format=%s%x1f%b%x1e' and are read by
        ConvertFrom-GitMeConventionalCommit, the parser the build's release
        tasks share: feat gives minor; fix and perf give patch; a '!' or a
        BREAKING CHANGE footer gives major. A body line that merely starts
        with 'feat:', or a sentence that mentions "breaking change", changes
        nothing.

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

    if (-not $Rules) {
        $Rules = Get-GitMeConvention
    }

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

    $commits = @(ConvertFrom-GitMeConventionalCommit -Text (@($log.Output) -join "`n") -Rules $Rules)
    Step-GitMeVersion -Version $CurrentVersion -Level (Get-GitMeBumpLevel -Commit $commits)
}
