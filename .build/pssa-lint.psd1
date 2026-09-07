@{
    Rules = @{
        PSAvoidUsingCmdletAliases                      = @{ Enable = $true }
        PSAvoidUsingPlainTextForPassword               = @{ Enable = $true }
        PSAvoidUsingConvertToSecureStringWithPlainText = @{ Enable = $true }
        PSAvoidUsingInvokeExpression                   = @{ Enable = $true }
        PSUseShouldProcessForStateChangingFunctions    = @{ Enable = $true }
    }
    ExcludeRules = @(
        'PSUseSingularNouns'
        'PSReviewUnusedParameter'
    )
}