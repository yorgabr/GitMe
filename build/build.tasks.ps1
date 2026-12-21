#Requires -Modules @{ModuleName='InvokeBuild';ModuleVersion='5.0.0'}, @{ModuleName='Pester';ModuleVersion='5.0.0'}
param(
    [string]$Configuration = 'Release',
    [string]$Repository    = 'PSGallery'
)

$ProjectRoot  = Split-Path -Parent $PSScriptRoot
$SrcRoot      = Join-Path $ProjectRoot 'src'
$TestsRoot    = Join-Path $ProjectRoot 'tests'
$PackagesRoot = Join-Path $ProjectRoot 'packages'
$DocsRoot     = Join-Path $ProjectRoot 'docs'
$ManifestRoot = Join-Path $ProjectRoot 'manifests'

# --- Version resolution ------------------------------------------------------
$script:ModuleVersion = (Import-PowerShellDataFile (Join-Path $SrcRoot 'GitMe.psd1')).ModuleVersion

# --- Entry task --------------------------------------------------------------
task . Clean, Format, Analyze, Security, Test, Build, Package

# --- Clean -------------------------------------------------------------------
task Clean {
    Remove-Item $PackagesRoot -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Path $PackagesRoot -Force | Out-Null
}

# --- Format ------------------------------------------------------------------
# Formats only .ps1 and .psm1 files (NOT .psd1) using the full formatting ruleset.
# Formatting .psd1 files triggers a known PSScriptAnalyzer bug with nested hashtables.
task Format {
    $settings = Join-Path $ProjectRoot 'PSScriptAnalyzerSettings.psd1'
    $files = Get-ChildItem -Path $SrcRoot -Include '*.ps1', '*.psm1' -Recurse
    foreach ($file in $files) {
        $content   = Get-Content -Raw -Path $file.FullName
        $formatted = Invoke-Formatter -ScriptDefinition $content -Settings $settings
        if ($formatted -ne $content) {
            Set-Content -Path $file.FullName -Value $formatted -Encoding UTF8 -NoNewline
            Write-Build Yellow "Formatted $($file.Name)"
        }
    }
}

# --- Lint / Static Analysis --------------------------------------------------
# Uses a lint-only settings file (no formatting rules) and targets only .ps1/.psm1
# files explicitly, avoiding the PSScriptAnalyzer enumeration bug on .psd1 files.
task Analyze {
    $settings = Join-Path $ProjectRoot 'PSScriptAnalyzerSettings.psd1'

    # Collect .ps1 and .psm1 files explicitly instead of passing the directory,
    # so PSScriptAnalyzer never attempts to parse .psd1 manifest files.
    $files = Get-ChildItem -Path $SrcRoot -Include '*.ps1', '*.psm1' -Recurse |
        Select-Object -ExpandProperty FullName

    if (-not $files) {
        Write-Build Green "No PowerShell script files found to analyze."
        return
    }

    $results = @()
    foreach ($file in $files) {
        $fileResults = Invoke-ScriptAnalyzer `
            -Path $file `
            -Settings $settings `
            -Severity @('Error', 'Warning')
        if ($fileResults) {
            $results += $fileResults
        }
    }

    if ($results) {
        $results | Format-Table -AutoSize
        throw "PSScriptAnalyzer found $($results.Count) issues."
    }
    Write-Build Green "PSScriptAnalyzer passed."
}

# --- Security Scan -----------------------------------------------------------
task Security {
    $secRules = Get-ScriptAnalyzerRule |
        Where-Object { $_.RuleName -match 'Credential|Password|SecureString|Injection|Unsafe|Shell' }

    $files = Get-ChildItem -Path $SrcRoot -Include '*.ps1', '*.psm1' -Recurse |
        Select-Object -ExpandProperty FullName

    if (-not $files) {
        Write-Build Green "No PowerShell script files found for security scan."
        return
    }

    $secResults = @()
    foreach ($file in $files) {
        $fileResults = Invoke-ScriptAnalyzer `
            -Path $file `
            -IncludeRule $secRules.RuleName
        if ($fileResults) {
            $secResults += $fileResults
        }
    }

    if ($secResults) {
        $secResults | Format-Table -AutoSize
        throw "Security scan found $($secResults.Count) issues."
    }
    Write-Build Green "Security scan passed."
}

# --- Test --------------------------------------------------------------------
task Test {
    # -- Defensive module cleanup -------------------------------------------
    # If GitMe was ever installed locally (scripts\Install-GitMe.ps1 adds an
    # `Import-Module GitMe` line to $PROFILE), an interactive session already
    # has the INSTALLED copy loaded before Invoke-Build even starts. Every
    # test file then imports the DEV-TREE copy (src\GitMe.psd1) on top of it,
    # so Get-Module -Name GitMe returns two entries and Pester's
    # InModuleScope refuses to pick one — "Multiple script or manifest
    # modules named 'GitMe' are currently loaded". Clearing every loaded
    # copy here, once, before Pester runs, removes the ambiguity regardless
    # of what the calling session had already auto-loaded via its profile.
    Get-Module -Name GitMe -All | Remove-Module -Force -ErrorAction SilentlyContinue

    # -- Preference isolation for a fully unattended run ---------------------
    # Several GitMe functions (New-GitMeVersionTag, Initialize-GitMeRepository,
    # Invoke-Gitme itself, ...) declare SupportsShouldProcess with ConfirmImpact
    # up to 'High' — intentional for real interactive use, see the comment in
    # New-GitMeVersionTag.ps1.
    #
    # IMPORTANT: Pester is itself a module, and it invokes every Describe/
    # Context/It scriptblock through ITS OWN module scope rather than as a
    # lexical child of this task's scriptblock. PowerShell's preference-
    # variable lookup walks the SCOPE chain, and that chain does not cross a
    # module boundary — so a plain, task-scoped `$ConfirmPreference = 'None'`
    # here never reaches the GitMe function calls Pester ends up making deep
    # inside its own runner, and the "Tem certeza..." prompt kept firing
    # exactly as before despite the earlier fix. `$global:` scope is the one
    # scope every module shares regardless of nesting, so setting the
    # preference there is the only assignment that actually reaches
    # $PSCmdlet.ShouldProcess() no matter how many module boundaries sit
    # between this task and the test code that triggers it.
    #
    # The same reasoning applies to $DebugPreference (it happened to look
    # fixed already because the specific runs so far didn't hit a caught
    # terminating error under the task-scoped value, not because task-scope
    # actually propagates) — it is moved to $global: here too, for the same
    # cross-module-boundary reason and so both fixes rest on the same,
    # correct mechanism instead of one of them working by coincidence.
    $savedConfirmPreference = $global:ConfirmPreference
    $savedDebugPreference   = $global:DebugPreference
    $global:ConfirmPreference = 'None'
    $global:DebugPreference   = 'SilentlyContinue'

    try {
        $config = New-PesterConfiguration
        $config.Run.Path                           = $TestsRoot
        $config.CodeCoverage.Enabled               = $true
        $config.CodeCoverage.Path                  = "$SrcRoot\*.ps1", "$SrcRoot\*\*.ps1"
        $config.CodeCoverage.OutputFormat          = 'JaCoCo'
        $config.CodeCoverage.OutputPath            = "$PackagesRoot\coverage.xml"
        $config.CodeCoverage.CoveragePercentTarget = 80
        $config.TestResult.Enabled                 = $true
        $config.TestResult.OutputPath              = "$PackagesRoot\test-results.xml"
        $config.Output.Verbosity                   = 'Detailed'

        $result = Invoke-Pester -Configuration $config

        if ($result.FailedCount -gt 0) {
            throw "$($result.FailedCount) test(s) failed."
        }

        # -- Parse JaCoCo XML for coverage percentage --------------------------
        [xml]$cov = Get-Content "$PackagesRoot\coverage.xml"

        $counter = $cov.report.counter | Where-Object { $_.type -eq 'INSTRUCTION' }
        $covered = [int]$counter.covered
        $missed  = [int]$counter.missed
        $total   = $covered + $missed

        $pct = if ($total -gt 0) { [math]::Round(($covered / $total) * 100, 2) } else { 100 }
        Write-Build Cyan "Code coverage: $pct % ($covered / $total instructions)"

        $minimumCoverage = 80
        if ($pct -lt $minimumCoverage) {
            throw "Coverage $pct % is below the required $minimumCoverage %."
        }
    }
    finally {
        # Restored unconditionally (success or failure), and back onto
        # $global: specifically — since that is where it was actually
        # changed above — so a red build still leaves the calling session's
        # global preferences exactly as it found them.
        $global:ConfirmPreference = $savedConfirmPreference
        $global:DebugPreference   = $savedDebugPreference
    }
}

# --- Build -------------------------------------------------------------------
task Build {
    $moduleOut = Join-Path $PackagesRoot "GitMe\$($script:ModuleVersion)"
    New-Item -ItemType Directory -Path $moduleOut -Force | Out-Null
    Copy-Item -Path "$SrcRoot\*" -Destination $moduleOut -Recurse -Force

    # Keep manifest version in sync
    $manifestPath = Join-Path $moduleOut 'GitMe.psd1'
    (Get-Content $manifestPath -Raw) `
        -replace "ModuleVersion\s*=\s*'[^']+'", "ModuleVersion = '$($script:ModuleVersion)'" |
        Set-Content $manifestPath -Encoding UTF8

    # Generate SHA-256 checksum manifest
    $hashes = Get-ChildItem $moduleOut -Recurse -File |
        Get-FileHash -Algorithm SHA256 |
        Select-Object Hash, @{
            N = 'Path'
            E = { $_.Path.Replace($moduleOut, '.').TrimStart('\') }
        }
    $hashes | ConvertTo-Json | Set-Content (Join-Path $PackagesRoot 'checksums.json') -Encoding UTF8

    Write-Build Green "Built module version $($script:ModuleVersion)"
}

# --- Version Bump (Conventional Commits) -------------------------------------
task VersionBump {
    $bumped = & (Join-Path $PSScriptRoot 'version.ps1') -CurrentVersion $script:ModuleVersion
    if ($bumped -ne $script:ModuleVersion) {
        Write-Build Yellow "Bumping version: $($script:ModuleVersion) -> $bumped"
        $script:ModuleVersion = $bumped
        $mf = Join-Path $SrcRoot 'GitMe.psd1'
        (Get-Content $mf -Raw) `
            -replace "ModuleVersion\s*=\s*'[^']+'", "ModuleVersion = '$bumped'" |
            Set-Content $mf -Encoding UTF8
    }
}

# --- Package -----------------------------------------------------------------
task Package -Jobs Build, {
    $moduleOut = Join-Path $PackagesRoot "GitMe\$($script:ModuleVersion)"

    # ZIP for Scoop / manual install
    $nugetOut = Join-Path $PackagesRoot 'nuget'
    New-Item -ItemType Directory -Path $nugetOut -Force | Out-Null
    $zipPath = Join-Path $nugetOut "GitMe.$($script:ModuleVersion).zip"
    Compress-Archive -Path "$moduleOut\*" -DestinationPath $zipPath -Force

    # Compute the release archive's SHA-256 once — Winget and Scoop manifests
    # both need it so the package managers can verify integrity before
    # installing. Previously this hash was never injected and manifests
    # shipped with a literal "PLACEHOLDER" string, breaking installation.
    $zipHash = (Get-FileHash -Path $zipPath -Algorithm SHA256).Hash
    Write-Build Cyan "Archive SHA-256: $zipHash"

    # Winget manifest
    $wingetDir = Join-Path $PackagesRoot 'winget'
    New-Item -ItemType Directory -Path $wingetDir -Force | Out-Null
    $wingetSrc = Join-Path $ManifestRoot 'winget\GitMe.yaml'
    Copy-Item $wingetSrc $wingetDir
    (Get-Content (Join-Path $wingetDir 'GitMe.yaml') -Raw) `
        -replace '{{VERSION}}', $script:ModuleVersion `
        -replace '{{HASH}}', $zipHash |
        Set-Content (Join-Path $wingetDir 'GitMe.yaml') -Encoding UTF8

    # Scoop manifest
    $scoopDir = Join-Path $PackagesRoot 'scoop'
    New-Item -ItemType Directory -Path $scoopDir -Force | Out-Null
    $scoopSrc = Join-Path $ManifestRoot 'scoop\gitme.json'
    Copy-Item $scoopSrc $scoopDir
    (Get-Content (Join-Path $scoopDir 'gitme.json') -Raw) `
        -replace '{{VERSION}}', $script:ModuleVersion `
        -replace '{{HASH}}', $zipHash |
        Set-Content (Join-Path $scoopDir 'gitme.json') -Encoding UTF8

    # irm | iex installer
    $installScript = Join-Path $PackagesRoot 'install.ps1'
    Copy-Item (Join-Path $ProjectRoot 'scripts\install.ps1') $installScript
    (Get-Content $installScript -Raw) `
        -replace '{{VERSION}}', $script:ModuleVersion |
        Set-Content $installScript -Encoding UTF8

    Write-Build Green "Packaging complete."
}

# --- Publish -----------------------------------------------------------------
task Publish -Jobs Package, {
    param([string]$NuGetApiKey)
    if (-not $NuGetApiKey) { throw 'NuGetApiKey is required for publish.' }
    $moduleOut = Join-Path $PackagesRoot "GitMe\$($script:ModuleVersion)"
    Publish-Module -Path $moduleOut -Repository $Repository -NuGetApiKey $NuGetApiKey -Force
    Write-Build Green "Published to $Repository."
}

# --- Docs (platyPS) -----------------------------------------------------------
# Regenerates docs/en-US/*.md from the module's comment-based help, then
# compiles external (MAML) help into the packaged module folder so
# Get-Help -Online / Update-Help work post-install, per the manifest's
# HelpInfoURI. Not part of the default chain — run explicitly, since
# markdown output should be reviewed/committed by a human before release.
# Source: https://learn.microsoft.com/en-us/powershell/utility-modules/platyps/overview
task Docs {
    Import-Module (Join-Path $SrcRoot 'GitMe.psd1') -Force
    Import-Module platyPS -MinimumVersion 0.14.2 -Force

    $docsDir = Join-Path $DocsRoot 'en-US'
    New-Item -ItemType Directory -Path $docsDir -Force | Out-Null

    $existing = Get-ChildItem -Path $docsDir -Filter '*.md' -ErrorAction SilentlyContinue
    if ($existing) {
        Update-MarkdownHelp -Path $docsDir | Out-Null
        Write-Build Yellow "Updated existing markdown help in $docsDir"
    }
    else {
        New-MarkdownHelp -Module 'GitMe' -OutputFolder $docsDir -WithModulePage | Out-Null
        Write-Build Yellow "Generated new markdown help in $docsDir"
    }

    Remove-Module GitMe -Force -ErrorAction SilentlyContinue
    Write-Build Green "Docs task complete. Review changes under $docsDir before committing."
}

# --- External Help Compilation (bundled into the packaged module) -------------
task CompileHelp -Jobs Build, {
    Import-Module platyPS -MinimumVersion 0.14.2 -Force

    $moduleOut = Join-Path $PackagesRoot "GitMe\$($script:ModuleVersion)"
    $docsDir = Join-Path $DocsRoot 'en-US'
    $helpOut = Join-Path $moduleOut 'en-US'

    if (-not (Test-Path $docsDir)) {
        Write-Build Yellow "No docs/en-US folder found — run 'Invoke-Build Docs' first. Skipping."
        return
    }

    New-Item -ItemType Directory -Path $helpOut -Force | Out-Null
    New-ExternalHelp -Path $docsDir -OutputPath $helpOut -Force | Out-Null
    Write-Build Green "Compiled external help into $helpOut"
}

# --- Changelog (Conventional Commits) ------------------------------------------
# Delegates categorisation to the same Get-GitMeVersionFromCommit-adjacent
# parsing rules used for SemVer bumping, so "what counts as a feat/fix/
# breaking commit" stays defined in one place across versioning and
# changelog generation.
task Changelog {
    $changelogScript = Join-Path $PSScriptRoot 'changelog.ps1'
    & $changelogScript -ProjectRoot $ProjectRoot -Version $script:ModuleVersion
}
