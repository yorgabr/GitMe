function Add-GitMeRemote {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RemoteUrl,
        [Parameter(Mandatory)][string]$PackVersion
    )
    Write-GitMeLog -Level Info -Message "Setting remote origin to $RemoteUrl..."

    $add = Invoke-GitMeNative @('remote', 'add', 'origin', $RemoteUrl)
    if ($add.ExitCode -ne 0) {
        $addOutput = ($add.Output -join ' ').Trim()

        # Only fall back to 'set-url' when git tells us the remote already
        # exists. Any other failure (invalid URL, permission issue, etc.) must
        # surface as a real error instead of being silently reattempted.
        if ($addOutput -match 'already exists') {
            Write-GitMeLog -Level Info -Message "Remote 'origin' already exists — updating its URL instead."
            $setUrl = Invoke-GitMeNative @('remote', 'set-url', 'origin', $RemoteUrl)
            if ($setUrl.ExitCode -ne 0) {
                $setUrlOutput = ($setUrl.Output -join ' ').Trim()
                throw "Failed to update remote 'origin' URL (exit $($setUrl.ExitCode))$(if ($setUrlOutput) { ": $setUrlOutput" })"
            }
        }
        else {
            throw "git remote add failed (exit $($add.ExitCode))$(if ($addOutput) { ": $addOutput" })"
        }
    }

    $branchResult = Invoke-GitMeNative @('branch', '--show-current')
    $branch = if ($branchResult.ExitCode -eq 0 -and $branchResult.Output) { $branchResult.Output } else { 'main' }

    Write-GitMeLog -Level Info -Message "Pushing branch '$branch'..."
    # A failed push is an error: the remote does not hold the repository,
    # so the run must not end with "Repository is live".
    $pushBranch = Invoke-GitMeNative @('push', '-u', 'origin', $branch)
    if ($pushBranch.ExitCode -ne 0) {
        $detail = ($pushBranch.Output -join ' ').Trim()
        throw "git push failed for branch '$branch' (exit $($pushBranch.ExitCode))$(if ($detail) { ": $detail" })"
    }
    Write-GitMeLog -Level Success -Message "Branch '$branch' pushed."

    Write-GitMeLog -Level Info -Message "Pushing tag v$PackVersion..."
    $pushTag = Invoke-GitMeNative @('push', 'origin', "v$PackVersion")
    if ($pushTag.ExitCode -ne 0) {
        $detail = ($pushTag.Output -join ' ').Trim()
        throw "git push failed for tag v$PackVersion (exit $($pushTag.ExitCode))$(if ($detail) { ": $detail" })"
    }
    Write-GitMeLog -Level Success -Message "Tag v$PackVersion pushed."
}