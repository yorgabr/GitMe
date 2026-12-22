function New-LocalRepository {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$RemotePath,
        [Parameter(Mandatory)][string]$RepoName,
        # The branch the local repository works on: the bare repository's
        # HEAD must point at it, or clones warn "remote HEAD refers to
        # nonexistent ref" and check nothing out.
        [string]$Branch = 'main'
    )
    if (-not $PSCmdlet.ShouldProcess($RemotePath, 'Initialize local bare git repository')) { return }

    Write-GitMeLog -Level Info -Message "Configuring local/CIFS remote at '$RemotePath'..."

    if (-not (Test-Path -LiteralPath $RemotePath)) {
        try {
            New-Item -ItemType Directory -Path $RemotePath -Force | Out-Null
            Write-GitMeLog -Level Success -Message "Created remote directory: $RemotePath"
        }
        catch {
            Write-GitMeLog -Level Error -Message "Failed to create remote directory: $_"
            throw
        }
    }

    $barePath = Join-Path -Path $RemotePath -ChildPath "$RepoName.git"
    if (-not (Test-Path -LiteralPath (Join-Path -Path $barePath -ChildPath 'HEAD'))) {
        try {
            $null = New-Item -ItemType Directory -Path $barePath -Force

            try {
                Push-Location -LiteralPath $barePath
                $init = Invoke-GitMeNative @('init', '--bare', "--initial-branch=$Branch")
                if ($init.ExitCode -ne 0) { throw 'git init --bare failed' }
                Write-GitMeLog -Level Success -Message "Initialised bare repository: $barePath"
            }
            finally {
                Pop-Location
            }
        }
        catch {
            Write-GitMeLog -Level Error -Message "Failed to initialise bare repository: $_"
            throw
        }
    }
    else {
        Write-GitMeLog -Level Info -Message "Bare repository already exists at $barePath"
    }

    # The remote is the plain path (C:/share/repo.git or \\server\share\repo.git),
    # never a file:// URL built by concatenation: such a URL is not
    # percent-encoded, and git rejects one with spaces or brackets.
    $uri = if ($barePath -match '^\\') {
        $barePath
    }
    else {
        (Resolve-Path -LiteralPath $barePath).Path -replace '\\', '/'
    }
    return [pscustomobject]@{ CloneUrl = $uri; HtmlUrl = $barePath; Provider = 'Local' }
}