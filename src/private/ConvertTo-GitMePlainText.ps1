function ConvertTo-GitMePlainText {
    <#
    .SYNOPSIS
        Safely decodes a SecureString to a plain-text string for a single,
        short-lived use (e.g. building an outbound Authorization header).

    .DESCRIPTION
        Uses the [System.Net.NetworkCredential] idiom instead of manual
        Marshal.SecureStringToGlobalAllocUnicode / ZeroFreeGlobalAllocUnicode
        pairs. The manual pattern leaks unmanaged memory if an exception is
        thrown between the alloc and the free; NetworkCredential handles that
        internally and is the pattern documented by Microsoft for this exact
        conversion.
        Source: https://learn.microsoft.com/en-us/dotnet/api/system.security.securestring
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][securestring]$SecureString
    )
    return [System.Net.NetworkCredential]::new('', $SecureString).Password
}