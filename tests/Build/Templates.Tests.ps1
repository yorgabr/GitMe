BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\Helpers\GitMe.TestHelpers.psm1') -Force -Global

    $root = Get-GitMeTestRepositoryRoot
    . (Join-Path -Path $root -ChildPath 'build\lib\Build.Helpers.ps1')
    $script:Context = Get-BuildContext -Root $root
    # 64 hex characters, the shape of a real SHA-256.
    $script:FakeHash = 'ab' * 32
    $script:Tokens = Get-BuildTemplateToken -Context $script:Context -ArchiveHash $script:FakeHash

    # Renders a template exactly as the Package task does.
    function Get-RenderedTemplate {
        param([Parameter(Mandatory)][string]$RelativePath)
        $text = [IO.File]::ReadAllText((Join-Path -Path $script:Context.Paths.Templates -ChildPath $RelativePath))
        Expand-BuildTemplate -Text $text -Token $script:Tokens
    }
}

Describe 'Expand-BuildTemplate' -Tag 'Build' {
    It 'replaces every occurrence of a token' {
        Expand-BuildTemplate -Text '{{A}}-{{A}}' -Token @{ A = 'x' } | Should -BeExactly 'x-x'
    }

    It 'turns CRLF into LF, whatever the checkout did' {
        Expand-BuildTemplate -Text "a: {{A}}`r`nb: 2`r`n" -Token @{ A = '1' } | Should -BeExactly "a: 1`nb: 2`n"
    }

    It 'fails on a token it does not know' {
        { Expand-BuildTemplate -Text 'a {{NOPE}} b' -Token @{ A = 'x' } } |
            Should -Throw -ExpectedMessage '*Unknown template token(s): {{NOPE}}*'
    }
}

Describe 'Package templates' -Tag 'Build' {
    It 'renders <Template> without unknown tokens' -ForEach @(
        @{ Template = 'winget\GitMe.yaml' }
        @{ Template = 'scoop\gitme.json' }
    ) {
        { Get-RenderedTemplate -RelativePath $Template } | Should -Not -Throw
    }

    It 'renders the Scoop manifest as JSON that names this version, archive and hash' {
        $scoop = Get-RenderedTemplate -RelativePath 'scoop\gitme.json' | ConvertFrom-Json

        $scoop.version | Should -BeExactly $script:Context.ModuleVersion
        $scoop.url | Should -BeLike "*/v$($script:Context.ModuleVersion)/$($script:Tokens.ARCHIVE_NAME)"
        $scoop.hash | Should -BeExactly $script:FakeHash
        $scoop.license | Should -BeExactly $script:Context.Settings.Distribution.License
    }

    It 'installs the Scoop package as a PowerShell module, with no install script (P05)' {
        $scoop = Get-RenderedTemplate -RelativePath 'scoop\gitme.json' | ConvertFrom-Json

        $scoop.psmodule.name | Should -BeExactly $script:Context.ModuleName
        $scoop.PSObject.Properties.Name | Should -Not -Contain 'installer'
        $scoop.PSObject.Properties.Name | Should -Not -Contain 'extract_dir'
        $scoop.autoupdate.hash.url | Should -BeExactly '$baseurl/SHA256SUMS'
    }

    It 'renders the Winget manifest with this version, archive and hash' {
        $winget = Get-RenderedTemplate -RelativePath 'winget\GitMe.yaml'

        $winget | Should -Match "(?m)^PackageVersion: $([regex]::Escape($script:Context.ModuleVersion))$"
        $winget | Should -Match "(?m)^\s+InstallerSha256: $($script:FakeHash)$"
        $winget | Should -Match "(?m)^PackageIdentifier: $([regex]::Escape($script:Context.Settings.Distribution.WingetPackageIdentifier))$"
    }
}
