<#
.SYNOPSIS
    Guards against bug #3 (Winget/Scoop manifests shipping a literal
    "PLACEHOLDER" hash) and bug #4 (broken docs/LICENSE.md link) recurring.
#>
Describe "Release manifest templates - placeholder contract (bug #3)" -Tag 'Build' {
    BeforeAll {
        $ManifestRoot = Join-Path $PSScriptRoot "..\..\manifests"
        $script:WingetTemplate = Get-Content (Join-Path $ManifestRoot 'winget\GitMe.yaml') -Raw
        $script:ScoopTemplate  = Get-Content (Join-Path $ManifestRoot 'scoop\gitme.json') -Raw
    }

    It "Winget manifest should declare {{VERSION}} and {{HASH}} placeholders and no literal PLACEHOLDER" {
        $script:WingetTemplate | Should -Match '\{\{VERSION\}\}'
        $script:WingetTemplate | Should -Match '\{\{HASH\}\}'
        $script:WingetTemplate | Should -Not -Match 'PLACEHOLDER'
    }

    It "Scoop manifest should declare {{VERSION}} and {{HASH}} placeholders and no literal PLACEHOLDER" {
        $script:ScoopTemplate | Should -Match '\{\{VERSION\}\}'
        $script:ScoopTemplate | Should -Match '\{\{HASH\}\}'
        $script:ScoopTemplate | Should -Not -Match 'PLACEHOLDER'
    }

    It "Winget manifest should reference the root LICENSE.md, not docs/LICENSE.md (bug #4)" {
        $script:WingetTemplate | Should -Match '/blob/main/LICENSE\.md'
        $script:WingetTemplate | Should -Not -Match '/docs/LICENSE\.md'
    }
}

Describe "Package task substitution logic - characterization (bug #3)" -Tag 'Build' {
    # Exercises the exact -replace pipeline used by the 'Package' Invoke-Build
    # task against a copy of the real templates in-memory, without running
    # Compress-Archive/Get-FileHash/the full build — keeping this fast while
    # still proving the substitution leaves no token behind.
    BeforeAll {
        $ManifestRoot = Join-Path $PSScriptRoot "..\..\manifests"
        $script:FakeVersion = '9.9.9'
        $script:FakeHash    = ('AB' * 32) # 64 hex chars, same shape as a real SHA-256
    }

    It "Should leave no {{VERSION}}/{{HASH}} token in the rendered Winget manifest" {
        $rendered = (Get-Content (Join-Path $ManifestRoot 'winget\GitMe.yaml') -Raw) `
            -replace '\{\{VERSION\}\}', $script:FakeVersion `
            -replace '\{\{HASH\}\}', $script:FakeHash

        $rendered | Should -Not -Match '\{\{'
        $rendered | Should -Match "InstallerSha256: $($script:FakeHash)"
        $rendered | Should -Match "PackageVersion: $($script:FakeVersion)"
    }

    It "Should leave no {{VERSION}}/{{HASH}} token in the rendered Scoop manifest and stay valid JSON" {
        $rendered = (Get-Content (Join-Path $ManifestRoot 'scoop\gitme.json') -Raw) `
            -replace '\{\{VERSION\}\}', $script:FakeVersion `
            -replace '\{\{HASH\}\}', $script:FakeHash

        $rendered | Should -Not -Match '\{\{'
        $parsed = $rendered | ConvertFrom-Json
        $parsed.hash    | Should -Be $script:FakeHash
        $parsed.version | Should -Be $script:FakeVersion
    }
}