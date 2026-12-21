BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath '..\..\Helpers\GitMe.TestHelpers.psm1') -Force -Global
    Import-GitMeTestModule
}

Describe 'ConvertTo-GitMePlainText' -Tag 'Unit' {
    It 'decodes a SecureString back to its original text' {
        $secure = ConvertTo-GitMeTestSecureString -Value 'super-secret-token'

        InModuleScope GitMe -Parameters @{ Secure = $secure } {
            param($Secure)
            ConvertTo-GitMePlainText -SecureString $Secure
        } | Should -BeExactly 'super-secret-token'
    }

    It 'returns an empty string for an empty SecureString' {
        $secure = ConvertTo-GitMeTestSecureString -Value ''

        InModuleScope GitMe -Parameters @{ Secure = $secure } {
            param($Secure)
            ConvertTo-GitMePlainText -SecureString $Secure
        } | Should -BeExactly ''
    }
}
