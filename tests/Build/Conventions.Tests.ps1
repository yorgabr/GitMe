<#
.SYNOPSIS
    Pins the Conventional Commits and Conventional Branch rules enforced on
    pull requests (build/lib/Conventions.ps1, src/data/Conventions.psd1).
#>
BeforeAll {
    $repositoryRoot = (Resolve-Path -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath '..\..')).Path
    . (Join-Path -Path $repositoryRoot -ChildPath 'build\lib\Conventions.ps1')
    $script:Rules = Import-PowerShellDataFile -Path (Join-Path -Path $repositoryRoot -ChildPath 'src\data\Conventions.psd1')
    $script:CheckScript = Join-Path -Path $repositoryRoot -ChildPath 'build\Test-Conventions.ps1'
}

Describe 'Get-ConventionalCommitViolation' -Tag 'Build' {
    It 'accepts <Header>' -ForEach @(
        @{ Header = 'feat: add GitLab subgroup support' }
        @{ Header = 'fix(remote): stop pushing when origin is missing' }
        @{ Header = 'feat(module)!: remove Get-GitmeTabCompletion' }
        @{ Header = 'ci(deps): bump actions/checkout from 7.0.1 to 7.0.2' }
        @{ Header = 'build: vendor pinned dependencies and add build.ps1 entry point' }
    ) {
        Get-ConventionalCommitViolation -Header $Header -Rules $script:Rules | Should -BeNullOrEmpty
    }

    It 'rejects <Case>' -ForEach @(
        @{ Case = 'a header without a type'; Header = 'Add GitLab support' }
        @{ Case = 'an unknown type'; Header = 'feature: add GitLab support' }
        @{ Case = 'an uppercase type'; Header = 'Fix: handle missing origin' }
        @{ Case = 'a missing space after the colon'; Header = 'fix:handle missing origin' }
        @{ Case = 'an empty description'; Header = 'fix: ' }
        @{ Case = 'an uppercase scope'; Header = 'fix(Remote): handle missing origin' }
        @{ Case = 'an empty scope'; Header = 'fix(): handle missing origin' }
        @{ Case = 'a header over 100 characters'; Header = 'feat: ' + ('x' * 95) }
    ) {
        Get-ConventionalCommitViolation -Header $Header -Rules $script:Rules | Should -Not -BeNullOrEmpty
    }
}

Describe 'Get-ConventionalBranchViolation' -Tag 'Build' {
    It 'accepts <Name>' -ForEach @(
        @{ Name = 'main' }
        @{ Name = 'feature/add-gitlab-groups' }
        @{ Name = 'feat/issue-123-new-login' }
        @{ Name = 'bugfix/handle-missing-origin' }
        @{ Name = 'release/v1.2.0' }
        @{ Name = 'chore/ci-pull-request-pipeline' }
        @{ Name = 'claude/fix-coverage-gate' }
        @{ Name = 'dependabot/github_actions/github-actions-abc123' }
    ) {
        Get-ConventionalBranchViolation -Name $Name -Rules $script:Rules | Should -BeNullOrEmpty
    }

    It 'rejects <Name>' -ForEach @(
        @{ Name = 'add-gitlab-groups' }
        @{ Name = 'docs/update-readme' }
        @{ Name = 'Feature/add-groups' }
        @{ Name = 'feature/Add-Groups' }
        @{ Name = 'feature/' }
        @{ Name = 'feature/add--groups' }
        @{ Name = 'feature/-add-groups' }
        @{ Name = 'feature/add-groups-' }
        @{ Name = 'release/v1.-2.0' }
        @{ Name = 'feature/add_groups' }
    ) {
        Get-ConventionalBranchViolation -Name $Name -Rules $script:Rules | Should -Not -BeNullOrEmpty
    }
}

Describe 'build/Test-Conventions.ps1' -Tag 'Build' {
    It 'passes for a valid title and branch name' {
        { & $script:CheckScript -PullRequestTitle 'ci: add release workflow' -BranchName 'chore/release-automation' } |
            Should -Not -Throw
    }

    It 'fails and names every problem for an invalid title and branch name' {
        { & $script:CheckScript -PullRequestTitle 'Update stuff' -BranchName 'docs/update-readme' } |
            Should -Throw -ExpectedMessage "*Title 'Update stuff'*Branch 'docs/update-readme'*"
    }

    It 'refuses to run with nothing to check' {
        { & $script:CheckScript -PullRequestTitle '' -BranchName '' } | Should -Throw -ExpectedMessage 'Nothing to check*'
    }
}
