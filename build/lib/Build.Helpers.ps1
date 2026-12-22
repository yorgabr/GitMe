<#
.SYNOPSIS
    Helper functions shared by the build tasks in build/tasks.

.DESCRIPTION
    Dot-sourced by gitme.build.ps1. Every task obtains its paths and settings
    from Get-BuildContext, so build/build.settings.psd1 remains the single
    source of truth, and writes text files through Write-BuildTextFile, so
    the encoding rules of .editorconfig hold for generated files too.
#>

function Get-BuildContext {
    <#
    .SYNOPSIS
        Returns the build settings and absolute paths for the repository.

    .DESCRIPTION
        Reads build/build.settings.psd1 and build/requirements.psd1 and
        resolves every configured path against the repository root. The
        module version is read from the source manifest each time, so a task
        that bumps it is seen by the tasks that run after it.

    .PARAMETER Root
        Repository root. Tasks pass $BuildRoot.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Root
    )

    $buildFolder = Join-Path -Path $Root -ChildPath 'build'
    $settings = Import-PowerShellDataFile -Path (Join-Path -Path $buildFolder -ChildPath 'build.settings.psd1')
    $requirements = Import-PowerShellDataFile -Path (Join-Path -Path $buildFolder -ChildPath 'requirements.psd1')

    $paths = @{}
    foreach ($key in $settings.Paths.Keys) {
        $paths[$key] = Join-Path -Path $Root -ChildPath $settings.Paths[$key]
    }

    $manifestPath = Join-Path -Path $paths.Source -ChildPath "$($settings.ModuleName).psd1"
    $moduleVersion = [string](Import-PowerShellDataFile -Path $manifestPath).ModuleVersion
    $moduleOutput = Join-Path -Path (Join-Path -Path $paths.Output -ChildPath $settings.ModuleName) -ChildPath $moduleVersion

    [pscustomobject]@{
        Root          = $Root
        BuildFolder   = $buildFolder
        Settings      = $settings
        Requirements  = $requirements
        Paths         = [pscustomobject]$paths
        ModuleName    = $settings.ModuleName
        ManifestPath  = $manifestPath
        ModuleVersion = $moduleVersion
        ModuleOutput  = $moduleOutput
    }
}

function Write-BuildTextFile {
    <#
    .SYNOPSIS
        Writes text to a file following the repository encoding rules.

    .DESCRIPTION
        Extensions listed in Encoding.BomExtensions (build.settings.psd1) are
        written as UTF-8 with BOM; every other file as UTF-8 without BOM, as
        are the outputs listed in Encoding.NoBomOutputs. The
        text is written exactly as given: no newline is appended. Missing
        parent folders are created.

    .PARAMETER Path
        Absolute path of the file to write.

    .PARAMETER Value
        Text to write.

    .PARAMETER Context
        Object returned by Get-BuildContext.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Value,

        [Parameter(Mandatory)]
        [pscustomobject]$Context
    )

    $withBom = $Context.Settings.Encoding.BomExtensions -contains [IO.Path]::GetExtension($Path)
    $outputRoot = $Context.Paths.Output.TrimEnd('\') + '\'
    if ($withBom -and $Path.StartsWith($outputRoot, [StringComparison]::OrdinalIgnoreCase)) {
        $withBom = @($Context.Settings.Encoding.NoBomOutputs) -notcontains $Path.Substring($outputRoot.Length)
    }
    $parent = Split-Path -Path $Path -Parent
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        $null = New-Item -ItemType Directory -Path $parent -Force
    }
    [IO.File]::WriteAllText($Path, $Value, [Text.UTF8Encoding]::new($withBom))
}

function Get-BuildQualityFile {
    <#
    .SYNOPSIS
        Lists the .ps1 and .psm1 files covered by the quality tasks.

    .DESCRIPTION
        Expands the folders and files in Quality.Paths (build.settings.psd1).
        Data files (.psd1) are left out: the formatter mishandles nested
        hashtables in them.

    .PARAMETER Context
        Object returned by Get-BuildContext.
    #>
    [CmdletBinding()]
    [OutputType([IO.FileInfo])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Context
    )

    $files = foreach ($relative in $Context.Settings.Quality.Paths) {
        $path = Join-Path -Path $Context.Root -ChildPath $relative
        if (Test-Path -LiteralPath $path -PathType Container) {
            Get-ChildItem -LiteralPath $path -Recurse -File |
                Where-Object { $_.Extension -in @('.ps1', '.psm1') }
        }
        elseif (Test-Path -LiteralPath $path -PathType Leaf) {
            Get-Item -LiteralPath $path
        }
    }
    $files | Sort-Object -Property FullName -Unique
}

function Import-BuildRequirement {
    <#
    .SYNOPSIS
        Imports a build dependency at the version pinned in requirements.psd1.

    .DESCRIPTION
        Any other loaded version of the module is removed first, so a copy
        that ships with Windows (such as Pester 3.4) can never be used by
        mistake.

    .PARAMETER Name
        Module name as listed in build/requirements.psd1.

    .PARAMETER Context
        Object returned by Get-BuildContext.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [pscustomobject]$Context
    )

    $version = $Context.Requirements[$Name]
    if (-not $version) {
        throw "$Name is not listed in build/requirements.psd1."
    }

    Get-Module -Name $Name |
        Where-Object { $_.Version -ne [version]$version } |
        Remove-Module -Force

    if (-not (Get-Module -Name $Name)) {
        Import-Module -Name $Name -RequiredVersion $version -Global -ErrorAction Stop
    }
}

function Invoke-BuildPester {
    <#
    .SYNOPSIS
        Runs the Pester suite with the repository settings and fails on any failed test.

    .DESCRIPTION
        Shared by the Test and QuickTest tasks. Reads Test.* from
        build.settings.psd1, removes any other loaded copy of the module
        under test, and returns Pester's result object. Test results and
        code coverage are written only with -Coverage.

    .PARAMETER Context
        Object returned by Get-BuildContext.

    .PARAMETER Tag
        Run only tests with one of these tags.

    .PARAMETER Coverage
        Measure code coverage and write test-results.xml and coverage.xml to
        the output folder.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Context,

        [string[]]$Tag = @(),

        [switch]$Coverage
    )

    $testSettings = $Context.Settings.Test
    Import-BuildRequirement -Name 'Pester' -Context $Context

    # An installed copy of the module would coexist with the source copy the
    # tests import, and InModuleScope refuses to choose between two modules
    # with the same name.
    Get-Module -Name $Context.ModuleName -All | Remove-Module -Force -ErrorAction SilentlyContinue

    # Debug output from the code under test would flood the report.
    $savedDebugPreference = Get-Variable -Name 'DebugPreference' -Scope Global -ValueOnly
    Set-Variable -Name 'DebugPreference' -Scope Global -Value 'SilentlyContinue'

    try {
        $config = New-PesterConfiguration
        $config.Run.Path = $Context.Paths.Tests
        # Without PassThru, Invoke-Pester returns nothing and failed tests
        # would never fail the build.
        $config.Run.PassThru = $true
        # Files marked '#pester:no-parallel' run one after another once the
        # parallel batch is done.
        $config.Run.Parallel = [bool]$testSettings.Parallel
        $config.Run.ParallelThrottleLimit = [int]$testSettings.ParallelThrottleLimit
        $config.Output.Verbosity = $testSettings.Verbosity
        if ($Tag.Count -gt 0) {
            $config.Filter.Tag = $Tag
        }

        if ($Coverage) {
            $null = New-Item -ItemType Directory -Path $Context.Paths.Output -Force
            $sourceRoot = $Context.Paths.Source
            $config.CodeCoverage.Enabled = $true
            $config.CodeCoverage.Path = @(
                (Join-Path -Path $sourceRoot -ChildPath '*.ps1'),
                (Join-Path -Path $sourceRoot -ChildPath '*\*.ps1')
            )
            $config.CodeCoverage.OutputFormat = $testSettings.CoverageFormat
            $config.CodeCoverage.OutputPath = Join-Path -Path $Context.Paths.Output -ChildPath 'coverage.xml'
            $config.CodeCoverage.CoveragePercentTarget = $testSettings.CoverageThreshold
            $config.TestResult.Enabled = $true
            $config.TestResult.OutputFormat = $testSettings.ResultFormat
            $config.TestResult.OutputPath = Join-Path -Path $Context.Paths.Output -ChildPath 'test-results.xml'
        }

        $result = Invoke-Pester -Configuration $config
        if ($result.FailedCount -gt 0) {
            throw "$($result.FailedCount) test(s) failed."
        }
        $result
    }
    finally {
        Set-Variable -Name 'DebugPreference' -Scope Global -Value $savedDebugPreference
    }
}

function Invoke-BuildFormatter {
    <#
    .SYNOPSIS
        Runs Invoke-Formatter over files, in parallel background jobs, and returns the files it would change.

    .DESCRIPTION
        Invoke-Formatter takes one script at a time and has no parallel
        mode, and Windows PowerShell 5.1 has no ForEach-Object -Parallel.
        The files are therefore split into batches, one per worker, and each
        batch runs in a Start-Job: a separate powershell.exe process with its
        own copy of PSScriptAnalyzer. Processes rather than runspaces,
        because PSScriptAnalyzer keeps shared static state of its own.

        Quality.FormatWorkers (build.settings.psd1) sets the number of
        workers: 0 means one per processor, 1 formats in this session,
        without jobs.

    .PARAMETER Context
        Object returned by Get-BuildContext.

    .PARAMETER Path
        Full paths of the files to format.

    .OUTPUTS
        One object (Path, Formatted) per file whose formatted text differs,
        sorted by path.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Context,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [string[]]$Path
    )

    if ($Path.Count -eq 0) {
        return
    }

    $formatBatch = {
        param(
            [string]$AnalyzerManifest,
            [string]$SettingsPath,
            [string[]]$File
        )

        $ErrorActionPreference = 'Stop'
        if ($AnalyzerManifest) {
            Import-Module -Name $AnalyzerManifest -Force
        }
        $settings = Import-PowerShellDataFile -Path $SettingsPath
        foreach ($item in $File) {
            $content = [IO.File]::ReadAllText($item)
            $formatted = Invoke-Formatter -ScriptDefinition $content -Settings $settings
            if ($formatted -cne $content) {
                [pscustomobject]@{ Path = $item; Formatted = $formatted }
            }
        }
    }

    $workers = [int]$Context.Settings.Quality.FormatWorkers
    if ($workers -le 0) {
        $workers = [Environment]::ProcessorCount
    }
    $workers = [Math]::Min($workers, $Path.Count)

    if ($workers -le 1) {
        # PSScriptAnalyzer is already imported in this session.
        $results = @(& $formatBatch '' $Context.Paths.Analyzer $Path)
    }
    else {
        $analyzer = Get-Module -Name 'PSScriptAnalyzer' | Select-Object -First 1
        if (-not $analyzer) {
            throw 'Import PSScriptAnalyzer (Import-BuildRequirement) before calling Invoke-BuildFormatter.'
        }
        $manifest = Join-Path -Path $analyzer.ModuleBase -ChildPath 'PSScriptAnalyzer.psd1'

        # Round-robin, so every worker gets a similar mix of file sizes.
        $batches = New-Object -TypeName 'System.Collections.Generic.List[string][]' -ArgumentList $workers
        for ($i = 0; $i -lt $workers; $i++) {
            $batches[$i] = [System.Collections.Generic.List[string]]::new()
        }
        for ($i = 0; $i -lt $Path.Count; $i++) {
            $batches[$i % $workers].Add($Path[$i])
        }

        $jobs = @(
            foreach ($batch in $batches) {
                Start-Job -ScriptBlock $formatBatch -ArgumentList $manifest, $Context.Paths.Analyzer, $batch.ToArray()
            }
        )
        try {
            $results = @($jobs | Receive-Job -Wait -ErrorAction Stop)
            $failed = @($jobs | Where-Object { $_.State -ne 'Completed' })
            if ($failed.Count -gt 0) {
                throw "$($failed.Count) formatter job(s) did not complete."
            }
        }
        finally {
            $jobs | Remove-Job -Force
        }
    }

    $results |
        Sort-Object -Property Path |
        ForEach-Object { [pscustomobject]@{ Path = [string]$_.Path; Formatted = [string]$_.Formatted } }
}

function Get-BuildTemplateToken {
    <#
    .SYNOPSIS
        Returns the values that package templates may reference as {{NAME}}.

    .DESCRIPTION
        Every value comes from a single source: the version, description,
        author and URLs from the module manifest; the license and package
        identifier from Distribution in build.settings.psd1; the hash from
        the archive just built.

    .PARAMETER Context
        Object returned by Get-BuildContext.

    .PARAMETER ArchiveHash
        SHA-256 of the release archive, lowercase hexadecimal.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Context,

        [Parameter(Mandatory)]
        [string]$ArchiveHash
    )

    $manifest = Import-PowerShellDataFile -Path $Context.ManifestPath
    $psData = $manifest.PrivateData.PSData
    $distribution = $Context.Settings.Distribution
    $version = $Context.ModuleVersion

    @{
        MODULE_NAME        = $Context.ModuleName
        VERSION            = $version
        HASH               = $ArchiveHash
        ARCHIVE_NAME       = Get-BuildArchiveName -Context $Context
        DESCRIPTION        = $manifest.Description
        PUBLISHER          = $manifest.Author
        PROJECT_URI        = $psData.ProjectUri
        LICENSE_URI        = $psData.LicenseUri
        RELEASE_URL        = "$($psData.ProjectUri)/releases/download/v$version"
        LICENSE            = $distribution.License
        PACKAGE_IDENTIFIER = $distribution.WingetPackageIdentifier
        COMMAND            = $distribution.Command
        # A YAML list: Winget tags are lowercase, without spaces.
        WINGET_TAGS        = (@($psData.Tags) | ForEach-Object { '  - ' + $_.ToLowerInvariant() }) -join "`n"
    }
}

function Get-BuildArchiveName {
    <#
    .SYNOPSIS
        Returns the file name of the release archive: <Module>.<Version>.zip.

    .PARAMETER Context
        Object returned by Get-BuildContext.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Context
    )

    "$($Context.ModuleName).$($Context.ModuleVersion).zip"
}

function Expand-BuildTemplate {
    <#
    .SYNOPSIS
        Replaces {{NAME}} tokens in a template and fails on any token it does not know.

    .DESCRIPTION
        The result always has LF line endings: on Windows the working copy
        holds the templates with CRLF (.gitattributes text=auto), and the
        rendered manifests must not depend on the checkout.

    .PARAMETER Text
        Template text.

    .PARAMETER Token
        Values by name, as Get-BuildTemplateToken returns them.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$Text,

        [Parameter(Mandatory)]
        [hashtable]$Token
    )

    $Text = $Text -replace "`r`n", "`n"
    foreach ($name in $Token.Keys) {
        $Text = $Text.Replace("{{$name}}", [string]$Token[$name])
    }

    $unknown = @([regex]::Matches($Text, '\{\{[A-Za-z_]+\}\}') | ForEach-Object { $_.Value } | Sort-Object -Unique)
    if ($unknown.Count -gt 0) {
        throw "Unknown template token(s): $($unknown -join ', ')."
    }
    $Text
}

function New-BuildArchive {
    <#
    .SYNOPSIS
        Zips the contents of a folder, with the folder's files at the archive root.

    .DESCRIPTION
        The release archive's layout is defined here and nowhere else: the
        module folder's contents sit at the root (GitMe.psd1, GitMe.psm1,
        private/, ...), with no wrapping GitMe/ folder, so Scoop, Winget and
        install.ps1 can all extract it straight into a module folder.

        Entries are written with forward slashes. Compress-Archive in
        Windows PowerShell 5.1 writes backslashes, which other zip tools
        read as part of the file name.

    .PARAMETER Source
        Folder whose contents go into the archive.

    .PARAMETER Destination
        Path of the archive to create; an existing file is replaced.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes build output only.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Source,

        [Parameter(Mandatory)]
        [string]$Destination
    )

    Add-Type -AssemblyName 'System.IO.Compression', 'System.IO.Compression.FileSystem'

    if (Test-Path -LiteralPath $Destination) {
        Remove-Item -LiteralPath $Destination -Force
    }
    $null = New-Item -ItemType Directory -Path (Split-Path -Path $Destination -Parent) -Force

    $root = (Resolve-Path -LiteralPath $Source).Path.TrimEnd('\') + '\'
    $archive = [System.IO.Compression.ZipFile]::Open($Destination, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($file in (Get-ChildItem -LiteralPath $root -File -Recurse | Sort-Object -Property FullName)) {
            $entryName = $file.FullName.Substring($root.Length).Replace('\', '/')
            $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $archive, $file.FullName, $entryName, [System.IO.Compression.CompressionLevel]::Optimal)
        }
    }
    finally {
        $archive.Dispose()
    }
}

function Get-BuildArchiveProblem {
    <#
    .SYNOPSIS
        Returns what is wrong with a release archive's layout; nothing means it is right.

    .PARAMETER Path
        Archive to inspect.

    .PARAMETER ModuleName
        Module whose manifest must sit at the archive root.

    .PARAMETER RequiredEntry
        Further entries that must be present, with forward slashes.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$ModuleName,

        [string[]]$RequiredEntry = @()
    )

    Add-Type -AssemblyName 'System.IO.Compression', 'System.IO.Compression.FileSystem'

    $archive = [System.IO.Compression.ZipFile]::OpenRead($Path)
    try {
        $entries = @($archive.Entries | ForEach-Object { $_.FullName })
    }
    finally {
        $archive.Dispose()
    }

    if ($entries.Count -eq 0) {
        'the archive is empty'
        return
    }
    if ($entries -notcontains "$ModuleName.psd1") {
        "$ModuleName.psd1 is not at the archive root"
    }
    foreach ($required in $RequiredEntry) {
        if ($entries -notcontains $required) {
            "$required is missing"
        }
    }
    foreach ($entry in $entries) {
        if ($entry.Contains('\')) {
            "entry '$entry' uses backslashes"
        }
    }
}

function Write-BuildChecksumFile {
    <#
    .SYNOPSIS
        Writes SHA256SUMS for every file in a folder, in the sha256sum format.

    .DESCRIPTION
        One line per file, '<lowercase hash>  <file name>', sorted by name,
        LF line endings, UTF-8 without BOM: what 'sha256sum -c', Scoop's
        autoupdate and install.ps1 all read.

    .PARAMETER Folder
        Folder with the release assets. SHA256SUMS itself is skipped.

    .PARAMETER Context
        Object returned by Get-BuildContext.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Folder,

        [Parameter(Mandatory)]
        [pscustomobject]$Context
    )

    $lines = foreach ($file in (Get-ChildItem -LiteralPath $Folder -File | Where-Object { $_.Name -ne 'SHA256SUMS' } | Sort-Object -Property Name)) {
        '{0}  {1}' -f (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant(), $file.Name
    }
    Write-BuildTextFile -Path (Join-Path -Path $Folder -ChildPath 'SHA256SUMS') -Value ((@($lines) -join "`n") + "`n") -Context $Context
}

function New-BuildLauncher {
    <#
    .SYNOPSIS
        Compiles the gitme.exe launcher with the .NET Framework's C# compiler.

    .DESCRIPTION
        csc.exe ships with the .NET Framework 4.x that every Windows 10/11
        machine and GitHub's Windows runners have (C# 5), so building the
        launcher needs no SDK.

    .PARAMETER Source
        C# source file.

    .PARAMETER Destination
        Executable to write.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Writes build output only.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Source,

        [Parameter(Mandatory)]
        [string]$Destination
    )

    $compiler = Join-Path -Path ([System.Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory()) -ChildPath 'csc.exe'
    if (-not (Test-Path -LiteralPath $compiler)) {
        throw "The .NET Framework C# compiler was not found at '$compiler'."
    }
    $null = New-Item -ItemType Directory -Path (Split-Path -Path $Destination -Parent) -Force

    # csc reports problems on stdout; 'Continue' keeps 5.1 from turning any
    # stderr line into a terminating error before the exit code is read.
    $ErrorActionPreference = 'Continue'
    $output = & $compiler '/nologo' '/target:exe' '/optimize+' '/platform:anycpu' "/out:$Destination" $Source 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "csc failed (exit $LASTEXITCODE): $((@($output) | ForEach-Object { "$_" }) -join ' ')"
    }
}
