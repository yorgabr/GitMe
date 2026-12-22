#Requires -Version 5.1
<#
.SYNOPSIS
    Installs GitMe from this working copy into your PowerShell modules folder.

.DESCRIPTION
    For development: copies src into <Documents>\WindowsPowerShell\Modules\GitMe\<version>
    (or, with -AllUsers, under Program Files) and imports it into this
    session. Both folders are on PSModulePath by default, so the module
    autoloads in every new session: nothing is added to PSModulePath or to
    your profile.

    Run from anywhere: .\scripts\Install-GitMe.ps1

.PARAMETER AllUsers
    Install under $env:ProgramFiles\WindowsPowerShell\Modules. Requires an
    elevated session.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Interactive installer output.')]
[CmdletBinding()]
param(
    [switch]$AllUsers
)

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Path $PSScriptRoot -Parent
$sourcePath = Join-Path -Path $repoRoot -ChildPath 'src'
$manifestFile = Join-Path -Path $sourcePath -ChildPath 'GitMe.psd1'
if (-not (Test-Path -LiteralPath $manifestFile)) {
    throw "Manifest not found at '$manifestFile'."
}
$version = (Import-PowerShellDataFile -Path $manifestFile).ModuleVersion

if ($AllUsers) {
    $principal = New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList ([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw '-AllUsers requires an elevated (Administrator) PowerShell session.'
    }
    $modulesRoot = Join-Path -Path $env:ProgramFiles -ChildPath 'WindowsPowerShell\Modules'
}
else {
    # The real Documents folder, which may be redirected (OneDrive).
    $modulesRoot = Join-Path -Path ([Environment]::GetFolderPath('MyDocuments')) -ChildPath 'WindowsPowerShell\Modules'
}
$destination = Join-Path -Path (Join-Path -Path $modulesRoot -ChildPath 'GitMe') -ChildPath $version

Write-Host "Installing GitMe $version to '$destination'..." -ForegroundColor Cyan
if (Test-Path -LiteralPath $destination) {
    Remove-Item -LiteralPath $destination -Recurse -Force
}
$null = New-Item -ItemType Directory -Path $destination -Force
Copy-Item -Path (Join-Path -Path $sourcePath -ChildPath '*') -Destination $destination -Recurse -Force

Get-Module -Name GitMe -All | Remove-Module -Force
Import-Module -Name (Join-Path -Path $destination -ChildPath 'GitMe.psd1') -Force -Global

Write-Host "GitMe $version installed. It loads by itself in new sessions; try: gitme -Help" -ForegroundColor Green
