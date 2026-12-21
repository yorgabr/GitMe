#pester:no-parallel
# Runs sequentially: it changes [Console]::OutputEncoding, which is process-wide (R12).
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

    It 'passes -Message through a file and reads non-ASCII output back intact (R12)' {
        $repository = New-GitMeTestRepository -Path (Join-Path -Path $TestDrive -ChildPath 'unicode')
        $subject = 'feat: ação "entre aspas" é ü'

        $commit = InModuleScope GitMe -Parameters @{ Repository = $repository; Subject = $subject } {
            param($Repository, $Subject)
            Invoke-GitMeNative -Arguments @('-C', $Repository, 'commit', '--allow-empty') -Message $Subject
        }
        $log = InModuleScope GitMe -Parameters @{ Repository = $repository } {
            param($Repository)
            Invoke-GitMeNative -Arguments @('-C', $Repository, 'log', '-1', '--format=%s')
        }

        $commit.ExitCode | Should -Be 0
        (@($log.Output) -join '') | Should -BeExactly $subject
    }

    It 'leaves the console output encoding as it found it' {
        $before = [Console]::OutputEncoding.CodePage

        $null = InModuleScope GitMe { Invoke-GitMeNative -Arguments @('--version') }

        [Console]::OutputEncoding.CodePage | Should -Be $before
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
