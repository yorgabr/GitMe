#pester:no-parallel
# Runs sequentially: it sets process-wide environment variables and redirects [Console]::Out (R16).
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'BeforeAll variables are consumed by the It blocks.')]
param()

BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule

    # Real git, no machine configuration: an empty global config and no system
    # config, so the results do not depend on who runs the suite.
    $script:SavedGitEnvironment = @{
        GIT_CONFIG_GLOBAL   = $env:GIT_CONFIG_GLOBAL
        GIT_CONFIG_NOSYSTEM = $env:GIT_CONFIG_NOSYSTEM
    }
    $globalConfig = Join-Path -Path $TestDrive -ChildPath 'gitconfig'
    $null = New-Item -ItemType File -Path $globalConfig -Force
    $env:GIT_CONFIG_GLOBAL = $globalConfig
    $env:GIT_CONFIG_NOSYSTEM = '1'

    $script:RemoteRoot = Join-Path -Path $TestDrive -ChildPath 'remotes'
    $null = New-Item -ItemType Directory -Path $script:RemoteRoot -Force
    $script:Api = Start-GitMeMockApi -RemoteRoot $script:RemoteRoot -Login 'gitme-test-user'

    # Common arguments: fixed identity, never prompt.
    $Identity = @{ UserName = 'gitme-test-user'; UserEmail = 'test@gitme.invalid'; Confirm = $false }

    function New-ProjectFolder {
        [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fixture under TestDrive.')]
        param([Parameter(Mandatory)][string]$Name)
        $path = Join-Path -Path $TestDrive -ChildPath "work\$Name"
        $null = New-Item -ItemType Directory -Path $path -Force
        Set-Content -LiteralPath (Join-Path -Path $path -ChildPath 'README.md') -Value "# $Name"
        $path
    }
}

AfterAll {
    if ($script:Api) {
        Stop-GitMeMockApi -Server $script:Api
    }
    foreach ($name in $script:SavedGitEnvironment.Keys) {
        $value = $script:SavedGitEnvironment[$name]
        if ($null -eq $value) {
            Remove-Item -Path "env:$name" -ErrorAction SilentlyContinue
        }
        else {
            Set-Item -Path "env:$name" -Value $value
        }
    }
}

Describe 'Invoke-Gitme end to end' -Tag 'Integration' {
    It 'creates a <Provider> repository through the API and pushes branch and tag to it' -ForEach @(
        @{ Provider = 'GitHub'; ApiPath = '' }
        @{ Provider = 'GitLab'; ApiPath = '/api/v4' }
    ) {
        $name = "hosted-$($Provider.ToLowerInvariant())"
        $project = New-ProjectFolder -Name $name
        $bare = New-GitMeTestRepository -Path (Join-Path -Path $script:RemoteRoot -ChildPath "$name.git") -Bare

        $invoke = @{
            Path = $project
            Provider = $Provider
            CreateRemote = $true
            Token = 'fake-token'
            ApiBaseUrl = "$($script:Api.Url)$ApiPath"
            PackVersion = '1.0.0'
        }

        $run = Invoke-GitMeConsoleCapture -ScriptBlock { Invoke-Gitme @invoke @Identity }

        $run.Exception | Should -BeNullOrEmpty
        Invoke-GitMeTestGit -Repository $bare -Arguments @('log', '-1', '--format=%s', 'main') | Should -BeExactly 'feat: initial commit'
        Invoke-GitMeTestGit -Repository $bare -Arguments @('tag', '-l') | Should -BeExactly 'v1.0.0'
        Invoke-GitMeTestGit -Repository $project -Arguments @('config', '--local', 'user.email') | Should -BeExactly 'test@gitme.invalid'
    }

    It 'creates a local bare repository and pushes to it' {
        $project = New-ProjectFolder -Name 'local-provider'
        $remote = Join-Path -Path $TestDrive -ChildPath 'nas-share'

        $run = Invoke-GitMeConsoleCapture -ScriptBlock {
            Invoke-Gitme -Path $project -Provider Local -RemotePath $remote -PackVersion '0.3.0' @Identity
        }

        $run.Exception | Should -BeNullOrEmpty
        $bare = Join-Path -Path $remote -ChildPath 'local-provider.git'
        Invoke-GitMeTestGit -Repository $bare -Arguments @('log', '-1', '--format=%s', 'main') | Should -BeExactly 'feat: initial commit'
        Invoke-GitMeTestGit -Repository $bare -Arguments @('tag', '-l') | Should -BeExactly 'v0.3.0'
        # R10: a clone checks out main instead of warning about a missing HEAD.
        Invoke-GitMeTestGit -Repository $bare -Arguments @('symbolic-ref', 'HEAD') | Should -BeExactly 'refs/heads/main'
    }

    It 'handles a folder whose name has wildcard characters (R14)' {
        $project = New-ProjectFolder -Name 'project [draft]'
        $remote = Join-Path -Path $TestDrive -ChildPath 'nas-brackets'

        $run = Invoke-GitMeConsoleCapture -ScriptBlock {
            Invoke-Gitme -Path $project -Provider Local -RemotePath $remote -PackVersion '0.4.0' @Identity
        }

        $run.Exception | Should -BeNullOrEmpty
        $bare = Join-Path -Path $remote -ChildPath 'project [draft].git'
        Invoke-GitMeTestGit -Repository $bare -Arguments @('tag', '-l') | Should -BeExactly 'v0.4.0'
    }

    It 'initializes, commits and tags locally when no remote is requested' {
        $project = New-ProjectFolder -Name 'local-only'

        $run = Invoke-GitMeConsoleCapture -ScriptBlock {
            Invoke-Gitme -Path $project -PackVersion '2.1.0' -VerboseOutput @Identity
        }

        $run.Exception | Should -BeNullOrEmpty
        $run.Out | Should -Match 'Local initialization complete'
        Invoke-GitMeTestGit -Repository $project -Arguments @('branch', '--show-current') | Should -BeExactly 'main'
        Invoke-GitMeTestGit -Repository $project -Arguments @('tag', '-l') | Should -BeExactly 'v2.1.0'
        Invoke-GitMeTestGit -Repository $project -Arguments @('remote') | Should -BeNullOrEmpty
    }

    It 'leaves the history alone on a second run' {
        $project = New-ProjectFolder -Name 'rerun'
        $first = Invoke-GitMeConsoleCapture -ScriptBlock { Invoke-Gitme -Path $project -PackVersion '1.0.0' @Identity }
        $first.Exception | Should -BeNullOrEmpty

        $second = Invoke-GitMeConsoleCapture -ScriptBlock { Invoke-Gitme -Path $project -PackVersion '1.0.0' @Identity }

        $second.Exception | Should -BeNullOrEmpty
        $second.Out | Should -Match 'skipping the initial commit'
        $second.Out | Should -Match 'Tag v1\.0\.0 already exists'
        Invoke-GitMeTestGit -Repository $project -Arguments @('rev-list', '--count', 'HEAD') | Should -BeExactly '1'
    }

    It 'refuses a folder inside another repository and leaves both untouched (R11)' {
        $outer = New-ProjectFolder -Name 'outer-repository'
        $null = Invoke-GitMeConsoleCapture -ScriptBlock { Invoke-Gitme -Path $outer -PackVersion '1.0.0' @Identity }
        $inner = Join-Path -Path $outer -ChildPath 'inner'
        $null = New-Item -ItemType Directory -Path $inner
        Set-Content -LiteralPath (Join-Path -Path $inner -ChildPath 'notes.txt') -Value 'x'

        $run = Invoke-GitMeConsoleCapture -ScriptBlock { Invoke-Gitme -Path $inner -PackVersion '2.0.0' @Identity }

        $run.Exception | Should -Not -BeNullOrEmpty
        Test-Path -LiteralPath (Join-Path -Path $inner -ChildPath '.git') | Should -BeFalse
        Invoke-GitMeTestGit -Repository $outer -Arguments @('tag', '-l') | Should -BeExactly 'v1.0.0'
    }

    It 'rolls back the tag and the .git folder it created when the hosted API rejects the request' {
        $project = New-ProjectFolder -Name 'rejected'

        # The emulator answers 404 to unknown paths: point the API at one.
        $run = Invoke-GitMeConsoleCapture -ScriptBlock {
            Invoke-Gitme -Path $project -CreateRemote -Token 'fake-token' -ApiBaseUrl "$($script:Api.Url)/missing" @Identity
        }

        $run.Exception | Should -Not -BeNullOrEmpty
        $run.Error | Should -Match 'Not found'
        Test-Path -LiteralPath (Join-Path -Path $project -ChildPath '.git') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path -Path $project -ChildPath 'README.md') | Should -BeTrue
    }
}
