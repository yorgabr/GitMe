<#
.SYNOPSIS
    Code-quality tasks: Format, FormatCheck, Analyze and Security.
#>

# Synopsis: Rewrite PowerShell sources in place with the repository formatter settings.
task Format {
    $context = Get-BuildContext -Root $BuildRoot
    Import-BuildRequirement -Name 'PSScriptAnalyzer' -Context $context

    foreach ($file in (Get-BuildQualityFile -Context $context)) {
        $content = [IO.File]::ReadAllText($file.FullName)
        $formatted = Invoke-Formatter -ScriptDefinition $content -Settings $context.Paths.Analyzer
        if ($formatted -cne $content) {
            Write-BuildTextFile -Path $file.FullName -Value $formatted -Context $context
            Write-Build -Color Yellow -Text "Formatted $($file.FullName)"
        }
    }
}

# Synopsis: Fail if any PowerShell source differs from the formatter output.
task FormatCheck {
    $context = Get-BuildContext -Root $BuildRoot
    Import-BuildRequirement -Name 'PSScriptAnalyzer' -Context $context

    $unformatted = @(
        foreach ($file in (Get-BuildQualityFile -Context $context)) {
            $content = [IO.File]::ReadAllText($file.FullName)
            $formatted = Invoke-Formatter -ScriptDefinition $content -Settings $context.Paths.Analyzer
            if ($formatted -cne $content) {
                $file.FullName
            }
        }
    )

    if ($unformatted.Count -gt 0) {
        $list = $unformatted -join "`n  "
        throw "Files not formatted (run '.\build.ps1 -Task Format'):`n  $list"
    }
    Write-Build -Color Green -Text 'Formatting check passed.'
}

# Synopsis: Run PSScriptAnalyzer with the repository settings; any finding fails the build.
task Analyze {
    $context = Get-BuildContext -Root $BuildRoot
    Import-BuildRequirement -Name 'PSScriptAnalyzer' -Context $context

    # The shipped module gets every rule, including the Windows PowerShell 5.1
    # compatibility profile; build scripts skip the module-only rules.
    $moduleSettings = Import-PowerShellDataFile -Path $context.Paths.Analyzer
    $scriptSettings = Import-PowerShellDataFile -Path $context.Paths.Analyzer
    $scriptSettings.ExcludeRules = @($scriptSettings.ExcludeRules) + @($context.Settings.Quality.ModuleOnlyRules)
    $sourcePrefix = $context.Paths.Source.TrimEnd('\') + '\'

    $results = @(
        foreach ($file in (Get-BuildQualityFile -Context $context)) {
            $isModuleFile = $file.FullName.StartsWith($sourcePrefix, [StringComparison]::OrdinalIgnoreCase)
            $settings = if ($isModuleFile) { $moduleSettings } else { $scriptSettings }
            Invoke-ScriptAnalyzer -Path $file.FullName -Settings $settings
        }
    )

    if ($results.Count -gt 0) {
        $report = $results |
            Format-Table -Property Severity, RuleName, ScriptName, Line, Message -AutoSize -Wrap |
            Out-String -Width 250
        Write-Build -Color Red -Text $report
        throw "PSScriptAnalyzer found $($results.Count) issue(s)."
    }
    Write-Build -Color Green -Text 'PSScriptAnalyzer passed.'
}

# Synopsis: Run the credential, injection and unsafe-code rules on their own.
task Security {
    $context = Get-BuildContext -Root $BuildRoot
    Import-BuildRequirement -Name 'PSScriptAnalyzer' -Context $context

    $ruleNames = @(
        Get-ScriptAnalyzerRule |
            Where-Object { $_.RuleName -match 'Credential|Password|SecureString|Injection|Unsafe|Shell' } |
            Select-Object -ExpandProperty RuleName
    )

    $results = @(
        foreach ($file in (Get-BuildQualityFile -Context $context)) {
            Invoke-ScriptAnalyzer -Path $file.FullName -IncludeRule $ruleNames
        }
    )

    if ($results.Count -gt 0) {
        $report = $results |
            Format-Table -Property Severity, RuleName, ScriptName, Line, Message -AutoSize -Wrap |
            Out-String -Width 250
        Write-Build -Color Red -Text $report
        throw "Security scan found $($results.Count) issue(s)."
    }
    Write-Build -Color Green -Text 'Security scan passed.'
}
