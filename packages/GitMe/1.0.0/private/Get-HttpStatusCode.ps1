function Get-HttpStatusCode {
    <#
    .SYNOPSIS
        Extracts the HTTP status code from a caught ErrorRecord.
        Compatible with both Windows PowerShell 5.1 and PowerShell 7+.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)]
        [System.Management.Automation.ErrorRecord]$ErrorRecord
    )

    $exception = $ErrorRecord.Exception
    if ($null -eq $exception) {
        return 0
    }

    $response = $null
    try { $response = $exception.Response } catch { $response = $null }

    if ($null -ne $response) {
        $statusCode = $null
        try { $statusCode = $response.StatusCode } catch { $statusCode = $null }

        if ($null -ne $statusCode) {
            if ($statusCode -is [System.Net.HttpStatusCode]) {
                return [int]$statusCode
            }
            if ($statusCode -is [int]) {
                return $statusCode
            }
            $asInt = $statusCode -as [int]
            if ($null -ne $asInt) { return $asInt }
        }
    }

    $inner = $null
    try { $inner = $exception.InnerException } catch { $inner = $null }

    if ($null -ne $inner) {
        $innerResponse = $null
        try { $innerResponse = $inner.Response } catch { $innerResponse = $null }

        if ($null -ne $innerResponse) {
            $statusCode = $null
            try { $statusCode = $innerResponse.StatusCode } catch { $statusCode = $null }

            if ($null -ne $statusCode) {
                if ($statusCode -is [System.Net.HttpStatusCode]) { return [int]$statusCode }
                if ($statusCode -is [int]) { return $statusCode }
                $asInt = $statusCode -as [int]
                if ($null -ne $asInt) { return $asInt }
            }
        }
    }

    return 0
}