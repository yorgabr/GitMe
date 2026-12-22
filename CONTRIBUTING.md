# Contributing to GitMe

Thank you for considering a contribution to GitMe. This document exists so that anyone, even if you have never submitted a pull request before, can move from an idea to a merged change with confidence. Read it once, keep it open while you work, and do not hesitate to ask questions in an issue if anything feels unclear.

## Philosophy

GitMe treats every user as a potential contributor. The codebase is intentionally small and modular so that a single afternoon is enough to understand the full flow. We value correctness over cleverness, clarity over brevity, and kindness over speed. If you fix a bug, add a feature, or improve a comment, you are already part of the project.

## Before You Write Code

The first step is always communication. Open an issue on GitHub describing what you want to achieve. If you found a bug, include the exact command you ran, the error message, and your PowerShell and Git versions. If you want a new feature, explain the use case: who needs it, why the current behaviour is insufficient, and how you imagine it working. A well-written issue saves hours of review later.

If an issue already exists and you want to claim it, leave a comment saying you are working on it. This prevents duplicate effort and lets maintainers offer guidance early.

## Setting Up Your Environment

You need a Windows machine with PowerShell 5.1 or PowerShell 7, Git 2.50.0 or newer, and an internet connection. Fork the repository on GitHub, then clone your fork locally:

```powershell
git clone https://github.com/YOUR_USERNAME/GitMe.git
cd GitMe
```

You do not install the build tools yourself. `build.ps1`, the single entry point for local builds and CI, runs `build\Bootstrap.ps1` first. It downloads the exact versions pinned in `build\requirements.psd1` (Invoke-Build, Pester, PSScriptAnalyzer, platyPS and PSResourceGet) from the PowerShell Gallery into the repository's `.tools\` folder. It needs no administrator rights, never touches your own module folders, and skips anything already present. Behind a corporate proxy, pass `-Proxy` (and `-ProxyUseDefaultCredentials` if the proxy authenticates you):

```powershell
.\build.ps1 -Task Clean
.\build.ps1 -Task Clean -Proxy http://proxy.example:8080 -ProxyUseDefaultCredentials
```

## Understanding the Layout

The repository is organised so that every file has a single, obvious home. The `src` folder contains the module itself. Inside `src`, `GitMe.psd1` is the manifest that PowerShell reads when you import the module, and `GitMe.psm1` is the root module that loads everything else. The `src/private` folder holds helper functions that users never call directly, such as the Git wrapper, the logging utility, and the remote-repository creators. The `src/public` folder holds the two functions that are exported: `Invoke-Gitme` and `Get-GitmeTabCompletion`. If you add a new feature, ask yourself whether it is part of the public surface or an internal detail, and place the file accordingly.

The `tests` folder mirrors the source tree, one test file per function:

- `tests/Unit/Private/<Function>.Tests.ps1` and `tests/Unit/Public/<Function>.Tests.ps1` test one function each, with every collaborator mocked.
- `tests/Integration/` runs `Invoke-Gitme` end to end with real git, an emulated GitHub/GitLab API on a free loopback port and bare remotes under `TestDrive:`.
- `tests/Build/` tests the build scripts and the package templates.
- `tests/Helpers/GitMe.TestHelpers.psm1` holds what the suites share: importing the module, fake `Invoke-GitMeNative` results and HTTP errors, console capture, test repositories and the API emulator.

Every suite carries a tag (`Unit`, `Integration` or `Build`), so you can run one kind with `Invoke-Pester -Path tests -TagFilter Unit`. Tests tagged `Characterization` pin down current behaviour that a planned fix will change; the finding id in the test name says which one.

The `build` folder holds the build configuration and tooling. `build.settings.psd1` is the single source of truth for paths, the coverage threshold and output encoding; `requirements.psd1` pins the build dependencies; `Bootstrap.ps1` vendors them; `tasks\*.Tasks.ps1` defines the Invoke-Build tasks and `lib\Build.Helpers.ps1` their shared helpers; `lib\Release.Helpers.ps1`, used by the release tasks, dot-sources the commit parser from `src\private` rather than keeping its own copy of the Conventional Commits rules. The analyzer and formatter rules live in `PSScriptAnalyzerSettings.psd1` at the repository root, and encoding rules in `.editorconfig`: UTF-8 with BOM for PowerShell files, UTF-8 without BOM for everything else. You rarely need to touch these files unless you are changing the pipeline itself.

The `scripts` folder holds `Install-GitMe.ps1`, the local installer you run from a cloned working copy. The `build\templates` folder contains the Winget and Scoop package definition templates and `release\install.ps1`, the one-line installer published with each release (`irm ... | iex`). That installer is published without a BOM and must stay ASCII-only; a test enforces it. The `Package` build task renders every template into `out\`. Their `{{TOKEN}}` values come from single sources (`Get-BuildTemplateToken` in `build\lib\Build.Helpers.ps1`): version, description and URLs from the module manifest, license and package identifier from `Distribution` in `build\build.settings.psd1`, and the release archive's SHA-256. An unknown token fails the build. The release assets (the archive, `install.ps1` and `SHA256SUMS`) go to `out\release`. `CONTRIBUTING.md`, `LICENSE.md`, and `README.md` live at the repository root.

## Making a Change

Create a branch from the latest `main`, named after the [Conventional Branch 1.1.0](https://conventionalbranch.org/) specification: `<type>/<description>`. The type set is fixed: `feature/` (or `feat/`), `bugfix/` (or `fix/`), `hotfix/`, `release/` and `chore/`, plus the AI agent prefixes (`ai/`, `claude/`, `codex/`, `copilot/`, `cursor/`). The description uses only lowercase letters, digits, hyphens and dots, with no doubled, adjacent, leading or trailing separators:

```powershell
git switch -c feature/add-gitlab-group-support
```

Branch types are not commit types. Documentation, CI, test and refactoring work goes on a `chore/` branch, and the commits on it still say `docs:`, `ci:`, `test:` or `refactor:`. Every rule is defined once, in `src\data\Conventions.psd1`, and checked on each pull request.

Write your code in small, focused commits. Each commit should do one thing and do it completely. If you are fixing a bug and also refactoring a nearby function, split those into two commits. This makes review faster and rollback safer.

Every commit message must follow the Conventional Commits specification. Start with a type, optionally followed by a scope in parentheses, then a colon and a space, then a short imperative description:

```
feat(remote): add support for GitLab subgroups
fix(wrapper): prevent null reference when git is missing
docs(readme): clarify Winget installation steps
```

If your change introduces a breaking change, append a `!` after the type or scope, or include a `BREAKING CHANGE:` footer in the commit body. The automated version bumper reads these markers and increments the major version accordingly.

Pull requests are squash-merged, so the pull-request title becomes the commit that lands on `main`. It must therefore be a Conventional Commits header as well, at most 100 characters long. The **PR title and branch name** check verifies both. To check them before you push, run:

```powershell
.\build\Test-Conventions.ps1 -PullRequestTitle 'feat(remote): add support for GitLab subgroups' -BranchName (git branch --show-current)
```

## Running the Build Locally

Before pushing anything, run the full build on your machine. From the repository root, type:

```powershell
.\build.ps1
```

This executes the default task chain: Clean, FormatCheck, Analyze, Security, Test and Package (which builds the module first). If any step fails, the build stops and tells you exactly what went wrong. Fix the issue, run `.\build.ps1` again, and repeat until everything is green. To run a single task, name it: `.\build.ps1 -Task Test`.

While you iterate on code, `.\build.ps1 -Task QuickTest` runs only the unit tests, without coverage and without the integration suite, in a fraction of the time. It is a shortcut, not a gate: run the full `.\build.ps1` before you push.

Test files can run in parallel, one per runspace (`Test.Parallel` in `build\build.settings.psd1`). It is off by default because, measured, it made this suite slower. Still, a file that touches process-wide state, such as `[Console]::Out`, environment variables or the console encoding, must start with a `#pester:no-parallel` line, so that turning it on stays safe.

Builds load .NET assemblies (Pester's among them) that cannot be unloaded from a session. After a dependency version changes, run the build in a fresh process: `powershell.exe -NoProfile -File .\build.ps1`.

The Test task is strict but not absolute: it runs every test in the `tests` folder and measures code coverage, and the build fails if coverage drops below the threshold set by `Test.CoverageThreshold` in `build\build.settings.psd1`. This is not bureaucracy; it is how we guarantee that the module behaves predictably on every supported platform. Write a test for every logical branch you add, including error paths, and aim to keep new code close to fully covered even though the enforced floor is lower. Use Pester's `Mock` command to replace external dependencies such as `git`, `Invoke-RestMethod`, and filesystem cmdlets. This keeps the suite fast and deterministic.

The default chain never rewrites your files: FormatCheck only reports the files that differ from the formatter output. Format and FormatCheck split the files across background jobs, one per processor (`Quality.FormatWorkers` in `build\build.settings.psd1`); set it to `1` to format in the build session instead, for example where background jobs are not allowed. Run `.\build.ps1 -Task Format` to rewrite them in place, review the result with `git diff`, and commit it separately so that the diff remains readable.

## Writing Tests

Tests in this project use Pester 6 (pinned in `build\requirements.psd1`). Each file starts the same way: its `BeforeAll` imports `tests/Helpers/GitMe.TestHelpers.psm1` and calls `Import-GitMeTestModule`, which loads the module once from `src/GitMe.psd1`. Never dot-source files from `src/` in a test: two copies of a function means a mock can hit the wrong one. Test private functions through `InModuleScope GitMe` and mock with `Mock -ModuleName GitMe`.

Test files go through the same FormatCheck and Analyze tasks as the module, so the same style rules apply. Name the `Describe` block after the function under test and the `It` blocks after behaviour, not after implementation. Use `-ForEach` for data-driven cases such as bump rules or HTTP status codes. Keep files, folders and repositories under `TestDrive:` and never use `$global:` variables or `$env:TEMP`, so the suite passes in any order.

When you mock a command, prefer `ParameterFilter` over broad mocks, and match arguments by position (`$Arguments[0] -eq 'add'`) rather than by membership (`$Arguments -contains 'add'` also matches `git remote add`). A broad, unconditional mock can hide the very branch you meant to test. Give every mock a complete behaviour (a default mock plus filtered ones): in Pester 6 a call that matches no `ParameterFilter` fails instead of falling through to the real command. In `-ForEach` data, do not reuse the names of the mocked command's parameters, or a filter ends up comparing a parameter with itself.

If your change touches the public `Invoke-Gitme` function, cover it in `tests/Unit/Public/Invoke-Gitme.Tests.ps1`, where every helper is mocked and the tests check what is called with which parameters, and, when the behaviour is visible from outside, in `tests/Integration/`.

For anything reachable through tab completion, prefer driving the real registered completer through `TabExpansion2` rather than reconstructing its scriptblock by hand in the test — a hand-copied scriptblock validates itself, not the module.

## Handling Secrets in Tests

Never commit a real API token, even a revoked one, to a test file. Use `ConvertTo-GitMeTestSecureString` from the test helpers with an obviously fake value (e.g. `'super-secret-token'`) when a test needs to exercise `-TokenSecure` or `ConvertTo-GitMePlainText`.

## Submitting Your Change

Push your branch to your fork and open a pull request against the upstream `main` branch. The pull-request template will ask for a summary, a list of changes, and a checklist. Fill it out honestly. The checklist includes items such as "I ran .\build.ps1 locally and it passed" and "I added tests for the branches I introduced or changed." These are not suggestions; they are requirements.

Once the pull request is open, the continuous-integration pipeline will run on GitHub Actions. It repeats the same steps you ran locally, but on a clean `windows-latest` runner under Windows PowerShell 5.1, the only PowerShell GitMe targets, ensuring that your change does not depend on anything specific to your machine. Three jobs must pass: **Format, analyzer and security**, **Tests (Windows PowerShell 5.1)** and **Package**. The last one runs only after the first two and uploads the built package as an artifact; test results and coverage are uploaded as well. If the pipeline fails, click into the logs, read the error, fix it, and push again. There is no shame in a red build; every contributor has been there.

A maintainer will review your pull request as soon as possible. Reviewers may ask questions, request changes, or suggest alternatives. This is a conversation, not an interrogation. Respond to each comment, either by making the requested change or by explaining why you chose a different approach. Once the reviewer is satisfied and the pipeline is green, your change will be merged.

After merge, your squashed commit is what the release process reads: its type decides whether the next release is a major, minor or patch version, using the same parser as `-AutoBump`, and its description becomes a line of the changelog.

## Releasing

Releases follow the release pull request model, in `.github/workflows/release.yml`; maintainers run it, contributors never need to.

1. Run the **Release** workflow from the Actions tab. `bump` is `auto` by default, which reads the commits since the last `vX.Y.Z` tag: a breaking change gives a major release, a `feat` a minor one, a `fix` or `perf` a patch. `patch`, `minor` or `major` force a level, but never one below what the commits need. `dry_run` is on by default: the run computes the version and the changelog section, then tests and packages them and uploads the result as artifacts, without pushing or publishing anything. Run it again with `dry_run` off to open the pull request `release/vX.Y.Z`, which changes only `src/GitMe.psd1` and `CHANGELOG.md`.
2. Review the pull request like any other. Correct the changelog section there if needed; it is never edited after the release.
3. Merge it. The same workflow tests and packages the merge commit, attests the provenance of the release assets, tags the commit, creates the GitHub release with the changelog section as its notes, publishes to the PowerShell Gallery, updates the Scoop bucket and opens the pull request in `microsoft/winget-pkgs`. A failed job can be re-run: every step skips what an earlier run already did.

The first release is the exception to step 1: with no version tag yet, it keeps the version in the manifest (1.0.0) and its changelog section lists the whole history. A change to `src/GitMe.psd1` that does not come from a release pull request (an exported command, a tag) publishes nothing, because only the release pull request adds the version's changelog section.

The same steps run locally, without publishing: `.\build.ps1 -Task Bump, ReleaseNotes -Bump auto` writes the version, the changelog section and `out\release-notes.md`, and `.\build.ps1 -Task ReleaseCheck` tells whether the manifest version still needs a release. Undo the local changes with `git restore src/GitMe.psd1 CHANGELOG.md` (or delete `CHANGELOG.md` if it did not exist).

The workflow needs three secrets. `RELEASE_TOKEN` is a fine-grained token with Contents and Pull requests (read and write) on this repository and Contents (read and write) on the Scoop bucket repository; a pull request opened with the workflow's own `GITHUB_TOKEN` would not run the required checks. `PSGALLERY_API_KEY` is a PowerShell Gallery API key, stored in the `release` environment. `WINGET_TOKEN` is a classic token with the `public_repo` scope, which `wingetcreate` needs.

## Code of Conduct

Treat everyone with respect. Harassment, discrimination, and aggressive behaviour are not tolerated. If you see something that violates this standard, contact the maintainers privately. We are here to build useful software together, and that requires a safe, welcoming environment for people of all backgrounds and experience levels.

## Getting Help

If you are stuck at any point, open an issue with the label `question`. Describe what you tried, what you expected, and what happened instead. The community monitors these issues and will help you move forward. There are no stupid questions, only unanswered ones.
