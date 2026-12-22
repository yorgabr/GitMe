function Get-GitMeConvention {
    <#
    .SYNOPSIS
        Returns the Conventional Commits and Conventional Branch rules from data/Conventions.psd1.

    .DESCRIPTION
        The same file drives -AutoBump, the build's changelog and the CI
        checks on pull-request titles and branch names, so all of them agree
        on what a feat, a fix or a breaking change is. Inside the module the
        file is found under the module base; when the function is
        dot-sourced on its own (build/lib/Release.Helpers.ps1), next to src/private.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param()

    $module = $MyInvocation.MyCommand.Module
    $root = if ($module) { $module.ModuleBase } else { Split-Path -Path $PSScriptRoot -Parent }
    Import-PowerShellDataFile -Path (Join-Path -Path $root -ChildPath 'data\Conventions.psd1')
}
