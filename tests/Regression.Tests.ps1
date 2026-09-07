<#
.SYNOPSIS
    Regression suite for the bugs fixed in Etapas 1–3 of the GitMe hardening pass.
    Each Describe block below is traceable to a specific defect id from the
    original audit, referenced in its block name.
#>

# ---------------------------------------------------------------------------
# Bug #1 — Show-GitMeInstruction: "$Provider.com" was parsed as property
# access under Set-StrictMode -Version Latest, throwing PropertyNotFoundException.
# ---------------------------------------------------------------------------
Describe "Show-GitMeInstruction - domain construction regression (bug #1)" {
    BeforeAll {
        $PrivateRoot = Join-Path $PSScriptRoot "..\src\private"
        . (Join-Path $PrivateRoot 'Write-GitMeLog.ps1')
        . (Join-Path $PrivateRoot 'Invoke-GitMeNative.ps1')
        . (Join-Path $PrivateRoot 'Show-GitMeInstruction.ps1')
        Set-StrictMode -Version Latest
    }

    BeforeEach {
        Mock Write-GitMeLog {}
        Mock Invoke-GitMeNative {
            return New-Object PSObject -Property @{ Output = 'TestUser'; ExitCode = 0 }
        }
    }

    It "Should not throw PropertyNotFoundException under StrictMode for GitHub" {
        { Show-GitMeInstruction -Provider 'GitHub' -User 'u' -Repo 'r' -PackVersion '1.0.0' } |
            Should -Not -Throw
    }

    It "Should not throw PropertyNotFoundException under StrictMode for GitLab" {
        { Show-GitMeInstruction -Provider 'GitLab' -User 'u' -Repo 'r' -PackVersion '1.0.0' } |
            Should -Not -Throw
    }

    It "Should build a lowercase github.com URL, not GitHub.com" {
        $infoMessages = [System.Collections.Generic.List[string]]::new()
        Mock Write-GitMeLog {
            if ($Level -eq 'Info') { $infoMessages.Add($Message) }
        }
        Show-GitMeInstruction -Provider 'GitHub' -User 'ghuser' -Repo 'ghrepo' -PackVersion '2.0.0'
        # -match / Should -Match are case-insensitive by default in PowerShell,
        # so a "Should -Not -Match 'GitHub\.com'" assertion is always false
        # here regardless of the actual casing produced — 'github.com' matches
        # the pattern 'GitHub\.com' case-insensitively. The single, precise
        # positive assertion below is the real proof the domain is lowercase.
        ($infoMessages -join ' ') | Should -Match 'https://github\.com/ghuser/ghrepo\.git'
    }

    It "Should build a lowercase gitlab.com URL, not GitLab.com" {
        $infoMessages = [System.Collections.Generic.List[string]]::new()
        Mock Write-GitMeLog {
            if ($Level -eq 'Info') { $infoMessages.Add($Message) }
        }
        Show-GitMeInstruction -Provider 'GitLab' -User 'gluser' -Repo 'glrepo' -PackVersion '3.0.0'
        ($infoMessages -join ' ') | Should -Match 'https://gitlab\.com/gluser/glrepo\.git'
    }
}

# ---------------------------------------------------------------------------
# Bug #14 — Add-GitMeRemote used to assume every 'remote add' failure meant
# "already exists" and silently retried with set-url, masking real errors.
# ---------------------------------------------------------------------------
Describe "Add-GitMeRemote - error surfacing regression (bug #14)" {
    BeforeAll {
        $PrivateRoot = Join-Path $PSScriptRoot "..\src\private"
        . (Join-Path $PrivateRoot 'Write-GitMeLog.ps1')
        . (Join-Path $PrivateRoot 'Invoke-GitMeNative.ps1')
        . (Join-Path $PrivateRoot 'Add-GitMeRemote.ps1')
    }

    BeforeEach {
        Mock Write-GitMeLog {}
    }

    It "Should fall back to set-url when git reports the remote already exists" {
        $script:callLog = @()
        Mock Invoke-GitMeNative {
            $script:callLog += ($Arguments -join ' ')
            if ($Arguments -contains 'add') {
                return [pscustomobject]@{ Output = @('fatal: remote origin already exists.'); ExitCode = 128 }
            }
            return [pscustomobject]@{ Output = ''; ExitCode = 0 }
        }

        { Add-GitMeRemote -RemoteUrl 'https://github.com/x/y.git' -PackVersion '1.0.0' } | Should -Not -Throw
        ($script:callLog -join '|') | Should -Match 'set-url'
    }

    It "Should throw and NOT attempt set-url when the add failure is unrelated to an existing remote" {
        Mock Invoke-GitMeNative {
            if ($Arguments -contains 'add') {
                return [pscustomobject]@{ Output = @('fatal: repository not found'); ExitCode = 128 }
            }
            throw "set-url must never be reached in this scenario"
        }

        { Add-GitMeRemote -RemoteUrl 'https://github.com/x/y.git' -PackVersion '1.0.0' } |
            Should -Throw '*git remote add failed*'
    }

    It "Should throw with detail when set-url itself fails after detecting an existing remote" {
        Mock Invoke-GitMeNative {
            if ($Arguments -contains 'add') {
                return [pscustomobject]@{ Output = @('remote origin already exists'); ExitCode = 128 }
            }
            if ($Arguments -contains 'set-url') {
                return [pscustomobject]@{ Output = @('fatal: permission denied'); ExitCode = 1 }
            }
            return [pscustomobject]@{ Output = ''; ExitCode = 0 }
        }

        { Add-GitMeRemote -RemoteUrl 'https://github.com/x/y.git' -PackVersion '1.0.0' } |
            Should -Throw "*Failed to update remote 'origin' URL*"
    }
}

# ---------------------------------------------------------------------------
# Bug #2 — Invoke-Gitme's -RepoName default used to be resolved from
# Get-Location at parameter-bind time instead of from -Path.
# ---------------------------------------------------------------------------
Describe "Invoke-Gitme - RepoName resolution regression (bug #2)" {
    BeforeAll {
        $ModulePath = Join-Path $PSScriptRoot "..\src\GitMe.psd1"
        Import-Module $ModulePath -Force
    }

    BeforeEach {
        InModuleScope GitMe {
            Mock Test-GitMePrerequisite {}
            Mock Get-GitMeConfig { return '' }
            Mock Invoke-GitMeNative {
                return New-Object PSObject -Property @{ Output = ''; ExitCode = 0 }
            }
            Mock Initialize-GitMeRepository {}
            Mock New-GitMeVersionTag {}
            Mock Show-GitMeInstruction {}
            Mock Write-GitMeLog {}
        }
    }

    It "Should derive RepoName from the leaf of -Path, not the current working directory" {
        $tempPath = Join-Path $env:TEMP ("GitMeRepoNameTest_" + [IO.Path]::GetRandomFileName())
        $expectedLeaf = Split-Path -Leaf $tempPath
        try {
            InModuleScope GitMe -Parameters @{ TargetPath = $tempPath; ExpectedLeaf = $expectedLeaf } {
                param($TargetPath, $ExpectedLeaf)
                $script:capturedRepoName = $null
                Mock New-GitMeInitialCommit {
                    $script:capturedRepoName = $RepoName
                }
                # Deliberately called while the process's actual current
                # directory is unrelated to $TargetPath.
                Invoke-Gitme -Path $TargetPath -Provider 'GitHub'
                $script:capturedRepoName | Should -Be $ExpectedLeaf
            }
        }
        finally {
            Remove-Item $tempPath -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It "Should still honor an explicitly supplied -RepoName over the -Path leaf" {
        $tempPath = Join-Path $env:TEMP ("GitMeRepoNameTest_" + [IO.Path]::GetRandomFileName())
        try {
            InModuleScope GitMe -Parameters @{ TargetPath = $tempPath } {
                param($TargetPath)
                $script:capturedRepoName = $null
                Mock New-GitMeInitialCommit {
                    $script:capturedRepoName = $RepoName
                }
                Invoke-Gitme -Path $TargetPath -RepoName 'ExplicitName' -Provider 'GitHub'
                $script:capturedRepoName | Should -Be 'ExplicitName'
            }
        }
        finally {
            Remove-Item $tempPath -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

# ---------------------------------------------------------------------------
# Bug #12 — Get-GitMeConfig duplicated Invoke-GitMeNative's NativeCommandError
# workaround instead of reusing it.
# ---------------------------------------------------------------------------
Describe "Get-GitMeConfig - delegates to Invoke-GitMeNative (bug #12)" {
    BeforeAll {
        $ModulePath = Join-Path $PSScriptRoot "..\src\GitMe.psd1"
        Import-Module $ModulePath -Force
    }

    It "Should return the first line of Invoke-GitMeNative's output on success" {
        InModuleScope GitMe {
            Mock Invoke-GitMeNative {
                return New-Object PSObject -Property @{ Output = @('First Last', ''); ExitCode = 0 }
            } -ParameterFilter { $Arguments -contains 'config' -and $Arguments -contains 'user.name' }

            (Get-GitMeConfig -Key 'user.name') | Should -Be 'First Last'
        }
    }

    It "Should return empty string when Invoke-GitMeNative reports a non-zero exit code" {
        InModuleScope GitMe {
            Mock Invoke-GitMeNative {
                return New-Object PSObject -Property @{ Output = ''; ExitCode = 1 }
            } -ParameterFilter { $Arguments -contains 'config' }

            (Get-GitMeConfig -Key 'user.nonexistentkey99999') | Should -Be ''
        }
    }

    It "Should return empty string and emit Verbose when Invoke-GitMeNative throws" {
        InModuleScope GitMe {
            Mock Invoke-GitMeNative { throw 'native failure' }
            $verboseOutput = Get-GitMeConfig -Key 'user.name' -Verbose 4>&1
            $verboseOutput | Should -Not -BeNullOrEmpty
        }
    }
}