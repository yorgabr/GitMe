#Requires -Version 5.1
<#
.SYNOPSIS
    Invoke-Build script for GitMe.

.DESCRIPTION
    Run it through .\build.ps1, which vendors the pinned dependencies first.
    Tasks live in build\tasks\*.Tasks.ps1, shared helpers in
    build\lib\Build.Helpers.ps1, and every path and threshold comes from
    build\build.settings.psd1.

.EXAMPLE
    .\build.ps1 -Task Test
#>

Set-StrictMode -Version Latest

. (Join-Path -Path $BuildRoot -ChildPath 'build\lib\Build.Helpers.ps1')

$taskFolder = Join-Path -Path $BuildRoot -ChildPath 'build\tasks'
foreach ($taskFile in (Get-ChildItem -LiteralPath $taskFolder -Filter '*.Tasks.ps1' -File | Sort-Object -Property Name)) {
    . $taskFile.FullName
}

# Synopsis: Full chain used locally and by CI. It never rewrites files: run Format for that.
task . Clean, FormatCheck, Analyze, Security, Test, Package
