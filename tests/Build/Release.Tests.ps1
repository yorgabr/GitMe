#pester:no-parallel
# Runs sequentially: it sets GITHUB_OUTPUT, which is process-wide.
BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    $root = Get-GitMeTestRepositoryRoot
    . (Join-Path -Path $root -ChildPath 'build\lib\Build.Helpers.ps1')
    . (Join-Path -Path $root -ChildPath 'build\lib\Release.Helpers.ps1')
    $script:Rules = Get-GitMeConvention

    function Initialize-TestHistory {
        param([string[]]$Tag = @(), [string[]]$Message = @())
        $repository = New-GitMeTestRepository -Path (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))) -WithCommit
        foreach ($name in $Tag) {
            $null = Invoke-GitMeTestGit -Repository $repository -Arguments @('tag', $name)
        }
        foreach ($text in $Message) {
            # Each paragraph of the message is one -m argument.
            $arguments = @('commit', '--allow-empty', '--quiet')
            foreach ($paragraph in ($text -split "`n`n")) {
                $arguments += @('-m', $paragraph)
            }
            $null = Invoke-GitMeTestGit -Repository $repository -Arguments $arguments
        }
        $repository
    }

    function Get-TestCommit {
        param([string]$Type = '', [string]$Scope = '', [string]$Description, [bool]$Breaking = $false, [string]$Note = '')
        $bump = 'none'
        if ($Type) {
            $bump = $script:Rules.Commit.Types[$Type].Bump
        }
        if ($Breaking) {
            $bump = 'major'
        }
        [pscustomobject]@{
            Type           = $Type
            Scope          = $Scope
            Description    = $Description
            IsConventional = [bool]$Type
            Breaking       = $Breaking
            BreakingNote   = $Note
            Bump           = $bump
        }
    }
}

Describe 'Release plan' -Tag 'Build' {
    It 'uses the manifest version for the first release and takes every commit' {
        $repository = Initialize-TestHistory -Message @('feat: add groups', 'fix: handle spaces')

        $plan = Get-BuildReleasePlan -Root $repository -Bump 'auto' -ManifestVersion '1.0.0' -Rules $script:Rules

        $plan.Version | Should -BeExactly '1.0.0'
        $plan.Bootstrap | Should -BeTrue
        $plan.PreviousTag | Should -BeExactly ''
        @($plan.Commits).Count | Should -Be 3
    }

    It 'ignores -Bump for the first release, with a warning' {
        $repository = Initialize-TestHistory -Message @('fix: x')

        $plan = Get-BuildReleasePlan -Root $repository -Bump 'major' -ManifestVersion '1.0.0' -Rules $script:Rules -WarningVariable warnings -WarningAction SilentlyContinue

        $plan.Version | Should -BeExactly '1.0.0'
        $warnings | Should -Not -BeNullOrEmpty
    }

    It 'gives <Expected> after v1.2.3 for <Case>' -ForEach @(
        @{ Case = 'a fix'; Message = @('fix: handle spaces', 'docs: typo'); Expected = '1.2.4' }
        @{ Case = 'a feat'; Message = @('fix: a', 'feat(remote): add -Owner'); Expected = '1.3.0' }
        @{ Case = "a '!' header"; Message = @('feat!: drop -VerboseOutput'); Expected = '2.0.0' }
        @{ Case = 'a BREAKING CHANGE footer'; Message = @("refactor: rename`n`nBREAKING CHANGE: -Name is now -RepoName"); Expected = '2.0.0' }
    ) {
        $repository = Initialize-TestHistory -Tag @('v1.2.3') -Message $Message

        $plan = Get-BuildReleasePlan -Root $repository -Bump 'auto' -ManifestVersion '1.2.3' -Rules $script:Rules

        $plan.Version | Should -BeExactly $Expected
        $plan.PreviousTag | Should -BeExactly 'v1.2.3'
        $plan.Bootstrap | Should -BeFalse
        @($plan.Commits).Count | Should -Be $Message.Count
    }

    It 'refuses an automatic release without release-worthy commits' {
        $repository = Initialize-TestHistory -Tag @('v1.0.0') -Message @('docs: typo', 'ci: cache tools')

        { Get-BuildReleasePlan -Root $repository -Bump 'auto' -ManifestVersion '1.0.0' -Rules $script:Rules } |
            Should -Throw -ExpectedMessage '*nothing to release*'
    }

    It 'releases a forced patch without release-worthy commits' {
        $repository = Initialize-TestHistory -Tag @('v1.0.0') -Message @('docs: typo')

        (Get-BuildReleasePlan -Root $repository -Bump 'patch' -ManifestVersion '1.0.0' -Rules $script:Rules).Version | Should -BeExactly '1.0.1'
    }

    It 'accepts a forced level above the one the commits need' {
        $repository = Initialize-TestHistory -Tag @('v1.0.0') -Message @('fix: x')

        (Get-BuildReleasePlan -Root $repository -Bump 'major' -ManifestVersion '1.0.0' -Rules $script:Rules).Version | Should -BeExactly '2.0.0'
    }

    It 'refuses a forced level below the one the commits need' {
        $repository = Initialize-TestHistory -Tag @('v1.0.0') -Message @('feat: x')

        { Get-BuildReleasePlan -Root $repository -Bump 'patch' -ManifestVersion '1.0.0' -Rules $script:Rules } |
            Should -Throw -ExpectedMessage '*need a minor release*'
    }

    It 'starts from the highest version tag and ignores other tags' {
        $repository = Initialize-TestHistory -Tag @('v1.9.0', 'v1.10.0', 'v2', 'nightly') -Message @('fix: x')

        $plan = Get-BuildReleasePlan -Root $repository -Bump 'auto' -ManifestVersion '1.10.0' -Rules $script:Rules

        $plan.PreviousTag | Should -BeExactly 'v1.10.0'
        $plan.Version | Should -BeExactly '1.10.1'
    }

    It 'rejects a manifest version that is not MAJOR.MINOR.PATCH for the first release' {
        $repository = Initialize-TestHistory

        { Get-BuildReleasePlan -Root $repository -Bump 'auto' -ManifestVersion '1.0' -Rules $script:Rules } |
            Should -Throw -ExpectedMessage '*not a MAJOR.MINOR.PATCH version*'
    }
}

Describe 'Release tags' -Tag 'Build' {
    It 'finds an existing tag and reports a missing one' {
        $repository = Initialize-TestHistory -Tag @('v1.0.0')

        Test-BuildTag -Root $repository -Tag 'v1.0.0' | Should -BeTrue
        Test-BuildTag -Root $repository -Tag 'v1.0.1' | Should -BeFalse
    }

    It 'returns no version tag for a repository without one' {
        Get-BuildVersionTag -Root (Initialize-TestHistory -Tag @('nightly')) | Should -BeNullOrEmpty
    }

    It 'throws when git fails' {
        $repository = Initialize-TestHistory

        { Invoke-BuildGit -Root $repository -Arguments @('log', 'no-such-ref') } | Should -Throw -ExpectedMessage '*failed with exit code*'
    }
}

Describe 'Changelog section' -Tag 'Build' {
    It 'lists breaking changes first, then the sections in Conventions.psd1 order' {
        $commits = @(
            Get-TestCommit -Type 'fix' -Scope 'remote' -Description 'handle a missing origin'
            Get-TestCommit -Type 'feat' -Description 'add groups'
            Get-TestCommit -Type 'refactor' -Description 'rename options' -Breaking $true -Note '-Name is now -RepoName'
            Get-TestCommit -Type 'perf' -Description 'faster clone'
        )

        $section = ConvertTo-BuildChangelogSection -Version '2.0.0' -Date '2026-12-22' -Commit $commits -Rules $script:Rules

        $expected = @(
            '## [2.0.0] - 2026-12-22'
            ''
            '### Breaking Changes'
            ''
            '- rename options'
            '  -Name is now -RepoName'
            ''
            '### Added'
            ''
            '- add groups'
            ''
            '### Fixed'
            ''
            '- **remote:** handle a missing origin'
            ''
            '### Performance'
            ''
            '- faster clone'
            ''
        ) -join "`n"

        $section | Should -BeExactly $expected
    }

    It 'leaves out types without a section and headers that are not conventional' {
        $commits = @(
            Get-TestCommit -Type 'docs' -Description 'typo'
            Get-TestCommit -Description 'Merge branch main'
            Get-TestCommit -Type 'fix' -Description 'x'
        )

        $section = ConvertTo-BuildChangelogSection -Version '1.0.1' -Date '2026-12-22' -Commit $commits -Rules $script:Rules

        $section | Should -Not -Match 'typo|Merge'
        $section | Should -Match '### Fixed'
    }

    It 'says so when no commit is user-facing' {
        $section = ConvertTo-BuildChangelogSection -Version '1.0.1' -Date '2026-12-22' -Commit @(Get-TestCommit -Type 'ci' -Description 'x') -Rules $script:Rules

        $section | Should -BeExactly "## [1.0.1] - 2026-12-22`n`nNo user-facing changes.`n"
    }

    It 'lists every changelog section of Commit.Types in Commit.SectionOrder' {
        $sections = @($script:Rules.Commit.Types.Values | ForEach-Object { $_.Section } | Where-Object { $_ } | Sort-Object -Unique)

        $sections | ForEach-Object { $script:Rules.Commit.SectionOrder | Should -Contain $_ }
    }
}

Describe 'CHANGELOG.md' -Tag 'Build' {
    BeforeAll {
        $script:Section1 = "## [1.0.0] - 2026-12-01`n`n### Added`n`n- first`n"
        $script:Section2 = "## [1.1.0] - 2026-12-22`n`n### Added`n`n- second`n"
    }

    It 'starts a missing changelog with the standard header' {
        $text = Add-BuildChangelogSection -Text '' -Section $script:Section1 -Version '1.0.0'

        $text | Should -Match '^# Changelog\n'
        $text | Should -Match 'Keep a Changelog'
        $text.EndsWith($script:Section1) | Should -BeTrue
    }

    It 'puts a new section above the previous ones' {
        $text = Add-BuildChangelogSection -Text (Add-BuildChangelogSection -Text '' -Section $script:Section1 -Version '1.0.0') -Section $script:Section2 -Version '1.1.0'

        $text.IndexOf('## [1.1.0]') | Should -BeLessThan $text.IndexOf('## [1.0.0]')
        $text | Should -Match "- second`n`n## \[1\.0\.0\]"
    }

    It 'refuses a second section for the same version' {
        $text = Add-BuildChangelogSection -Text '' -Section $script:Section1 -Version '1.0.0'

        { Add-BuildChangelogSection -Text $text -Section $script:Section1 -Version '1.0.0' } | Should -Throw -ExpectedMessage '*already has a section for 1.0.0*'
    }

    It 'extracts the body of one section for the release notes' {
        $text = Add-BuildChangelogSection -Text (Add-BuildChangelogSection -Text '' -Section $script:Section1 -Version '1.0.0') -Section $script:Section2 -Version '1.1.0'

        Get-BuildChangelogSection -Text $text -Version '1.1.0' | Should -BeExactly "### Added`n`n- second`n"
        Get-BuildChangelogSection -Text ($text -replace "`n", "`r`n") -Version '1.0.0' | Should -BeExactly "### Added`n`n- first`n"
    }

    It 'throws when the section is missing' {
        { Get-BuildChangelogSection -Text '' -Version '9.9.9' } | Should -Throw -ExpectedMessage '*no section for 9.9.9*'
    }

    It 'returns nothing for a missing section with -AllowMissing' {
        Get-BuildChangelogSection -Text $script:Section1 -Version '9.9.9' -AllowMissing | Should -BeNullOrEmpty
    }

    It 'reads a missing file as empty text' {
        Read-BuildTextFile -Path (Join-Path -Path $TestDrive -ChildPath 'missing.md') | Should -BeExactly ''
    }
}

Describe 'Manifest version' -Tag 'Build' {
    It 'replaces ModuleVersion and nothing else' {
        $text = "@{`r`n    RootModule = 'GitMe.psm1'`r`n    ModuleVersion        = '1.0.0'`r`n}"

        Edit-BuildManifestVersion -Text $text -Version '1.1.0' | Should -BeExactly ($text -replace "'1\.0\.0'", "'1.1.0'")
    }

    It 'edits the real manifest' {
        $text = [IO.File]::ReadAllText((Join-Path -Path (Get-GitMeTestRepositoryRoot) -ChildPath 'src\GitMe.psd1'))

        Edit-BuildManifestVersion -Text $text -Version '9.8.7' | Should -Match "ModuleVersion\s*=\s*'9\.8\.7'"
    }

    It 'throws when <Case>' -ForEach @(
        @{ Case = 'there is no ModuleVersion'; Text = "@{ RootModule = 'x' }" }
        @{ Case = 'there are two'; Text = "@{`n    ModuleVersion = '1.0.0'`n    ModuleVersion = '1.0.0'`n}" }
    ) {
        { Edit-BuildManifestVersion -Text $Text -Version '1.1.0' } | Should -Throw -ExpectedMessage '*Expected one ModuleVersion line*'
    }
}

Describe 'GitHub Actions outputs' -Tag 'Build' {
    BeforeEach {
        $script:SavedOutput = $env:GITHUB_OUTPUT
    }

    AfterEach {
        $env:GITHUB_OUTPUT = $script:SavedOutput
    }

    It 'appends name=value lines to GITHUB_OUTPUT' {
        $env:GITHUB_OUTPUT = Join-Path -Path $TestDrive -ChildPath 'output.txt'

        Write-BuildGitHubOutput -Name 'version' -Value '1.1.0'
        Write-BuildGitHubOutput -Name 'release' -Value 'true'

        [IO.File]::ReadAllText($env:GITHUB_OUTPUT) | Should -BeExactly "version=1.1.0`nrelease=true`n"
    }

    It 'does nothing outside GitHub Actions' {
        $env:GITHUB_OUTPUT = $null

        { Write-BuildGitHubOutput -Name 'version' -Value '1.1.0' } | Should -Not -Throw
    }

    It 'rejects a value with a line break' {
        $env:GITHUB_OUTPUT = $null

        { Write-BuildGitHubOutput -Name 'notes' -Value "a`nb" } | Should -Throw -ExpectedMessage '*single line*'
    }
}
