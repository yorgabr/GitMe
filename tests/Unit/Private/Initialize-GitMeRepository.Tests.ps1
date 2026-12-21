BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

Describe 'Initialize-GitMeRepository' -Tag 'Unit' {
    BeforeAll {
        Mock -ModuleName GitMe Write-GitMeLog {}
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult }
    }

    BeforeEach {
        # The function works on the current location, as Invoke-Gitme leaves it.
        $script:WorkDir = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $script:WorkDir -Force
        Push-Location -LiteralPath $script:WorkDir
    }

    AfterEach {
        Pop-Location
    }

    Context 'Repository creation' {
        It "runs 'git init -b main' when there is no .git folder" {
            InModuleScope GitMe { Initialize-GitMeRepository -DevName 'dev' -DevEmail 'dev@example.invalid' }

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                ($Arguments -join ' ') -eq 'init -b main'
            }
        }

        It 'throws when git init fails' {
            Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -ExitCode 1 } -ParameterFilter { $Arguments[0] -eq 'init' }

            { InModuleScope GitMe { Initialize-GitMeRepository -DevName 'dev' -DevEmail '' } } |
                Should -Throw -ExpectedMessage '*git init failed*'
        }

        It 'skips init and says so when .git already exists' {
            $null = New-Item -ItemType Directory -Path (Join-Path -Path $script:WorkDir -ChildPath '.git')

            InModuleScope GitMe { Initialize-GitMeRepository -DevName 'dev' -DevEmail 'dev@example.invalid' }

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly -ParameterFilter { $Arguments[0] -eq 'init' }
            Should -Invoke -CommandName Write-GitMeLog -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Level -eq 'Info' -and $Message -like '*already exists*'
            }
        }

        It 'warns instead when .git exists and -Force is set' {
            $null = New-Item -ItemType Directory -Path (Join-Path -Path $script:WorkDir -ChildPath '.git')

            InModuleScope GitMe { Initialize-GitMeRepository -DevName 'dev' -DevEmail '' -Force }

            Should -Invoke -CommandName Write-GitMeLog -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Level -eq 'Warn' -and $Message -like '*reinitialising*'
            }
        }
    }

    Context 'Local identity' {
        It 'writes user.name and user.email to the local config' {
            InModuleScope GitMe { Initialize-GitMeRepository -DevName 'Dev Name' -DevEmail 'dev@example.invalid' }

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                ($Arguments -join '|') -eq 'config|--local|user.name|Dev Name'
            }
            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                ($Arguments -join '|') -eq 'config|--local|user.email|dev@example.invalid'
            }
        }

        It 'does not write an empty user.email' {
            InModuleScope GitMe { Initialize-GitMeRepository -DevName 'Dev Name' -DevEmail '' }

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly -ParameterFilter {
                $Arguments.Count -eq 4 -and $Arguments[2] -eq 'user.email'
            }
        }

        It 'leaves the local config alone when SetLocalConfig is false' {
            InModuleScope GitMe { Initialize-GitMeRepository -DevName 'Dev Name' -DevEmail 'dev@example.invalid' -SetLocalConfig $false }

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly -ParameterFilter { $Arguments[0] -eq 'config' }
            Should -Invoke -CommandName Write-GitMeLog -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Message -like '*global git config*'
            }
        }
    }

    It 'changes nothing under -WhatIf' {
        InModuleScope GitMe { Initialize-GitMeRepository -DevName 'dev' -DevEmail 'dev@example.invalid' -WhatIf }

        Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly
    }
}
