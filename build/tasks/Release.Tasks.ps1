<#
.SYNOPSIS
    Release tasks: Bump, ReleaseCheck and ReleaseNotes.

.DESCRIPTION
    The release workflow (.github/workflows/release.yml) only calls these
    tasks; every decision lives here and in build/lib/Release.Helpers.ps1.
    Values the workflow needs are published as step outputs through
    Write-BuildGitHubOutput.
#>

# Synopsis: Set the next version in the manifest and add its CHANGELOG.md section (-Bump auto|patch|minor|major).
task Bump {
    $context = Get-BuildContext -Root $BuildRoot
    $rules = Get-GitMeConvention
    $plan = Get-BuildReleasePlan -Root $context.Root -Bump $Bump -ManifestVersion $context.ModuleVersion -Rules $rules

    $manifest = [IO.File]::ReadAllText($context.ManifestPath)
    Write-BuildTextFile -Path $context.ManifestPath -Value (Edit-BuildManifestVersion -Text $manifest -Version $plan.Version) -Context $context

    $changelogPath = $context.Paths.Changelog
    $changelog = Read-BuildTextFile -Path $changelogPath
    $section = ConvertTo-BuildChangelogSection -Version $plan.Version -Date (Get-Date -Format 'yyyy-MM-dd') -Commit $plan.Commits -Rules $rules
    Write-BuildTextFile -Path $changelogPath -Value (Add-BuildChangelogSection -Text $changelog -Section $section -Version $plan.Version) -Context $context

    if ($plan.Bootstrap) {
        Write-Build -Color Yellow -Text "First release: $($plan.Version), the manifest version, with $($plan.Commits.Count) commit(s)."
    }
    else {
        Write-Build -Color Yellow -Text "Next release: $($plan.Version) ($($plan.Level) after $($plan.PreviousTag), $($plan.Commits.Count) commit(s))."
    }
    Write-BuildGitHubOutput -Name 'version' -Value $plan.Version
}

# Synopsis: Tell whether the manifest version is a release still to publish; publishes release, version and tag outputs.
task ReleaseCheck {
    $context = Get-BuildContext -Root $BuildRoot
    $version = $context.ModuleVersion
    $tag = "v$version"

    # A version is released once it has its tag. Before that, only the
    # release pull request makes it a release, by adding its CHANGELOG.md
    # section: any other change to the manifest on main (exported commands,
    # tags) must never publish the version it happens to carry.
    $release = $false
    if (Test-BuildTag -Root $context.Root -Tag $tag) {
        Write-Build -Color Green -Text "$tag is already released: nothing to do."
    }
    elseif (-not (Get-BuildChangelogSection -Text (Read-BuildTextFile -Path $context.Paths.Changelog) -Version $version -AllowMissing)) {
        Write-Build -Color Green -Text "CHANGELOG.md has no section for ${version}: not a release commit, nothing to do."
    }
    else {
        $latest = Get-BuildVersionTag -Root $context.Root
        if ($latest -and [version]$version -le [version]$latest.Version) {
            throw "The manifest version $version is not newer than $($latest.Tag); run the Bump task."
        }
        $release = $true
        Write-Build -Color Yellow -Text "$tag is not tagged yet: release it."
    }

    $distribution = $context.Settings.Distribution
    Write-BuildGitHubOutput -Name 'release' -Value ([string]$release).ToLowerInvariant()
    Write-BuildGitHubOutput -Name 'version' -Value $version
    Write-BuildGitHubOutput -Name 'tag' -Value $tag
    Write-BuildGitHubOutput -Name 'scoop-bucket' -Value $distribution.ScoopBucket
    Write-BuildGitHubOutput -Name 'winget-identifier' -Value $distribution.WingetPackageIdentifier
}

# Synopsis: Write out\release-notes.md from the CHANGELOG.md section of the manifest version.
task ReleaseNotes {
    $context = Get-BuildContext -Root $BuildRoot
    $notes = Get-BuildChangelogSection -Text (Read-BuildTextFile -Path $context.Paths.Changelog) -Version $context.ModuleVersion
    $path = Join-Path -Path $context.Paths.Output -ChildPath 'release-notes.md'
    Write-BuildTextFile -Path $path -Value $notes -Context $context
    Write-Build -Color Green -Text "Release notes for $($context.ModuleVersion) written to $path"
}
