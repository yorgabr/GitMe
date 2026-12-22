BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    $root = Get-GitMeTestRepositoryRoot
    . (Join-Path -Path $root -ChildPath 'build\lib\Build.Helpers.ps1')
    $script:Context = Get-BuildContext -Root $root

    # The module as the archive lays it out: src plus the launcher at the root.
    $script:Module = Join-Path -Path $TestDrive -ChildPath 'GitMe'
    $null = New-Item -ItemType Directory -Path $script:Module -Force
    Copy-Item -Path (Join-Path -Path $script:Context.Paths.Source -ChildPath '*') -Destination $script:Module -Recurse
    $script:Launcher = Join-Path -Path $script:Module -ChildPath "$($script:Context.Settings.Distribution.Command).exe"
    New-BuildLauncher -Source $script:Context.Paths.Launcher -Destination $script:Launcher

    function Invoke-Launcher {
        param([string[]]$Argument)
        $ErrorActionPreference = 'Continue'
        $output = & $script:Launcher @Argument 2>&1
        [pscustomobject]@{
            Text     = (@($output) | ForEach-Object { "$_" }) -join "`n"
            ExitCode = $LASTEXITCODE
        }
    }
}

Describe 'gitme.exe and bin/gitme.ps1' -Tag 'Build' {
    It 'runs Invoke-Gitme and passes its output and exit code on' {
        $run = Invoke-Launcher -Argument @('-Version')

        $run.ExitCode | Should -Be 0
        $run.Text | Should -Match ([regex]::Escape("GitMe version $($script:Context.ModuleVersion)"))
    }

    It 'exits with 1 and reports a bad argument on stderr' {
        $run = Invoke-Launcher -Argument @('-Bogus')

        $run.ExitCode | Should -Be 1
        $run.Text | Should -Match "Unknown parameter '-Bogus'"
    }

    It 'keeps an argument with spaces in one piece' {
        $target = Join-Path -Path $TestDrive -ChildPath 'folder with spaces'

        $run = Invoke-Launcher -Argument @('-Path', $target, '-WhatIf')

        $run.ExitCode | Should -Be 0
        $run.Text | Should -Match ([regex]::Escape($target))
        Test-Path -LiteralPath $target | Should -BeFalse
    }
}
