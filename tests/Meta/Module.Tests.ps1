[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Discovery data is consumed by -ForEach in sibling blocks.')]
param()

BeforeDiscovery {
    $root = (Resolve-Path -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath '..\..')).Path
    $source = Join-Path -Path $root -ChildPath 'src'

    # Known violations, each tied to the finding that fixes it. The matching
    # tests are skipped (visible as Skipped, never silently green) and the
    # "debt list is current" tests fail once a name here no longer exists.
    $nounDebt = @{
        'Invoke-Gitme'           = 'H04'
        'Get-GitmeTabCompletion' = 'H04'
        'New-LocalRepository'    = 'H05'
        'New-RemoteRepository'   = 'H05'
        'Get-HttpStatusCode'     = 'H05'
    }
    $helpDebt = @{
        'Get-GitmeTabCompletion|Description' = 'removed in Phase 8'
        'Get-GitmeTabCompletion|Example'     = 'removed in Phase 8'
        'Invoke-Gitme|Parameters'            = 'D03'
    }

    $isFunction = { param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }
    $functions = @(
        foreach ($file in (Get-ChildItem -LiteralPath $source -Filter '*.ps1' -File -Recurse)) {
            $tokens = $null
            $errors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors)
            foreach ($definition in $ast.FindAll($isFunction, $false)) {
                @{ Name = $definition.Name; File = $file.Name; Finding = $nounDebt[$definition.Name] }
            }
        }
    )
    $nounCompliant = @($functions | Where-Object { -not $_.Finding })
    $nounPending = @($functions | Where-Object { $_.Finding })

    $publicCommands = @(Get-ChildItem -LiteralPath (Join-Path -Path $source -ChildPath 'public') -Filter '*.ps1' -File | ForEach-Object { $_.BaseName })
    $helpRows = @(
        foreach ($command in $publicCommands) {
            foreach ($section in @('Synopsis', 'Description', 'Example', 'Parameters')) {
                @{ Name = $command; Section = $section; Finding = $helpDebt["$command|$section"] }
            }
        }
    )
    $helpCompliant = @($helpRows | Where-Object { -not $_.Finding })
    $helpPending = @($helpRows | Where-Object { $_.Finding })

    $debtNames = @(
        foreach ($name in $nounDebt.Keys) { @{ Name = $name } }
        foreach ($key in $helpDebt.Keys) { @{ Name = $key.Split('|')[0] } }
    )
}

BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule

    $script:Root = Get-GitMeTestRepositoryRoot
    $script:Source = Join-Path -Path $script:Root -ChildPath 'src'
    $script:ManifestPath = Join-Path -Path $script:Source -ChildPath 'GitMe.psd1'
    $script:Manifest = Import-PowerShellDataFile -Path $script:ManifestPath
    $script:PublicCommands = @(
        Get-ChildItem -LiteralPath (Join-Path -Path $script:Source -ChildPath 'public') -Filter '*.ps1' -File |
            ForEach-Object { $_.BaseName } |
            Sort-Object
    )
    $isFunction = { param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }
    $script:SourceFunctions = @(
        foreach ($file in (Get-ChildItem -LiteralPath $script:Source -Filter '*.ps1' -File -Recurse)) {
            $tokens = $null
            $errors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors)
            $ast.FindAll($isFunction, $false) |
                ForEach-Object { $_.Name }
        }
    )

    # Returns what is missing from one section of a command's help, as
    # Get-Help shows it. Written for StrictMode: help objects only carry the
    # properties of the sections that exist.
    function Get-HelpGap {
        param(
            [Parameter(Mandatory)][string]$Name,
            [Parameter(Mandatory)][string]$Section
        )

        $help = Get-Help -Name $Name -Full
        switch ($Section) {
            'Synopsis' {
                # Without comment-based help, Get-Help puts the syntax line here.
                if ([string]::IsNullOrWhiteSpace($help.Synopsis) -or $help.Synopsis -match '<CommonParameters>') {
                    'no .SYNOPSIS'
                }
            }
            'Description' {
                $text = ''
                if ($help.PSObject.Properties['description']) {
                    $text = ($help.description | Out-String).Trim()
                }
                if ([string]::IsNullOrWhiteSpace($text)) {
                    'no .DESCRIPTION'
                }
            }
            'Example' {
                $count = 0
                if ($help.PSObject.Properties['examples'] -and $help.examples.PSObject.Properties['example']) {
                    $count = @($help.examples.example).Count
                }
                if ($count -eq 0) {
                    'no .EXAMPLE'
                }
            }
            'Parameters' {
                $parameters = @()
                if ($help.PSObject.Properties['parameters'] -and $help.parameters.PSObject.Properties['parameter']) {
                    $parameters = @($help.parameters.parameter)
                }
                foreach ($parameter in $parameters) {
                    $text = ''
                    if ($parameter.PSObject.Properties['description']) {
                        $text = ($parameter.description | Out-String).Trim()
                    }
                    if ([string]::IsNullOrWhiteSpace($text)) {
                        "no .PARAMETER $($parameter.name)"
                    }
                }
            }
        }
    }
}

Describe 'Module manifest' -Tag 'Meta' {
    It 'passes Test-ModuleManifest' {
        { Test-ModuleManifest -Path $script:ManifestPath -ErrorAction Stop } | Should -Not -Throw
    }

    It 'targets Windows PowerShell 5.1' {
        $script:Manifest.PowerShellVersion | Should -BeExactly '5.1'
    }

    It 'has a three-part ModuleVersion' {
        $script:Manifest.ModuleVersion | Should -Match '^\d+\.\d+\.\d+$'
    }

    It 'states the SPDX license of build.settings.psd1 in its Copyright (P06)' {
        $settings = Import-PowerShellDataFile -Path (Join-Path -Path $script:Root -ChildPath 'build\build.settings.psd1')

        $script:Manifest.Copyright | Should -BeLike "*$($settings.Distribution.License)*"
    }

    It 'points LicenseUri at a file that exists in the repository' {
        $fileName = ($script:Manifest.PrivateData.PSData.LicenseUri -split '/')[-1]

        Test-Path -LiteralPath (Join-Path -Path $script:Root -ChildPath $fileName) | Should -BeTrue
    }

    It 'has a real GUID, not the placeholder (R25)' {
        $script:Manifest.GUID | Should -Not -Be 'a1b2c3d4-e5f6-7890-abcd-ef1234567890'
    }

    It 'declares the Desktop edition only (R25)' {
        $script:Manifest.CompatiblePSEditions | Should -Be @('Desktop')
    }

    It 'has no HelpInfoURI without updatable help behind it (pending B13)' -Skip {
        $script:Manifest.ContainsKey('HelpInfoURI') | Should -BeFalse
    }
}

Describe 'Exported commands' -Tag 'Meta' {
    It 'lists exactly the files in src/public in FunctionsToExport' {
        @($script:Manifest.FunctionsToExport | Sort-Object) | Should -Be $script:PublicCommands
    }

    It 'exports exactly the files in src/public' {
        @((Get-Module -Name GitMe).ExportedFunctions.Keys | Sort-Object) | Should -Be $script:PublicCommands
    }

    It 'exports the gitme alias from the module itself (R08)' {
        (Get-Module -Name GitMe).ExportedAliases.Keys | Should -Contain 'gitme'
        (Get-Alias -Name gitme).ResolvedCommandName | Should -BeExactly 'Invoke-Gitme'
    }

    It 'takes the gitme alias away with Remove-Module (R08)' {
        try {
            Remove-Module -Name GitMe -Force

            Get-Alias -Name gitme -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        }
        finally {
            Import-GitMeTestModule
        }
    }
}

Describe 'Command naming' -Tag 'Meta' {
    BeforeAll {
        $script:ApprovedVerbs = @(Get-Verb | ForEach-Object { $_.Verb })
    }

    It '<Name> (<File>) uses an approved verb' -ForEach $functions {
        $Name.Split('-')[0] | Should -BeIn $script:ApprovedVerbs
    }

    It '<Name> starts its noun with GitMe' -ForEach $nounCompliant {
        $Name.Split('-', 2)[1] | Should -MatchExactly '^GitMe'
    }

    It '<Name> starts its noun with GitMe (pending <Finding>)' -ForEach $nounPending -Skip {
        $Name.Split('-', 2)[1] | Should -MatchExactly '^GitMe'
    }
}

Describe 'Help of public commands' -Tag 'Meta' {
    It '<Name> documents its <Section>' -ForEach $helpCompliant {
        Get-HelpGap -Name $Name -Section $Section | Should -BeNullOrEmpty
    }

    It '<Name> documents its <Section> (<Finding>)' -ForEach $helpPending -Skip {
        Get-HelpGap -Name $Name -Section $Section | Should -BeNullOrEmpty
    }
}

Describe 'Single sources of truth' -Tag 'Meta' {
    It 'repeats the module version nowhere in src but the manifest (R09)' {
        $literal = "'$($script:Manifest.ModuleVersion)'"
        $offenders = @(
            Get-ChildItem -LiteralPath $script:Source -File -Recurse |
                Where-Object { $_.Name -ne 'GitMe.psd1' } |
                Where-Object { (Get-Content -LiteralPath $_.FullName -Raw).Contains($literal) } |
                ForEach-Object { $_.Name }
        )

        $offenders | Should -BeNullOrEmpty
    }
}

Describe 'Known-debt lists' -Tag 'Meta' {
    It 'names only functions that still exist: <Name>' -ForEach $debtNames {
        $script:SourceFunctions | Should -Contain $Name -Because 'a fixed finding must also leave the debt list in tests/Meta/Module.Tests.ps1'
    }
}
