BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

Describe 'Add-GitMeRemote' -Tag 'Unit' {
    BeforeAll {
        Mock -ModuleName GitMe Write-GitMeLog {}
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult }
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'feature-x' } -ParameterFilter {
            ($Arguments -join ' ') -eq 'branch --show-current'
        }
    }

    It 'adds origin, then pushes the current branch and the version tag' {
        InModuleScope GitMe { Add-GitMeRemote -RemoteUrl 'https://example.invalid/x.git' -PackVersion '1.2.3' }

        Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
            ($Arguments -join ' ') -eq 'remote add origin https://example.invalid/x.git'
        }
        Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
            ($Arguments -join ' ') -eq 'push -u origin feature-x'
        }
        Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
            ($Arguments -join ' ') -eq 'push origin v1.2.3'
        }
    }

    It "pushes 'main' when the current branch cannot be determined" {
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output '' } -ParameterFilter {
            ($Arguments -join ' ') -eq 'branch --show-current'
        }

        InModuleScope GitMe { Add-GitMeRemote -RemoteUrl 'https://example.invalid/x.git' -PackVersion '1.0.0' }

        Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
            ($Arguments -join ' ') -eq 'push -u origin main'
        }
    }

    It 'updates the URL with set-url when origin already exists' {
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'error: remote origin already exists.' -ExitCode 3 } -ParameterFilter {
            $Arguments[0] -eq 'remote' -and $Arguments[1] -eq 'add'
        }

        { InModuleScope GitMe { Add-GitMeRemote -RemoteUrl 'https://example.invalid/x.git' -PackVersion '1.0.0' } } |
            Should -Not -Throw

        Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
            ($Arguments -join ' ') -eq 'remote set-url origin https://example.invalid/x.git'
        }
    }

    It 'throws without trying set-url when remote add fails for another reason' {
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'fatal: invalid URL' -ExitCode 128 } -ParameterFilter {
            $Arguments[0] -eq 'remote' -and $Arguments[1] -eq 'add'
        }

        { InModuleScope GitMe { Add-GitMeRemote -RemoteUrl 'bad url' -PackVersion '1.0.0' } } |
            Should -Throw -ExpectedMessage '*git remote add failed (exit 128): fatal: invalid URL*'

        Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly -ParameterFilter {
            $Arguments[1] -eq 'set-url'
        }
    }

    It 'throws with the git output when set-url itself fails' {
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'remote origin already exists' -ExitCode 3 } -ParameterFilter {
            $Arguments[0] -eq 'remote' -and $Arguments[1] -eq 'add'
        }
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'fatal: permission denied' -ExitCode 1 } -ParameterFilter {
            $Arguments[0] -eq 'remote' -and $Arguments[1] -eq 'set-url'
        }

        { InModuleScope GitMe { Add-GitMeRemote -RemoteUrl 'https://example.invalid/x.git' -PackVersion '1.0.0' } } |
            Should -Throw -ExpectedMessage "*Failed to update remote 'origin' URL (exit 1): fatal: permission denied*"
    }

    It 'throws, and skips the tag push, when the branch push fails (R05)' {
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output '! [rejected] feature-x' -ExitCode 1 } -ParameterFilter {
            $Arguments[0] -eq 'push' -and $Arguments[1] -eq '-u'
        }

        { InModuleScope GitMe { Add-GitMeRemote -RemoteUrl 'https://example.invalid/x.git' -PackVersion '1.0.0' } } |
            Should -Throw -ExpectedMessage "*git push failed for branch 'feature-x' (exit 1): ! ``[rejected``] feature-x*"

        Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly -ParameterFilter {
            ($Arguments -join ' ') -eq 'push origin v1.0.0'
        }
    }

    It 'throws when the tag push fails (R05)' {
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'tag rejected' -ExitCode 1 } -ParameterFilter {
            ($Arguments -join ' ') -eq 'push origin v1.0.0'
        }

        { InModuleScope GitMe { Add-GitMeRemote -RemoteUrl 'https://example.invalid/x.git' -PackVersion '1.0.0' } } |
            Should -Throw -ExpectedMessage '*git push failed for tag v1.0.0 (exit 1): tag rejected*'
    }
}
