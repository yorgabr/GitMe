BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule

    function ConvertFrom-TestCommandLine {
        param([string[]]$Argument)
        InModuleScope GitMe -Parameters @{ Argument = $Argument } {
            param($Argument)
            ConvertFrom-GitMeCommandLine -Argument $Argument
        }
    }
}

Describe 'ConvertFrom-GitMeCommandLine' -Tag 'Unit' {
    It 'returns an empty table for no arguments' {
        (ConvertFrom-TestCommandLine -Argument @()).Count | Should -Be 0
    }

    It 'pairs each -Name with the value after it and sets switches' {
        $result = ConvertFrom-TestCommandLine -Argument @('-Provider', 'GitLab', '-CreateRemote', '-RepoName', 'demo')

        $result.Provider | Should -BeExactly 'GitLab'
        $result.CreateRemote | Should -BeTrue
        $result.RepoName | Should -BeExactly 'demo'
        $result.Count | Should -Be 3
    }

    It 'takes -Name:value and -Switch:false' {
        $result = ConvertFrom-TestCommandLine -Argument @('-Path:C:\work\demo', '-Force:false', '-Private:true')

        $result.Path | Should -BeExactly 'C:\work\demo'
        $result.Force | Should -BeFalse
        $result.Private | Should -BeTrue
    }

    It 'matches names case-insensitively and by unique prefix' {
        $result = ConvertFrom-TestCommandLine -Argument @('-provider', 'Local', '-RemoteP', '\\nas\git')

        $result.Provider | Should -BeExactly 'Local'
        $result.RemotePath | Should -BeExactly '\\nas\git'
    }

    It 'takes the next argument as the value even when it starts with a dash' {
        (ConvertFrom-TestCommandLine -Argument @('-RepoName', '-odd-name')).RepoName | Should -BeExactly '-odd-name'
    }

    It 'throws for <Case>' -ForEach @(
        @{ Case = 'a bare value'; Arguments = @('demo'); Message = "*Unexpected argument 'demo'*" }
        @{ Case = 'an unknown name'; Arguments = @('-Nope'); Message = "*Unknown parameter '-Nope'*" }
        @{ Case = 'an ambiguous prefix'; Arguments = @('-P', 'x'); Message = "*Ambiguous parameter '-P'*-Path*-Provider*" }
        @{ Case = 'a missing value'; Arguments = @('-RepoName'); Message = "*Parameter '-RepoName' needs a value*" }
        @{ Case = 'a SecureString parameter'; Arguments = @('-TokenSecure', 'x'); Message = '*-TokenSecure cannot be given on the command line*' }
    ) {
        { ConvertFrom-TestCommandLine -Argument $Arguments } | Should -Throw -ExpectedMessage $Message
    }
}
