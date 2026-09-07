<#
.SYNOPSIS
    Fixes bug #16: the previous test reconstructed the completer scriptblock
    by hand, so it validated a copy, not what the module actually registers.
    This suite drives the REAL registered completer through TabExpansion2,
    the same mechanism the PowerShell console uses.
    Source: Microsoft Learn — Register-ArgumentCompleter, TabExpansion2.
#>
BeforeAll {
    $ModulePath = Join-Path $PSScriptRoot "..\src\GitMe.psd1"
    Get-Module -Name GitMe -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module $ModulePath -Force
}

Describe "Register-GitMeArgumentCompleter - real registration" {
    It "Should suggest GitHub and GitLab (not Local) for '-Provider Git'" {
        $inputScript = "Invoke-Gitme -Provider Git"
        $result = TabExpansion2 -inputScript $inputScript -cursorColumn $inputScript.Length
        $texts = $result.CompletionMatches | ForEach-Object { $_.CompletionText }
        $texts | Should -Contain 'GitHub'
        $texts | Should -Contain 'GitLab'
        $texts | Should -Not -Contain 'Local'
    }

    It "Should suggest all three providers for '-Provider ' with an empty word" {
        $inputScript = "Invoke-Gitme -Provider "
        $result = TabExpansion2 -inputScript $inputScript -cursorColumn $inputScript.Length
        $texts = $result.CompletionMatches | ForEach-Object { $_.CompletionText }
        $texts | Should -Contain 'GitHub'
        $texts | Should -Contain 'GitLab'
        $texts | Should -Contain 'Local'
    }

    It "Should suggest only the GitHub API base URL for '-ApiBaseUrl https://api'" {
        $inputScript = "Invoke-Gitme -ApiBaseUrl https://api"
        $result = TabExpansion2 -inputScript $inputScript -cursorColumn $inputScript.Length
        $texts = $result.CompletionMatches | ForEach-Object { $_.CompletionText }
        ($texts -join ' ') | Should -Match 'api\.github\.com'
        ($texts -join ' ') | Should -Not -Match 'gitlab'
    }

    It "Should suggest both API base URLs for '-ApiBaseUrl ' with an empty word" {
        $inputScript = "Invoke-Gitme -ApiBaseUrl "
        $result = TabExpansion2 -inputScript $inputScript -cursorColumn $inputScript.Length
        $texts = $result.CompletionMatches | ForEach-Object { $_.CompletionText }
        ($texts -join ' ') | Should -Match 'api\.github\.com'
        ($texts -join ' ') | Should -Match 'gitlab\.com'
    }

    It "Should also complete for the 'gitme' alias" {
        $inputScript = "gitme -Provider Lo"
        $result = TabExpansion2 -inputScript $inputScript -cursorColumn $inputScript.Length
        $texts = $result.CompletionMatches | ForEach-Object { $_.CompletionText }
        $texts | Should -Contain 'Local'
    }
}