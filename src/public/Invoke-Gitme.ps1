function Invoke-Gitme {
    <#
    .SYNOPSIS
        Invoke-Gitme initializes a Git repository, optionally creates a remote, and pushes it.

    .DESCRIPTION
        Idempotent, convention-driven Git repository bootstrapper supporting GitHub, GitLab,
        and local/CIFS remotes. Runs on Windows PowerShell 5.1.

    .EXAMPLE
        Invoke-Gitme -UserName jdoe -RepoName myproject -Provider GitHub -VerboseOutput

    .EXAMPLE
        Invoke-Gitme -Provider Local -RemotePath '\\nas\git' -RepoName myproject -Force

    .EXAMPLE
        Invoke-Gitme -Path C:\Projects\Foo -Verbose

    .EXAMPLE
        $secure = Read-Host -AsSecureString -Prompt 'GitHub token'
        Invoke-Gitme -RepoName myproject -Provider GitHub -CreateRemote -TokenSecure $secure
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    [Alias('gitme')]
    param(
        [string]$Path = (Get-Location),

        # No default value here on purpose: the leaf-name default must be
        # derived from the *resolved* -Path, not from the current working
        # directory at parameter-bind time. See resolution block below.
        [string]$RepoName,

        [ValidateSet('GitHub', 'GitLab', 'Local')]
        [string]$Provider = 'GitHub',

        [string]$RemotePath,
        [string]$UserName,
        [string]$UserEmail,
        [string]$PackVersion,
        [switch]$Force,
        [switch]$CreateRemote,
        [switch]$Private,

        # Plain-text token, kept for backward compatibility with existing
        # automation (e.g. -Token $env:GITHUB_TOKEN). Prefer -TokenSecure.
        [string]$Token,

        # Preferred, secure alternative to -Token. Takes precedence when both
        # are supplied.
        [securestring]$TokenSecure,

        [string]$ApiBaseUrl,
        [switch]$NoLocalConfig,

        # Create the repository even when the target folder sits inside
        # another repository's work tree (a nested repository).
        [switch]$AllowNested,

        [switch]$Version,
        [switch]$Help,
        [switch]$VerboseOutput,
        [switch]$AutoBump
    )

    # Meta flags — these exit early without performing any repository operations
    if ($Version) {
        "GitMe version $script:GitMeVersion"
        return
    }

    if ($Help) {
        @"
Invoke-Gitme -- Initialize a Git repository with tagging and remote publishing.

Usage:
  Invoke-Gitme -RepoName <n> [options]
  gitme        -RepoName <n> [options]

Required:
  -RepoName              Repository name (default: leaf folder name of -Path)

Identity (optional):
  -UserName              Committer name (default: git config user.name)
  -UserEmail             Committer email (default: git config user.email)

Remote:
  -Provider              GitHub | GitLab | Local  (default: GitHub)
  -CreateRemote          Create the remote repository via API (GitHub/GitLab)
  -Private               Make the remote repository private
  -Token                 API token as plain text (legacy; prefer -TokenSecure)
  -TokenSecure           API token as a SecureString (recommended)
  -ApiBaseUrl            Override API endpoint (e.g. GitHub Enterprise)
  -RemotePath            UNC or local path when Provider = Local

Versioning:
  -PackVersion           SemVer string for tag (default: 0.1.0 or auto-detected)
  -AutoBump              Derive next SemVer from Conventional Commits
  -Force                 Recreate tag if it exists; re-init if needed

Config:
  -NoLocalConfig         Do not write local git user.name / user.email
  -AllowNested           Allow a repository inside another repository's work tree
  -VerboseOutput         Print INFO and SUCCESS messages
  -Verbose               Print DEBUG messages in addition to all other levels
  -Version               Show version and exit
  -Help                  Show this help and exit

Examples:
  gitme -RepoName myproject -Provider GitHub -CreateRemote -Token "tok"
  gitme -RepoName myproject -Provider GitLab -CreateRemote -Token "tok"
  gitme -RepoName myproject -Provider Local -RemotePath '\\server\share'
  gitme -Path C:\Projects\Foo -Verbose
"@
        return
    }

    # ── Target and approval, before any side effect ──────────────────────────
    # The path is only resolved here, never created: -WhatIf must report what
    # would happen and change nothing, and -Confirm must ask before anything
    # runs. $originalLocation and $targetDirPreexisted also feed the rollback
    # below (whether the folder is this run's to delete, and where to step
    # back to).
    $originalLocation = (Get-Location).Path
    $target = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
    $targetDirPreexisted = Test-Path -LiteralPath $target

    # The leaf of the RESOLVED target, not of Get-Location, so -RepoName
    # stays consistent with an explicit -Path.
    if (-not $PSBoundParameters.ContainsKey('RepoName') -or [string]::IsNullOrWhiteSpace($RepoName)) {
        $RepoName = Split-Path -Path $target -Leaf
    }

    $operation = "Initialise Git repository '$RepoName' at $target with remote $Provider"
    if (-not $PSCmdlet.ShouldProcess($target, $operation)) {
        return
    }
    # Approved once, here: the steps below must not prompt again one by one.
    # Set in this function's scope only; the helpers inherit it.
    Set-Variable -Name 'ConfirmPreference' -Value 'None' -Scope Local

    if (-not $targetDirPreexisted) {
        $null = New-Item -ItemType Directory -Path $target -Force
    }
    Push-Location -LiteralPath $target

    # ── Rollback bookkeeping ─────────────────────────────────────────────────
    # Populated as the pipeline below progresses. On failure, the catch block
    # uses this to undo exactly what THIS invocation is responsible for —
    # never anything that pre-existed the call — so a failed run leaves zero
    # extra footprint instead of a half-initialized repository, a dangling
    # tag, or a half-wired remote behind.
    $rollbackState = [ordered]@{
        TargetDirCreated = -not $targetDirPreexisted
        GitDirPreexisted = Test-Path -LiteralPath '.git'
        TagName          = $null
        RemoteAdded      = $false
        LocalBarePath    = $null
    }

    # Everything the catch block reads must exist before the try: under
    # StrictMode an unset variable there would replace the original error.
    $remoteInfo = $null

    try {
        # ── Log-level resolution ──────────────────────────────────────────────
        # -Verbose (standard PS switch) activates Debug level, which is a
        # superset of Info.  -VerboseOutput activates Info level only.
        # Neither switch leaves the level at Quiet.
        if ($PSCmdlet.MyInvocation.BoundParameters.ContainsKey('Verbose') -and
            $PSCmdlet.MyInvocation.BoundParameters['Verbose'] -eq $true) {
            $script:GitMeLogLevel = 'Debug'
        }
        elseif ($VerboseOutput) {
            $script:GitMeLogLevel = 'Info'
        }
        else {
            $script:GitMeLogLevel = 'Quiet'
        }

        Write-GitMeLog -Level Debug -Message "GitMe $script:GitMeVersion starting."
        Write-GitMeLog -Level Debug -Message "Resolved target path: $target"
        Write-GitMeLog -Level Debug -Message "Resolved RepoName: '$RepoName'"
        Write-GitMeLog -Level Debug -Message "Parameters: RepoName='$RepoName' Provider='$Provider' CreateRemote=$CreateRemote AutoBump=$AutoBump Force=$Force"

        # Prerequisites
        Test-GitMePrerequisite

        # Inside another work tree, describe would read the outer tags and
        # config the outer local settings, and a nested repository would be
        # created silently. Refuse unless asked.
        if (-not $rollbackState.GitDirPreexisted -and -not $AllowNested) {
            $topLevel = Invoke-GitMeNative @('rev-parse', '--show-toplevel')
            $outerRoot = (@($topLevel.Output) -join '').Trim()
            if ($topLevel.ExitCode -eq 0 -and $outerRoot) {
                throw "'$target' is inside the work tree of '$outerRoot'. Pass -AllowNested to create a nested repository anyway."
            }
        }

        # Identity fallback chain: explicit param > git config > environment
        $defaultName = Get-GitMeConfig 'user.name'
        $defaultEmail = Get-GitMeConfig 'user.email'

        Write-GitMeLog -Level Debug -Message "Git global user.name='$defaultName' user.email='$defaultEmail'"

        $devName = if ($UserName) { $UserName }  elseif ($defaultName) { $defaultName }  else { $env:USERNAME }
        $devEmail = if ($UserEmail) { $UserEmail } elseif ($defaultEmail) { $defaultEmail } else { '' }

        Write-GitMeLog -Level Debug -Message "Resolved identity: name='$devName' email='$devEmail'"

        # git refuses to commit without an author e-mail; fail before
        # touching anything instead of halfway through.
        if (-not $devEmail) {
            throw "No e-mail address for the commit author: pass -UserEmail or set 'git config --global user.email'."
        }

        # Version resolution — attempt to read from existing tags first
        $describeResult = Invoke-GitMeNative @('describe', '--tags', '--abbrev=0', '--match', 'v[0-9]*')

        Write-GitMeLog -Level Debug -Message "git describe exit=$($describeResult.ExitCode) output='$($describeResult.Output)'"

        $currentTag = if ($describeResult.ExitCode -eq 0 -and $describeResult.Output) {
            ($describeResult.Output -replace '^v', '').Trim()
        }
        else {
            '0.1.0'
        }

        Write-GitMeLog -Level Debug -Message "Current tag resolved to: '$currentTag'"

        if ($AutoBump) {
            $PackVersion = Get-GitMeVersionFromCommit -CurrentVersion $currentTag
            Write-GitMeLog -Level Info  -Message "Auto-bumped version: $PackVersion"
            Write-GitMeLog -Level Debug -Message "Version before bump: '$currentTag' — after: '$PackVersion'"
        }
        elseif (-not $PackVersion) {
            $PackVersion = $currentTag
            Write-GitMeLog -Level Debug -Message "PackVersion not supplied — using current tag: '$PackVersion'"
        }
        else {
            Write-GitMeLog -Level Debug -Message "PackVersion supplied explicitly: '$PackVersion'"
        }

        # ── Token resolution ─────────────────────────────────────────────────
        # -TokenSecure (SecureString) takes precedence when supplied. -Token
        # remains supported for scripted/CI usage (e.g. -Token $env:GITHUB_TOKEN)
        # but is never written to any log stream in this module.
        $resolvedToken = if ($PSBoundParameters.ContainsKey('TokenSecure')) {
            ConvertTo-GitMePlainText -SecureString $TokenSecure
        }
        else {
            $Token
        }

        # Local setup via splatting
        $repoParams = @{
            DevName        = $devName
            DevEmail       = $devEmail
            SetLocalConfig = (-not $NoLocalConfig.IsPresent)
            Force          = $Force
        }

        Write-GitMeLog -Level Debug -Message "Calling Initialize-GitMeRepository with SetLocalConfig=$($repoParams.SetLocalConfig)"

        Initialize-GitMeRepository @repoParams

        $commitParams = @{
            RepoName    = $RepoName
            PackVersion = $PackVersion
            DevName     = $devName
            DevEmail    = $devEmail
        }

        Write-GitMeLog -Level Debug -Message "Calling New-GitMeInitialCommit for '$RepoName' v$PackVersion"

        New-GitMeInitialCommit @commitParams

        $tagParams = @{
            RepoName    = $RepoName
            PackVersion = $PackVersion
            DevName     = $devName
            DevEmail    = $devEmail
            Force       = $Force
        }

        Write-GitMeLog -Level Debug -Message "Calling New-GitMeVersionTag for v$PackVersion"

        # Snapshot tag existence *before* delegating to New-GitMeVersionTag so
        # the catch block below can tell a tag THIS run created apart from one
        # that already existed (and that -Force may simply have recreated) —
        # only the former is safe to delete automatically on failure.
        $tagExistedBeforeThisRun = [bool](Invoke-GitMeNative @('tag', '-l', "v$PackVersion")).Output

        New-GitMeVersionTag @tagParams

        if (-not $tagExistedBeforeThisRun -and (Invoke-GitMeNative @('tag', '-l', "v$PackVersion")).Output) {
            $rollbackState.TagName = "v$PackVersion"
        }

        # Remote creation — triggered by -CreateRemote or implicitly for Local provider
        if ($CreateRemote -or $Provider -eq 'Local') {
            Write-GitMeLog -Level Debug -Message "Remote creation requested — Provider='$Provider'"

            switch ($Provider) {
                'GitHub' {
                    if (-not $resolvedToken) { throw '-Token or -TokenSecure is required for GitHub remote creation.' }
                    $remoteParams = @{
                        Provider  = 'GitHub'
                        Owner     = $devName
                        Name      = $RepoName
                        Token     = $resolvedToken
                        IsPrivate = $Private.IsPresent
                    }
                    if ($ApiBaseUrl) {
                        $remoteParams['ApiBaseUrl'] = $ApiBaseUrl
                        Write-GitMeLog -Level Debug -Message "GitHub ApiBaseUrl override: '$ApiBaseUrl'"
                    }
                    $remoteInfo = New-RemoteRepository @remoteParams
                }
                'GitLab' {
                    if (-not $resolvedToken) { throw '-Token or -TokenSecure is required for GitLab remote creation.' }
                    $remoteParams = @{
                        Provider  = 'GitLab'
                        Owner     = $devName
                        Name      = $RepoName
                        Token     = $resolvedToken
                        IsPrivate = $Private.IsPresent
                    }
                    if ($ApiBaseUrl) {
                        $remoteParams['ApiBaseUrl'] = $ApiBaseUrl
                        Write-GitMeLog -Level Debug -Message "GitLab ApiBaseUrl override: '$ApiBaseUrl'"
                    }
                    $remoteInfo = New-RemoteRepository @remoteParams
                }
                'Local' {
                    if (-not $RemotePath) { throw '-RemotePath is required when Provider is Local.' }
                    $currentBranch = (@((Invoke-GitMeNative @('branch', '--show-current')).Output) -join '').Trim()
                    if (-not $currentBranch) { $currentBranch = 'main' }
                    $localParams = @{
                        RemotePath = $RemotePath
                        RepoName   = $RepoName
                        Branch     = $currentBranch
                    }
                    Write-GitMeLog -Level Debug -Message "Local bare repository path: '$RemotePath'"

                    # Recorded speculatively, BEFORE the call: if the bare
                    # repository does not exist yet, New-LocalRepository is
                    # about to create it, and it is purely local disk state —
                    # safe (and desirable) to delete wholesale if a later step
                    # in this run fails, including if New-LocalRepository
                    # itself throws partway through its own work.
                    $localBarePath = Join-Path -Path $RemotePath -ChildPath "$RepoName.git"
                    if (-not (Test-Path -LiteralPath (Join-Path -Path $localBarePath -ChildPath 'HEAD'))) {
                        $rollbackState.LocalBarePath = $localBarePath
                    }

                    $remoteInfo = New-LocalRepository @localParams
                }
            }

            Write-GitMeLog -Level Debug -Message "Remote info — CloneUrl='$($remoteInfo.CloneUrl)' Provider='$($remoteInfo.Provider)'"
        }
        else {
            Write-GitMeLog -Level Debug -Message "No remote creation requested — skipping API call."
        }

        # Push or display manual instructions
        if ($remoteInfo) {
            Write-GitMeLog -Level Debug -Message "Pushing to remote '$($remoteInfo.CloneUrl)'"

            # Same idea as the tag snapshot above: only an 'origin' that THIS
            # run actually created should be removed if something goes wrong
            # further down; an 'origin' that already pointed somewhere else
            # (Add-GitMeRemote's set-url fallback) must be left exactly as
            # it was found.
            $originExistedBeforeThisRun = (Invoke-GitMeNative @('remote')).Output -contains 'origin'

            # Flagged before the call: Add-GitMeRemote can add 'origin' and
            # then fail to push. The catch block checks that 'origin' really
            # exists before removing it.
            if (-not $originExistedBeforeThisRun) { $rollbackState.RemoteAdded = $true }

            Add-GitMeRemote -RemoteUrl $remoteInfo.CloneUrl -PackVersion $PackVersion

            Write-GitMeLog -Level Success -Message '=== Repository is live ==='
        }
        else {
            $instructionParams = @{
                Provider    = $Provider
                User        = $devName
                Repo        = $RepoName
                PackVersion = $PackVersion
                RemoteUrl   = $RemotePath
            }
            Show-GitMeInstruction @instructionParams
            Write-GitMeLog -Level Success -Message '=== Local initialization complete ==='
        }

        Write-GitMeLog -Level Debug -Message "Invoke-Gitme completed successfully."
    }
    catch {
        # ── Failure handling: explain what happened, then undo what THIS
        # invocation is responsible for ──────────────────────────────────────
        # Previously a failed run just let the raw exception from whichever
        # private function threw bubble up, leaving behind whatever partial
        # git state the last successful step produced (an initialized .git
        # with no remote, a dangling tag, a half-wired 'origin', ...) with no
        # indication of what to clean up. This block restores a "zero
        # footprint" guarantee for everything it can safely undo, logs an
        # itemized account of what was rolled back and what still needs the
        # caller's manual attention, and only THEN re-raises the ORIGINAL
        # error untouched — so callers (and Pester's Should -Throw '*...*'
        # assertions) keep matching the exact original message.
        $undone = [System.Collections.Generic.List[string]]::new()
        $manual = [System.Collections.Generic.List[string]]::new()

        if ($rollbackState.TagName) {
            $del = Invoke-GitMeNative @('tag', '-d', $rollbackState.TagName)
            if ($del.ExitCode -eq 0) { $undone.Add("deleted tag $($rollbackState.TagName)") }
            else { $manual.Add("delete the tag '$($rollbackState.TagName)' by hand (git tag -d $($rollbackState.TagName))") }
        }

        if ($rollbackState.RemoteAdded -and ((Invoke-GitMeNative @('remote')).Output -contains 'origin')) {
            $rm = Invoke-GitMeNative @('remote', 'remove', 'origin')
            if ($rm.ExitCode -eq 0) { $undone.Add("removed the local remote 'origin'") }
            else { $manual.Add("remove the local remote 'origin' by hand (git remote remove origin)") }
        }

        if ($rollbackState.LocalBarePath -and (Test-Path -LiteralPath $rollbackState.LocalBarePath)) {
            Remove-Item -LiteralPath $rollbackState.LocalBarePath -Recurse -Force -ErrorAction SilentlyContinue
            if (-not (Test-Path -LiteralPath $rollbackState.LocalBarePath)) { $undone.Add("removed the freshly created bare repository '$($rollbackState.LocalBarePath)'") }
            else { $manual.Add("remove the bare repository '$($rollbackState.LocalBarePath)' by hand") }
        }

        if (-not $rollbackState.GitDirPreexisted) {
            if ($rollbackState.TargetDirCreated) {
                # The whole working directory was created by this invocation.
                # Step out of it first — Windows refuses to remove a
                # directory that is still the process's current directory —
                # then delete it entirely so nothing of this run is left on
                # disk at all.
                Set-Location -LiteralPath $originalLocation -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath $target -Recurse -Force -ErrorAction SilentlyContinue
                if (-not (Test-Path -LiteralPath $target)) { $undone.Add("removed the newly created directory '$target'") }
                else { $manual.Add("remove the directory '$target' by hand") }
            }
            else {
                # Directory pre-existed but .git did not: only the repository
                # this run created needs to go, not the surrounding folder.
                Remove-Item -LiteralPath (Join-Path $target '.git') -Recurse -Force -ErrorAction SilentlyContinue
                if (-not (Test-Path -LiteralPath (Join-Path -Path $target -ChildPath '.git'))) { $undone.Add("removed the newly initialized .git folder in '$target'") }
                else { $manual.Add("remove the '.git' folder in '$target' by hand") }
            }
        }

        if ($remoteInfo -and $Provider -ne 'Local') {
            # A hosted GitHub/GitLab repository is an external side effect
            # this module never deletes automatically — doing so silently on
            # failure would be more dangerous than leaving it for a human to
            # review, so it is only ever reported here, never removed.
            $manual.Add("a remote repository may already have been created on $Provider for '$RepoName' — GitMe never deletes remote repositories automatically; remove it by hand if it is not wanted")
        }

        Write-GitMeLog -Level Error -Message "Invoke-Gitme failed for '$RepoName' at '$target': $($_.Exception.Message)"
        if ($undone.Count -gt 0) {
            Write-GitMeLog -Level Warn -Message "Rolled back to leave zero footprint: $($undone -join '; ')."
        }
        if ($manual.Count -gt 0) {
            Write-GitMeLog -Level Warn -Message "Needs your attention: $($manual -join '; ')."
        }

        throw
    }
    finally {
        try {
            Pop-Location -ErrorAction Stop
        }
        catch {
            # The directory pushed into above may have just been removed by
            # the zero-footprint cleanup in the catch block. Falling back to
            # the caller's original location keeps the session in a valid
            # directory instead of surfacing a confusing "path not found"
            # error on top of the real one.
            Set-Location -LiteralPath $originalLocation -ErrorAction SilentlyContinue
        }
        Write-GitMeLog -Level Debug -Message "Working directory restored."
    }
}
