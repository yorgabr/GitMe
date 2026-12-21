BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\Helpers\GitMe.TestHelpers.psm1') -Force -Global

    $manifestRoot = Join-Path -Path (Get-GitMeTestRepositoryRoot) -ChildPath 'manifests'
    $script:WingetTemplate = Get-Content -LiteralPath (Join-Path -Path $manifestRoot -ChildPath 'winget\GitMe.yaml') -Raw
    $script:ScoopTemplate = Get-Content -LiteralPath (Join-Path -Path $manifestRoot -ChildPath 'scoop\gitme.json') -Raw
    $script:FakeVersion = '9.9.9'
    # 64 hex characters, the shape of a real SHA-256.
    $script:FakeHash = 'AB' * 32

    # The same substitution the Package task applies.
    function ConvertTo-RenderedTemplate {
        param([Parameter(Mandatory)][string]$Template)
        $Template -replace '\{\{VERSION\}\}', $script:FakeVersion -replace '\{\{HASH\}\}', $script:FakeHash
    }
}

# Guards against templates shipping a literal "PLACEHOLDER" hash (bug #3) and
# a broken docs/LICENSE.md link (bug #4). Phase 5 replaces these templates.
Describe 'Package manifest templates' -Tag 'Build' {
    It 'declares {{VERSION}} and {{HASH}} and no literal PLACEHOLDER in the <Name> template' -ForEach @(
        @{ Name = 'Winget' }
        @{ Name = 'Scoop' }
    ) {
        $template = if ($Name -eq 'Winget') {
            $script:WingetTemplate
        }
        else {
            $script:ScoopTemplate
        }

        $template | Should -Match '\{\{VERSION\}\}'
        $template | Should -Match '\{\{HASH\}\}'
        $template | Should -Not -Match 'PLACEHOLDER'
    }

    It 'points the Winget license at the root LICENSE.md' {
        $script:WingetTemplate | Should -Match '/blob/main/LICENSE\.md'
        $script:WingetTemplate | Should -Not -Match '/docs/LICENSE\.md'
    }

    It 'renders the Winget template without leftover tokens' {
        $rendered = ConvertTo-RenderedTemplate -Template $script:WingetTemplate

        $rendered | Should -Not -Match '\{\{'
        $rendered | Should -Match "InstallerSha256: $($script:FakeHash)"
        $rendered | Should -Match "PackageVersion: $($script:FakeVersion)"
    }

    It 'renders the Scoop template as valid JSON without leftover tokens' {
        $rendered = ConvertTo-RenderedTemplate -Template $script:ScoopTemplate

        $rendered | Should -Not -Match '\{\{'
        $parsed = $rendered | ConvertFrom-Json
        $parsed.hash | Should -Be $script:FakeHash
        $parsed.version | Should -Be $script:FakeVersion
    }
}
