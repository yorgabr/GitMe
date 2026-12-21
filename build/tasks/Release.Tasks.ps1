<#
.SYNOPSIS
    Release tasks: VersionBump and Changelog.
#>

# Synopsis: Bump ModuleVersion in the source manifest from the Conventional Commits since the last tag.
task VersionBump {
    $context = Get-BuildContext -Root $BuildRoot
    $current = $context.ModuleVersion
    $bumped = & (Join-Path -Path $context.BuildFolder -ChildPath 'version.ps1') -CurrentVersion $current

    if ($bumped -ne $current) {
        Write-Build -Color Yellow -Text "Bumping version: $current -> $bumped"
        $manifest = [IO.File]::ReadAllText($context.ManifestPath)
        $updated = $manifest -replace "ModuleVersion\s*=\s*'[^']+'", "ModuleVersion = '$bumped'"
        Write-BuildTextFile -Path $context.ManifestPath -Value $updated -Context $context
    }
    else {
        Write-Build -Color Green -Text "No release-worthy commits since the last tag; version stays $current."
    }
}

# Synopsis: Prepend the commits since the last tag to CHANGELOG.md.
task Changelog {
    $context = Get-BuildContext -Root $BuildRoot
    & (Join-Path -Path $context.BuildFolder -ChildPath 'changelog.ps1') -ProjectRoot $context.Root -Version $context.ModuleVersion
}
