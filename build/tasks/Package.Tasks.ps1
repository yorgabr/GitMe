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

# Synopsis: Copy the module into out\<Module>\<Version> and write checksums.json.
task Build {
    $context = Get-BuildContext -Root $BuildRoot
    $moduleOutput = $context.ModuleOutput

    if (Test-Path -LiteralPath $moduleOutput) {
        Remove-Item -LiteralPath $moduleOutput -Recurse -Force
    }
    $null = New-Item -ItemType Directory -Path $moduleOutput -Force
    Copy-Item -Path (Join-Path -Path $context.Paths.Source -ChildPath '*') -Destination $moduleOutput -Recurse -Force

    # SHA-256 of every module file. TODO(P01): verification moves to a
    # separately published SHA256SUMS asset.
    $hashes = Get-ChildItem -LiteralPath $moduleOutput -Recurse -File |
        Get-FileHash -Algorithm SHA256 |
        Select-Object -Property Hash, @{ Name = 'Path'; Expression = { $_.Path.Replace($moduleOutput, '.') } }
    $checksumsPath = Join-Path -Path $context.Paths.Output -ChildPath 'checksums.json'
    Write-BuildTextFile -Path $checksumsPath -Value ($hashes | ConvertTo-Json) -Context $context

    Write-Build -Color Green -Text "Built $($context.ModuleName) $($context.ModuleVersion) in $moduleOutput"
}

# Synopsis: Create the release archive and render the Winget, Scoop and installer templates.
task Package Build, {
    $context = Get-BuildContext -Root $BuildRoot
    $version = $context.ModuleVersion
    $outputRoot = $context.Paths.Output

    # Release assets (archive, checksums, installer) go to out\release.
    $releaseFolder = Join-Path -Path $outputRoot -ChildPath 'release'
    $archivePath = Join-Path -Path $releaseFolder -ChildPath (Get-BuildArchiveName -Context $context)
    New-BuildArchive -Source $context.ModuleOutput -Destination $archivePath
    $problems = @(Get-BuildArchiveProblem -Path $archivePath -ModuleName $context.ModuleName)
    if ($problems.Count -gt 0) {
        throw "Release archive layout is wrong: $($problems -join '; ')."
    }

    # Winget and Scoop both verify the archive's SHA-256 before installing.
    $archiveHash = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash.ToLowerInvariant()
    Write-Build -Color Cyan -Text "Archive SHA-256: $archiveHash"

    # Every template under build/templates is rendered to the same relative
    # path under out/; an unknown {{TOKEN}} fails the build.
    $tokens = Get-BuildTemplateToken -Context $context -ArchiveHash $archiveHash
    $templateRoot = $context.Paths.Templates.TrimEnd('\') + '\'
    foreach ($template in (Get-ChildItem -LiteralPath $context.Paths.Templates -File -Recurse)) {
        $relative = $template.FullName.Substring($templateRoot.Length)
        $rendered = Expand-BuildTemplate -Text ([IO.File]::ReadAllText($template.FullName)) -Token $tokens
        Write-BuildTextFile -Path (Join-Path -Path $outputRoot -ChildPath $relative) -Value $rendered -Context $context
    }

    $installer = [IO.File]::ReadAllText((Join-Path -Path $context.Paths.Scripts -ChildPath 'install.ps1'))
    Write-BuildTextFile -Path (Join-Path -Path $outputRoot -ChildPath 'install.ps1') -Value $installer.Replace('{{VERSION}}', $version) -Context $context

    Write-Build -Color Green -Text 'Packaging complete.'
}

# Synopsis: Publish the built module; the API key comes from the environment variable named in build.settings.psd1.
task Publish Package, {
    $context = Get-BuildContext -Root $BuildRoot
    $publishSettings = $context.Settings.Publish

    $apiKey = [Environment]::GetEnvironmentVariable($publishSettings.ApiKeyVariable)
    if ([string]::IsNullOrWhiteSpace($apiKey)) {
        throw "Set the $($publishSettings.ApiKeyVariable) environment variable to publish."
    }

    # PSResourceGet publishes from Windows PowerShell 5.1 without nuget.exe.
    Import-BuildRequirement -Name 'Microsoft.PowerShell.PSResourceGet' -Context $context
    Publish-PSResource -Path $context.ModuleOutput -Repository $publishSettings.Repository -ApiKey $apiKey
    Write-Build -Color Green -Text "Published $($context.ModuleName) $($context.ModuleVersion) to $($publishSettings.Repository)."
}
