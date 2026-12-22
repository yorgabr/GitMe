# Build configuration: single source of truth for paths, thresholds and
# output rules. Every task reads it through Get-BuildContext
# (build/lib/Build.Helpers.ps1); nothing in the tasks hard-codes these values.
@{
    ModuleName   = 'GitMe'

    # All paths are relative to the repository root.
    Paths        = @{
        Source    = 'src'
        Tests     = 'tests'
        Output    = 'out'
        Docs      = 'docs'
        Templates = 'build\templates'
        Launcher  = 'build\launcher\GitMe.Launcher.cs'
        Tools     = '.tools'
        Analyzer  = 'PSScriptAnalyzerSettings.psd1'
        Changelog = 'CHANGELOG.md'
    }

    Dependencies = @{
        # PowerShell Gallery v2 package endpoint: <Feed>/<Name>/<Version>.
        Feed = 'https://www.powershellgallery.com/api/v2/package'
    }

    Quality      = @{
        # Folders and files covered by Format, FormatCheck, Analyze and Security.
        Paths           = @('src', 'build', 'tests', 'build.ps1', 'gitme.build.ps1')
        # Applied to the shipped module only: build scripts call Invoke-Build
        # and Pester commands that the Windows PowerShell 5.1 profile lacks.
        ModuleOnlyRules = @('PSUseCompatibleCommands', 'PSUseCompatibleTypes')
        # Formatter jobs for Format and FormatCheck: 0 means one per processor,
        # 1 formats in the build session without jobs. 1 by default: measured
        # on an 8-thread machine, starting the jobs cost as much as they saved.
        FormatWorkers   = 1
    }

    Test         = @{
        CoverageThreshold     = 85
        CoverageFormat        = 'JaCoCo'
        ResultFormat          = 'NUnitXml'
        Verbosity             = 'Detailed'
        # Pester 6 experimental parallel runner: one test file per runspace;
        # files marked '#pester:no-parallel' always run after the parallel
        # batch. Off by default: measured, the suite took 132 s in parallel
        # against 79 s sequentially, as every runspace re-imports the module
        # and the test helpers.
        Parallel              = $false
        # Files at the same time; 0 uses every processor.
        ParallelThrottleLimit = 0
    }

    Encoding     = @{
        # Written as UTF-8 with BOM; every other text file is UTF-8 without BOM.
        # Mirrors .editorconfig.
        BomExtensions = @('.ps1', '.psm1', '.psd1', '.ps1xml')
        # Generated files, relative to Paths.Output, written without BOM in
        # spite of their extension. The release installer is fetched with
        # 'irm | iex', where a BOM breaks the command; it must be ASCII-only.
        NoBomOutputs  = @('release\install.ps1')
    }

    # Identity of the package in the distribution channels. Description,
    # URLs and author come from the module manifest (PSData); only what the
    # manifest cannot say lives here.
    Distribution = @{
        # SPDX identifier, as the Winget and Scoop manifests require.
        License                 = 'GPL-3.0-or-later'
        WingetPackageIdentifier = 'YorgaBabuscan.GitMe'
        # Command the Winget package puts on PATH: <Command>.exe at the
        # archive root runs bin\<Command>.ps1.
        Command                 = 'gitme'
        # GitHub repository of the Scoop bucket; the release workflow writes
        # the rendered manifest to its bucket folder.
        ScoopBucket             = 'yorgabr/scoop-bucket'
    }

    Publish      = @{
        Repository     = 'PSGallery'
        # Name of the environment variable that holds the API key.
        ApiKeyVariable = 'PSGALLERY_API_KEY'
    }
}
