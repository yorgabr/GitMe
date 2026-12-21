<#
.SYNOPSIS
    Help tasks: Docs (markdown) and CompileHelp (MAML).
#>

# Synopsis: Regenerate docs\en-US\*.md from the comment-based help; review the diff before committing.
task Docs {
    $context = Get-BuildContext -Root $BuildRoot
    Import-BuildRequirement -Name 'platyPS' -Context $context
    Import-Module -Name $context.ManifestPath -Force

    $docsFolder = Join-Path -Path $context.Paths.Docs -ChildPath 'en-US'
    $null = New-Item -ItemType Directory -Path $docsFolder -Force
    # Markdown is UTF-8 without BOM (.editorconfig); platyPS defaults to a BOM.
    $encoding = [Text.UTF8Encoding]::new($false)

    $existing = @(Get-ChildItem -LiteralPath $docsFolder -Filter '*.md' -File)
    if ($existing.Count -gt 0) {
        $null = Update-MarkdownHelp -Path $docsFolder -Encoding $encoding
        Write-Build -Color Yellow -Text "Updated markdown help in $docsFolder"
    }
    else {
        $null = New-MarkdownHelp -Module $context.ModuleName -OutputFolder $docsFolder -WithModulePage -Encoding $encoding
        Write-Build -Color Yellow -Text "Generated markdown help in $docsFolder"
    }

    Remove-Module -Name $context.ModuleName -Force -ErrorAction SilentlyContinue
}

# Synopsis: Compile docs\en-US into MAML help inside the built module.
task CompileHelp Build, {
    $context = Get-BuildContext -Root $BuildRoot
    $docsFolder = Join-Path -Path $context.Paths.Docs -ChildPath 'en-US'
    if (-not (Test-Path -LiteralPath $docsFolder)) {
        Write-Build -Color Yellow -Text "No $docsFolder folder; run '.\build.ps1 -Task Docs' first. Skipping."
        return
    }

    Import-BuildRequirement -Name 'platyPS' -Context $context
    $helpFolder = Join-Path -Path $context.ModuleOutput -ChildPath 'en-US'
    $null = New-Item -ItemType Directory -Path $helpFolder -Force
    $null = New-ExternalHelp -Path $docsFolder -OutputPath $helpFolder -Force
    Write-Build -Color Green -Text "Compiled external help into $helpFolder"
}
