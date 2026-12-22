BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    $root = Get-GitMeTestRepositoryRoot
    . (Join-Path -Path $root -ChildPath 'build\lib\Build.Helpers.ps1')
    $script:Context = Get-BuildContext -Root $root

    # The module as the archive lays it out: src plus the launcher at the root.
    # It is built under the output folder rather than TestDrive: TestDrive lives
    # in %TEMP%, where managed Windows machines commonly forbid running
    # executables (AppLocker, Software Restriction Policies, NTFS ACLs).
    $script:Work = Join-Path -Path $script:Context.Paths.Output -ChildPath ('test\launcher-{0}' -f [guid]::NewGuid().ToString('N'))
    $script:Module = Join-Path -Path $script:Work -ChildPath 'GitMe'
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

    # A local policy may still refuse to start a freshly compiled, unsigned
    # executable. That says nothing about the launcher, so a developer machine
    # skips these tests with the reason; CI never does.
    $script:BlockedReason = $null
    try {
        $null = Invoke-Launcher -Argument @('-Version')
    }
    catch [System.Management.Automation.ApplicationFailedException] {
        $win32 = $_.Exception.InnerException -as [System.ComponentModel.Win32Exception]
        # 5 = ERROR_ACCESS_DENIED, 1260 = ERROR_ACCESS_DISABLED_BY_POLICY.
        if ($null -eq $win32 -or $win32.NativeErrorCode -notin 5, 1260 -or $env:GITHUB_ACTIONS -eq 'true') {
            throw
        }
        $script:BlockedReason = "this machine does not allow running '$script:Launcher' ($($win32.Message))"
    }
}

AfterAll {
    if ($script:Work -and (Test-Path -LiteralPath $script:Work)) {
        Remove-Item -LiteralPath $script:Work -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Describe 'gitme.exe and bin/gitme.ps1' -Tag 'Build' {
    It 'runs Invoke-Gitme and passes its output and exit code on' {
        if ($script:BlockedReason) { Set-ItResult -Skipped -Because $script:BlockedReason }

        $run = Invoke-Launcher -Argument @('-Version')

        $run.ExitCode | Should -Be 0
        $run.Text | Should -Match ([regex]::Escape("GitMe version $($script:Context.ModuleVersion)"))
    }

    It 'exits with 1 and reports a bad argument on stderr' {
        if ($script:BlockedReason) { Set-ItResult -Skipped -Because $script:BlockedReason }

        $run = Invoke-Launcher -Argument @('-Bogus')

        $run.ExitCode | Should -Be 1
        $run.Text | Should -Match "Unknown parameter '-Bogus'"
    }

    It 'keeps an argument with spaces in one piece' {
        if ($script:BlockedReason) { Set-ItResult -Skipped -Because $script:BlockedReason }

        $target = Join-Path -Path $TestDrive -ChildPath 'folder with spaces'

        $run = Invoke-Launcher -Argument @('-Path', $target, '-WhatIf')

        $run.ExitCode | Should -Be 0
        $run.Text | Should -Match ([regex]::Escape($target))
        Test-Path -LiteralPath $target | Should -BeFalse
    }
}
