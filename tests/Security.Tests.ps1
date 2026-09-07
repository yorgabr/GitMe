<#
.SYNOPSIS
    Covers the Etapa 2 security hardening: ConvertTo-GitMePlainText and
    Invoke-Gitme's -TokenSecure parameter.
#>
BeforeAll {
    $ModulePath = Join-Path $PSScriptRoot "..\src\GitMe.psd1"
    Get-Module -Name GitMe -All | Remove-Module -Force -ErrorAction SilentlyContinue
    Import-Module $ModulePath -Force
}

Describe "ConvertTo-GitMePlainText" {
    It "Should decode a SecureString back to its original plain-text value" {
        InModuleScope GitMe {
            $secure = ConvertTo-SecureString -String 'super-secret-token' -AsPlainText -Force
            (ConvertTo-GitMePlainText -SecureString $secure) | Should -Be 'super-secret-token'
        }
    }

    It "Should handle an empty SecureString without throwing" {
        InModuleScope GitMe {
            # ConvertTo-SecureString -AsPlainText valida -String com
            # ValidateNotNullOrEmpty e rejeita '' antes mesmo de chegar a
            # ConvertTo-GitMePlainText. Para obter uma SecureString
            # genuinamente vazia (Length 0), instancia-se o tipo diretamente.
            # Fonte: https://learn.microsoft.com/en-us/dotnet/api/system.security.securestring
            $secure = [System.Security.SecureString]::new()
            { ConvertTo-GitMePlainText -SecureString $secure } | Should -Not -Throw
            (ConvertTo-GitMePlainText -SecureString $secure) | Should -Be ''
        }
    }
}

Describe "Invoke-Gitme - TokenSecure resolution" {
    BeforeEach {
        InModuleScope GitMe {
            Mock Test-GitMePrerequisite {}
            Mock Get-GitMeConfig { return 'user' }
            Mock Invoke-GitMeNative {
                return New-Object PSObject -Property @{ Output = ''; ExitCode = 0 }
            }
            Mock Initialize-GitMeRepository {}
            Mock New-GitMeInitialCommit {}
            Mock New-GitMeVersionTag {}
            Mock Add-GitMeRemote {}
            Mock Write-GitMeLog {}
        }
    }

    It "Should pass the decoded value of -TokenSecure to New-RemoteRepository" {
        InModuleScope GitMe {
            $script:capturedToken = $null
            Mock New-RemoteRepository {
                $script:capturedToken = $Token
                return [pscustomobject]@{ CloneUrl = 'https://github.com/x/y.git'; HtmlUrl = ''; Provider = 'GitHub' }
            }

            $secure = ConvertTo-SecureString -String 'secure-pat-123' -AsPlainText -Force
            Invoke-Gitme -RepoName 'SecTest' -Provider 'GitHub' -CreateRemote -TokenSecure $secure

            $script:capturedToken | Should -Be 'secure-pat-123'
        }
    }

    It "Should prefer -TokenSecure over -Token when both are supplied" {
        InModuleScope GitMe {
            $script:capturedToken = $null
            Mock New-RemoteRepository {
                $script:capturedToken = $Token
                return [pscustomobject]@{ CloneUrl = 'https://github.com/x/y.git'; HtmlUrl = ''; Provider = 'GitHub' }
            }

            $secure = ConvertTo-SecureString -String 'secure-wins' -AsPlainText -Force
            Invoke-Gitme -RepoName 'SecTest2' -Provider 'GitHub' -CreateRemote -Token 'plaintext-loses' -TokenSecure $secure

            $script:capturedToken | Should -Be 'secure-wins'
        }
    }

    It "Should still accept legacy plain-text -Token when -TokenSecure is not supplied" {
        InModuleScope GitMe {
            $script:capturedToken = $null
            Mock New-RemoteRepository {
                $script:capturedToken = $Token
                return [pscustomobject]@{ CloneUrl = 'https://gitlab.com/x/y.git'; HtmlUrl = ''; Provider = 'GitLab' }
            }

            Invoke-Gitme -RepoName 'SecTest3' -Provider 'GitLab' -CreateRemote -Token 'legacy-plain-token'

            $script:capturedToken | Should -Be 'legacy-plain-token'
        }
    }

    It "Should throw when neither -Token nor -TokenSecure is supplied for GitHub -CreateRemote" {
        InModuleScope GitMe {
            { Invoke-Gitme -RepoName 'SecTest4' -Provider 'GitHub' -CreateRemote } |
                Should -Throw '*Token or -TokenSecure is required for GitHub*'
        }
    }
}