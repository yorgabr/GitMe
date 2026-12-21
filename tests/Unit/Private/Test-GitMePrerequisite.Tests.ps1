BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

# The version cases stay far from the minimum on purpose: R20 moves it from
# 2.50.0 to 2.28.0 and these tests must survive that change.
Describe 'Test-GitMePrerequisite' -Tag 'Unit' {
    BeforeEach {
        Mock -ModuleName GitMe Write-GitMeLog {}
    }

    It 'throws when git is not on PATH' {
        Mock -ModuleName GitMe Get-Command { $null } -ParameterFilter { $Name -eq 'git' }

        { InModuleScope GitMe { Test-GitMePrerequisite } } | Should -Throw -ExpectedMessage 'Git is not installed or not in PATH.'
    }

    It 'throws when the git version is <Case>' -ForEach @(
        @{ Case = 'far too old'; Version = [version]'2.0.0' }
        @{ Case = 'unknown'; Version = $null }
    ) {
        Mock -ModuleName GitMe Get-GitMeVersion { $Version }

        { InModuleScope GitMe { Test-GitMePrerequisite } } | Should -Throw -ExpectedMessage '*is below the required*'
    }

    It 'logs the detected version when git is recent enough' {
        Mock -ModuleName GitMe Get-GitMeVersion { [version]'99.0.0' }

        { InModuleScope GitMe { Test-GitMePrerequisite } } | Should -Not -Throw

        Should -Invoke -CommandName Write-GitMeLog -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
            $Message -eq 'Git 99.0.0 detected.'
        }
    }
}
