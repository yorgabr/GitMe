<#
.SYNOPSIS
    Installs a GitMe release for the current user, after checking the archive's SHA-256.

.DESCRIPTION
    Downloads the release archive and SHA256SUMS, checks the archive against
    SHA256SUMS before extracting anything, and extracts it to
    <Documents>\WindowsPowerShell\Modules\{{MODULE_NAME}}\<version>. That folder is
    on PSModulePath by default, so nothing else is changed: no profile, no
    environment variable, no administrator rights.

    From Windows PowerShell 5.1:
        irm {{PROJECT_URI}}/releases/latest/download/install.ps1 | iex

    This file is published without a BOM and must stay ASCII-only: 'irm'
    returns a downloaded release asset as text, where a BOM would turn into
    stray characters and break 'iex'.

.PARAMETER Version
    Release to install: a version such as 1.2.0, or 'latest'. Defaults to
    the release this script was published with.

.PARAMETER InstallPath
    Modules folder to install into, instead of <Documents>\WindowsPowerShell\Modules.

.PARAMETER ReleaseBaseUrl
    Folder URL that holds the release assets, for a mirror. Defaults to the
    GitHub release of -Version.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '', Justification = 'Interactive installer output.')]
[CmdletBinding()]
param(
    [string]$Version = '{{VERSION}}',
    [string]$InstallPath,
    [string]$ReleaseBaseUrl
)

# Everything runs in its own scope, so 'irm | iex' leaves no variables behind.
& {
    $ErrorActionPreference = 'Stop'
    $moduleName = '{{MODULE_NAME}}'
    $projectUri = '{{PROJECT_URI}}'

    if ($PSVersionTable.PSVersion.Major -ne 5) {
        throw "$moduleName needs Windows PowerShell 5.1; this is PowerShell $($PSVersionTable.PSVersion)."
    }

    $savedProtocol = [Net.ServicePointManager]::SecurityProtocol
    $staging = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath ("$moduleName-install-" + [guid]::NewGuid().ToString('N'))
    try {
        # GitHub requires TLS 1.2; add it without removing what is enabled.
        [Net.ServicePointManager]::SecurityProtocol = $savedProtocol -bor [Net.SecurityProtocolType]::Tls12
        # The progress bar makes Invoke-WebRequest many times slower in 5.1;
        # set in this scope only, so the caller's preference is untouched.
        Set-Variable -Name 'ProgressPreference' -Value 'SilentlyContinue' -Scope Local

        $releaseVersion = $Version
        if ($releaseVersion -eq 'latest') {
            $apiUrl = $projectUri -replace '^https://github\.com/', 'https://api.github.com/repos/'
            $releaseVersion = ((Invoke-RestMethod -Uri "$apiUrl/releases/latest" -UseBasicParsing).tag_name) -replace '^v', ''
        }
        if ($releaseVersion -notmatch '^\d+\.\d+\.\d+$') {
            throw "'$releaseVersion' is not a release version (MAJOR.MINOR.PATCH or 'latest')."
        }

        $baseUrl = $ReleaseBaseUrl
        if (-not $baseUrl) {
            $baseUrl = "$projectUri/releases/download/v$releaseVersion"
        }
        $baseUrl = $baseUrl.TrimEnd('/')
        $archiveName = "$moduleName.$releaseVersion.zip"

        $null = New-Item -ItemType Directory -Path $staging -Force
        $archive = Join-Path -Path $staging -ChildPath $archiveName
        $sums = Join-Path -Path $staging -ChildPath 'SHA256SUMS'
        Write-Host "Downloading $moduleName $releaseVersion..." -ForegroundColor Cyan
        Invoke-WebRequest -Uri "$baseUrl/$archiveName" -OutFile $archive -UseBasicParsing
        Invoke-WebRequest -Uri "$baseUrl/SHA256SUMS" -OutFile $sums -UseBasicParsing

        # Check before extracting: nothing from an unverified archive touches the disk.
        $expected = $null
        foreach ($line in (Get-Content -LiteralPath $sums)) {
            if ($line -match '^(?<hash>[0-9A-Fa-f]{64}) [ *](?<name>.+)$' -and $Matches['name'] -eq $archiveName) {
                $expected = $Matches['hash'].ToLowerInvariant()
            }
        }
        if (-not $expected) {
            throw "SHA256SUMS lists no hash for $archiveName; nothing was installed."
        }
        $actual = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne $expected) {
            throw "SHA-256 mismatch for ${archiveName}: expected $expected, got $actual. Nothing was installed."
        }
        Write-Host 'Archive SHA-256 verified.' -ForegroundColor Green

        $extracted = Join-Path -Path $staging -ChildPath 'module'
        Expand-Archive -LiteralPath $archive -DestinationPath $extracted
        if (-not (Test-Path -LiteralPath (Join-Path -Path $extracted -ChildPath "$moduleName.psd1"))) {
            throw "$archiveName does not hold $moduleName.psd1 at its root; nothing was installed."
        }
        Get-ChildItem -LiteralPath $extracted -Recurse -File | Unblock-File

        $modulesRoot = $InstallPath
        if (-not $modulesRoot) {
            # The real Documents folder, which may be redirected (OneDrive).
            $modulesRoot = Join-Path -Path ([Environment]::GetFolderPath('MyDocuments')) -ChildPath 'WindowsPowerShell\Modules'
        }
        $destination = Join-Path -Path (Join-Path -Path $modulesRoot -ChildPath $moduleName) -ChildPath $releaseVersion
        if (Test-Path -LiteralPath $destination) {
            Remove-Item -LiteralPath $destination -Recurse -Force
        }
        $null = New-Item -ItemType Directory -Path (Split-Path -Path $destination -Parent) -Force
        Move-Item -LiteralPath $extracted -Destination $destination

        Write-Host "$moduleName $releaseVersion installed to $destination." -ForegroundColor Green
        Write-Host 'It loads by itself in new sessions; try: gitme -Help' -ForegroundColor Green
    }
    finally {
        [Net.ServicePointManager]::SecurityProtocol = $savedProtocol
        if (Test-Path -LiteralPath $staging) {
            Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
