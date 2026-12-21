BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

Describe 'New-GitMeInitialCommit' -Tag 'Unit' {
    BeforeAll {
        Mock -ModuleName GitMe Write-GitMeLog {}
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult }
        # A new repository: HEAD does not resolve yet.
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -ExitCode 1 } -ParameterFilter {
            $Arguments[0] -eq 'rev-parse'
        }
    }

    BeforeEach {
        # The function stages the current location, as Invoke-Gitme leaves it.
        $script:WorkDir = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $script:WorkDir -Force
        Push-Location -LiteralPath $script:WorkDir
    }

    AfterEach {
        Pop-Location
    }

    Context 'Empty working directory' {
        It 'throws an actionable error when the folder has no files' {
            { InModuleScope GitMe { New-GitMeInitialCommit -RepoName 'repo' -PackVersion '0.1.0' } } |
                Should -Throw -ExpectedMessage '*is empty. Add at least one file*'

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly -ParameterFilter { $Arguments[0] -in 'add', 'commit' }
        }

        It 'does not count the .git folder as content' {
            $null = New-Item -ItemType Directory -Path (Join-Path -Path $script:WorkDir -ChildPath '.git')

            { InModuleScope GitMe { New-GitMeInitialCommit -RepoName 'repo' -PackVersion '0.1.0' } } |
                Should -Throw -ExpectedMessage '*is empty*'
        }
    }

    Context 'Folder with content' {
        BeforeEach {
            Set-Content -LiteralPath (Join-Path -Path $script:WorkDir -ChildPath 'README.md') -Value '# repo'
        }

        It 'stages everything and commits with the project, version and author in the message' {
            InModuleScope GitMe {
                New-GitMeInitialCommit -RepoName 'repo' -PackVersion '1.2.3' -DevName 'Dev' -DevEmail 'dev@example.invalid'
            }

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                ($Arguments -join ' ') -eq 'add .'
            }
            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Arguments[0] -eq 'commit' -and $Arguments[1] -eq '-m' -and
                $Arguments[2] -eq "feat: initial commit`n`n- Project: repo`n- Version: 1.2.3`n- Author: Dev <dev@example.invalid>"
            }
        }

        It 'uses the name alone as author when there is no e-mail' {
            InModuleScope GitMe { New-GitMeInitialCommit -RepoName 'repo' -PackVersion '1.0.0' -DevName 'Dev' }

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Arguments[0] -eq 'commit' -and $Arguments[2].EndsWith("`n- Author: Dev")
            }
        }

        It 'throws with the git output when git add fails' {
            Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'fatal: index.lock exists' -ExitCode 128 } -ParameterFilter {
                $Arguments[0] -eq 'add'
            }

            { InModuleScope GitMe { New-GitMeInitialCommit -RepoName 'repo' -PackVersion '1.0.0' } } |
                Should -Throw -ExpectedMessage '*git add failed (exit 128): fatal: index.lock exists*'

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly -ParameterFilter { $Arguments[0] -eq 'commit' }
        }

        It 'only warns when git commit fails (current behaviour, see R05)' {
            Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'Author identity unknown' -ExitCode 128 } -ParameterFilter {
                $Arguments[0] -eq 'commit'
            }

            { InModuleScope GitMe { New-GitMeInitialCommit -RepoName 'repo' -PackVersion '1.0.0' } } | Should -Not -Throw

            Should -Invoke -CommandName Write-GitMeLog -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Level -eq 'Warn' -and $Message -like 'Nothing to commit or commit failed*'
            }
        }

        It 'stages and commits nothing when the repository already has commits (R06)' {
            Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'abc123' } -ParameterFilter {
                $Arguments[0] -eq 'rev-parse'
            }

            InModuleScope GitMe { New-GitMeInitialCommit -RepoName 'repo' -PackVersion '1.0.0' }

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly -ParameterFilter { $Arguments[0] -in 'add', 'commit' }
            Should -Invoke -CommandName Write-GitMeLog -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Level -eq 'Warn' -and $Message -like '*skipping the initial commit*'
            }
        }

        It 'changes nothing under -WhatIf' {
            InModuleScope GitMe { New-GitMeInitialCommit -RepoName 'repo' -PackVersion '1.0.0' -WhatIf }

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly
        }
    }
}
