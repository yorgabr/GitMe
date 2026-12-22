BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    . (Join-Path -Path (Get-GitMeTestRepositoryRoot) -ChildPath 'build\lib\Build.Helpers.ps1')
    Add-Type -AssemblyName 'System.IO.Compression', 'System.IO.Compression.FileSystem'

    function Get-ArchiveEntry {
        param([Parameter(Mandatory)][string]$Path)
        $archive = [System.IO.Compression.ZipFile]::OpenRead($Path)
        try {
            @($archive.Entries | ForEach-Object { $_.FullName } | Sort-Object)
        }
        finally {
            $archive.Dispose()
        }
    }
}

# One layout for every channel (P02): the module's files at the archive
# root, entries with forward slashes.
Describe 'Release archive' -Tag 'Build' {
    BeforeEach {
        # <guid>\GitMe holds the module; the archive goes to another folder.
        $script:Parent = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $script:Module = Join-Path -Path $script:Parent -ChildPath 'GitMe'
        $null = New-Item -ItemType Directory -Path (Join-Path -Path $script:Module -ChildPath 'private') -Force
        Set-Content -LiteralPath (Join-Path -Path $script:Module -ChildPath 'GitMe.psd1') -Value '@{}'
        Set-Content -LiteralPath (Join-Path -Path $script:Module -ChildPath 'private\Helper.ps1') -Value '# x'
        $script:Archive = Join-Path -Path $TestDrive -ChildPath "$([guid]::NewGuid().ToString('N'))\GitMe.zip"
    }

    It 'puts the module files at the root, with forward slashes' {
        New-BuildArchive -Source $script:Module -Destination $script:Archive

        Get-ArchiveEntry -Path $script:Archive | Should -Be @('GitMe.psd1', 'private/Helper.ps1')
    }

    It 'passes its own layout check' {
        New-BuildArchive -Source $script:Module -Destination $script:Archive

        Get-BuildArchiveProblem -Path $script:Archive -ModuleName 'GitMe' | Should -BeNullOrEmpty
    }

    It 'flags a missing required entry' {
        New-BuildArchive -Source $script:Module -Destination $script:Archive

        Get-BuildArchiveProblem -Path $script:Archive -ModuleName 'GitMe' -RequiredEntry @('gitme.exe', 'private/Helper.ps1') |
            Should -Be @('gitme.exe is missing')
    }

    It 'flags an archive whose files sit inside a GitMe folder' {
        New-BuildArchive -Source $script:Parent -Destination $script:Archive

        Get-BuildArchiveProblem -Path $script:Archive -ModuleName 'GitMe' | Should -Contain 'GitMe.psd1 is not at the archive root'
    }

    It 'replaces an existing archive' {
        New-BuildArchive -Source $script:Module -Destination $script:Archive
        Remove-Item -LiteralPath (Join-Path -Path $script:Module -ChildPath 'private\Helper.ps1')

        New-BuildArchive -Source $script:Module -Destination $script:Archive

        Get-ArchiveEntry -Path $script:Archive | Should -Be @('GitMe.psd1')
    }
}

Describe 'Write-BuildChecksumFile' -Tag 'Build' {
    It 'lists every asset as "<lowercase sha256>  <name>", sorted, and skips itself' {
        $folder = Join-Path -Path $TestDrive -ChildPath 'release'
        $null = New-Item -ItemType Directory -Path $folder -Force
        [IO.File]::WriteAllText((Join-Path -Path $folder -ChildPath 'b.zip'), 'b')
        [IO.File]::WriteAllText((Join-Path -Path $folder -ChildPath 'a.ps1'), 'a')
        $context = Get-BuildContext -Root (Get-GitMeTestRepositoryRoot)

        Write-BuildChecksumFile -Folder $folder -Context $context
        Write-BuildChecksumFile -Folder $folder -Context $context

        $text = [IO.File]::ReadAllText((Join-Path -Path $folder -ChildPath 'SHA256SUMS'))
        # SHA-256 of 'a' and of 'b'.
        $text | Should -BeExactly ("ca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb  a.ps1`n" +
            "3e23e8160039594a33894f6564e1b1348bbd7a0088d42c4acb73eeaed59c009d  b.zip`n")
    }
}
