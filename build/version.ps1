<#
.SYNOPSIS
    Standalone CI entry point for Conventional Commits SemVer resolution.

.DESCRIPTION
    This script used to keep its own copy of the tag-lookup and commit-parsing
    rules, duplicating src/private/Get-GitMeVersionFromCommit.ps1. The two
    copies had already begun to drift (this file, for instance, never
    accounted for the -GitInvoker seam used by the module's Pester tests).
    It now dot-sources the module's private implementation and defers to it,
    so there is exactly one place where "what counts as a breaking/feat/fix
    commit" is defined.
#>
[CmdletBinding()]
param([string]$CurrentVersion = '0.1.0')

$RepoRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $RepoRoot 'src\private\Invoke-GitMeNative.ps1')
. (Join-Path $RepoRoot 'src\private\Get-GitMeConvention.ps1')
. (Join-Path $RepoRoot 'src\private\Get-GitMeVersionFromCommit.ps1')

Get-GitMeVersionFromCommit -CurrentVersion $CurrentVersion