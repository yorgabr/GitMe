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

        [xml]$coverage = Get-Content -LiteralPath $coveragePath -Raw
        $counter = $coverage.report.counter | Where-Object { $_.type -eq 'INSTRUCTION' }
        $covered = [int]$counter.covered
        $total = $covered + [int]$counter.missed
        $percent = if ($total -gt 0) { [math]::Round(($covered / $total) * 100, 2) } else { 100 }
        Write-Build -Color Cyan -Text "Code coverage: $percent % ($covered / $total instructions)"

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
