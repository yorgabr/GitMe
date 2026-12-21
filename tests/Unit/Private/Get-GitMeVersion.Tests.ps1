BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

Describe 'Get-GitMeVersion' -Tag 'Unit' {
    It 'parses the version out of Git for Windows output' {
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'git version 2.45.1.windows.1' }

        InModuleScope GitMe { Get-GitMeVersion } | Should -Be ([version]'2.45.1')
    }

    It 'returns nothing when git exits with an error' {
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output '' -ExitCode 1 }

        InModuleScope GitMe { Get-GitMeVersion } | Should -BeNullOrEmpty
    }

    It 'returns nothing when the output has no version number' {
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'git version UNKNOWN' }

        InModuleScope GitMe { Get-GitMeVersion } | Should -BeNullOrEmpty
    }
}
