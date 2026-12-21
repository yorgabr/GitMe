BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule

    # Drives the completer the module really registers, through TabExpansion2,
    # the same entry point the console uses.
    function Get-CompletionText {
        param([string]$InputScript)
        $result = TabExpansion2 -inputScript $InputScript -cursorColumn $InputScript.Length
        @($result.CompletionMatches | ForEach-Object { $_.CompletionText })
    }
}

Describe 'Register-GitMeArgumentCompleter' -Tag 'Unit' {
    It 'completes <Command> -Provider "<Word>" to <Expected>' -ForEach @(
        @{ Command = 'Invoke-Gitme'; Word = 'Git'; Expected = @('GitHub', 'GitLab') }
        @{ Command = 'Invoke-Gitme'; Word = ''; Expected = @('GitHub', 'GitLab', 'Local') }
        @{ Command = 'Invoke-Gitme'; Word = 'Lo'; Expected = @('Local') }
        @{ Command = 'gitme'; Word = 'GitL'; Expected = @('GitLab') }
    ) {
        $texts = Get-CompletionText -InputScript "$Command -Provider $Word"

        $texts | Should -Be $Expected
    }

    It 'completes <Command> -ApiBaseUrl "<Word>" to <Expected>' -ForEach @(
        @{ Command = 'Invoke-Gitme'; Word = 'https://api'; Expected = @('https://api.github.com') }
        @{ Command = 'Invoke-Gitme'; Word = ''; Expected = @('https://api.github.com', 'https://gitlab.com/api/v4') }
        @{ Command = 'gitme'; Word = 'https://gitlab'; Expected = @('https://gitlab.com/api/v4') }
    ) {
        $texts = Get-CompletionText -InputScript "$Command -ApiBaseUrl $Word"

        $texts | Should -Be $Expected
    }
}
