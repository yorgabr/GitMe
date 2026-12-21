<#
.SYNOPSIS
    Test tasks: the full suite with coverage gate, and a quick unit-only run.
#>

# Synopsis: Run the Pester suite with code coverage and enforce the coverage threshold.
task Test {
    $context = Get-BuildContext -Root $BuildRoot
    $result = Invoke-BuildPester -Context $context -Coverage

    # Use Pester's own figure instead of re-parsing the JaCoCo file: the
    # number that gates the build is the one Pester prints. A missing
    # figure is an error, never a pass.
    $coverage = $result.CodeCoverage
    if ($null -eq $coverage -or $coverage.CommandsAnalyzedCount -eq 0) {
        throw 'Pester reported no code coverage data; refusing to pass the coverage gate.'
    }
    $percent = [math]::Round([double]$coverage.CoveragePercent, 2)
    Write-Build -Color Cyan -Text "Code coverage: $percent % ($($coverage.CommandsExecutedCount) / $($coverage.CommandsAnalyzedCount) commands)"

    $threshold = [double]$context.Settings.Test.CoverageThreshold
    if ($percent -lt $threshold) {
        throw "Coverage $percent % is below the required $threshold % (build/build.settings.psd1, Test.CoverageThreshold)."
    }
}

# Synopsis: Run only the unit tests, without coverage, for a fast edit-and-test loop.
task QuickTest {
    $context = Get-BuildContext -Root $BuildRoot
    $null = Invoke-BuildPester -Context $context -Tag 'Unit'
    Write-Build -Color Green -Text 'Unit tests passed (no coverage, no integration; run .\build.ps1 before pushing).'
}
