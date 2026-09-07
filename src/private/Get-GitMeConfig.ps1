function Get-GitMeConfig {
    <#
    .SYNOPSIS
        Reads a single git config value, returning an empty string if unset.

    .DESCRIPTION
        Delegates to Invoke-GitMeNative instead of re-implementing its own
        $ErrorActionPreference / stderr-suppression dance.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Key)

    try {
        $result = Invoke-GitMeNative @('config', $Key)
        if ($result.ExitCode -eq 0 -and $result.Output) {
            return ($result.Output | Select-Object -First 1)
        }
    }
    catch {
        Write-Verbose "Git config query failed for key '$Key': $_"
    }
    return ''
}