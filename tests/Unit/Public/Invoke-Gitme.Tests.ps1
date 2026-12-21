BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

# Orchestration tests: every collaborator is mocked, so these pin down what
# Invoke-Gitme asks for and in which order, including its rollback.
# A finding id in a test name (R01, R05, ...) marks the regression test of
# that fix.
Describe 'Invoke-Gitme' -Tag 'Unit' {
    BeforeAll {
        Mock -ModuleName GitMe Write-GitMeLog { $script:Logs.Add([pscustomobject]@{ Level = $Level; Message = $Message }) }

        Mock -ModuleName GitMe Test-GitMePrerequisite {}
        Mock -ModuleName GitMe Get-GitMeConfig { '' }
        Mock -ModuleName GitMe Get-GitMeConfig { 'default@example.invalid' } -ParameterFilter { $Key -eq 'user.email' }
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult }
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'fatal: No names found' -ExitCode 128 } -ParameterFilter {
            $Arguments[0] -eq 'describe'
        }
        Mock -ModuleName GitMe Initialize-GitMeRepository {}
        Mock -ModuleName GitMe New-GitMeInitialCommit {}
        Mock -ModuleName GitMe New-GitMeVersionTag {}
        Mock -ModuleName GitMe Add-GitMeRemote {}
        Mock -ModuleName GitMe Show-GitMeInstruction {}
        Mock -ModuleName GitMe New-RemoteRepository {
            [pscustomobject]@{ CloneUrl = "https://example.invalid/$Owner/$Name.git"; HtmlUrl = 'https://example.invalid'; Provider = $Provider }
        }
        Mock -ModuleName GitMe New-LocalRepository {
            [pscustomobject]@{ CloneUrl = 'file:///C:/remote/repo.git'; HtmlUrl = 'C:\remote\repo.git'; Provider = 'Local' }
        }
    }

    BeforeEach {
        $script:Logs = [System.Collections.Generic.List[pscustomobject]]::new()
        $script:Target = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $script:Target -Force
        $script:StartLocation = (Get-Location).Path
    }

    AfterEach {
        Set-Location -LiteralPath $script:StartLocation
    }

    Context 'Meta switches' {
        It '-Version prints the manifest version and does nothing else' {
            $manifest = Import-PowerShellDataFile -Path (Join-Path -Path (Get-GitMeTestRepositoryRoot) -ChildPath 'src\GitMe.psd1')

            Invoke-Gitme -Version | Should -BeExactly "GitMe version $($manifest.ModuleVersion)"

            Should -Invoke -CommandName Test-GitMePrerequisite -ModuleName GitMe -Times 0 -Exactly
        }

        It '-Help prints the usage text and does nothing else' {
            $text = Invoke-Gitme -Help

            $text | Should -Match 'Usage:'
            $text | Should -Match '-TokenSecure'
            Should -Invoke -CommandName Test-GitMePrerequisite -ModuleName GitMe -Times 0 -Exactly
        }
    }

    Context 'Target folder and repository name' {
        It 'creates a missing target folder and names the repository after it' {
            $missing = Join-Path -Path $TestDrive -ChildPath 'brand-new-project'

            Invoke-Gitme -Path $missing

            Test-Path -LiteralPath $missing | Should -BeTrue
            Should -Invoke -CommandName New-GitMeInitialCommit -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $RepoName -eq 'brand-new-project'
            }
        }

        It 'prefers an explicit -RepoName over the folder name' {
            Invoke-Gitme -Path $script:Target -RepoName 'explicit-name'

            Should -Invoke -CommandName New-GitMeInitialCommit -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $RepoName -eq 'explicit-name'
            }
        }

        It 'works inside the target folder and restores the caller location' {
            Mock -ModuleName GitMe Initialize-GitMeRepository { $script:WorkLocation = (Get-Location).Path }

            Invoke-Gitme -Path $script:Target

            $script:WorkLocation | Should -BeExactly $script:Target
            (Get-Location).Path | Should -BeExactly $script:StartLocation
        }

        It 'restores the caller location when it fails' {
            Mock -ModuleName GitMe Add-GitMeRemote { throw 'push exploded' }

            { Invoke-Gitme -Path $script:Target -CreateRemote -Token 'fake-token' } | Should -Throw -ExpectedMessage 'push exploded'

            (Get-Location).Path | Should -BeExactly $script:StartLocation
        }
    }

    Context 'Identity' {
        It 'uses -UserName and -UserEmail when given' {
            Invoke-Gitme -Path $script:Target -UserName 'Param Name' -UserEmail 'param@example.invalid'

            Should -Invoke -CommandName Initialize-GitMeRepository -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $DevName -eq 'Param Name' -and $DevEmail -eq 'param@example.invalid' -and $SetLocalConfig -eq $true
            }
        }

        It 'falls back to the git configuration' {
            Mock -ModuleName GitMe Get-GitMeConfig { 'Config Name' } -ParameterFilter { $Key -eq 'user.name' }
            Mock -ModuleName GitMe Get-GitMeConfig { 'config@example.invalid' } -ParameterFilter { $Key -eq 'user.email' }

            Invoke-Gitme -Path $script:Target

            Should -Invoke -CommandName New-GitMeInitialCommit -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $DevName -eq 'Config Name' -and $DevEmail -eq 'config@example.invalid'
            }
        }

        It 'falls back to the Windows user name' {
            Invoke-Gitme -Path $script:Target

            Should -Invoke -CommandName New-GitMeInitialCommit -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $DevName -eq $env:USERNAME -and $DevEmail -eq 'default@example.invalid'
            }
        }

        It 'throws before changing anything when no e-mail address can be found (R05)' {
            Mock -ModuleName GitMe Get-GitMeConfig { '' } -ParameterFilter { $Key -eq 'user.email' }

            { Invoke-Gitme -Path $script:Target } | Should -Throw -ExpectedMessage 'No e-mail address for the commit author*'

            Should -Invoke -CommandName Initialize-GitMeRepository -ModuleName GitMe -Times 0 -Exactly
        }

        It '-NoLocalConfig leaves the local git configuration alone' {
            Invoke-Gitme -Path $script:Target -NoLocalConfig

            Should -Invoke -CommandName Initialize-GitMeRepository -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $SetLocalConfig -eq $false
            }
        }
    }

    Context 'Version' {
        It 'uses 0.1.0 when the repository has no tag' {
            Invoke-Gitme -Path $script:Target

            Should -Invoke -CommandName New-GitMeVersionTag -ModuleName GitMe -Times 1 -Exactly -ParameterFilter { $PackVersion -eq '0.1.0' }
        }

        It 'reuses the latest tag without its v prefix' {
            Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'v1.4.2' } -ParameterFilter { $Arguments[0] -eq 'describe' }

            Invoke-Gitme -Path $script:Target

            Should -Invoke -CommandName New-GitMeVersionTag -ModuleName GitMe -Times 1 -Exactly -ParameterFilter { $PackVersion -eq '1.4.2' }
        }

        It 'prefers an explicit -PackVersion' {
            Invoke-Gitme -Path $script:Target -PackVersion '3.0.0'

            Should -Invoke -CommandName New-GitMeVersionTag -ModuleName GitMe -Times 1 -Exactly -ParameterFilter { $PackVersion -eq '3.0.0' }
        }

        It '-AutoBump asks Get-GitMeVersionFromCommit for the next version' {
            Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'v1.4.2' } -ParameterFilter { $Arguments[0] -eq 'describe' }
            Mock -ModuleName GitMe Get-GitMeVersionFromCommit { '1.5.0' }

            Invoke-Gitme -Path $script:Target -AutoBump

            Should -Invoke -CommandName Get-GitMeVersionFromCommit -ModuleName GitMe -Times 1 -Exactly -ParameterFilter { $CurrentVersion -eq '1.4.2' }
            Should -Invoke -CommandName New-GitMeVersionTag -ModuleName GitMe -Times 1 -Exactly -ParameterFilter { $PackVersion -eq '1.5.0' }
        }

        It 'forwards -Force to the repository and tag steps' {
            Invoke-Gitme -Path $script:Target -Force

            Should -Invoke -CommandName Initialize-GitMeRepository -ModuleName GitMe -Times 1 -Exactly -ParameterFilter { [bool]$Force }
            Should -Invoke -CommandName New-GitMeVersionTag -ModuleName GitMe -Times 1 -Exactly -ParameterFilter { [bool]$Force }
        }
    }

    Context 'Hosted remote (GitHub and GitLab)' {
        It 'prints manual instructions and creates nothing without -CreateRemote' {
            Invoke-Gitme -Path $script:Target -Provider GitHub

            Should -Invoke -CommandName New-RemoteRepository -ModuleName GitMe -Times 0 -Exactly
            Should -Invoke -CommandName Add-GitMeRemote -ModuleName GitMe -Times 0 -Exactly
            Should -Invoke -CommandName Show-GitMeInstruction -ModuleName GitMe -Times 1 -Exactly -ParameterFilter { $Provider -eq 'GitHub' }
        }

        It 'creates the <ProviderName> repository and pushes to it' -ForEach @(
            @{ ProviderName = 'GitHub' }
            @{ ProviderName = 'GitLab' }
        ) {
            # Data keys must not reuse the mocked parameter names, or a
            # ParameterFilter would compare a parameter with itself.
            $expectedUrl = 'https://example.invalid/owner/' + (Split-Path -Path $script:Target -Leaf) + '.git'

            Invoke-Gitme -Path $script:Target -Provider $ProviderName -CreateRemote -Token 'fake-token' -UserName 'owner' -PackVersion '1.0.0'

            Should -Invoke -CommandName New-RemoteRepository -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Provider -eq $ProviderName -and $Owner -eq 'owner' -and $Token -eq 'fake-token' -and $IsPrivate -eq $false
            }
            Should -Invoke -CommandName Add-GitMeRemote -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $RemoteUrl -eq $expectedUrl -and $PackVersion -eq '1.0.0'
            }
            Should -Invoke -CommandName Show-GitMeInstruction -ModuleName GitMe -Times 0 -Exactly
        }

        It 'throws for <Provider> -CreateRemote without a token' -ForEach @(
            @{ Provider = 'GitHub' }
            @{ Provider = 'GitLab' }
        ) {
            { Invoke-Gitme -Path $script:Target -Provider $Provider -CreateRemote } |
                Should -Throw -ExpectedMessage "-Token or -TokenSecure is required for $Provider remote creation."
        }

        It 'forwards -Private and -ApiBaseUrl' {
            Invoke-Gitme -Path $script:Target -CreateRemote -Token 'fake-token' -Private -ApiBaseUrl 'https://ghe.example/api/v3'

            Should -Invoke -CommandName New-RemoteRepository -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $IsPrivate -eq $true -and $ApiBaseUrl -eq 'https://ghe.example/api/v3'
            }
        }

        It 'decodes -TokenSecure and prefers it over -Token' {
            $secure = ConvertTo-GitMeTestSecureString -Value 'secure-wins'

            Invoke-Gitme -Path $script:Target -CreateRemote -Token 'plain-loses' -TokenSecure $secure

            Should -Invoke -CommandName New-RemoteRepository -ModuleName GitMe -Times 1 -Exactly -ParameterFilter { $Token -eq 'secure-wins' }
        }
    }

    Context 'Local remote' {
        It 'throws without -RemotePath' {
            { Invoke-Gitme -Path $script:Target -Provider Local } |
                Should -Throw -ExpectedMessage '-RemotePath is required when Provider is Local.'
        }

        It 'creates the bare repository and pushes to it even without -CreateRemote' {
            $remote = Join-Path -Path $TestDrive -ChildPath 'remotes'

            Invoke-Gitme -Path $script:Target -Provider Local -RemotePath $remote -RepoName 'repo'

            Should -Invoke -CommandName New-LocalRepository -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $RemotePath -eq $remote -and $RepoName -eq 'repo' -and $Branch -eq 'main'
            }
            Should -Invoke -CommandName Add-GitMeRemote -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $RemoteUrl -eq 'file:///C:/remote/repo.git'
            }
        }
    }

    Context 'Nested repositories (R11)' {
        BeforeAll {
            $script:Outer = 'C:/work/outer-repository'
        }

        It 'refuses to create a repository inside another work tree' {
            Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output $script:Outer } -ParameterFilter {
                ($Arguments -join ' ') -eq 'rev-parse --show-toplevel'
            }

            { Invoke-Gitme -Path $script:Target } | Should -Throw -ExpectedMessage "*inside the work tree of '$($script:Outer)'*"

            Should -Invoke -CommandName Initialize-GitMeRepository -ModuleName GitMe -Times 0 -Exactly
        }

        It 'creates it anyway with -AllowNested' {
            Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output $script:Outer } -ParameterFilter {
                ($Arguments -join ' ') -eq 'rev-parse --show-toplevel'
            }

            { Invoke-Gitme -Path $script:Target -AllowNested } | Should -Not -Throw

            Should -Invoke -CommandName Initialize-GitMeRepository -ModuleName GitMe -Times 1 -Exactly
        }

        It 'does not look for an outer work tree when the target is a repository already' {
            $null = New-Item -ItemType Directory -Path (Join-Path -Path $script:Target -ChildPath '.git')

            Invoke-Gitme -Path $script:Target

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly -ParameterFilter {
                ($Arguments -join ' ') -eq 'rev-parse --show-toplevel'
            }
        }
    }

    Context 'Local remote branch' {
        It 'creates the bare repository on the branch the project is on (R10)' {
            Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'trunk' } -ParameterFilter {
                ($Arguments -join ' ') -eq 'branch --show-current'
            }

            Invoke-Gitme -Path $script:Target -Provider Local -RemotePath (Join-Path -Path $TestDrive -ChildPath 'remotes') -RepoName 'repo'

            Should -Invoke -CommandName New-LocalRepository -ModuleName GitMe -Times 1 -Exactly -ParameterFilter { $Branch -eq 'trunk' }
        }
    }

    Context 'Log level' {
        It 'is <Expected> with <Switches>' -ForEach @(
            @{ Switches = 'no switch'; Splat = @{}; Expected = 'Quiet' }
            @{ Switches = '-VerboseOutput'; Splat = @{ VerboseOutput = $true }; Expected = 'Info' }
            @{ Switches = '-Verbose'; Splat = @{ Verbose = $true }; Expected = 'Debug' }
        ) {
            Invoke-Gitme -Path $script:Target @Splat 4>$null

            InModuleScope GitMe { $script:GitMeLogLevel } | Should -BeExactly $Expected
        }
    }

    Context '-WhatIf' {
        It 'stops before changing the repository' {
            Invoke-Gitme -Path $script:Target -CreateRemote -Token 'fake-token' -WhatIf

            Should -Invoke -CommandName Test-GitMePrerequisite -ModuleName GitMe -Times 0 -Exactly
            Should -Invoke -CommandName Initialize-GitMeRepository -ModuleName GitMe -Times 0 -Exactly
            Should -Invoke -CommandName New-GitMeInitialCommit -ModuleName GitMe -Times 0 -Exactly
            Should -Invoke -CommandName New-GitMeVersionTag -ModuleName GitMe -Times 0 -Exactly
            Should -Invoke -CommandName New-RemoteRepository -ModuleName GitMe -Times 0 -Exactly
            Should -Invoke -CommandName Add-GitMeRemote -ModuleName GitMe -Times 0 -Exactly
        }

        It 'reports a missing target folder without creating it (R07)' {
            $missing = Join-Path -Path $TestDrive -ChildPath 'whatif-target'

            { Invoke-Gitme -Path $missing -WhatIf } | Should -Not -Throw

            Test-Path -LiteralPath $missing | Should -BeFalse
            Should -Invoke -CommandName Test-GitMePrerequisite -ModuleName GitMe -Times 0 -Exactly
        }

        It 'leaves the caller location unchanged' {
            Invoke-Gitme -Path $script:Target -WhatIf

            (Get-Location).Path | Should -BeExactly $script:StartLocation
        }
    }

    Context 'Rollback' {
        It 'deletes a folder it created when a later step fails' {
            $missing = Join-Path -Path $TestDrive -ChildPath 'created-then-removed'
            Mock -ModuleName GitMe Add-GitMeRemote { throw 'push exploded' }

            { Invoke-Gitme -Path $missing -CreateRemote -Token 'fake-token' } | Should -Throw -ExpectedMessage 'push exploded'

            Test-Path -LiteralPath $missing | Should -BeFalse
            ($script:Logs | Where-Object Level -EQ 'Warn').Message -join "`n" |
                Should -Match 'Rolled back.*removed the newly created directory'
        }

        It 'removes a .git folder it created but keeps the user files' {
            Set-Content -LiteralPath (Join-Path -Path $script:Target -ChildPath 'keep.txt') -Value 'user data'
            Mock -ModuleName GitMe Initialize-GitMeRepository { $null = New-Item -ItemType Directory -Path '.git' }
            Mock -ModuleName GitMe Add-GitMeRemote { throw 'push exploded' }

            { Invoke-Gitme -Path $script:Target -CreateRemote -Token 'fake-token' } | Should -Throw

            Test-Path -LiteralPath (Join-Path -Path $script:Target -ChildPath '.git') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path -Path $script:Target -ChildPath 'keep.txt') | Should -BeTrue
        }

        It 'never touches a .git folder that was already there' {
            $gitDir = Join-Path -Path $script:Target -ChildPath '.git'
            $null = New-Item -ItemType Directory -Path $gitDir
            Mock -ModuleName GitMe Add-GitMeRemote { throw 'push exploded' }

            { Invoke-Gitme -Path $script:Target -CreateRemote -Token 'fake-token' } | Should -Throw

            Test-Path -LiteralPath $gitDir | Should -BeTrue
        }

        It 'deletes a tag created in this run' {
            $script:TagListCalls = 0
            Mock -ModuleName GitMe Invoke-GitMeNative {
                $script:TagListCalls++
                if ($script:TagListCalls -gt 1) {
                    New-GitMeNativeResult -Output 'v0.1.0'
                }
                else {
                    New-GitMeNativeResult
                }
            } -ParameterFilter { $Arguments[0] -eq 'tag' -and $Arguments[1] -eq '-l' }
            Mock -ModuleName GitMe Add-GitMeRemote { throw 'push exploded' }

            { Invoke-Gitme -Path $script:Target -CreateRemote -Token 'fake-token' } | Should -Throw

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                ($Arguments -join ' ') -eq 'tag -d v0.1.0'
            }
        }

        It 'keeps a tag that existed before the run' {
            Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'v0.1.0' } -ParameterFilter {
                $Arguments[0] -eq 'tag' -and $Arguments[1] -eq '-l'
            }
            Mock -ModuleName GitMe Add-GitMeRemote { throw 'push exploded' }

            { Invoke-Gitme -Path $script:Target -CreateRemote -Token 'fake-token' } | Should -Throw

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly -ParameterFilter { $Arguments[1] -eq '-d' }
        }

        It 'asks for manual cleanup when the tag cannot be deleted' {
            $script:TagListCalls = 0
            Mock -ModuleName GitMe Invoke-GitMeNative {
                $script:TagListCalls++
                if ($script:TagListCalls -gt 1) {
                    New-GitMeNativeResult -Output 'v0.1.0'
                }
                else {
                    New-GitMeNativeResult
                }
            } -ParameterFilter { $Arguments[0] -eq 'tag' -and $Arguments[1] -eq '-l' }
            Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -ExitCode 1 } -ParameterFilter {
                $Arguments[0] -eq 'tag' -and $Arguments[1] -eq '-d'
            }
            Mock -ModuleName GitMe Add-GitMeRemote { throw 'push exploded' }

            { Invoke-Gitme -Path $script:Target -CreateRemote -Token 'fake-token' } | Should -Throw

            ($script:Logs | Where-Object Level -EQ 'Warn').Message -join "`n" |
                Should -Match "Needs your attention:.*delete the tag 'v0\.1\.0' by hand"
        }

        It 'removes an origin remote it added when a later step fails' {
            # 'origin' is absent when the run starts and present afterwards.
            $script:RemoteListCalls = 0
            Mock -ModuleName GitMe Invoke-GitMeNative {
                $script:RemoteListCalls++
                if ($script:RemoteListCalls -gt 1) {
                    New-GitMeNativeResult -Output 'origin'
                }
                else {
                    New-GitMeNativeResult
                }
            } -ParameterFilter { ($Arguments -join ' ') -eq 'remote' }
            Mock -ModuleName GitMe Write-GitMeLog { throw 'late failure' } -ParameterFilter { $Message -eq '=== Repository is live ===' }

            { Invoke-Gitme -Path $script:Target -CreateRemote -Token 'fake-token' } | Should -Throw -ExpectedMessage 'late failure'

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                ($Arguments -join ' ') -eq 'remote remove origin'
            }
        }

        It 'removes origin when the push fails after adding it (R05)' {
            # 'origin' is absent when the run starts and present afterwards.
            $script:RemoteListCalls = 0
            Mock -ModuleName GitMe Invoke-GitMeNative {
                $script:RemoteListCalls++
                if ($script:RemoteListCalls -gt 1) {
                    New-GitMeNativeResult -Output 'origin'
                }
                else {
                    New-GitMeNativeResult
                }
            } -ParameterFilter { ($Arguments -join ' ') -eq 'remote' }
            Mock -ModuleName GitMe Add-GitMeRemote { throw "git push failed for branch 'main'" }

            { Invoke-Gitme -Path $script:Target -CreateRemote -Token 'fake-token' } | Should -Throw -ExpectedMessage '*git push failed*'

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                ($Arguments -join ' ') -eq 'remote remove origin'
            }
        }

        It 'removes nothing when adding origin itself failed' {
            Mock -ModuleName GitMe Add-GitMeRemote { throw 'git remote add failed' }

            { Invoke-Gitme -Path $script:Target -CreateRemote -Token 'fake-token' } | Should -Throw

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly -ParameterFilter { $Arguments[1] -eq 'remove' }
        }

        It 'keeps an origin remote that existed before the run' {
            Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output @('origin') } -ParameterFilter {
                ($Arguments -join ' ') -eq 'remote'
            }
            Mock -ModuleName GitMe Write-GitMeLog { throw 'late failure' } -ParameterFilter { $Message -eq '=== Repository is live ===' }

            { Invoke-Gitme -Path $script:Target -CreateRemote -Token 'fake-token' } | Should -Throw

            Should -Invoke -CommandName Invoke-GitMeNative -ModuleName GitMe -Times 0 -Exactly -ParameterFilter { $Arguments[1] -eq 'remove' }
        }

        It 'deletes a local bare repository it created' {
            $remote = Join-Path -Path $TestDrive -ChildPath 'bare-remotes'
            $bare = Join-Path -Path $remote -ChildPath 'repo.git'
            Mock -ModuleName GitMe New-LocalRepository {
                $null = New-Item -ItemType Directory -Path $bare -Force
                [pscustomobject]@{ CloneUrl = 'file:///unused'; HtmlUrl = $bare; Provider = 'Local' }
            }
            Mock -ModuleName GitMe Add-GitMeRemote { throw 'push exploded' }

            { Invoke-Gitme -Path $script:Target -Provider Local -RemotePath $remote -RepoName 'repo' } | Should -Throw

            Test-Path -LiteralPath $bare | Should -BeFalse
        }

        It 'reports, but never deletes, a hosted repository it created' {
            Mock -ModuleName GitMe Add-GitMeRemote { throw 'push exploded' }

            { Invoke-Gitme -Path $script:Target -CreateRemote -Token 'fake-token' } | Should -Throw

            ($script:Logs | Where-Object Level -EQ 'Warn').Message -join "`n" |
                Should -Match 'GitMe never deletes remote repositories automatically'
        }

        It 'logs the original error before rethrowing it' {
            Mock -ModuleName GitMe Add-GitMeRemote { throw 'push exploded' }

            { Invoke-Gitme -Path $script:Target -RepoName 'repo' -CreateRemote -Token 'fake-token' } | Should -Throw

            ($script:Logs | Where-Object Level -EQ 'Error').Message |
                Should -BeLike "Invoke-Gitme failed for 'repo' at '*': push exploded"
        }

        It 'asks for manual cleanup when origin cannot be removed' {
            # 'origin' is absent when the run starts and present afterwards.
            $script:RemoteListCalls = 0
            Mock -ModuleName GitMe Invoke-GitMeNative {
                $script:RemoteListCalls++
                if ($script:RemoteListCalls -gt 1) {
                    New-GitMeNativeResult -Output 'origin'
                }
                else {
                    New-GitMeNativeResult
                }
            } -ParameterFilter { ($Arguments -join ' ') -eq 'remote' }
            Mock -ModuleName GitMe Write-GitMeLog { throw 'late failure' } -ParameterFilter { $Message -eq '=== Repository is live ===' }
            Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -ExitCode 1 } -ParameterFilter {
                ($Arguments -join ' ') -eq 'remote remove origin'
            }

            { Invoke-Gitme -Path $script:Target -CreateRemote -Token 'fake-token' } | Should -Throw

            ($script:Logs | Where-Object Level -EQ 'Warn').Message -join "`n" |
                Should -Match "remove the local remote 'origin' by hand"
        }

        It 'asks for manual cleanup when the folder it created cannot be deleted' {
            $missing = Join-Path -Path $TestDrive -ChildPath 'undeletable-folder'
            Mock -ModuleName GitMe Remove-Item {}
            Mock -ModuleName GitMe Add-GitMeRemote { throw 'push exploded' }

            { Invoke-Gitme -Path $missing -CreateRemote -Token 'fake-token' } | Should -Throw

            ($script:Logs | Where-Object Level -EQ 'Warn').Message -join "`n" |
                Should -Match 'remove the directory .* by hand'
        }

        It 'asks for manual cleanup when the .git folder it created cannot be deleted' {
            Mock -ModuleName GitMe Initialize-GitMeRepository { $null = New-Item -ItemType Directory -Path '.git' }
            Mock -ModuleName GitMe Remove-Item {}
            Mock -ModuleName GitMe Add-GitMeRemote { throw 'push exploded' }

            { Invoke-Gitme -Path $script:Target -CreateRemote -Token 'fake-token' } | Should -Throw

            ($script:Logs | Where-Object Level -EQ 'Warn').Message -join "`n" |
                Should -Match "remove the '\.git' folder in .* by hand"
        }

        It 'asks for manual cleanup when the bare repository it created cannot be deleted' {
            $remote = Join-Path -Path $TestDrive -ChildPath 'undeletable-remotes'
            $bare = Join-Path -Path $remote -ChildPath 'repo.git'
            Mock -ModuleName GitMe New-LocalRepository {
                $null = New-Item -ItemType Directory -Path $bare -Force
                [pscustomobject]@{ CloneUrl = 'file:///unused'; HtmlUrl = $bare; Provider = 'Local' }
            }
            Mock -ModuleName GitMe Remove-Item {}
            Mock -ModuleName GitMe Add-GitMeRemote { throw 'push exploded' }

            { Invoke-Gitme -Path $script:Target -Provider Local -RemotePath $remote -RepoName 'repo' } | Should -Throw

            ($script:Logs | Where-Object Level -EQ 'Warn').Message -join "`n" |
                Should -Match 'remove the bare repository .* by hand'
        }

        It 'rethrows and logs the original error when a step before the remote fails (R01)' {
            Mock -ModuleName GitMe New-GitMeInitialCommit { throw 'commit exploded' }

            { Invoke-Gitme -Path $script:Target } | Should -Throw -ExpectedMessage 'commit exploded'

            ($script:Logs | Where-Object Level -EQ 'Error').Message | Should -BeLike '*: commit exploded'
        }
    }
}
