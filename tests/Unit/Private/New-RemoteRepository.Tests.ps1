BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

Describe 'New-RemoteRepository' -Tag 'Unit' {
    BeforeAll {
        # The JSON body is sent as UTF-8 bytes (R13).
        function ConvertFrom-GitMeTestBody {
            param([AllowNull()][object]$Body)
            if ($Body -is [byte[]]) {
                return [System.Text.Encoding]::UTF8.GetString($Body)
            }
            [string]$Body
        }
    }

    BeforeAll {
        Mock -ModuleName GitMe Write-GitMeLog {}
    }

    Context 'GitHub' {
        BeforeAll {
            Mock -ModuleName GitMe Invoke-RestMethod { [pscustomobject]@{ login = 'octo' } } -ParameterFilter {
                [string]$Uri -match '/user$'
            }
            Mock -ModuleName GitMe Invoke-RestMethod {
                [pscustomobject]@{ clone_url = 'https://github.example/octo/repo.git'; html_url = 'https://github.example/octo/repo' }
            } -ParameterFilter { $Method -eq 'Post' }
        }

        It 'creates the repository under the personal account when the owner is the token user' {
            $result = InModuleScope GitMe { New-RemoteRepository -Provider GitHub -Owner 'octo' -Name 'repo' -Token 'fake-token' }

            $result.CloneUrl | Should -BeExactly 'https://github.example/octo/repo.git'
            $result.HtmlUrl | Should -BeExactly 'https://github.example/octo/repo'
            $result.Provider | Should -BeExactly 'GitHub'
            Should -Invoke -CommandName Invoke-RestMethod -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Method -eq 'Post' -and [string]$Uri -eq 'https://api.github.com/user/repos' -and
                $Headers.Authorization -eq 'Bearer fake-token' -and
                (ConvertFrom-GitMeTestBody -Body $Body) -match '"name":\s*"repo"' -and (ConvertFrom-GitMeTestBody -Body $Body) -match '"private":\s*false'
            }
        }

        It 'uses the organization endpoint when the owner is not the token user' {
            $null = InModuleScope GitMe { New-RemoteRepository -Provider GitHub -Owner 'my-org' -Name 'repo' -Token 'fake-token' }

            Should -Invoke -CommandName Invoke-RestMethod -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Method -eq 'Post' -and [string]$Uri -eq 'https://api.github.com/orgs/my-org/repos'
            }
        }

        It 'falls back to the personal endpoint with a warning when /user fails' {
            Mock -ModuleName GitMe Invoke-RestMethod { throw 'network down' } -ParameterFilter { [string]$Uri -match '/user$' }

            $null = InModuleScope GitMe { New-RemoteRepository -Provider GitHub -Owner 'my-org' -Name 'repo' -Token 'fake-token' }

            Should -Invoke -CommandName Invoke-RestMethod -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Method -eq 'Post' -and [string]$Uri -eq 'https://api.github.com/user/repos'
            }
            Should -Invoke -CommandName Write-GitMeLog -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Level -eq 'Warn' -and $Message -like 'Could not verify GitHub identity*'
            }
        }

        It 'honours -ApiBaseUrl and drops its trailing slash' {
            $null = InModuleScope GitMe {
                New-RemoteRepository -Provider GitHub -Owner 'octo' -Name 'repo' -Token 'fake-token' -ApiBaseUrl 'https://ghe.example/api/v3/'
            }

            Should -Invoke -CommandName Invoke-RestMethod -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                [string]$Uri -eq 'https://ghe.example/api/v3/user'
            }
            Should -Invoke -CommandName Invoke-RestMethod -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                [string]$Uri -eq 'https://ghe.example/api/v3/user/repos'
            }
        }

        It 'sends the body as UTF-8 bytes so accented names survive (R13)' {
            $null = InModuleScope GitMe { New-RemoteRepository -Provider GitHub -Owner 'octo' -Name 'Instalação' -Token 'fake-token' }

            Should -Invoke -CommandName Invoke-RestMethod -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Method -eq 'Post' -and $Body -is [byte[]] -and $ContentType -eq 'application/json; charset=utf-8' -and
                ((ConvertFrom-GitMeTestBody -Body $Body) | ConvertFrom-Json).name -eq 'Instalação'
            }
        }

        It 'asks for a private repository with -IsPrivate' {
            $null = InModuleScope GitMe { New-RemoteRepository -Provider GitHub -Owner 'octo' -Name 'repo' -Token 'fake-token' -IsPrivate $true }

            Should -Invoke -CommandName Invoke-RestMethod -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Method -eq 'Post' -and (ConvertFrom-GitMeTestBody -Body $Body) -match '"private":\s*true'
            }
        }

        It 'logs "<Expected>" and rethrows on HTTP <Status>' -ForEach @(
            @{ Status = 422; Expected = "Repository 'repo' already exists or name is invalid." }
            @{ Status = 401; Expected = "Authentication failed*verify the token has 'repo' scope." }
            @{ Status = 403; Expected = 'Permission denied*token lacks repository creation rights.' }
            @{ Status = 404; Expected = "Not found*page 'https://api.github.com/user/repos' could not be found." }
            @{ Status = 500; Expected = 'GitHub API error (500): HTTP 500' }
        ) {
            $record = New-GitMeHttpErrorRecord -StatusCode $Status
            Mock -ModuleName GitMe Invoke-RestMethod { throw $record } -ParameterFilter { $Method -eq 'Post' }

            { InModuleScope GitMe { New-RemoteRepository -Provider GitHub -Owner 'octo' -Name 'repo' -Token 'fake-token' } } |
                Should -Throw

            Should -Invoke -CommandName Write-GitMeLog -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Level -eq 'Error' -and $Message -like $Expected
            }
        }
    }

    Context 'GitLab' {
        BeforeAll {
            Mock -ModuleName GitMe Invoke-RestMethod {
                [pscustomobject]@{ http_url_to_repo = 'https://gitlab.example/dev/repo.git'; web_url = 'https://gitlab.example/dev/repo' }
            }
        }

        It 'creates a public project with the PRIVATE-TOKEN header' {
            $result = InModuleScope GitMe { New-RemoteRepository -Provider GitLab -Owner 'dev' -Name 'repo' -Token 'fake-token' }

            $result.CloneUrl | Should -BeExactly 'https://gitlab.example/dev/repo.git'
            $result.HtmlUrl | Should -BeExactly 'https://gitlab.example/dev/repo'
            $result.Provider | Should -BeExactly 'GitLab'
            Should -Invoke -CommandName Invoke-RestMethod -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Method -eq 'Post' -and [string]$Uri -eq 'https://gitlab.com/api/v4/projects' -and
                $Headers['PRIVATE-TOKEN'] -eq 'fake-token' -and (ConvertFrom-GitMeTestBody -Body $Body) -match '"visibility":\s*"public"'
            }
        }

        It 'asks for a private project with -IsPrivate and honours -ApiBaseUrl' {
            $null = InModuleScope GitMe {
                New-RemoteRepository -Provider GitLab -Owner 'dev' -Name 'repo' -Token 'fake-token' -IsPrivate $true -ApiBaseUrl 'https://gitlab.example/api/v4/'
            }

            Should -Invoke -CommandName Invoke-RestMethod -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                [string]$Uri -eq 'https://gitlab.example/api/v4/projects' -and (ConvertFrom-GitMeTestBody -Body $Body) -match '"visibility":\s*"private"'
            }
        }

        It 'logs "<Expected>" and rethrows on HTTP <Status>' -ForEach @(
            @{ Status = 400; Expected = "Project 'repo' already exists or path is invalid." }
            @{ Status = 401; Expected = 'Authentication failed*verify your GitLab personal access token.' }
            @{ Status = 403; Expected = 'Permission denied*token lacks project creation rights.' }
            @{ Status = 404; Expected = "Not found*page 'https://gitlab.com/api/v4/projects' could not be found." }
            @{ Status = 502; Expected = 'GitLab API error (502): HTTP 502' }
        ) {
            $record = New-GitMeHttpErrorRecord -StatusCode $Status
            Mock -ModuleName GitMe Invoke-RestMethod { throw $record }

            { InModuleScope GitMe { New-RemoteRepository -Provider GitLab -Owner 'dev' -Name 'repo' -Token 'fake-token' } } |
                Should -Throw

            Should -Invoke -CommandName Write-GitMeLog -ModuleName GitMe -Times 1 -Exactly -ParameterFilter {
                $Level -eq 'Error' -and $Message -like $Expected
            }
        }
    }

    It 'makes no HTTP call under -WhatIf' {
        Mock -ModuleName GitMe Invoke-RestMethod {}

        InModuleScope GitMe { New-RemoteRepository -Provider GitHub -Owner 'octo' -Name 'repo' -Token 'fake-token' -WhatIf }

        Should -Invoke -CommandName Invoke-RestMethod -ModuleName GitMe -Times 0 -Exactly
    }

    It 'rejects an unknown provider' {
        { InModuleScope GitMe { New-RemoteRepository -Provider Gitea -Owner 'o' -Name 'n' -Token 't' } } |
            Should -Throw -ErrorId 'ParameterArgumentValidationError*'
    }
}
