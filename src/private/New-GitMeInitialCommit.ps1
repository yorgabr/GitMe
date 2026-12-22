function New-GitMeInitialCommit {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory)][string]$RepoName,
        [Parameter(Mandatory)][string]$PackVersion,
        [string]$DevName,
        [string]$DevEmail
    )
    if (-not $PSCmdlet.ShouldProcess($RepoName, 'Create initial git commit')) { return }

    # A repository with history keeps it as it is: 'git add .' plus an
    # "initial commit" would sweep any work in progress into it.
    $head = Invoke-GitMeNative @('rev-parse', '--verify', '--quiet', 'HEAD')
    if ($head.ExitCode -eq 0) {
        Write-GitMeLog -Level Warn -Message 'The repository already has commits: skipping the initial commit (nothing was staged or committed).'
        return
    }

    # ── Guard: abort if the working directory contains no files to commit ─────
    # git add returns exit code 128 on a completely empty tree.  Rather than
    # letting a cryptic native error surface, we detect the condition early and
    # emit an actionable message.
    #
    # NOTE: the @() array subexpression operator is mandatory here. Get-ChildItem
    # returns a SCALAR object (not a collection) when exactly one item matches.
    # In Windows PowerShell 5.1 (Desktop edition), scalar objects do not carry
    # an intrinsic .Count property — that convenience was only added in
    # PowerShell 6.1+ (Core). Under Set-StrictMode -Version Latest, accessing
    # .Count on that scalar throws PropertyNotFoundException instead of
    # silently returning $null. Wrapping the pipeline in @() guarantees an
    # array (Count = 0/1/n) on every PowerShell edition this module targets.
    # Source: about_Arrays (Microsoft Learn) — array subexpression operator.
    $items = @(
        Get-ChildItem -LiteralPath (Get-Location).Path -Force |
            Where-Object { $_.Name -ne '.git' }
    )

    Write-GitMeLog -Level Debug -Message "Items found (excluding .git): $($items.Count)"

    if ($items.Count -eq 0) {
        throw "The directory '$(Get-Location)' is empty. Add at least one file before running gitme."
    }

    Write-GitMeLog -Level Info -Message 'Staging all files...'
    $add = Invoke-GitMeNative @('add', '.')

    Write-GitMeLog -Level Debug -Message "git add exit code: $($add.ExitCode)"
    Write-GitMeLog -Level Debug -Message "git add output: $($add.Output -join ' ')"

    if ($add.ExitCode -ne 0) {
        $detail = ($add.Output -join ' ').Trim()
        throw "git add failed (exit $($add.ExitCode))$(if ($detail) { ": $detail" })"
    }

    $author = if ($DevEmail) { "$DevName <$DevEmail>" } else { $DevName }
    $message = "feat: initial commit`n`n- Project: $RepoName`n- Version: $PackVersion`n- Author: $author"

    Write-GitMeLog -Level Info    -Message 'Creating initial commit...'
    Write-GitMeLog -Level Debug   -Message "Commit message: $($message -replace "`n", ' | ')"

    $commit = Invoke-GitMeNative -Arguments @('commit') -Message $message

    Write-GitMeLog -Level Debug -Message "git commit exit code: $($commit.ExitCode)"
    Write-GitMeLog -Level Debug -Message "git commit output: $($commit.Output -join ' ')"

    if ($commit.ExitCode -ne 0) {
        # Never a warning: without this commit there is nothing to tag or push.
        $detail = ($commit.Output -join ' ').Trim()
        throw "git commit failed (exit $($commit.ExitCode))$(if ($detail) { ": $detail" })"
    }
    Write-GitMeLog -Level Success -Message 'Initial commit created.'
}