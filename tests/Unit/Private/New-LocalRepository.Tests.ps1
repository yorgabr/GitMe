BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

Describe 'New-LocalRepository' -Tag 'Unit' {
    BeforeAll {
        Mock -ModuleName GitMe Write-GitMeLog {}
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult }
    }

    BeforeEach {
        $script:RemoteRoot = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $script:BarePath = Join-Path -Path $script:RemoteRoot -ChildPath 'repo.git'
    }

    Context 'Local drive path' {
        It 'creates the remote folder and the bare repository, then returns a file:/// URL' {
            $result = InModuleScope GitMe -Parameters @{ Root = $script:RemoteRoot } {
                param($Root)
                New-LocalRepository -RemotePath $Root -RepoName 'repo'
            }

            Test-Path -LiteralPath $script:BarePath | Should -BeTrue
            $result.CloneUrl | Should -BeExactly ('file:///' + ($script:BarePath -replace '\\', '/'))
            $result.HtmlUrl | Should -BeExactly $script:BarePath
            $result.Provider | Should -BeExactly 'Local'
            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                ($Arguments -join ' ') -eq 'init --bare --initial-branch=main'
            }
        }

        It 'points the bare HEAD at the given branch (R10)' {
            $null = InModuleScope GitMe -Parameters @{ Root = $script:RemoteRoot } {
                param($Root)
                New-LocalRepository -RemotePath $Root -RepoName 'repo' -Branch 'trunk'
            }

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                ($Arguments -join ' ') -eq 'init --bare --initial-branch=trunk'
            }
        }

        It 'runs git init --bare inside the bare folder and restores the location' {
            Mock -ModuleName GitMe Invoke-GitMeNative {
                $script:InitLocation = (Get-Location).Path
                New-GitMeNativeResult
            } -ParameterFilter { $Arguments[0] -eq 'init' }
            $before = (Get-Location).Path

            $null = InModuleScope GitMe -Parameters @{ Root = $script:RemoteRoot } {
                param($Root)
                New-LocalRepository -RemotePath $Root -RepoName 'repo'
            }

            $script:InitLocation | Should -BeExactly $script:BarePath
            (Get-Location).Path | Should -BeExactly $before
        }

        It 'reuses an existing bare repository without running git' {
            $null = New-Item -ItemType Directory -Path $script:BarePath -Force
            Set-Content -LiteralPath (Join-Path -Path $script:BarePath -ChildPath 'HEAD') -Value 'ref: refs/heads/main'

            $null = InModuleScope GitMe -Parameters @{ Root = $script:RemoteRoot } {
                param($Root)
                New-LocalRepository -RemotePath $Root -RepoName 'repo'
            }

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly
            Should -Invoke -CommandName Write-GitMeLog -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Level -eq 'Info' -and $Message -like 'Bare repository already exists*'
            }
        }

        It 'logs and rethrows when git init --bare fails' {
            Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -ExitCode 1 }

            {
                InModuleScope GitMe -Parameters @{ Root = $script:RemoteRoot } {
                    param($Root)
                    New-LocalRepository -RemotePath $Root -RepoName 'repo'
                }
            } | Should -Throw -ExpectedMessage '*git init --bare failed*'

            Should -Invoke -CommandName Write-GitMeLog -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Level -eq 'Error' -and $Message -like 'Failed to initialise bare repository*'
            }
        }

        It 'logs and rethrows when the remote folder cannot be created' {
            Mock -ModuleName GitMe New-Item { throw 'simulated filesystem error' }

            {
                InModuleScope GitMe -Parameters @{ Root = $script:RemoteRoot } {
                    param($Root)
                    New-LocalRepository -RemotePath $Root -RepoName 'repo'
                }
            } | Should -Throw -ExpectedMessage '*simulated filesystem error*'

            Should -Invoke -CommandName Write-GitMeLog -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Level -eq 'Error' -and $Message -like 'Failed to create remote directory*'
            }
        }
    }

    Context 'UNC path' {
        It 'returns the UNC path itself as the clone URL' {
            # The share does not exist: pretend both folders are already there.
            Mock -ModuleName GitMe Test-Path { $true }

            $result = InModuleScope GitMe { New-LocalRepository -RemotePath '\\server.invalid\share' -RepoName 'repo' }

            $result.CloneUrl | Should -BeExactly '\\server.invalid\share\repo.git'
            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly
        }
    }

    It 'changes nothing under -WhatIf' {
        InModuleScope GitMe -Parameters @{ Root = $script:RemoteRoot } {
            param($Root)
            New-LocalRepository -RemotePath $Root -RepoName 'repo' -WhatIf
        }

        Test-Path -LiteralPath $script:RemoteRoot | Should -BeFalse
        Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly
    }
}
