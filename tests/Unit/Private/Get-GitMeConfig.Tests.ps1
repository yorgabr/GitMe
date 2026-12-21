BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

Describe 'Get-GitMeConfig' -Tag 'Unit' {
    BeforeEach {
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output @('First Last', 'ignored second line') }
    }

    It 'asks git for the key and returns the first line of its output' {
        InModuleScope GitMe { Get-GitMeConfig -Key 'user.name' } | Should -BeExactly 'First Last'

        Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
            ($Arguments -join ' ') -eq 'config user.name'
        }
    }

    It 'returns an empty string when git exits with an error' {
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output '' -ExitCode 1 }

        InModuleScope GitMe { Get-GitMeConfig -Key 'user.missing' } | Should -BeExactly ''
    }

    It 'returns an empty string when the key is set but empty' {
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output '' }

        InModuleScope GitMe { Get-GitMeConfig -Key 'user.email' } | Should -BeExactly ''
    }

    It 'returns an empty string and reports the failure on the verbose stream when git cannot run' {
        Mock -ModuleName GitMe Invoke-GitMeNative { throw 'native failure' }

        $output = @(InModuleScope GitMe { Get-GitMeConfig -Key 'user.name' -Verbose 4>&1 })

        $verbose = @($output | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] })
        ($verbose.Message -join "`n") | Should -Match "Git config query failed for key 'user\.name'"
        @($output | Where-Object { $_ -is [string] }) | Should -Be @('')
    }
}
