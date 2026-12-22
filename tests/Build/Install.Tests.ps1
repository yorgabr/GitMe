BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    $root = Get-GitMeTestRepositoryRoot
    . (Join-Path -Path $root -ChildPath 'build\lib\Build.Helpers.ps1')
    $script:Context = Get-BuildContext -Root $root
    $script:TemplatePath = Join-Path -Path $script:Context.Paths.Templates -ChildPath 'release\install.ps1'

    # A fake release 9.9.9: an archive with a manifest at its root, its
    # SHA256SUMS, and the installer rendered as the Package task renders it.
    $script:ReleaseVersion = '9.9.9'
    $archiveName = "$($script:Context.ModuleName).$($script:ReleaseVersion).zip"
    $module = Join-Path -Path $TestDrive -ChildPath 'module'
    $null = New-Item -ItemType Directory -Path $module -Force
    Set-Content -LiteralPath (Join-Path -Path $module -ChildPath "$($script:Context.ModuleName).psd1") -Value '@{}'

    $script:GoodRelease = Join-Path -Path $TestDrive -ChildPath 'good'
    New-BuildArchive -Source $module -Destination (Join-Path -Path $script:GoodRelease -ChildPath $archiveName)
    Write-BuildChecksumFile -Folder $script:GoodRelease -Context $script:Context

    $script:TamperedRelease = Join-Path -Path $TestDrive -ChildPath 'tampered'
    New-BuildArchive -Source $module -Destination (Join-Path -Path $script:TamperedRelease -ChildPath $archiveName)
    [IO.File]::WriteAllText((Join-Path -Path $script:TamperedRelease -ChildPath 'SHA256SUMS'), (('0' * 64) + "  $archiveName`n"))

    $script:UnlistedRelease = Join-Path -Path $TestDrive -ChildPath 'unlisted'
    New-BuildArchive -Source $module -Destination (Join-Path -Path $script:UnlistedRelease -ChildPath $archiveName)
    [IO.File]::WriteAllText((Join-Path -Path $script:UnlistedRelease -ChildPath 'SHA256SUMS'), (('0' * 64) + "  other.zip`n"))

    $tokens = Get-BuildTemplateToken -Context $script:Context -ArchiveHash ('0' * 64)
    $tokens.VERSION = $script:ReleaseVersion
    $script:Installer = Join-Path -Path $TestDrive -ChildPath 'install.ps1'
    $rendered = Expand-BuildTemplate -Text ([IO.File]::ReadAllText($script:TemplatePath)) -Token $tokens
    [IO.File]::WriteAllText($script:Installer, $rendered, [Text.UTF8Encoding]::new($false))

    $script:Servers = @{
        Good     = Start-GitMeTestFileServer -Root $script:GoodRelease
        Tampered = Start-GitMeTestFileServer -Root $script:TamperedRelease
        Unlisted = Start-GitMeTestFileServer -Root $script:UnlistedRelease
    }
}

AfterAll {
    foreach ($server in $script:Servers.Values) {
        Stop-GitMeMockApi -Server $server
    }
}

Describe 'Release installer (install.ps1)' -Tag 'Build' {
    BeforeEach {
        $script:Modules = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
    }

    It 'is ASCII-only, so it survives irm | iex without a BOM' {
        $bytes = [IO.File]::ReadAllBytes($script:TemplatePath)
        $start = 0
        if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
            $start = 3
        }

        @($bytes[$start..($bytes.Length - 1)] | Where-Object { $_ -gt 0x7F }).Count | Should -Be 0
    }

    It 'is written to out\release without a BOM, unlike other PowerShell output' {
        $output = Join-Path -Path $TestDrive -ChildPath 'out'
        $fakeContext = [pscustomobject]@{
            Settings = $script:Context.Settings
            Paths    = [pscustomobject]@{ Output = $output }
        }

        Write-BuildTextFile -Path (Join-Path -Path $output -ChildPath 'release\install.ps1') -Value 'x' -Context $fakeContext
        Write-BuildTextFile -Path (Join-Path -Path $output -ChildPath 'other.ps1') -Value 'x' -Context $fakeContext

        [IO.File]::ReadAllBytes((Join-Path -Path $output -ChildPath 'release\install.ps1'))[0] | Should -Be ([byte][char]'x')
        [IO.File]::ReadAllBytes((Join-Path -Path $output -ChildPath 'other.ps1'))[0] | Should -Be 0xEF
    }

    It 'installs the verified release into <modules>\GitMe\<version>' {
        & $script:Installer -ReleaseBaseUrl $script:Servers.Good.Url -InstallPath $script:Modules 6>$null

        Test-Path -LiteralPath (Join-Path -Path $script:Modules -ChildPath "GitMe\$($script:ReleaseVersion)\GitMe.psd1") | Should -BeTrue
    }

    It 'installs nothing when the archive does not match SHA256SUMS (P01)' {
        { & $script:Installer -ReleaseBaseUrl $script:Servers.Tampered.Url -InstallPath $script:Modules 6>$null } |
            Should -Throw -ExpectedMessage '*SHA-256 mismatch*Nothing was installed*'

        Test-Path -LiteralPath $script:Modules | Should -BeFalse
    }

    It 'installs nothing when SHA256SUMS does not list the archive (P01)' {
        { & $script:Installer -ReleaseBaseUrl $script:Servers.Unlisted.Url -InstallPath $script:Modules 6>$null } |
            Should -Throw -ExpectedMessage '*lists no hash for*'

        Test-Path -LiteralPath $script:Modules | Should -BeFalse
    }

    It 'rejects a version that is not MAJOR.MINOR.PATCH' {
        { & $script:Installer -Version 'v1' -ReleaseBaseUrl $script:Servers.Good.Url -InstallPath $script:Modules 6>$null } |
            Should -Throw -ExpectedMessage "*'v1' is not a release version*"
    }
}
