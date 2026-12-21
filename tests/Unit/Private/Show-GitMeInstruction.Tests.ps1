#pester:no-parallel
# Runs sequentially: it redirects [Console]::Out, which is process-wide (R16).
BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

Describe 'Show-GitMeInstruction' -Tag 'Unit' {
    BeforeAll {
        Mock -ModuleName GitMe Write-GitMeLog { $script:Messages.Add($Message) }
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult }
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'Dev Name' } -ParameterFilter {
            ($Arguments -join ' ') -eq 'config user.name'
        }
        Mock -ModuleName GitMe Invoke-GitMeNative { New-GitMeNativeResult -Output 'dev@example.invalid' } -ParameterFilter {
            ($Arguments -join ' ') -eq 'config user.email'
        }
    }

    BeforeEach {
        $script:Messages = [System.Collections.Generic.List[string]]::new()
    }

    It 'prints a lowercase https://<Domain> URL for <Provider> (StrictMode-safe)' -ForEach @(
        @{ Provider = 'GitHub'; Domain = 'github.com' }
        @{ Provider = 'GitLab'; Domain = 'gitlab.com' }
    ) {
        $capture = Invoke-GitMeConsoleCapture -ScriptBlock {
            InModuleScope GitMe -Parameters @{ Provider = $Provider } {
                param($Provider)
                Show-GitMeInstruction -Provider $Provider -User 'user' -Repo 'repo' -PackVersion '2.0.0'
            }
        }

        $capture.Exception | Should -BeNullOrEmpty
        # -ccontains: the domain must be lowercase.
        $script:Messages -ccontains "  git remote add origin https://$Domain/user/repo.git" | Should -BeTrue
    }

    It 'prints the given path as the remote for Local' {
        $null = Invoke-GitMeConsoleCapture -ScriptBlock {
            InModuleScope GitMe {
                Show-GitMeInstruction -Provider 'Local' -User 'user' -Repo 'repo' -PackVersion '1.0.0' -RemoteUrl '\\nas\git'
            }
        }

        $script:Messages | Should -Contain "  git remote add origin '\\nas\git'"
    }

    It 'prints the push commands and the active identity' {
        $null = Invoke-GitMeConsoleCapture -ScriptBlock {
            InModuleScope GitMe { Show-GitMeInstruction -Provider 'GitHub' -User 'user' -Repo 'repo' -PackVersion '1.4.0' }
        }

        $script:Messages | Should -Contain '  git push -u origin main'
        $script:Messages | Should -Contain '  git push origin v1.4.0'
        $script:Messages | Should -Contain 'Active git identity: Dev Name <dev@example.invalid>'
    }
}
