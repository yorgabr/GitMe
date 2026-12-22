<#
.SYNOPSIS
    Command-line entry point of GitMe: what gitme.exe runs.

.DESCRIPTION
    gitme.exe (the Winget package's command) starts
    'powershell.exe -NoProfile -File <this file> <arguments>'. This script
    imports the module next to it, turns the raw arguments into parameters
    of Invoke-Gitme (ConvertFrom-GitMeCommandLine) and runs it. It exits
    with 0 on success and 1 on any error, after writing the error to
    stderr.

    It is not part of the module's autoloaded code: GitMe.psm1 loads only
    private\ and public\.
#>

$ErrorActionPreference = 'Stop'
try {
    $manifest = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'GitMe.psd1'
    $module = Import-Module -Name $manifest -Force -PassThru
    # The converter is private: run it inside the module's scope.
    $raw = [string[]]$args
    $parameters = & $module { param([string[]]$Raw) ConvertFrom-GitMeCommandLine -Argument $Raw } -Raw $raw
    Invoke-Gitme @parameters
    exit 0
}
catch {
    [Console]::Error.WriteLine("gitme: $($_.Exception.Message)")
    exit 1
}
