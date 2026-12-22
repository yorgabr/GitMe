#Requires -Version 5.1
<#
.SYNOPSIS
    Build entry point: vendors the pinned dependencies, then runs Invoke-Build.

.DESCRIPTION
    Use this script instead of calling Invoke-Build directly. It runs
    build\Bootstrap.ps1, which needs no administrator rights, imports the
    pinned InvokeBuild version and runs the requested tasks from
    gitme.build.ps1. CI calls it exactly the same way.

.PARAMETER Task
    Tasks to run. Defaults to the full chain ('.').

.PARAMETER Bump
    Version increment for the Bump task (auto, patch, minor or major).

.PARAMETER Proxy
    Proxy server used to download the build dependencies.

.PARAMETER ProxyUseDefaultCredentials
    Authenticate to the proxy with the current Windows credentials.

.EXAMPLE
    .\build.ps1

.EXAMPLE
    .\build.ps1 -Task Test

.EXAMPLE
    .\build.ps1 -Task Format

.EXAMPLE
    .\build.ps1 -Task Bump, ReleaseNotes -Bump minor
#>
[CmdletBinding()]
param(
    [string[]]$Task = @('.'),

    [string]$Bump = 'auto',

    [uri]$Proxy,

    [switch]$ProxyUseDefaultCredentials
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$bootstrapParameters = @{}
if ($PSBoundParameters.ContainsKey('Proxy')) {
    $bootstrapParameters.Proxy = $Proxy
}
if ($ProxyUseDefaultCredentials) {
    $bootstrapParameters.ProxyUseDefaultCredentials = $true
}
& (Join-Path -Path $PSScriptRoot -ChildPath 'build\Bootstrap.ps1') @bootstrapParameters

$requirements = Import-PowerShellDataFile -Path (Join-Path -Path $PSScriptRoot -ChildPath 'build\requirements.psd1')
Import-Module -Name 'InvokeBuild' -RequiredVersion $requirements.InvokeBuild -Force

Invoke-Build -Task $Task -File (Join-Path -Path $PSScriptRoot -ChildPath 'gitme.build.ps1') -Bump $Bump
