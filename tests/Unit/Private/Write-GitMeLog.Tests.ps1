#pester:no-parallel
# Runs sequentially: it redirects [Console]::Out, which is process-wide (R16).
BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

# Characterizes the current console-based logger; R16 moves it to the native
# PowerShell streams and will rewrite these tests.
Describe 'Write-GitMeLog' -Tag 'Unit' {
    AfterEach {
        InModuleScope GitMe { $script:GitMeLogLevel = 'Info' }
    }

    It '<Level> at log level <LogLevel> goes to <Stream> as "<Tag>"' -ForEach @(
        @{ Level = 'Info'; LogLevel = 'Info'; Stream = 'Out'; Tag = '[INFO]' }
        @{ Level = 'Success'; LogLevel = 'Info'; Stream = 'Out'; Tag = '[SUCCESS]' }
        @{ Level = 'Warn'; LogLevel = 'Quiet'; Stream = 'Out'; Tag = '[WARN]' }
        @{ Level = 'Error'; LogLevel = 'Quiet'; Stream = 'Error'; Tag = '[ERROR]' }
        @{ Level = 'Debug'; LogLevel = 'Debug'; Stream = 'Out'; Tag = '[DEBUG]' }
    ) {
        $capture = Invoke-GitMeConsoleCapture -ScriptBlock {
            InModuleScope GitMe -Parameters @{ Level = $Level; LogLevel = $LogLevel } {
                param($Level, $LogLevel)
                $script:GitMeLogLevel = $LogLevel
                Write-GitMeLog -Level $Level -Message 'hello'
            }
        }

        $capture.$Stream | Should -Match ([regex]::Escape($Tag) + '.* hello')
    }

    It '<Level> is silent at log level <LogLevel>' -ForEach @(
        @{ Level = 'Info'; LogLevel = 'Quiet' }
        @{ Level = 'Success'; LogLevel = 'Quiet' }
        @{ Level = 'Debug'; LogLevel = 'Info' }
    ) {
        $capture = Invoke-GitMeConsoleCapture -ScriptBlock {
            InModuleScope GitMe -Parameters @{ Level = $Level; LogLevel = $LogLevel } {
                param($Level, $LogLevel)
                $script:GitMeLogLevel = $LogLevel
                Write-GitMeLog -Level $Level -Message 'hello'
            }
        }

        $capture.Out | Should -BeNullOrEmpty
        $capture.Error | Should -BeNullOrEmpty
    }

    It 'rejects an unknown level' {
        { InModuleScope GitMe { Write-GitMeLog -Level 'Trace' -Message 'x' } } |
            Should -Throw -ErrorId 'ParameterArgumentValidationError*'
    }
}
