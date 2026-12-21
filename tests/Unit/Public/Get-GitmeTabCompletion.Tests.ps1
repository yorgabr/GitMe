BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

Describe 'Get-GitmeTabCompletion' -Tag 'Unit' {
    It 'returns the supported providers in order' {
        Get-GitmeTabCompletion | Should -Be @('GitHub', 'GitLab', 'Local')
    }

    It 'lists the same providers that Invoke-Gitme -Provider accepts' {
        $validateSet = (Get-Command -Name Invoke-Gitme).Parameters['Provider'].Attributes |
            Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] }

        Get-GitmeTabCompletion | Should -Be $validateSet.ValidValues
    }
}
