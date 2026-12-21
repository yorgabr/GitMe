BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

Describe 'Get-HttpStatusCode' -Tag 'Unit' {
    It 'returns <Expected> for a <Kind> status code on the <Where> exception' -ForEach @(
        @{ Kind = 'HttpStatusCode'; Where = 'outer'; Value = [System.Net.HttpStatusCode]::Conflict; Inner = $false; Expected = 409 }
        @{ Kind = 'int'; Where = 'outer'; Value = 403; Inner = $false; Expected = 403 }
        @{ Kind = 'numeric string'; Where = 'outer'; Value = '409'; Inner = $false; Expected = 409 }
        @{ Kind = 'HttpStatusCode'; Where = 'inner'; Value = [System.Net.HttpStatusCode]::NotFound; Inner = $true; Expected = 404 }
        @{ Kind = 'int'; Where = 'inner'; Value = 401; Inner = $true; Expected = 401 }
        @{ Kind = 'numeric string'; Where = 'inner'; Value = '500'; Inner = $true; Expected = 500 }
        @{ Kind = 'non-numeric string'; Where = 'outer'; Value = 'teapot'; Inner = $false; Expected = 0 }
    ) {
        $record = New-GitMeHttpErrorRecord -StatusCode $Value -OnInnerException:$Inner

        InModuleScope GitMe -Parameters @{ Record = $record } {
            param($Record)
            Get-HttpStatusCode -ErrorRecord $Record
        } | Should -Be $Expected
    }

    It 'returns 0 when the exception carries no response' {
        $record = [System.Management.Automation.ErrorRecord]::new(
            [System.Net.WebException]::new('no response'),
            'NoResponse',
            [System.Management.Automation.ErrorCategory]::ConnectionError,
            $null
        )

        InModuleScope GitMe -Parameters @{ Record = $record } {
            param($Record)
            Get-HttpStatusCode -ErrorRecord $Record
        } | Should -Be 0
    }
}
