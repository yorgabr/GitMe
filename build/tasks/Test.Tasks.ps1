<#
.SYNOPSIS
    Test task: Pester suite, test results and coverage threshold.
#>

# Synopsis: Run the Pester suite with code coverage and enforce the coverage threshold.
task Test {
    $context = Get-BuildContext -Root $BuildRoot
    $testSettings = $context.Settings.Test
    Import-BuildRequirement -Name 'Pester' -Context $context

    # An installed copy of the module (scripts\Install-GitMe.ps1 adds it to the
    # profile) would coexist with the source copy the tests import, and
    # InModuleScope refuses to choose between two modules with the same name.
    Get-Module -Name $context.ModuleName -All | Remove-Module -Force -ErrorAction SilentlyContinue

    # TEMPORARY, removed with the fix for R03 (New-GitMeVersionTag declares
    # ConfirmImpact = 'High', so every call prompts). Pester runs the tests in
    # its own module scope, so only the global preference reaches the code
    # under test.
    $savedConfirmPreference = Get-Variable -Name 'ConfirmPreference' -Scope Global -ValueOnly
    $savedDebugPreference = Get-Variable -Name 'DebugPreference' -Scope Global -ValueOnly
    Set-Variable -Name 'ConfirmPreference' -Scope Global -Value 'None'
    Set-Variable -Name 'DebugPreference' -Scope Global -Value 'SilentlyContinue'

    $null = New-Item -ItemType Directory -Path $context.Paths.Output -Force
    $coveragePath = Join-Path -Path $context.Paths.Output -ChildPath 'coverage.xml'
    $resultsPath = Join-Path -Path $context.Paths.Output -ChildPath 'test-results.xml'
    $sourceRoot = $context.Paths.Source

    try {
        $config = New-PesterConfiguration
        $config.Run.Path = $context.Paths.Tests
        # Without PassThru, Invoke-Pester returns nothing and failed tests
        # would never fail the build.
        $config.Run.PassThru = $true
        $config.CodeCoverage.Enabled = $true
        $config.CodeCoverage.Path = @(
            (Join-Path -Path $sourceRoot -ChildPath '*.ps1'),
            (Join-Path -Path $sourceRoot -ChildPath '*\*.ps1')
        )
        $config.CodeCoverage.OutputFormat = $testSettings.CoverageFormat
        $config.CodeCoverage.OutputPath = $coveragePath
        $config.CodeCoverage.CoveragePercentTarget = $testSettings.CoverageThreshold
        $config.TestResult.Enabled = $true
        $config.TestResult.OutputFormat = $testSettings.ResultFormat
        $config.TestResult.OutputPath = $resultsPath
        $config.Output.Verbosity = $testSettings.Verbosity

        $result = Invoke-Pester -Configuration $config
        if ($result.FailedCount -gt 0) {
            throw "$($result.FailedCount) test(s) failed."
        }

        # Use Pester's own figure instead of re-parsing the JaCoCo file: the
        # number that gates the build is the one Pester prints. A missing
        # figure is an error, never a pass.
        $coverage = $result.CodeCoverage
        if ($null -eq $coverage -or $coverage.CommandsAnalyzedCount -eq 0) {
            throw 'Pester reported no code coverage data; refusing to pass the coverage gate.'
        }
        $percent = [math]::Round([double]$coverage.CoveragePercent, 2)
        Write-Build -Color Cyan -Text "Code coverage: $percent % ($($coverage.CommandsExecutedCount) / $($coverage.CommandsAnalyzedCount) commands)"

        $threshold = [double]$testSettings.CoverageThreshold
        if ($percent -lt $threshold) {
            throw "Coverage $percent % is below the required $threshold % (build/build.settings.psd1, Test.CoverageThreshold)."
        }
    }
    finally {
        Set-Variable -Name 'ConfirmPreference' -Scope Global -Value $savedConfirmPreference
        Set-Variable -Name 'DebugPreference' -Scope Global -Value $savedDebugPreference
    }
}
