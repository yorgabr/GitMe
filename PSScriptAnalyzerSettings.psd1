# Single PSScriptAnalyzer configuration for the whole repository.
# Used by the Format, FormatCheck, Analyze and Security build tasks, and
# picked up automatically by editors that integrate PSScriptAnalyzer.
#
# The compatibility rules pin the target to Windows PowerShell 5.1: any
# syntax, command or .NET type that 5.1 lacks fails the build.
@{
    Severity     = @('Error', 'Warning')

    Rules        = @{
        # --- Formatting (One True Brace Style, 4 spaces) -------------------
        PSPlaceOpenBrace                               = @{
            Enable             = $true
            OnSameLine         = $true
            NewLineAfter       = $true
            IgnoreOneLineBlock = $true
        }
        PSPlaceCloseBrace                              = @{
            Enable             = $true
            NoEmptyLineBefore  = $false
            IgnoreOneLineBlock = $true
        }
        PSUseConsistentWhitespace                      = @{
            Enable                                  = $true
            CheckInnerBrace                         = $true
            CheckOpenBrace                          = $true
            CheckOpenParen                          = $true
            CheckOperator                           = $true
            CheckPipe                               = $true
            CheckPipeForRedundantWhitespace         = $false
            CheckSeparator                          = $true
            CheckParameter                          = $false
            IgnoreAssignmentOperatorInsideHashTable = $true
        }
        PSUseConsistentIndentation                     = @{
            Enable          = $true
            IndentationSize = 4
            Kind            = 'space'
        }
        PSAlignAssignmentStatement                     = @{
            Enable = $false
        }

        # --- Correctness and security --------------------------------------
        PSAvoidUsingCmdletAliases                      = @{
            Enable    = $true
            # Invoke-Build is itself an alias (to Invoke-Build.ps1) and its task
            # DSL is made of aliases by design. Without this list the formatter
            # would replace them with absolute paths into .tools.
            allowlist = @('Invoke-Build', 'task', 'exec', 'assert', 'equals', 'property', 'requires', 'use', 'print', 'remove')
        }
        PSAvoidUsingPlainTextForPassword               = @{ Enable = $true }
        PSAvoidUsingConvertToSecureStringWithPlainText = @{ Enable = $true }
        PSAvoidUsingInvokeExpression                   = @{ Enable = $true }
        PSUseShouldProcessForStateChangingFunctions    = @{ Enable = $true }

        # --- Windows PowerShell 5.1 only -----------------------------------
        PSUseCompatibleSyntax                          = @{
            Enable         = $true
            TargetVersions = @('5.1')
        }
        PSUseCompatibleCommands                        = @{
            Enable         = $true
            TargetProfiles = @('win-48_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework')
        }
        PSUseCompatibleTypes                           = @{
            Enable         = $true
            TargetProfiles = @('win-48_x64_10.0.17763.0_5.1.17763.316_x64_4.0.30319.42000_framework')
        }
    }

    # TODO(B08): replace these global exclusions with targeted
    # [Diagnostics.CodeAnalysis.SuppressMessageAttribute()] where needed.
    ExcludeRules = @(
        'PSUseSingularNouns'
        'PSReviewUnusedParameter'
    )
}
