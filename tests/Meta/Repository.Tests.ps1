BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\Helpers\GitMe.TestHelpers.psm1') -Force -Global

    $script:Root = Get-GitMeTestRepositoryRoot
    $settings = Import-PowerShellDataFile -Path (Join-Path -Path $script:Root -ChildPath 'build\build.settings.psd1')
    $script:BomExtensions = @($settings.Encoding.BomExtensions)
    $script:BinaryExtensions = @('.zip', '.nupkg', '.png', '.jpg', '.gif', '.ico', '.exe', '.dll', '.pdf')

    # Tracked files only: build output and vendored tools are not ours.
    $script:TrackedFiles = @(
        (Invoke-GitMeTestGit -Repository $script:Root -Arguments @('ls-files')) -split "`n" |
            Where-Object { $_ } |
            ForEach-Object { Join-Path -Path $script:Root -ChildPath ($_ -replace '/', '\') }
    )

    function Test-Bom {
        param([Parameter(Mandatory)][string]$Path)

        $stream = [System.IO.File]::OpenRead($Path)
        try {
            $buffer = New-Object -TypeName byte[] -ArgumentList 3
            $read = $stream.Read($buffer, 0, 3)
            $read -eq 3 -and $buffer[0] -eq 0xEF -and $buffer[1] -eq 0xBB -and $buffer[2] -eq 0xBF
        }
        finally {
            $stream.Dispose()
        }
    }
}

# Encoding policy (.editorconfig, build.settings.psd1 Encoding.BomExtensions):
# UTF-8 with BOM for Windows PowerShell 5.1 files, UTF-8 without BOM for
# everything else.
Describe 'File encoding' -Tag 'Meta' {
    It 'finds the tracked files' {
        $script:TrackedFiles.Count | Should -BeGreaterThan 0
    }

    It 'writes every PowerShell file as UTF-8 with BOM' {
        $missing = @(
            $script:TrackedFiles |
                Where-Object { [System.IO.Path]::GetExtension($_) -in $script:BomExtensions } |
                Where-Object { -not (Test-Bom -Path $_) }
        )

        $missing | Should -BeNullOrEmpty -Because 'Windows PowerShell 5.1 reads BOM-less files in the ANSI code page'
    }

    It 'writes every other text file as UTF-8 without BOM' {
        $extra = @(
            $script:TrackedFiles |
                Where-Object { [System.IO.Path]::GetExtension($_) -notin ($script:BomExtensions + $script:BinaryExtensions) } |
                Where-Object { Test-Bom -Path $_ }
        )

        $extra | Should -BeNullOrEmpty -Because 'a BOM breaks shebangs, YAML and JSON consumers'
    }
}
