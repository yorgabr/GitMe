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
        Manifests = 'manifests'
        Scripts   = 'scripts'
        Tools     = '.tools'
        Analyzer  = 'PSScriptAnalyzerSettings.psd1'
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
        # Parallel formatter jobs for Format and FormatCheck: 0 means one per
        # processor, 1 formats in the build session without jobs.
        FormatWorkers   = 0
    }

    Test         = @{
        CoverageThreshold     = 85
        CoverageFormat        = 'JaCoCo'
        ResultFormat          = 'NUnitXml'
        Verbosity             = 'Detailed'
        # Pester 6 experimental parallel runner: one test file per runspace.
        # Set to $false if it misbehaves; files marked '#pester:no-parallel'
        # always run sequentially, after the parallel batch.
        Parallel              = $true
        # Files at the same time; 0 uses every processor.
        ParallelThrottleLimit = 0
    }

    Encoding     = @{
        # Written as UTF-8 with BOM; every other text file is UTF-8 without BOM.
        # Mirrors .editorconfig.
        BomExtensions = @('.ps1', '.psm1', '.psd1', '.ps1xml')
    }

    Publish      = @{
        Repository     = 'PSGallery'
        # Name of the environment variable that holds the API key.
        ApiKeyVariable = 'PSGALLERY_API_KEY'
    }
}
