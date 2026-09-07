<#
.SYNOPSIS
    End-to-end regression for bug #13: .build/version.ps1 must delegate to
    Get-GitMeVersionFromCommit instead of maintaining a second copy of the
    Conventional Commits bump rules.
#>
Describe ".build/version.ps1 - delegates to Get-GitMeVersionFromCommit (bug #13)" {
    BeforeAll {
        $RepoRoot = Split-Path -Parent $PSScriptRoot
        $script:VersionScript = Join-Path $RepoRoot '.build\version.ps1'
    }

    It "Should return the current version unchanged with no relevant commits since the last tag" {
        $tempRepo = Join-Path $env:TEMP ("GitMeVersionScript_" + [IO.Path]::GetRandomFileName())
        $null = New-Item -ItemType Directory -Path $tempRepo -Force
        Push-Location $tempRepo
        try {
            git init -q -b main
            git config user.email 'test@test.dev'
            git config user.name 'Test'
            Set-Content -Path 'README.md' -Value '# temp'
            git add . | Out-Null
            git commit -q -m 'chore: init'

            (& $script:VersionScript -CurrentVersion '1.0.0') | Should -Be '1.0.0'
        }
        finally {
            Pop-Location
            Remove-Item $tempRepo -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It "Should return a minor bump when a feat commit exists after the last tag" {
        $tempRepo = Join-Path $env:TEMP ("GitMeVersionScript_" + [IO.Path]::GetRandomFileName())
        $null = New-Item -ItemType Directory -Path $tempRepo -Force
        Push-Location $tempRepo
        try {
            git init -q -b main
            git config user.email 'test@test.dev'
            git config user.name 'Test'
            Set-Content -Path 'README.md' -Value '# temp'
            git add . | Out-Null
            git commit -q -m 'chore: init'
            git tag v1.0.0
            Set-Content -Path 'feature.txt' -Value 'x'
            git add . | Out-Null
            git commit -q -m 'feat: add new capability'

            (& $script:VersionScript -CurrentVersion '1.0.0') | Should -Be '1.1.0'
        }
        finally {
            Pop-Location
            Remove-Item $tempRepo -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}