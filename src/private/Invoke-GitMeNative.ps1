function Invoke-GitMeNative {
    <#
    .SYNOPSIS
        Invokes git with stderr merged into stdout, immune to PS 5.1 NativeCommandError.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Arguments
    )
    $savedEA = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = & git @Arguments 2>&1
        $exitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $savedEA
    }
    $flat = $output | ForEach-Object {
        if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.ToString() } else { $_ }
    }
    return [pscustomobject]@{ Output = $flat; ExitCode = $exitCode }
}