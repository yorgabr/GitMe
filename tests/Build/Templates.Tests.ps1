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
    It 'renders every template without unknown tokens, in its name or its text' {
        $templateRoot = $script:Context.Paths.Templates.TrimEnd('\') + '\'
        foreach ($template in (Get-ChildItem -LiteralPath $script:Context.Paths.Templates -File -Recurse)) {
            $relative = $template.FullName.Substring($templateRoot.Length)

            { Expand-BuildTemplate -Text $relative -Token $script:Tokens } | Should -Not -Throw
            { Get-RenderedTemplate -RelativePath $relative } | Should -Not -Throw
        }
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
}

# Multi-file manifests, as microsoft/winget-pkgs expects (P03).
Describe 'Winget manifests' -Tag 'Build' {
    BeforeAll {
        $script:Identifier = $script:Context.Settings.Distribution.WingetPackageIdentifier
        $script:Winget = @{
            version   = Get-RenderedTemplate -RelativePath 'winget\{{PACKAGE_IDENTIFIER}}.yaml'
            installer = Get-RenderedTemplate -RelativePath 'winget\{{PACKAGE_IDENTIFIER}}.installer.yaml'
            locale    = Get-RenderedTemplate -RelativePath 'winget\{{PACKAGE_IDENTIFIER}}.locale.en-US.yaml'
        }
    }

    It 'gives the <File> file its manifest type, this package and this version' -ForEach @(
        @{ File = 'version'; Type = 'version' }
        @{ File = 'installer'; Type = 'installer' }
        @{ File = 'locale'; Type = 'defaultLocale' }
    ) {
        $text = $script:Winget[$File]

        $text | Should -Match "(?m)^ManifestType: $Type$"
        $text | Should -Match '(?m)^ManifestVersion: 1\.12\.0$'
        $text | Should -Match "(?m)^PackageIdentifier: $([regex]::Escape($script:Identifier))$"
        $text | Should -Match "(?m)^PackageVersion: $([regex]::Escape($script:Context.ModuleVersion))$"
    }

    It 'points the portable command at the launcher, not at the module manifest' {
        $command = $script:Context.Settings.Distribution.Command

        $script:Winget.installer | Should -Match "(?m)^  - RelativeFilePath: $command\.exe$"
        $script:Winget.installer | Should -Match "(?m)^    PortableCommandAlias: $command$"
        $script:Winget.installer | Should -Not -Match 'GitMe\.psd1'
    }

    It 'carries the archive URL and hash' {
        $script:Winget.installer | Should -Match "(?m)^    InstallerUrl: .*/$([regex]::Escape($script:Tokens.ARCHIVE_NAME))$"
        $script:Winget.installer | Should -Match "(?m)^    InstallerSha256: $($script:FakeHash)$"
    }

    It 'lists the module tags in lowercase' {
        $script:Winget.locale | Should -Match '(?m)^  - git$'
        $script:Winget.locale | Should -Match '(?m)^  - conventionalcommits$'
    }
}
