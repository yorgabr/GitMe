<#
.SYNOPSIS
    Shared helpers for the GitMe Pester suites.

.DESCRIPTION
    Every test file imports this module once (BeforeAll) and then calls
    Import-GitMeTestModule, so all suites load GitMe the same way: from the
    source manifest, exactly once, with no dot-sourced duplicates of the
    private functions.
#>
Set-StrictMode -Version Latest

$script:RepositoryRoot = (Resolve-Path -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath '..\..')).Path

function Get-GitMeTestRepositoryRoot {
    <#
    .SYNOPSIS
        Returns the absolute path of the GitMe repository under test.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    $script:RepositoryRoot
}

function Import-GitMeTestModule {
    <#
    .SYNOPSIS
        Removes every loaded copy of GitMe and imports the source manifest globally.

    .DESCRIPTION
        An installed copy of GitMe would otherwise coexist with the source
        copy, and InModuleScope refuses to choose between two modules with
        the same name.
    #>
    [CmdletBinding()]
    param()

    Get-Module -Name 'GitMe' -All | Remove-Module -Force -ErrorAction SilentlyContinue
    $manifest = Join-Path -Path $script:RepositoryRoot -ChildPath 'src\GitMe.psd1'
    Import-Module -Name $manifest -Force -Global -ErrorAction Stop
}

function New-GitMeNativeResult {
    <#
    .SYNOPSIS
        Builds the object Invoke-GitMeNative returns, for use in mocks.

    .PARAMETER Output
        Lines git printed (stdout and stderr merged).

    .PARAMETER ExitCode
        Exit code git returned.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates in-memory test data only.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [object]$Output = '',

        [int]$ExitCode = 0
    )

    [pscustomobject]@{ Output = $Output; ExitCode = $ExitCode }
}

function New-GitMeHttpErrorRecord {
    <#
    .SYNOPSIS
        Builds an ErrorRecord shaped like the ones Invoke-RestMethod throws on HTTP errors.

    .DESCRIPTION
        The exception carries a Response note property with a StatusCode,
        because System.Net.WebException.Response is read-only in Windows
        PowerShell 5.1.

    .PARAMETER StatusCode
        Value of Response.StatusCode: an int, an [System.Net.HttpStatusCode]
        or a string.

    .PARAMETER OnInnerException
        Attach the response to an inner exception instead of the outer one.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates in-memory test data only.')]
    [CmdletBinding()]
    [OutputType([System.Management.Automation.ErrorRecord])]
    param(
        [Parameter(Mandatory)]
        [object]$StatusCode,

        [switch]$OnInnerException
    )

    $carrier = [System.Exception]::new("HTTP $StatusCode")
    $carrier | Add-Member -MemberType NoteProperty -Name 'Response' -Value ([pscustomobject]@{ StatusCode = $StatusCode }) -Force
    $exception = $carrier
    if ($OnInnerException) {
        $exception = [System.Exception]::new('Request failed', $carrier)
    }

    [System.Management.Automation.ErrorRecord]::new(
        $exception,
        'GitMeTestHttpError',
        [System.Management.Automation.ErrorCategory]::InvalidOperation,
        $null
    )
}

function ConvertTo-GitMeTestSecureString {
    <#
    .SYNOPSIS
        Builds a SecureString from test text without ConvertTo-SecureString -AsPlainText.

    .PARAMETER Value
        Text to protect. Use obviously fake values only.
    #>
    [CmdletBinding()]
    [OutputType([securestring])]
    param(
        [AllowEmptyString()]
        [string]$Value = ''
    )

    $secure = [securestring]::new()
    foreach ($character in $Value.ToCharArray()) {
        $secure.AppendChar($character)
    }
    $secure.MakeReadOnly()
    $secure
}

function New-GitMeTestGitInvoker {
    <#
    .SYNOPSIS
        Builds a -GitInvoker script block for Get-GitMeVersionFromCommit.

    .PARAMETER LatestTag
        Latest version tag; empty means none, and then 'git describe' fails
        the way real git does (exit 128, 'fatal: No names found').

    .PARAMETER Log
        Commit messages, newest first, one per element: header, then an
        optional blank line and body. They are rendered the way
        'git log --format=%s%x1f%b%x1e' prints them.

    .PARAMETER LogExitCode
        Exit code of 'git log'.

    .PARAMETER Calls
        Optional list that receives every git command line, for assertions.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Creates an in-memory script block only.')]
    [CmdletBinding()]
    [OutputType([scriptblock])]
    param(
        [AllowEmptyString()]
        [string]$LatestTag = '',

        [AllowEmptyCollection()]
        [string[]]$Log = @(),

        [int]$LogExitCode = 0,

        [AllowNull()]
        [System.Collections.Generic.List[string]]$Calls = $null
    )

    $tag = $LatestTag
    $records = foreach ($messageText in $Log) {
        $parts = ($messageText -replace "`r`n", "`n").Split([char[]]"`n", 2)
        $body = ''
        if ($parts.Count -gt 1) {
            $body = $parts[1].TrimStart("`n")
        }
        $parts[0] + [char]0x1f + $body + [char]0x1e
    }
    # git prints the records as text; Invoke-GitMeNative returns its lines.
    $lines = @()
    if ($Log.Count -gt 0) {
        $lines = (@($records) -join "`n") -split "`n"
    }
    $logExit = $LogExitCode
    $record = $Calls

    {
        param([string[]]$Arguments)

        if ($null -ne $record) {
            $record.Add($Arguments -join ' ')
        }
        if ($Arguments[0] -eq 'describe') {
            if ($tag) {
                return [pscustomobject]@{ Output = $tag; ExitCode = 0 }
            }
            return [pscustomobject]@{ Output = 'fatal: No names found, cannot describe anything.'; ExitCode = 128 }
        }
        if ($Arguments[0] -eq 'log') {
            return [pscustomobject]@{ Output = $lines; ExitCode = $logExit }
        }
        [pscustomobject]@{ Output = ''; ExitCode = 0 }
    }.GetNewClosure()
}

function Invoke-GitMeConsoleCapture {
    <#
    .SYNOPSIS
        Runs a script block with [Console]::Out and [Console]::Error captured.

    .DESCRIPTION
        Write-GitMeLog writes straight to the .NET console, bypassing the
        PowerShell streams. This keeps that text out of the test report and
        returns it for assertions. An exception thrown by the script block
        is returned rather than rethrown, so the console is always restored.

    .PARAMETER ScriptBlock
        Code to run.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [scriptblock]$ScriptBlock
    )

    $savedOut = [Console]::Out
    $savedError = [Console]::Error
    $outWriter = [System.IO.StringWriter]::new()
    $errorWriter = [System.IO.StringWriter]::new()
    $result = $null
    $failure = $null

    [Console]::SetOut($outWriter)
    [Console]::SetError($errorWriter)
    try {
        $result = & $ScriptBlock
    }
    catch {
        $failure = $_
    }
    finally {
        [Console]::SetOut($savedOut)
        [Console]::SetError($savedError)
    }

    [pscustomobject]@{
        Output    = $result
        Out       = $outWriter.ToString()
        Error     = $errorWriter.ToString()
        Exception = $failure
    }
}

function New-GitMeTestRepository {
    <#
    .SYNOPSIS
        Creates a real git repository for a test, normally under $TestDrive.

    .PARAMETER Path
        Directory to create the repository in.

    .PARAMETER Bare
        Create a bare repository (a stand-in for a remote).

    .PARAMETER WithCommit
        Add a README.md and commit it (ignored for bare repositories).

    .PARAMETER InitialBranch
        Name of the initial branch.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fixture under TestDrive.')]
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [switch]$Bare,

        [switch]$WithCommit,

        [string]$InitialBranch = 'main'
    )

    # Windows PowerShell 5.1 turns git's stderr into errors under 'Stop'.
    $ErrorActionPreference = 'Continue'
    $null = New-Item -ItemType Directory -Path $Path -Force
    if ($Bare) {
        $null = & git init --quiet --bare "--initial-branch=$InitialBranch" $Path 2>&1
        if ($LASTEXITCODE -ne 0) {
            throw "git init --bare failed for $Path"
        }
        return $Path
    }

    $null = & git init --quiet "--initial-branch=$InitialBranch" $Path 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "git init failed for $Path"
    }
    $null = & git -C $Path config user.name 'GitMe Test' 2>&1
    $null = & git -C $Path config user.email 'test@gitme.invalid' 2>&1

    if ($WithCommit) {
        Set-Content -LiteralPath (Join-Path -Path $Path -ChildPath 'README.md') -Value '# test'
        $null = & git -C $Path add --all 2>&1
        $null = & git -C $Path commit --quiet -m 'chore: init' 2>&1
        if ($LASTEXITCODE -ne 0) {
            throw "git commit failed for $Path"
        }
    }
    $Path
}

function Invoke-GitMeTestGit {
    <#
    .SYNOPSIS
        Runs git against a test repository and returns its output as one string.

    .DESCRIPTION
        Sets ErrorActionPreference to 'Continue' locally, because Windows
        PowerShell 5.1 turns anything git writes to stderr into an error
        under 'Stop'. Throws when git exits with an error, unless
        -AllowFailure is set.

    .PARAMETER Repository
        Repository folder (passed to git -C).

    .PARAMETER Arguments
        git arguments.

    .PARAMETER AllowFailure
        Return the output even when git exits with an error.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$Repository,

        [Parameter(Mandatory)]
        [string[]]$Arguments,

        [switch]$AllowFailure
    )

    $ErrorActionPreference = 'Continue'
    $lines = & git -C $Repository @Arguments 2>&1
    $exitCode = $LASTEXITCODE
    $text = (@($lines) | ForEach-Object { "$_" }) -join "`n"
    if ($exitCode -ne 0 -and -not $AllowFailure) {
        throw "git $($Arguments -join ' ') failed (exit $exitCode): $text"
    }
    $text
}

function Start-GitMeMockApi {
    <#
    .SYNOPSIS
        Starts a local HTTP server that emulates the GitHub and GitLab create-repository APIs.

    .DESCRIPTION
        Listens on a free loopback port. Every created repository gets a clone
        URL pointing to <RemoteRoot>\<name>.git, so a test that creates that
        bare repository first gets a real, isolated push target.

    .PARAMETER RemoteRoot
        Folder holding the bare repositories the clone URLs point to.

    .PARAMETER Login
        Login returned by GET /user.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Starts a loopback test server only.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$RemoteRoot,

        [string]$Login = 'gitme-test-user'
    )

    $probe = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $probe.Start()
    $port = ([System.Net.IPEndPoint]$probe.LocalEndpoint).Port
    $probe.Stop()

    $prefix = "http://localhost:$port/"
    $listener = [System.Net.HttpListener]::new()
    $listener.Prefixes.Add($prefix)
    $listener.Start()

    $server = {
        param($Listener, $RemoteRoot, $Login)

        while ($Listener.IsListening) {
            try {
                $context = $Listener.GetContext()
            }
            catch {
                break
            }

            $request = $context.Request
            $response = $context.Response
            $path = $request.Url.AbsolutePath.ToLowerInvariant()
            $body = ''
            if ($request.HasEntityBody) {
                $reader = [System.IO.StreamReader]::new($request.InputStream, [System.Text.Encoding]::UTF8)
                $body = $reader.ReadToEnd()
                $reader.Dispose()
            }

            $status = 404
            $payload = @{ message = 'Not Found' }
            if ($request.HttpMethod -eq 'GET' -and $path -eq '/user') {
                $status = 200
                $payload = @{ login = $Login }
            }
            elseif ($request.HttpMethod -eq 'POST' -and ($path -eq '/user/repos' -or $path -like '/orgs/*/repos')) {
                $name = ($body | ConvertFrom-Json).name
                $status = 201
                $payload = @{
                    clone_url = 'file:///' + ((Join-Path -Path $RemoteRoot -ChildPath "$name.git") -replace '\\', '/')
                    html_url  = "https://github.example/$Login/$name"
                }
            }
            elseif ($request.HttpMethod -eq 'POST' -and $path -eq '/api/v4/projects') {
                $name = ($body | ConvertFrom-Json).name
                $status = 201
                $payload = @{
                    http_url_to_repo = 'file:///' + ((Join-Path -Path $RemoteRoot -ChildPath "$name.git") -replace '\\', '/')
                    web_url          = "https://gitlab.example/$Login/$name"
                }
            }

            $bytes = [System.Text.Encoding]::UTF8.GetBytes(($payload | ConvertTo-Json))
            $response.StatusCode = $status
            $response.ContentType = 'application/json'
            $response.ContentLength64 = $bytes.Length
            $response.OutputStream.Write($bytes, 0, $bytes.Length)
            $response.Close()
        }
    }

    $powershell = [PowerShell]::Create()
    $null = $powershell.AddScript($server).AddArgument($listener).AddArgument($RemoteRoot).AddArgument($Login)
    $handle = $powershell.BeginInvoke()

    [pscustomobject]@{
        Url        = $prefix.TrimEnd('/')
        Listener   = $listener
        PowerShell = $powershell
        Handle     = $handle
    }
}

function Start-GitMeTestFileServer {
    <#
    .SYNOPSIS
        Serves the files of a folder over HTTP on a free loopback port, for installer tests.

    .DESCRIPTION
        GET /<name> returns <Root>\<name> as application/octet-stream, like a
        GitHub release asset; anything else is a 404. Stop it with
        Stop-GitMeMockApi.

    .PARAMETER Root
        Folder whose files are served.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Starts a loopback test server only.')]
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Root
    )

    $probe = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $probe.Start()
    $port = ([System.Net.IPEndPoint]$probe.LocalEndpoint).Port
    $probe.Stop()

    $prefix = "http://localhost:$port/"
    $listener = [System.Net.HttpListener]::new()
    $listener.Prefixes.Add($prefix)
    $listener.Start()

    $server = {
        param($Listener, $Root)

        while ($Listener.IsListening) {
            try {
                $context = $Listener.GetContext()
            }
            catch {
                break
            }

            $response = $context.Response
            $name = [System.Uri]::UnescapeDataString($context.Request.Url.AbsolutePath.TrimStart('/'))
            $file = Join-Path -Path $Root -ChildPath $name
            if ($name -and -not $name.Contains('/') -and -not $name.Contains('\') -and (Test-Path -LiteralPath $file -PathType Leaf)) {
                $bytes = [System.IO.File]::ReadAllBytes($file)
                $response.StatusCode = 200
                $response.ContentType = 'application/octet-stream'
            }
            else {
                $bytes = [System.Text.Encoding]::UTF8.GetBytes('Not Found')
                $response.StatusCode = 404
            }
            $response.ContentLength64 = $bytes.Length
            $response.OutputStream.Write($bytes, 0, $bytes.Length)
            $response.Close()
        }
    }

    $powershell = [PowerShell]::Create()
    $null = $powershell.AddScript($server).AddArgument($listener).AddArgument($Root)
    $handle = $powershell.BeginInvoke()

    [pscustomobject]@{
        Url        = $prefix.TrimEnd('/')
        Listener   = $listener
        PowerShell = $powershell
        Handle     = $handle
    }
}

function Stop-GitMeMockApi {
    <#
    .SYNOPSIS
        Stops a server started by Start-GitMeMockApi and releases its runspace.

    .PARAMETER Server
        Object returned by Start-GitMeMockApi.
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Stops a loopback test server only.')]
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Server
    )

    if ($Server.Listener.IsListening) {
        $Server.Listener.Stop()
    }
    $Server.Listener.Close()
    try {
        $null = $Server.PowerShell.EndInvoke($Server.Handle)
    }
    catch {
        Write-Verbose -Message "Mock API runspace ended with: $_"
    }
    $Server.PowerShell.Dispose()
}

Export-ModuleMember -Function @(
    'Get-GitMeTestRepositoryRoot'
    'Import-GitMeTestModule'
    'New-GitMeNativeResult'
    'New-GitMeHttpErrorRecord'
    'ConvertTo-GitMeTestSecureString'
    'New-GitMeTestGitInvoker'
    'Invoke-GitMeConsoleCapture'
    'New-GitMeTestRepository'
    'Invoke-GitMeTestGit'
    'Start-GitMeMockApi'
    'Start-GitMeTestFileServer'
    'Stop-GitMeMockApi'
)
