<#
.SYNOPSIS
    Packaging tasks: Clean, Build, Package and Publish.
#>

# Synopsis: Delete and recreate the build output directory.
task Clean {
    $context = Get-BuildContext -Root $BuildRoot
    if (Test-Path -LiteralPath $context.Paths.Output) {
        Remove-Item -LiteralPath $context.Paths.Output -Recurse -Force
    }
    $null = New-Item -ItemType Directory -Path $context.Paths.Output -Force
}

# Synopsis: Copy the module into out\<Module>\<Version>.
task Build {
    $context = Get-BuildContext -Root $BuildRoot
    $moduleOutput = $context.ModuleOutput

    if (Test-Path -LiteralPath $moduleOutput) {
        Remove-Item -LiteralPath $moduleOutput -Recurse -Force
    }
    $null = New-Item -ItemType Directory -Path $moduleOutput -Force
    Copy-Item -Path (Join-Path -Path $context.Paths.Source -ChildPath '*') -Destination $moduleOutput -Recurse -Force

    # The Winget command: <Command>.exe at the module root runs bin\<Command>.ps1.
    $launcher = Join-Path -Path $moduleOutput -ChildPath "$($context.Settings.Distribution.Command).exe"
    New-BuildLauncher -Source $context.Paths.Launcher -Destination $launcher

    Write-Build -Color Green -Text "Built $($context.ModuleName) $($context.ModuleVersion) in $moduleOutput"
}

# Synopsis: Create the release archive and render the Winget, Scoop and installer templates.
task Package Build, {
    $context = Get-BuildContext -Root $BuildRoot
    $outputRoot = $context.Paths.Output

    # Release assets (archive, checksums, installer) go to out\release.
    $releaseFolder = Join-Path -Path $outputRoot -ChildPath 'release'
    $archivePath = Join-Path -Path $releaseFolder -ChildPath (Get-BuildArchiveName -Context $context)
    New-BuildArchive -Source $context.ModuleOutput -Destination $archivePath
    $command = $context.Settings.Distribution.Command
    $problems = @(Get-BuildArchiveProblem -Path $archivePath -ModuleName $context.ModuleName -RequiredEntry @("$command.exe", "bin/$command.ps1"))
    if ($problems.Count -gt 0) {
        throw "Release archive layout is wrong: $($problems -join '; ')."
    }

    # Winget and Scoop both verify the archive's SHA-256 before installing.
    $archiveHash = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash.ToLowerInvariant()
    Write-Build -Color Cyan -Text "Archive SHA-256: $archiveHash"

    # Every template under build/templates is rendered to the same relative
    # path under out/; tokens work in file names too (the Winget files are
    # named after the package identifier). An unknown {{TOKEN}} fails the
    # build.
    $tokens = Get-BuildTemplateToken -Context $context -ArchiveHash $archiveHash
    $templateRoot = $context.Paths.Templates.TrimEnd('\') + '\'
    foreach ($template in (Get-ChildItem -LiteralPath $context.Paths.Templates -File -Recurse)) {
        $relative = Expand-BuildTemplate -Text $template.FullName.Substring($templateRoot.Length) -Token $tokens
        $rendered = Expand-BuildTemplate -Text ([IO.File]::ReadAllText($template.FullName)) -Token $tokens
        Write-BuildTextFile -Path (Join-Path -Path $outputRoot -ChildPath $relative) -Value $rendered -Context $context
    }

    # Published next to the assets, never inside the archive: a checksum
    # shipped in the file it protects proves nothing.
    Write-BuildChecksumFile -Folder $releaseFolder -Context $context

    Write-Build -Color Green -Text 'Packaging complete.'
}

# Synopsis: Publish out\<Module>\<Version> as built by Package; the API key comes from the environment variable named in build.settings.psd1.
task Publish {
    $context = Get-BuildContext -Root $BuildRoot
    $publishSettings = $context.Settings.Publish

    # Publish exactly what was packaged and attested instead of rebuilding:
    # csc does not produce identical bytes twice, so a rebuilt gitme.exe
    # would differ from the one in the release archive.
    $manifest = Join-Path -Path $context.ModuleOutput -ChildPath "$($context.ModuleName).psd1"
    if (-not (Test-Path -LiteralPath $manifest)) {
        throw "No built module in $($context.ModuleOutput); run '.\build.ps1 -Task Package, Publish'."
    }

    $apiKey = [Environment]::GetEnvironmentVariable($publishSettings.ApiKeyVariable)
    if ([string]::IsNullOrWhiteSpace($apiKey)) {
        throw "Set the $($publishSettings.ApiKeyVariable) environment variable to publish."
    }

    # PSResourceGet publishes from Windows PowerShell 5.1 without nuget.exe.
    Import-BuildRequirement -Name 'Microsoft.PowerShell.PSResourceGet' -Context $context
    $published = Find-PSResource -Name $context.ModuleName -Version $context.ModuleVersion -Repository $publishSettings.Repository -ErrorAction SilentlyContinue
    if ($published) {
        # A re-run of the release workflow must not fail on what already worked.
        Write-Build -Color Yellow -Text "$($context.ModuleName) $($context.ModuleVersion) is already on $($publishSettings.Repository)."
        return
    }
    Publish-PSResource -Path $context.ModuleOutput -Repository $publishSettings.Repository -ApiKey $apiKey
    Write-Build -Color Green -Text "Published $($context.ModuleName) $($context.ModuleVersion) to $($publishSettings.Repository)."
}
