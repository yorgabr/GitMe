BeforeAll {
    $PrivateRoot = Join-Path $PSScriptRoot "..\src\private"
    . (Join-Path $PrivateRoot 'Write-GitMeLog.ps1')
    . (Join-Path $PrivateRoot 'Invoke-GitMeNative.ps1')
    . (Join-Path $PrivateRoot 'New-LocalRepository.ps1')
}

Describe "New-LocalRepository - CloneUrl construction (bug #18 test-quality fix)" {
    BeforeEach {
        Mock Write-GitMeLog {}
    }

    It "Should return a file:/// URL built from a real resolved local-drive path" {
        $tempRemote = Join-Path $env:TEMP ("GitMeLocalDriveReal_" + [IO.Path]::GetRandomFileName())
        try {
            $result = New-LocalRepository -RemotePath $tempRemote -RepoName 'drivetest'

            $bareRepoPath = Join-Path $tempRemote 'drivetest.git'
            Test-Path (Join-Path $bareRepoPath 'HEAD') | Should -Be $true
            $result.CloneUrl | Should -Match '^file:///'
            $result.CloneUrl | Should -Match 'drivetest\.git'
            $result.HtmlUrl  | Should -Be $bareRepoPath
        }
        finally {
            Remove-Item $tempRemote -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It "Should be idempotent and report an already-existing bare repository on a second call" {
        $tempRemote = Join-Path $env:TEMP ("GitMeLocalDriveIdem_" + [IO.Path]::GetRandomFileName())
        try {
            $null = New-LocalRepository -RemotePath $tempRemote -RepoName 'idemrepo'

            $infoMessages = [System.Collections.Generic.List[string]]::new()
            Mock Write-GitMeLog {
                if ($Level -eq 'Info') { $infoMessages.Add($Message) }
            }
            $result = New-LocalRepository -RemotePath $tempRemote -RepoName 'idemrepo'

            ($infoMessages -join ' ') | Should -Match 'already exists'
            $result.CloneUrl | Should -Match '^file:///'
        }
        finally {
            Remove-Item $tempRemote -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It "Should return a raw UNC-style CloneUrl (no file:/// prefix) for a path rooted with a literal backslash" {
        # A real UNC share is not available in CI, so only the filesystem
        # calls New-LocalRepository actually makes are mocked, scoped
        # precisely to the paths under test — unlike the previous version of
        # this test, which mocked Test-Path unconditionally to $true and
        # therefore never exercised the real '-match ^\\' branch logic.
        $uncPath = '\\fake-nas\git'
        Mock Test-Path { return $true } -ParameterFilter { $Path -eq $uncPath }
        Mock Test-Path { return $true } -ParameterFilter { $Path -match 'HEAD$' }
        Mock Invoke-GitMeNative { return [pscustomobject]@{ Output = ''; ExitCode = 0 } }

        $result = New-LocalRepository -RemotePath $uncPath -RepoName 'uncrepo'

        $result.CloneUrl | Should -Not -Match '^file:///'
        $result.CloneUrl | Should -Match '^\\\\fake-nas\\git\\uncrepo\.git$'
    }

    It "Should throw and log Error when New-Item for the remote directory fails" {
        $tempRemote = Join-Path $env:TEMP ("GitMeLocalFail_" + [IO.Path]::GetRandomFileName())
        if (Test-Path $tempRemote) { Remove-Item $tempRemote -Recurse -Force }

        $errorMessages = [System.Collections.Generic.List[string]]::new()
        Mock Write-GitMeLog {
            if ($Level -eq 'Error') { $errorMessages.Add($Message) }
        }
        Mock New-Item {
            throw 'Simulated filesystem error'
        } -ParameterFilter { $ItemType -eq 'Directory' -and $Path -eq $tempRemote }

        { New-LocalRepository -RemotePath $tempRemote -RepoName 'myrepo' } | Should -Throw
        ($errorMessages -join ' ') | Should -Match 'Failed to create remote directory'
    }
}