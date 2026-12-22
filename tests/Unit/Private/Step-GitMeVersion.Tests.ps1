BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

Describe 'Step-GitMeVersion' -Tag 'Unit' {
    It 'turns <Version> into <Expected> for <Level>' -ForEach @(
        @{ Version = '1.2.3'; Level = 'major'; Expected = '2.0.0' }
        @{ Version = '1.2.3'; Level = 'minor'; Expected = '1.3.0' }
        @{ Version = '1.2.3'; Level = 'patch'; Expected = '1.2.4' }
        @{ Version = '1.2.3'; Level = 'none'; Expected = '1.2.3' }
        @{ Version = '0.9.9'; Level = 'minor'; Expected = '0.10.0' }
    ) {
        InModuleScope GitMe -Parameters @{ Version = $Version; Level = $Level } {
            param($Version, $Level)
            Step-GitMeVersion -Version $Version -Level $Level
        } | Should -BeExactly $Expected
    }

    It 'throws for <Version>' -ForEach @(
        @{ Version = '1.0' }
        @{ Version = '1.0.0-rc1' }
        @{ Version = 'v1.0.0' }
    ) {
        {
            InModuleScope GitMe -Parameters @{ Version = $Version } {
                param($Version)
                Step-GitMeVersion -Version $Version -Level 'patch'
            }
        } | Should -Throw -ExpectedMessage '*is not a MAJOR.MINOR.PATCH version*'
    }
}
