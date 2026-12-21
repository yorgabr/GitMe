BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

# Exercises the real git binary: this wrapper is the one place that talks to it.
Describe 'Invoke-GitMeNative' -Tag 'Unit' {
    BeforeAll {
        # 'git -C <missing folder>' fails the same way on every machine.
        $script:MissingFolder = Join-Path -Path $TestDrive -ChildPath 'does-not-exist'
    }

    It 'returns the output and a zero exit code for a successful command' {
        $result = InModuleScope GitMe { Invoke-GitMeNative -Arguments @('--version') }

        $result.ExitCode | Should -Be 0
        ($result.Output -join '') | Should -Match '^git version \d+\.\d+'
    }

    It 'returns stderr as plain text and the exit code instead of throwing' {
        $result = InModuleScope GitMe -Parameters @{ Missing = $script:MissingFolder } {
            param($Missing)
            Invoke-GitMeNative -Arguments @('-C', $Missing, 'status')
        }

        $result.ExitCode | Should -Be 128
        ($result.Output -join "`n") | Should -Match 'fatal'
        @($result.Output | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] }).Count | Should -Be 0
    }

    It "restores the caller's ErrorActionPreference, even 'Stop'" {
        $after = InModuleScope GitMe -Parameters @{ Missing = $script:MissingFolder } {
            param($Missing)
            $ErrorActionPreference = 'Stop'
            $null = Invoke-GitMeNative -Arguments @('-C', $Missing, 'status')
            $ErrorActionPreference
        }

        $after | Should -Be 'Stop'
    }
}
