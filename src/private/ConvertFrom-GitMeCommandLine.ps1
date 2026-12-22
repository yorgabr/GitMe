function ConvertFrom-GitMeCommandLine {
    <#
    .SYNOPSIS
        Turns raw command-line arguments into a hashtable to splat onto a command.

    .DESCRIPTION
        Used by bin/gitme.ps1, the entry point of gitme.exe, so the
        parameters of Invoke-Gitme stay the single definition of the
        command line. The rules follow PowerShell's own:
        - '-Name value', or '-Name:value' for any parameter;
        - '-Switch' sets a switch, '-Switch:false' (or $false, 0) clears it;
        - names are case-insensitive, and a unique prefix is enough (-Prov).
        Anything else, such as a bare value, an unknown or ambiguous name, or
        a missing value, throws. SecureString parameters are refused: a
        secret cannot be typed as plain text on a command line and stay
        secret.

    .PARAMETER Argument
        Arguments as the process received them.

    .PARAMETER CommandName
        Command whose parameters define what is accepted.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [AllowEmptyCollection()]
        [string[]]$Argument = @(),

        [string]$CommandName = 'Invoke-Gitme'
    )

    $parameters = @((Get-Command -Name $CommandName).Parameters.Values)
    $result = @{}
    $index = 0
    while ($index -lt $Argument.Count) {
        $token = $Argument[$index]
        $index++

        $match = [regex]::Match($token, '^-(?<name>[A-Za-z][A-Za-z0-9]*)(?<inline>:(?<value>.*))?$')
        if (-not $match.Success) {
            throw "Unexpected argument '$token': values must follow a -Parameter name."
        }
        $name = $match.Groups['name'].Value
        $hasInline = $match.Groups['inline'].Success
        $inline = $match.Groups['value'].Value

        $found = @($parameters | Where-Object { $_.Name -eq $name -or $_.Aliases -contains $name })
        if ($found.Count -eq 0) {
            $found = @($parameters | Where-Object { $_.Name -like "$name*" })
        }
        if ($found.Count -eq 0) {
            throw "Unknown parameter '-$name'."
        }
        if ($found.Count -gt 1) {
            throw "Ambiguous parameter '-$name': it could be $((($found | ForEach-Object { "-$($_.Name)" }) | Sort-Object) -join ', ')."
        }
        $parameter = $found[0]

        if ($parameter.ParameterType -eq [System.Management.Automation.SwitchParameter]) {
            $result[$parameter.Name] = -not ($hasInline -and @('false', '$false', '0') -contains $inline)
            continue
        }
        if ($parameter.ParameterType -eq [securestring]) {
            throw "-$($parameter.Name) cannot be given on the command line; run Invoke-Gitme from PowerShell instead."
        }

        if ($hasInline) {
            $result[$parameter.Name] = $inline
            continue
        }
        if ($index -ge $Argument.Count) {
            throw "Parameter '-$($parameter.Name)' needs a value."
        }
        $result[$parameter.Name] = $Argument[$index]
        $index++
    }
    $result
}
