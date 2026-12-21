BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

# Calls pass -Confirm:$false so the tests never depend on the session's
# ConfirmPreference.
Describe 'New-GitMeVersionTag' -Tag 'Unit' {
    BeforeAll {
        Mock -ModuleName GitMe Write-GitMeLog {}
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult }
    }

    Context 'Tag does not exist yet' {
        It 'creates an annotated tag with the release, project and author in the message' {
            InModuleScope GitMe {
                New-GitMeVersionTag -PackVersion '1.2.3' -RepoName 'repo' -DevName 'Dev' -DevEmail 'dev@example.invalid' -Confirm:$false
            }

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Arguments[0] -eq 'tag' -and $Arguments[1] -eq '-a' -and $Arguments[2] -eq 'v1.2.3' -and
                $Arguments[3] -eq '-m' -and
                $Arguments[4] -eq "Release v1.2.3`n`nInitial release of repo.`nAuthor: Dev <dev@example.invalid>"
            }
        }

        It 'uses the name alone as author when there is no e-mail' {
            InModuleScope GitMe { New-GitMeVersionTag -PackVersion '1.0.0' -RepoName 'repo' -DevName 'Dev' -Confirm:$false }

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Arguments[1] -eq '-a' -and $Arguments[4].EndsWith("`nAuthor: Dev")
            }
        }

        It 'only warns when git tag fails' {
            Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'fatal: Failed to resolve HEAD' -ExitCode 128 } -ParameterFilter {
                $Arguments[0] -eq 'tag' -and $Arguments[1] -eq '-a'
            }

            { InModuleScope GitMe { New-GitMeVersionTag -PackVersion '1.0.0' -RepoName 'repo' -Confirm:$false } } | Should -Not -Throw

            Should -Invoke -CommandName Write-GitMeLog -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Level -eq 'Warn' -and $Message -eq 'Failed to create tag v1.0.0.'
            }
        }
    }

    Context 'Tag already exists' {
        BeforeAll {
            Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'v1.0.0' } -ParameterFilter {
                $Arguments[0] -eq 'tag' -and $Arguments[1] -eq '-l'
            }
        }

        It 'warns and keeps the existing tag without -Force' {
            InModuleScope GitMe { New-GitMeVersionTag -PackVersion '1.0.0' -RepoName 'repo' -Confirm:$false }

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly -ParameterFilter { $Arguments[1] -in '-a', '-d' }
            Should -Invoke -CommandName Write-GitMeLog -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Level -eq 'Warn' -and $Message -like '*already exists. Use -Force*'
            }
        }

        It 'deletes and recreates the tag with -Force' {
            InModuleScope GitMe { New-GitMeVersionTag -PackVersion '1.0.0' -RepoName 'repo' -Force -Confirm:$false }

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                ($Arguments -join ' ') -eq 'tag -d v1.0.0'
            }
            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Arguments[1] -eq '-a' -and $Arguments[2] -eq 'v1.0.0'
            }
        }

        It 'skips creation when the old tag cannot be deleted' {
            Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -ExitCode 1 } -ParameterFilter {
                $Arguments[0] -eq 'tag' -and $Arguments[1] -eq '-d'
            }

            InModuleScope GitMe { New-GitMeVersionTag -PackVersion '1.0.0' -RepoName 'repo' -Force -Confirm:$false }

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly -ParameterFilter { $Arguments[1] -eq '-a' }
            Should -Invoke -CommandName Write-GitMeLog -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Level -eq 'Warn' -and $Message -like 'Could not delete existing tag*'
            }
        }
    }

    It 'declares a ConfirmImpact below the default ConfirmPreference, so ordinary runs never prompt (R03)' {
        $metadata = InModuleScope GitMe { [System.Management.Automation.CommandMetadata]::new((Get-Command -Name New-GitMeVersionTag)) }

        $metadata.ConfirmImpact | Should -Be ([System.Management.Automation.ConfirmImpact]::Medium)
    }

    It 'deletes nothing under -WhatIf, even with -Force' {
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'v1.0.0' } -ParameterFilter {
            $Arguments[0] -eq 'tag' -and $Arguments[1] -eq '-l'
        }

        InModuleScope GitMe { New-GitMeVersionTag -PackVersion '1.0.0' -RepoName 'repo' -Force -WhatIf }

        Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly -ParameterFilter { $Arguments[1] -in '-a', '-d' }
    }

    It 'changes nothing under -WhatIf' {
        InModuleScope GitMe { New-GitMeVersionTag -PackVersion '1.0.0' -RepoName 'repo' -WhatIf }

        Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly
    }
}
