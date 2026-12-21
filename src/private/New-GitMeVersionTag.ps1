function New-GitMeVersionTag {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)][string]$PackVersion,
        [Parameter(Mandatory)][string]$RepoName,
        [string]$DevName,
        [string]$DevEmail,
        [switch]$Force
    )
    # Medium, not High: with the default ConfirmPreference ('High') a High
    # impact prompted on every ordinary run. The destructive step, deleting
    # an existing tag under -Force, gets its own ShouldProcess below.
    if (-not $PSCmdlet.ShouldProcess("v$PackVersion", 'Create annotated git tag')) { return }

    Write-GitMeLog -Level Info -Message "Tagging repository as v$PackVersion..."

    $existing = (Invoke-GitMeNative @('tag', '-l', "v$PackVersion")).Output
    if ($existing) {
        if ($Force) {
            if (-not $PSCmdlet.ShouldProcess("v$PackVersion", 'Delete the existing tag before recreating it')) { return }
            Write-GitMeLog -Level Warn -Message "Tag v$PackVersion exists — deleting (-Force set)."
            $del = Invoke-GitMeNative @('tag', '-d', "v$PackVersion")
            if ($del.ExitCode -ne 0) {
                $detail = ($del.Output -join ' ').Trim()
                throw "Could not delete the existing tag v$PackVersion (exit $($del.ExitCode))$(if ($detail) { ": $detail" })"
            }
        }
        else {
            Write-GitMeLog -Level Warn -Message "Tag v$PackVersion already exists. Use -Force to recreate."
            return
        }
    }

    $author = if ($DevEmail) { "$DevName <$DevEmail>" } else { $DevName }
    $tagMessage = "Release v$PackVersion`n`nInitial release of $RepoName.`nAuthor: $author"

    $tag = Invoke-GitMeNative -Arguments @('tag', '-a', "v$PackVersion") -Message $tagMessage
    if ($tag.ExitCode -ne 0) {
        $detail = ($tag.Output -join ' ').Trim()
        throw "git tag failed for v$PackVersion (exit $($tag.ExitCode))$(if ($detail) { ": $detail" })"
    }
    Write-GitMeLog -Level Success -Message "Tag v$PackVersion created."
}