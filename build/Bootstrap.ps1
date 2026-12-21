#Requires -Version 5.1
<#
.SYNOPSIS
    Vendors the pinned build dependencies into the repository's .tools folder.

.DESCRIPTION
    Reads build/requirements.psd1 and downloads every module, at exactly the
    pinned version, from the PowerShell Gallery v2 package feed into
    <repository>/.tools/Modules/<Name>/<Version>. It then prepends that folder
    to $env:PSModulePath for the current process.

    It needs no administrator rights, no PowerShellGet update and no NuGet
    package provider, and it never touches the user's module folders. Modules
    already present at the pinned version are skipped, so repeated runs cost
    nothing.

.PARAMETER Proxy
    Proxy server for the downloads, for networks that require one.

.PARAMETER ProxyUseDefaultCredentials
    Authenticate to the proxy with the current Windows credentials.

.PARAMETER Force
    Download every module again, even if it is already present.

.EXAMPLE
    .\build\Bootstrap.ps1

.EXAMPLE
    .\build\Bootstrap.ps1 -Proxy http://proxy.example:8080 -ProxyUseDefaultCredentials
#>
[CmdletBinding()]
param(
    [uri]$Proxy,

    [switch]$ProxyUseDefaultCredentials,

    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repositoryRoot = Split-Path -Path $PSScriptRoot -Parent
$settings = Import-PowerShellDataFile -Path (Join-Path -Path $PSScriptRoot -ChildPath 'build.settings.psd1')
$requirements = Import-PowerShellDataFile -Path (Join-Path -Path $PSScriptRoot -ChildPath 'requirements.psd1')

$toolsRoot = Join-Path -Path $repositoryRoot -ChildPath $settings.Paths.Tools
$modulesRoot = Join-Path -Path $toolsRoot -ChildPath 'Modules'
$feed = $settings.Dependencies.Feed.TrimEnd('/')

# The PowerShell Gallery only accepts TLS 1.2 or later. Add it to whatever the
# process already allows instead of replacing the setting.
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$webParameters = @{ UseBasicParsing = $true }
if ($PSBoundParameters.ContainsKey('Proxy')) {
    $webParameters.Proxy = $Proxy
}
if ($ProxyUseDefaultCredentials) {
    $webParameters.ProxyUseDefaultCredentials = $true
}

Add-Type -AssemblyName 'System.IO.Compression.FileSystem'

# Invoke-WebRequest's progress bar slows Windows PowerShell 5.1 downloads
# dramatically; restore the caller's preference afterwards.
$savedProgressPreference = $ProgressPreference
$ProgressPreference = 'SilentlyContinue'
try {
    foreach ($name in ($requirements.Keys | Sort-Object)) {
        $version = [string]$requirements[$name]
        $moduleRoot = Join-Path -Path $modulesRoot -ChildPath $name
        $target = Join-Path -Path $moduleRoot -ChildPath $version
        $manifest = Join-Path -Path $target -ChildPath "$name.psd1"

        if ((Test-Path -LiteralPath $manifest) -and -not $Force) {
            Write-Verbose -Message "$name $version already present."
            continue
        }

        Write-Information -MessageData "Downloading $name $version..." -InformationAction Continue
        $workRoot = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath ('GitMe.Bootstrap.' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $workRoot -Force
        try {
            # Windows PowerShell 5.1 needs a .zip extension to treat the package
            # as an archive, so the .nupkg is saved under that name.
            $archive = Join-Path -Path $workRoot -ChildPath "$name.$version.zip"
            $staging = Join-Path -Path $workRoot -ChildPath 'content'
            Invoke-WebRequest -Uri "$feed/$name/$version" -OutFile $archive @webParameters
            [IO.Compression.ZipFile]::ExtractToDirectory($archive, $staging)

            # Drop the NuGet packaging metadata; what remains is the module itself.
            foreach ($entry in @('_rels', 'package', '[Content_Types].xml')) {
                $entryPath = Join-Path -Path $staging -ChildPath $entry
                if (Test-Path -LiteralPath $entryPath) {
                    Remove-Item -LiteralPath $entryPath -Recurse -Force
                }
            }
            Get-ChildItem -LiteralPath $staging -Filter '*.nuspec' -File | Remove-Item -Force

            if (-not (Test-Path -LiteralPath (Join-Path -Path $staging -ChildPath "$name.psd1"))) {
                throw "Package $name $version has no $name.psd1 at its root; refusing to install it."
            }

            if (Test-Path -LiteralPath $target) {
                Remove-Item -LiteralPath $target -Recurse -Force
            }
            $null = New-Item -ItemType Directory -Path $moduleRoot -Force
            # Copy rather than move: the temporary folder may be on another volume.
            Copy-Item -LiteralPath $staging -Destination $target -Recurse
            Get-ChildItem -LiteralPath $target -Recurse -File | Unblock-File
        }
        finally {
            Remove-Item -LiteralPath $workRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
finally {
    $ProgressPreference = $savedProgressPreference
}

$separator = [IO.Path]::PathSeparator
if (($env:PSModulePath -split $separator) -notcontains $modulesRoot) {
    $env:PSModulePath = $modulesRoot + $separator + $env:PSModulePath
}
Write-Verbose -Message "Build dependencies available from $modulesRoot."
