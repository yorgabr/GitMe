function Invoke-GitMeNative {
    <#
    .SYNOPSIS
        Invokes git with stderr merged into stdout, immune to PS 5.1 NativeCommandError.

    .DESCRIPTION
        Returns the output as text and the exit code instead of throwing.
        Every call runs with core.quotepath=false and with the console output
        encoding set to UTF-8 for its duration, so non-ASCII paths and
        messages come back intact instead of in the console code page
        (CP850 on a Portuguese Windows).

    .PARAMETER Arguments
        git arguments.

    .PARAMETER Message
        Text for git to read with -F (commit and tag messages). It goes
        through a UTF-8 file without BOM instead of the command line, where
        Windows PowerShell 5.1 does not escape embedded quotes.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$Arguments,
        [string]$Message
    )

    $gitArguments = @('-c', 'core.quotepath=false') + $Arguments
    $messageFile = $null
    if ($PSBoundParameters.ContainsKey('Message')) {
        $messageFile = [System.IO.Path]::GetTempFileName()
        [System.IO.File]::WriteAllText($messageFile, ($Message -replace "`r`n", "`n"), [System.Text.UTF8Encoding]::new($false))
        $gitArguments += @('-F', $messageFile)
    }

    # Windows PowerShell decodes native output with [Console]::OutputEncoding.
    # Hosts without a console cannot change it; they keep their default.
    $savedOutputEncoding = $null
    try {
        $savedOutputEncoding = [Console]::OutputEncoding
        [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    }
    catch {
        $savedOutputEncoding = $null
        Write-Verbose -Message "Console output encoding left unchanged: $_"
    }

    $savedEA = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $output = & git @gitArguments 2>&1
        $exitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $savedEA
        if ($null -ne $savedOutputEncoding) {
            [Console]::OutputEncoding = $savedOutputEncoding
        }
        if ($messageFile) {
            Remove-Item -LiteralPath $messageFile -Force -ErrorAction SilentlyContinue
        }
    }
    $flat = $output | ForEach-Object {
        if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.ToString() } else { $_ }
    }
    return [pscustomobject]@{ Output = $flat; ExitCode = $exitCode }
}
