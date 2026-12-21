# Build dependencies, pinned to exact versions (single source of truth).
# build/Bootstrap.ps1 vendors each one into .tools/Modules; CI caches that
# folder keyed on this file. Every version below supports Windows
# PowerShell 5.1. Bump a version deliberately and in its own commit.
@{
    'InvokeBuild'                        = '5.14.23'
    'Pester'                             = '6.3.0'
    'PSScriptAnalyzer'                   = '1.25.0'
    'platyPS'                            = '0.14.2'
    'Microsoft.PowerShell.PSResourceGet' = '1.3.1'
}
