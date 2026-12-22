BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

Describe 'Get-GitMeVersionFromCommit' -Tag 'Unit' {
    Context 'Conventional Commits bump rules' {
        It 'returns <Expected> from <Current> for <Case>' -ForEach @(
            @{ Case = "a '!' header"; Current = '1.2.3'; Log = @('feat(core)!: break the API', 'fix: patch'); Expected = '2.0.0' }
            @{ Case = 'a BREAKING CHANGE footer'; Current = '1.2.3'; Log = @("refactor: change api`n`nBREAKING CHANGE: all broke"); Expected = '2.0.0' }
            @{ Case = 'a BREAKING-CHANGE footer'; Current = '1.2.3'; Log = @("refactor: change api`n`nBREAKING-CHANGE: all broke"); Expected = '2.0.0' }
            @{ Case = 'a feat commit'; Current = '1.2.3'; Log = @('feat: new feature', 'fix: adjustment'); Expected = '1.3.0' }
            @{ Case = 'fix commits only'; Current = '1.2.3'; Log = @('fix: bug one', 'docs: change readme'); Expected = '1.2.4' }
            @{ Case = 'a perf commit'; Current = '1.2.3'; Log = @('perf: faster clone'); Expected = '1.2.4' }
            @{ Case = 'no release-worthy commits'; Current = '1.2.3'; Log = @('chore: cleanup', 'docs: typo'); Expected = '1.2.3' }
            @{ Case = 'headers that are not Conventional Commits'; Current = '1.2.3'; Log = @('Update stuff', 'Feat: capitalised type'); Expected = '1.2.3' }
            @{ Case = 'an empty log'; Current = '2.0.0'; Log = @(); Expected = '2.0.0' }
            @{ Case = 'a body line that starts with feat: (R18)'; Current = '1.2.3'; Log = @("fix: small fix`n`nfeat: mentioned in the body"); Expected = '1.2.4' }
            @{ Case = 'breaking change mentioned in prose (R18)'; Current = '1.2.3'; Log = @("fix: small fix`n`nThis is not a BREAKING CHANGE: just words."); Expected = '1.2.4' }
        ) {
            $invoker = New-GitMeTestGitInvoker -Log $Log

            InModuleScope GitMe -Parameters @{ Current = $Current; Invoker = $invoker } {
                param($Current, $Invoker)
                Get-GitMeVersionFromCommit -CurrentVersion $Current -GitInvoker $Invoker
            } | Should -BeExactly $Expected
        }

        It 'throws for <Current> instead of guessing a version (R18)' -ForEach @(
            @{ Current = 'not-a-version' }
            @{ Current = '1.0' }
            @{ Current = '1.0.0-rc1' }
        ) {
            $invoker = New-GitMeTestGitInvoker -Log @('feat: something new')

            {
                InModuleScope GitMe -Parameters @{ Current = $Current; Invoker = $invoker } {
                    param($Current, $Invoker)
                    Get-GitMeVersionFromCommit -CurrentVersion $Current -GitInvoker $Invoker
                }
            } | Should -Throw -ExpectedMessage '*is not a MAJOR.MINOR.PATCH version*'
        }

        It 'returns the current version when git log fails' {
            $invoker = New-GitMeTestGitInvoker -Log @('feat: ignored') -LogExitCode 128

            InModuleScope GitMe -Parameters @{ Invoker = $invoker } {
                param($Invoker)
                Get-GitMeVersionFromCommit -CurrentVersion '1.0.0' -GitInvoker $Invoker
            } | Should -BeExactly '1.0.0'
        }
    }

    Context 'Commit range' {
        It 'reads the commits since the latest tag' {
            $calls = [System.Collections.Generic.List[string]]::new()
            $invoker = New-GitMeTestGitInvoker -LatestTag 'v1.0.0' -Log @('fix: something') -Calls $calls

            InModuleScope GitMe -Parameters @{ Invoker = $invoker } {
                param($Invoker)
                Get-GitMeVersionFromCommit -CurrentVersion '1.0.0' -GitInvoker $Invoker
            } | Should -BeExactly '1.0.1'

            $calls | Should -Contain 'log v1.0.0..HEAD --format=%s%x1f%b%x1e'
        }

        It 'looks for version tags only' {
            $calls = [System.Collections.Generic.List[string]]::new()
            $invoker = New-GitMeTestGitInvoker -LatestTag 'v1.0.0' -Calls $calls

            $null = InModuleScope GitMe -Parameters @{ Invoker = $invoker } {
                param($Invoker)
                Get-GitMeVersionFromCommit -CurrentVersion '1.0.0' -GitInvoker $Invoker
            }

            $calls | Should -Contain 'describe --tags --abbrev=0 --match v[0-9]*'
        }

        It 'bumps from the current version when the repository has no tag yet (R02)' {
            $invoker = New-GitMeTestGitInvoker -LatestTag '' -Log @('feat: first feature')

            InModuleScope GitMe -Parameters @{ Invoker = $invoker } {
                param($Invoker)
                Get-GitMeVersionFromCommit -CurrentVersion '0.1.0' -GitInvoker $Invoker
            } | Should -BeExactly '0.2.0'
        }

        It 'reads the whole history when describe reports no tag' {
            $calls = [System.Collections.Generic.List[string]]::new()
            $invoker = New-GitMeTestGitInvoker -LatestTag '' -Log @('chore: init') -Calls $calls

            $null = InModuleScope GitMe -Parameters @{ Invoker = $invoker } {
                param($Invoker)
                Get-GitMeVersionFromCommit -CurrentVersion '0.1.0' -GitInvoker $Invoker
            }

            $calls | Should -Contain 'log HEAD --format=%s%x1f%b%x1e'
        }

        It 'uses Invoke-GitMeNative when no -GitInvoker is given' {
            Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output '' -ExitCode 1 }

            InModuleScope GitMe { Get-GitMeVersionFromCommit -CurrentVersion '2.5.0' } | Should -BeExactly '2.5.0'

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -ParameterFilter { $Arguments[0] -eq 'describe' }
            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -ParameterFilter { $Arguments[0] -eq 'log' }
        }
    }
}
