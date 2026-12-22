BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

Describe 'Get-GitMeBumpLevel' -Tag 'Unit' {
    It 'returns <Expected> for <Levels>' -ForEach @(
        @{ Levels = @('none', 'patch'); Expected = 'patch' }
        @{ Levels = @('patch', 'minor', 'none'); Expected = 'minor' }
        @{ Levels = @('minor', 'major', 'patch'); Expected = 'major' }
        @{ Levels = @('none'); Expected = 'none' }
    ) {
        $commits = @(foreach ($level in $Levels) { [pscustomobject]@{ Bump = $level } })

        InModuleScope GitMe -Parameters @{ Commits = $commits } {
            param($Commits)
            Get-GitMeBumpLevel -Commit $Commits
        } | Should -BeExactly $Expected
    }

    It 'returns none for no commits' {
        InModuleScope GitMe { Get-GitMeBumpLevel -Commit @() } | Should -BeExactly 'none'
    }
}
