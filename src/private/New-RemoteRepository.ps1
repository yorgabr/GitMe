function New-RemoteRepository {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('GitHub', 'GitLab')]
        [string]$Provider,
        [Parameter(Mandatory)][string]$Owner,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Token,
        [bool]$IsPrivate = $false,
        [string]$ApiBaseUrl
    )

    # SupportsShouldProcess lets callers use -WhatIf/-Confirm to preview or
    # gate the remote creation before any network call is made.
    if (-not $PSCmdlet.ShouldProcess("$Provider/$Owner/$Name", 'Create remote repository')) { return }

    # Windows PowerShell 5.1 can send a string body as ISO-8859-1, which
    # corrupts names such as 'Instalação'. Send UTF-8 bytes and say so.
    $jsonContentType = 'application/json; charset=utf-8'

    if ($Provider -eq 'GitHub') {
        $apiUrl = if ($ApiBaseUrl) { $ApiBaseUrl.TrimEnd('/') } else { 'https://api.github.com' }
        $visibility = if ($IsPrivate) { 'private' } else { 'public' }
        Write-GitMeLog -Level Info -Message "Creating $visibility GitHub repository '$Name'..."

        # Default endpoint assumes creating under the authenticated user's
        # personal account. We probe /user to find out who the token
        # actually belongs to, since GitHub uses a different endpoint
        # (orgs/{org}/repos) when -Owner names an organization instead.
        $uri = "$apiUrl/user/repos"
        try {
            $me = Invoke-RestMethod -Uri "$apiUrl/user" -Headers @{ Authorization = "Bearer $Token" } -ErrorAction Stop
            if ($Owner -ne $me.login) { $uri = "$apiUrl/orgs/$Owner/repos" }
        }
        catch {
            # Non-fatal: if identity lookup fails (bad token, network hiccup,
            # etc.) we fall back to the personal-account endpoint rather than
            # aborting the whole operation here — the real create call below
            # will surface any auth problem properly.
            Write-GitMeLog -Level Warn -Message "Could not verify GitHub identity; assuming personal account. ($_)"
        }

        $headers = @{
            Authorization  = "Bearer $Token"
            Accept         = 'application/vnd.github.v3+json'
        }
        $body = @{
            name        = $Name
            private     = [bool]$IsPrivate
            auto_init   = $false
            description = "Repository created by GitMe"
        } | ConvertTo-Json

        try {
            $response = Invoke-RestMethod -Uri $uri -Method Post -Headers $headers -Body ([System.Text.Encoding]::UTF8.GetBytes($body)) -ContentType $jsonContentType -ErrorAction Stop
            Write-GitMeLog -Level Success -Message "Repository created at $($response.html_url)"
            return [pscustomobject]@{
                CloneUrl = $response.clone_url
                HtmlUrl  = $response.html_url
                Provider = 'GitHub'
            }
        }
        catch {
            # FIX: capture the catch's $_ into $errRecord BEFORE entering the
            # switch. Inside a `switch` statement, PowerShell rebinds $_ to
            # the item currently being evaluated (here, $code) within each
            # branch scriptblock. That means the old
            # "$_.Exception.Message" in the `default` branch was no longer
            # pointing at the ErrorRecord from the catch — it was pointing
            # at $code (an int, or $null), which has no .Exception property.
            # Under Set-StrictMode -Version Latest (enabled module-wide),
            # accessing a missing property throws PropertyNotFoundException:
            # "The property 'Exception' cannot be found on this object."
            # Assigning to a dedicated variable sidesteps the $_ shadowing.
            $errRecord = $_
            $code = Get-HttpStatusCode -ErrorRecord $errRecord
            $detail = switch ($code) {
                422 { "Repository '$Name' already exists or name is invalid." }
                401 { "Authentication failed — verify the token has 'repo' scope." }
                403 { "Permission denied — token lacks repository creation rights." }
                404 { "Not found — page '${uri}' could not be found." }
                default { "GitHub API error (${code}): $($errRecord.Exception.Message)" }
            }
            Write-GitMeLog -Level Error -Message $detail
            throw
        }
    }
    elseif ($Provider -eq 'GitLab') {
        $apiUrl = if ($ApiBaseUrl) { $ApiBaseUrl.TrimEnd('/') } else { 'https://gitlab.com/api/v4' }
        $visibilityLevel = if ($IsPrivate) { 'private' } else { 'public' }
        Write-GitMeLog -Level Info -Message "Creating $visibilityLevel GitLab project '$Name'..."

        # GitLab authenticates via a PRIVATE-TOKEN header rather than
        # Authorization: Bearer, and has no separate personal-vs-org
        # endpoint distinction for project creation the way GitHub does —
        # namespace resolution happens server-side from -Owner/-Name.
        $headers = @{
            'PRIVATE-TOKEN' = $Token
        }
        $body = @{
            name                   = $Name
            visibility             = $visibilityLevel
            initialize_with_readme = $false
        } | ConvertTo-Json

        $uri = "$apiUrl/projects"
        try {
            $response = Invoke-RestMethod -Uri $uri -Method Post -Headers $headers -Body ([System.Text.Encoding]::UTF8.GetBytes($body)) -ContentType $jsonContentType -ErrorAction Stop
            Write-GitMeLog -Level Success -Message "Project created at $($response.web_url)"
            return [pscustomobject]@{
                CloneUrl = $response.http_url_to_repo
                HtmlUrl  = $response.web_url
                Provider = 'GitLab'
            }
        }
        catch {
            # FIX: same $_-shadowing bug as the GitHub branch above — $_
            # inside the `switch` no longer refers to the catch's
            # ErrorRecord. Capture it in $errRecord first so the `default`
            # branch reads the actual exception instead of $code.
            $errRecord = $_
            $code = Get-HttpStatusCode -ErrorRecord $errRecord
            $detail = switch ($code) {
                400 { "Project '$Name' already exists or path is invalid." }
                401 { "Authentication failed — verify your GitLab personal access token." }
                403 { "Permission denied — token lacks project creation rights." }
                404 { "Not found — page '${uri}' could not be found." }
                default { "GitLab API error (${code}): $($errRecord.Exception.Message)" }
            }
            Write-GitMeLog -Level Error -Message $detail
            throw
        }
    }
}