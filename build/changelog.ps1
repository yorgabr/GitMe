<#
.SYNOPSIS
    Prepends a Keep a Changelog-style entry to CHANGELOG.md, grouping commits
    since the last tag by Conventional Commits type.

.DESCRIPTION
    Reuses the same commit-classification vocabulary (feat/fix/BREAKING
    CHANGE) already centralised in src/private/Get-GitMeVersionFromCommit.ps1,
    but does its own grouping pass since that function only needs to decide
    a single bump level, not enumerate every commit by category.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ProjectRoot,
    [Parameter(Mandatory)][string]$Version
)

. (Join-Path $ProjectRoot 'src\private\Invoke-GitMeNative.ps1')

$describeResult = Invoke-GitMeNative -Arguments @('describe', '--tags', '--abbrev=0')
$latestTag = if ($describeResult.ExitCode -eq 0) { $describeResult.Output } else { $null }
$range = if ($latestTag) { "$latestTag..HEAD" } else { 'HEAD' }

$logResult = Invoke-GitMeNative -Arguments @('log', $range, '--pretty=format:%s')
if ($logResult.ExitCode -ne 0 -or -not $logResult.Output) {
    Write-Warning "No commits found in range '$range' — nothing to add to CHANGELOG.md."
    return
}

$breaking = [System.Collections.Generic.List[string]]::new()
$features = [System.Collections.Generic.List[string]]::new()
$fixes = [System.Collections.Generic.List[string]]::new()
$other = [System.Collections.Generic.List[string]]::new()

foreach ($subject in $logResult.Output) {
    if ($subject -match '^[a-z]+(\(.+\))?!:' -or $subject -match 'BREAKING CHANGE') {
        $breaking.Add($subject)
    }
    elseif ($subject -match '^feat(\(.+\))?:\s*(.+)$') {
        $features.Add($Matches[2])
    }
    elseif ($subject -match '^fix(\(.+\))?:\s*(.+)$') {
        $fixes.Add($Matches[2])
    }
    else {
        $other.Add($subject)
    }
}

$entry = New-Object System.Text.StringBuilder
[void]$entry.AppendLine("## [$Version] - $(Get-Date -Format 'yyyy-MM-dd')")
[void]$entry.AppendLine()

if ($breaking.Count -gt 0) {
    [void]$entry.AppendLine('### Breaking Changes')
    foreach ($line in $breaking) { [void]$entry.AppendLine("- $line") }
    [void]$entry.AppendLine()
}
if ($features.Count -gt 0) {
    [void]$entry.AppendLine('### Added')
    foreach ($line in $features) { [void]$entry.AppendLine("- $line") }
    [void]$entry.AppendLine()
}
if ($fixes.Count -gt 0) {
    [void]$entry.AppendLine('### Fixed')
    foreach ($line in $fixes) { [void]$entry.AppendLine("- $line") }
    [void]$entry.AppendLine()
}

$changelogPath = Join-Path $ProjectRoot 'CHANGELOG.md'
$header = "# Changelog`n`nAll notable changes to this project are documented here.`nFormat based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); this project follows [SemVer](https://semver.org/) via Conventional Commits.`n`n"

if (Test-Path $changelogPath) {
    $existing = Get-Content $changelogPath -Raw
    # Insert the new entry right after the standing header, above prior entries.
    $bodyStart = $existing.IndexOf('## [')
    if ($bodyStart -ge 0) {
        $newContent = $existing.Substring(0, $bodyStart) + $entry.ToString() + "`n" + $existing.Substring($bodyStart)
    }
    else {
        $newContent = $existing.TrimEnd() + "`n`n" + $entry.ToString()
    }
}
else {
    $newContent = $header + $entry.ToString()
}

# Markdown is written as UTF-8 without BOM (see .editorconfig).
[IO.File]::WriteAllText($changelogPath, $newContent, [Text.UTF8Encoding]::new($false))
Write-Information -MessageData "CHANGELOG.md updated for v$Version." -InformationAction Continue