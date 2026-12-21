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
        written as UTF-8 with BOM; every other file as UTF-8 without BOM. The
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

    # TEMPORARY, removed with the fix for R03 (New-GitMeVersionTag declares
    # ConfirmImpact = 'High', so every call prompts). Only the global
    # preference reaches the code under test, and only in this runspace:
    # parallel workers start with the defaults, so the tests pass
    # -Confirm:$false explicitly where it matters.
    $savedConfirmPreference = Get-Variable -Name 'ConfirmPreference' -Scope Global -ValueOnly
    $savedDebugPreference = Get-Variable -Name 'DebugPreference' -Scope Global -ValueOnly
    Set-Variable -Name 'ConfirmPreference' -Scope Global -Value 'None'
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
        Set-Variable -Name 'ConfirmPreference' -Scope Global -Value $savedConfirmPreference
        Set-Variable -Name 'DebugPreference' -Scope Global -Value $savedDebugPreference
    }
}
