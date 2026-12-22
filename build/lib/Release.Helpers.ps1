<#
.SYNOPSIS
    Helper functions for the release tasks in build/tasks/Release.Tasks.ps1.

.DESCRIPTION
    Dot-sourced by gitme.build.ps1. Commit parsing, bump levels and version
    arithmetic come from the module's own private functions, dot-sourced
    from src/private below, so the release of GitMe and Invoke-Gitme
    -AutoBump read commits the same way. Rules come from
    src/data/Conventions.psd1.
#>

$sourcePrivate = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent | Split-Path -Parent) -ChildPath 'src\private'
foreach ($name in @('Invoke-GitMeNative', 'Get-GitMeConvention', 'ConvertFrom-GitMeConventionalCommit', 'Get-GitMeBumpLevel', 'Step-GitMeVersion')) {
    . (Join-Path -Path $sourcePrivate -ChildPath "$name.ps1")
}
Remove-Variable -Name sourcePrivate, name

function Invoke-BuildGit {
    <#
    .SYNOPSIS
        Runs git in a repository and returns its output lines; throws when git fails.

    .PARAMETER Root
        Repository folder.

    .PARAMETER Arguments
        git arguments.

    .PARAMETER AllowFailure
        Return $null instead of throwing when git exits with an error.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [string]$Root,

        [Parameter(Mandatory)]
        [string[]]$Arguments,

        [switch]$AllowFailure
    )

    $result = Invoke-GitMeNative -Arguments (@('-C', $Root) + $Arguments)
    if ($result.ExitCode -ne 0) {
        if ($AllowFailure) {
            return $null
        }
        throw "git $($Arguments -join ' ') failed with exit code $($result.ExitCode): $(@($result.Output) -join ' ')"
    }
    # Piping $null would yield one empty line: drop nulls first.
    , [string[]]@(@($result.Output) | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ })
}

function Get-BuildVersionTag {
    <#
    .SYNOPSIS
        Returns the highest vMAJOR.MINOR.PATCH tag reachable from HEAD, or $null.

    .DESCRIPTION
        Tags that are not exactly vMAJOR.MINOR.PATCH (for example 'nightly'
        or 'v2') are ignored.

    .PARAMETER Root
        Repository folder.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Root
    )

    $tags = Invoke-BuildGit -Root $Root -Arguments @('tag', '--list', 'v[0-9]*', '--merged', 'HEAD')
    $versions = @(
        foreach ($tag in $tags) {
            if ($tag -match '^v(\d+\.\d+\.\d+)$') {
                [pscustomobject]@{ Tag = $tag; Version = $Matches[1] }
            }
        }
    )
    if ($versions.Count -eq 0) {
        return $null
    }
    $versions | Sort-Object -Property { [version]$_.Version } -Descending | Select-Object -First 1
}

function Test-BuildTag {
    <#
    .SYNOPSIS
        Tells whether a tag exists in the repository.

    .PARAMETER Root
        Repository folder.

    .PARAMETER Tag
        Tag name, for example v1.2.0.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string]$Root,

        [Parameter(Mandatory)]
        [string]$Tag
    )

    $null -ne (Invoke-BuildGit -Root $Root -Arguments @('rev-parse', '--quiet', '--verify', "refs/tags/$Tag") -AllowFailure)
}

function Get-BuildReleaseCommit {
    <#
    .SYNOPSIS
        Returns the Conventional Commits since a tag, newest first.

    .PARAMETER Root
        Repository folder.

    .PARAMETER Since
        Tag to start after; empty reads the whole history.

    .PARAMETER Rules
        Conventions from Get-GitMeConvention.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Root,

        [AllowEmptyString()]
        [string]$Since = '',

        [Parameter(Mandatory)]
        [hashtable]$Rules
    )

    $range = if ($Since) { "$Since..HEAD" } else { 'HEAD' }
    $lines = Invoke-BuildGit -Root $Root -Arguments @('log', $range, '--format=%s%x1f%b%x1e')
    ConvertFrom-GitMeConventionalCommit -Text ($lines -join "`n") -Rules $Rules
}

function Get-BuildReleasePlan {
    <#
    .SYNOPSIS
        Works out the next release: its version and the commits it contains.

    .DESCRIPTION
        Without any version tag (the first release), the version is the one
        in the module manifest and every commit belongs to it. Otherwise the
        version is the latest tag's, incremented by -Bump:
        - auto takes the highest level among the commits since the tag, and
          throws when none of them is a feat, fix, perf or breaking change;
        - patch, minor or major force a level, and throw when the commits
          need a higher one, because that release would break SemVer.

    .PARAMETER Root
        Repository folder.

    .PARAMETER Bump
        auto, patch, minor or major.

    .PARAMETER ManifestVersion
        ModuleVersion from the source manifest.

    .PARAMETER Rules
        Conventions from Get-GitMeConvention.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Root,

        [Parameter(Mandatory)]
        [ValidateSet('auto', 'patch', 'minor', 'major')]
        [string]$Bump,

        [Parameter(Mandatory)]
        [string]$ManifestVersion,

        [Parameter(Mandatory)]
        [hashtable]$Rules
    )

    $latest = Get-BuildVersionTag -Root $Root
    $previousTag = ''
    if ($latest) {
        $previousTag = $latest.Tag
    }
    $commits = @(Get-BuildReleaseCommit -Root $Root -Since $previousTag -Rules $Rules)
    $needed = Get-GitMeBumpLevel -Commit $commits

    if (-not $latest) {
        if ($ManifestVersion -notmatch '^\d+\.\d+\.\d+$') {
            throw "The manifest version '$ManifestVersion' is not a MAJOR.MINOR.PATCH version."
        }
        if ($Bump -ne 'auto') {
            Write-Warning -Message "No version tag yet: the first release uses the manifest version $ManifestVersion and ignores -Bump $Bump."
        }
        return [pscustomobject]@{
            Version     = $ManifestVersion
            PreviousTag = ''
            Level       = 'none'
            Bootstrap   = $true
            Commits     = $commits
        }
    }

    $order = @('none', 'patch', 'minor', 'major')
    $level = $Bump
    if ($Bump -eq 'auto') {
        if ($needed -eq 'none') {
            throw "No feat, fix, perf or breaking change since $($latest.Tag): nothing to release. Choose patch, minor or major to release anyway."
        }
        $level = $needed
    }
    elseif ($order.IndexOf($Bump) -lt $order.IndexOf($needed)) {
        throw "The commits since $($latest.Tag) need a $needed release; a $Bump release would break SemVer."
    }

    [pscustomobject]@{
        Version     = Step-GitMeVersion -Version $latest.Version -Level $level
        PreviousTag = $latest.Tag
        Level       = $level
        Bootstrap   = $false
        Commits     = $commits
    }
}

function ConvertTo-BuildChangelogSection {
    <#
    .SYNOPSIS
        Renders the CHANGELOG.md section of a release.

    .DESCRIPTION
        Breaking changes come first, then the sections in Commit.SectionOrder
        (src/data/Conventions.psd1). Types without a section (chore, ci,
        docs, ...) and headers that are not Conventional Commits are left
        out. Ends with a single newline.

    .PARAMETER Version
        Release version.

    .PARAMETER Date
        Release date, yyyy-MM-dd.

    .PARAMETER Commit
        Objects from ConvertFrom-GitMeConventionalCommit.

    .PARAMETER Rules
        Conventions from Get-GitMeConvention.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$Version,

        [Parameter(Mandatory)]
        [string]$Date,

        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$Commit,

        [Parameter(Mandatory)]
        [hashtable]$Rules
    )

    $commitRules = $Rules.Commit
    $format = {
        param($Item)
        if ($Item.Scope) { "- **$($Item.Scope):** $($Item.Description)" } else { "- $($Item.Description)" }
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("## [$Version] - $Date")

    $breaking = @($Commit | Where-Object { $_.Breaking })
    if ($breaking.Count -gt 0) {
        $lines.Add('')
        $lines.Add("### $($commitRules.BreakingSection)")
        $lines.Add('')
        foreach ($item in $breaking) {
            $lines.Add((& $format $item))
            if ($item.BreakingNote) {
                $lines.Add("  $($item.BreakingNote)")
            }
        }
    }

    foreach ($section in $commitRules.SectionOrder) {
        $types = @($commitRules.Types.Keys | Where-Object { $commitRules.Types[$_].Section -eq $section })
        $entries = @($Commit | Where-Object { $_.IsConventional -and -not $_.Breaking -and $types -contains $_.Type })
        if ($entries.Count -eq 0) {
            continue
        }
        $lines.Add('')
        $lines.Add("### $section")
        $lines.Add('')
        foreach ($item in $entries) {
            $lines.Add((& $format $item))
        }
    }

    if ($lines.Count -eq 1) {
        $lines.Add('')
        $lines.Add('No user-facing changes.')
    }
    ($lines -join "`n") + "`n"
}

function Add-BuildChangelogSection {
    <#
    .SYNOPSIS
        Inserts a release section above the previous ones and returns the new CHANGELOG.md text.

    .DESCRIPTION
        An empty text gets the standard header first. Line endings are
        normalized to LF. A second section for the same version throws.

    .PARAMETER Text
        Current CHANGELOG.md text; empty when the file does not exist.

    .PARAMETER Section
        Output of ConvertTo-BuildChangelogSection.

    .PARAMETER Version
        Version of that section.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Text,

        [Parameter(Mandatory)]
        [string]$Section,

        [Parameter(Mandatory)]
        [string]$Version
    )

    $Text = $Text -replace "`r`n", "`n"
    if (-not $Text.Trim()) {
        $Text = @(
            '# Changelog'
            ''
            'All notable changes to GitMe are documented in this file. Each section is'
            'generated from the Conventional Commits on main by the release workflow'
            '(.\build.ps1 -Task Bump); correct it in the release pull request, not after'
            'the release.'
            ''
            'The format follows [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/),'
            'and versions follow [Semantic Versioning 2.0.0](https://semver.org/spec/v2.0.0.html).'
            ''
        ) -join "`n"
    }

    if ($Text -match "(?m)^## \[$([regex]::Escape($Version))\]") {
        throw "CHANGELOG.md already has a section for $Version."
    }

    $first = [regex]::Match($Text, '(?m)^## \[')
    if ($first.Success) {
        return $Text.Substring(0, $first.Index) + $Section + "`n" + $Text.Substring($first.Index)
    }
    $Text.TrimEnd("`n") + "`n`n" + $Section
}

function Read-BuildTextFile {
    <#
    .SYNOPSIS
        Returns the text of a file, or an empty string when it does not exist.

    .PARAMETER Path
        File to read.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return ''
    }
    [IO.File]::ReadAllText($Path)
}

function Get-BuildChangelogSection {
    <#
    .SYNOPSIS
        Returns the body of a release section of CHANGELOG.md, without its heading.

    .PARAMETER Text
        CHANGELOG.md text.

    .PARAMETER Version
        Release version.

    .PARAMETER AllowMissing
        Return $null instead of throwing when there is no such section.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Text,

        [Parameter(Mandatory)]
        [string]$Version,

        [switch]$AllowMissing
    )

    $pattern = "(?ms)^## \[$([regex]::Escape($Version))\][^\n]*\n(?<body>.*?)(?=^## \[|\z)"
    $match = [regex]::Match(($Text -replace "`r`n", "`n"), $pattern)
    if (-not $match.Success) {
        if ($AllowMissing) {
            return $null
        }
        throw "CHANGELOG.md has no section for $Version; the Bump task writes it."
    }
    $match.Groups['body'].Value.Trim() + "`n"
}

function Edit-BuildManifestVersion {
    <#
    .SYNOPSIS
        Returns the module manifest text with ModuleVersion replaced.

    .DESCRIPTION
        Throws unless the text holds exactly one ModuleVersion line, so a
        changed manifest layout can never be half-edited.

    .PARAMETER Text
        Manifest text.

    .PARAMETER Version
        New version.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$Text,

        [Parameter(Mandatory)]
        [string]$Version
    )

    $pattern = "(?m)^(\s*ModuleVersion\s*=\s*)'[^']*'"
    $count = [regex]::Matches($Text, $pattern).Count
    if ($count -ne 1) {
        throw "Expected one ModuleVersion line in the manifest, found $count."
    }
    [regex]::Replace($Text, $pattern, ('${1}' + "'$Version'"))
}

function Write-BuildGitHubOutput {
    <#
    .SYNOPSIS
        Publishes a step output for GitHub Actions; does nothing outside Actions.

    .PARAMETER Name
        Output name.

    .PARAMETER Value
        Single-line value.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Name,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Value
    )

    if ($Value -match '[\r\n]') {
        throw "The value of output '$Name' must be a single line."
    }
    if ($env:GITHUB_OUTPUT) {
        [IO.File]::AppendAllText($env:GITHUB_OUTPUT, "$Name=$Value`n", [Text.UTF8Encoding]::new($false))
    }
}
