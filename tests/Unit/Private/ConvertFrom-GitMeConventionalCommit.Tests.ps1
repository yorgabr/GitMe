BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule

    # Renders messages the way 'git log --format=%s%x1f%b%x1e' prints them.
    function ConvertTo-TestLogText {
        param([string[]]$Message)
        $records = foreach ($text in $Message) {
            $parts = $text.Split([char[]]"`n", 2)
            $body = ''
            if ($parts.Count -gt 1) {
                $body = $parts[1].TrimStart("`n")
            }
            $parts[0] + [char]0x1f + $body + [char]0x1e
        }
        @($records) -join "`n"
    }

    function ConvertFrom-TestCommit {
        param([string[]]$Message)
        $text = ConvertTo-TestLogText -Message $Message
        InModuleScope GitMe -Parameters @{ Text = $text } {
            param($Text)
            ConvertFrom-GitMeConventionalCommit -Text $Text -Rules (Get-GitMeConvention)
        }
    }
}

Describe 'ConvertFrom-GitMeConventionalCommit' -Tag 'Unit' {
    It 'splits a header into type, scope and description' {
        $commit = ConvertFrom-TestCommit -Message @('fix(remote): handle a missing origin')

        $commit.Type | Should -BeExactly 'fix'
        $commit.Scope | Should -BeExactly 'remote'
        $commit.Description | Should -BeExactly 'handle a missing origin'
        $commit.IsConventional | Should -BeTrue
        $commit.Breaking | Should -BeFalse
        $commit.Bump | Should -BeExactly 'patch'
        $commit.PSObject.TypeNames | Should -Contain 'GitMe.ConventionalCommit'
    }

    It 'gives <Bump> for <Header>' -ForEach @(
        @{ Header = 'feat: add groups'; Bump = 'minor' }
        @{ Header = 'perf: faster clone'; Bump = 'patch' }
        @{ Header = 'docs: fix a typo'; Bump = 'none' }
        @{ Header = 'feat(api)!: drop v3'; Bump = 'major' }
        @{ Header = 'Update stuff'; Bump = 'none' }
        @{ Header = 'Feat: capitalised type'; Bump = 'none' }
        @{ Header = 'wip: unknown type'; Bump = 'none' }
    ) {
        (ConvertFrom-TestCommit -Message @($Header)).Bump | Should -BeExactly $Bump
    }

    It 'keeps a header that is not conventional as its description' {
        $commit = ConvertFrom-TestCommit -Message @('Merge branch main')

        $commit.IsConventional | Should -BeFalse
        $commit.Type | Should -BeExactly ''
        $commit.Description | Should -BeExactly 'Merge branch main'
    }

    It 'reads a <Footer> footer as breaking and keeps its note' -ForEach @(
        @{ Footer = 'BREAKING CHANGE' }
        @{ Footer = 'BREAKING-CHANGE' }
    ) {
        $commit = ConvertFrom-TestCommit -Message @("refactor: rename options`n`nLonger text.`n`n${Footer}: -Name is now -RepoName")

        $commit.Breaking | Should -BeTrue
        $commit.Bump | Should -BeExactly 'major'
        $commit.BreakingNote | Should -BeExactly '-Name is now -RepoName'
    }

    It 'ignores prose that mentions a breaking change' {
        $commit = ConvertFrom-TestCommit -Message @("fix: small fix`n`nThis is not a BREAKING CHANGE: just words.")

        $commit.Breaking | Should -BeFalse
        $commit.Bump | Should -BeExactly 'patch'
    }

    It 'ignores a body line that starts with a type' {
        (ConvertFrom-TestCommit -Message @("fix: small fix`n`nfeat: mentioned in the body")).Bump | Should -BeExactly 'patch'
    }

    It 'returns one object per commit, in log order' {
        $commits = @(ConvertFrom-TestCommit -Message @('feat: second', 'fix: first'))

        $commits.Count | Should -Be 2
        $commits[0].Description | Should -BeExactly 'second'
        $commits[1].Description | Should -BeExactly 'first'
    }

    It 'returns nothing for empty text' {
        @(InModuleScope GitMe { ConvertFrom-GitMeConventionalCommit -Text '' -Rules (Get-GitMeConvention) }).Count | Should -Be 0
    }
}
