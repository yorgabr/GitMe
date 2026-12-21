#Requires -Version 5.1
<#
.SYNOPSIS
    Checks a pull-request title and a branch name against the project conventions.

.DESCRIPTION
    The title must be a Conventional Commits header, because squash merges
    turn it into the commit on main that the version bump and the changelog
    read. The branch name must follow Conventional Branch 1.1.0. All rules
    come from src/data/Conventions.psd1.

    Both values default to environment variables: CI passes untrusted text
    such as a pull-request title through the environment and never
    interpolates it into a script.

.PARAMETER PullRequestTitle
    Title to check. Defaults to $env:GITME_PR_TITLE.

.PARAMETER BranchName
    Branch name to check. Defaults to $env:GITME_BRANCH_NAME.

.EXAMPLE
    .\build\Test-Conventions.ps1 -PullRequestTitle 'ci: add release workflow' -BranchName 'chore/release-automation'
#>
[CmdletBinding()]
param(
    [string]$PullRequestTitle = $env:GITME_PR_TITLE,

    [string]$BranchName = $env:GITME_BRANCH_NAME
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path -Path $PSScriptRoot -ChildPath 'lib\Conventions.ps1')
$repositoryRoot = Split-Path -Path $PSScriptRoot -Parent
$rules = Import-PowerShellDataFile -Path (Join-Path -Path $repositoryRoot -ChildPath 'src\data\Conventions.psd1')

if ([string]::IsNullOrEmpty($PullRequestTitle) -and [string]::IsNullOrEmpty($BranchName)) {
    throw 'Nothing to check: pass -PullRequestTitle and/or -BranchName (or set GITME_PR_TITLE / GITME_BRANCH_NAME).'
}

$problems = [System.Collections.Generic.List[string]]::new()
if (-not [string]::IsNullOrEmpty($PullRequestTitle)) {
    foreach ($violation in (Get-ConventionalCommitViolation -Header $PullRequestTitle -Rules $rules)) {
        $problems.Add("Title '$PullRequestTitle' $violation.")
    }
}
if (-not [string]::IsNullOrEmpty($BranchName)) {
    foreach ($violation in (Get-ConventionalBranchViolation -Name $BranchName -Rules $rules)) {
        $problems.Add("Branch '$BranchName' $violation.")
    }
}

if ($problems.Count -gt 0) {
    throw ($problems -join [Environment]::NewLine)
}
Write-Information -MessageData 'Conventions check passed.' -InformationAction Continue
