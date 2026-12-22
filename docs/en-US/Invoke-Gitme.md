---
external help file: GitMe-help.xml
Module Name: GitMe
online version:
schema: 2.0.0
---

# Invoke-Gitme

## SYNOPSIS
Invoke-Gitme initializes a Git repository, optionally creates a remote, and pushes it.

## SYNTAX

```
Invoke-Gitme [[-Path] <String>] [[-RepoName] <String>] [[-Provider] <String>] [[-RemotePath] <String>]
 [[-UserName] <String>] [[-UserEmail] <String>] [[-PackVersion] <String>] [-Force] [-CreateRemote]
 [-Private] [[-Token] <String>] [[-TokenSecure] <SecureString>] [[-ApiBaseUrl] <String>] [-NoLocalConfig]
 [-Version] [-Help] [-VerboseOutput] [-AutoBump] [-WhatIf] [-Confirm] [<CommonParameters>]
```

## DESCRIPTION
Idempotent, convention-driven Git repository bootstrapper supporting GitHub, GitLab,
and local/CIFS remotes. Compatible with Windows PowerShell 5.1 and PowerShell 7+.

The repository name defaults to the leaf folder name of the resolved -Path.
Version tagging follows SemVer and Conventional Commits; pass -AutoBump to
derive the next version automatically from commit history.

## EXAMPLES

### Example 1
```powershell
Invoke-Gitme -UserName jdoe -RepoName myproject -Provider GitHub -VerboseOutput
```

### Example 2
```powershell
Invoke-Gitme -Provider Local -RemotePath '\\nas\git' -RepoName myproject -Force
```

### Example 3
```powershell
Invoke-Gitme -Path C:\Projects\Foo -Verbose
```

### Example 4
```powershell
$secure = Read-Host -AsSecureString -Prompt 'GitHub token'
Invoke-Gitme -RepoName myproject -Provider GitHub -CreateRemote -TokenSecure $secure
```

## PARAMETERS

### -Path
Directory to operate in. Created if it does not exist. Defaults to the current location.

### -RepoName
Repository name. Defaults to the leaf folder name of the resolved -Path (not the
shell's current working directory), so `-Path C:\Projects\Foo` implies `Foo`.

### -Provider
{{ GitHub | GitLab | Local }}. Defaults to GitHub.

### -Token
Plain-text API token. Retained for scripted/CI usage (e.g. `-Token $env:GITHUB_TOKEN`).
Prefer -TokenSecure for interactive sessions.

### -TokenSecure
SecureString API token. Takes precedence over -Token when both are supplied.
Decoded only for the lifetime of the single outbound API call that needs it.

### -AutoBump
Derives the next SemVer version from Conventional Commits since the last tag,
using the same logic as GitMe's own release workflow.

## INPUTS

### None

## OUTPUTS

### System.String
Only when -Version or -Help is specified.

## NOTES

## RELATED LINKS

[https://github.com/yorgabr/GitMe](https://github.com/yorgabr/GitMe)
