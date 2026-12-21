BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    $script:VersionScript = Join-Path -Path (Get-GitMeTestRepositoryRoot) -ChildPath 'build\version.ps1'
}

# build/version.ps1 must keep delegating to Get-GitMeVersionFromCommit
# instead of carrying a second copy of the bump rules.
Describe 'build/version.ps1' -Tag 'Build' {
    BeforeEach {
        $script:Repository = New-GitMeTestRepository -Path (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))) -WithCommit
        $null = Invoke-GitMeTestGit -Repository $script:Repository -Arguments @('tag', 'v1.0.0')
        Push-Location -LiteralPath $script:Repository
    }

    AfterEach {
        Pop-Location
    }

    It 'keeps the version when nothing release-worthy happened since the last tag' {
        & $script:VersionScript -CurrentVersion '1.0.0' | Should -BeExactly '1.0.0'
    }

    It 'bumps the minor version after a feat commit' {
        Set-Content -LiteralPath (Join-Path -Path $script:Repository -ChildPath 'feature.txt') -Value 'x'
        $null = Invoke-GitMeTestGit -Repository $script:Repository -Arguments @('add', '--all')
        $null = Invoke-GitMeTestGit -Repository $script:Repository -Arguments @('commit', '--quiet', '-m', 'feat: add new capability')

        & $script:VersionScript -CurrentVersion '1.0.0' | Should -BeExactly '1.1.0'
    }
}
