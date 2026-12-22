# Conventional Commits 1.0.0 and Conventional Branch 1.1.0 rules for GitMe.
#
# Single source of truth for the pull-request checks, the version bump
# (-AutoBump and the release workflow) and the changelog. It ships inside the
# module so that GitMe can apply the same rules to the repositories it
# creates.
@{
    Commit = @{
        # Allowed types. Bump: release level the type triggers on its own
        # ('major' comes only from '!' or a BREAKING CHANGE footer).
        # Section: changelog heading ('' keeps the type out of the changelog).
        Types                 = @{
            feat     = @{ Bump = 'minor'; Section = 'Added' }
            fix      = @{ Bump = 'patch'; Section = 'Fixed' }
            perf     = @{ Bump = 'patch'; Section = 'Performance' }
            revert   = @{ Bump = 'none'; Section = 'Reverted' }
            build    = @{ Bump = 'none'; Section = '' }
            chore    = @{ Bump = 'none'; Section = '' }
            ci       = @{ Bump = 'none'; Section = '' }
            docs     = @{ Bump = 'none'; Section = '' }
            refactor = @{ Bump = 'none'; Section = '' }
            style    = @{ Bump = 'none'; Section = '' }
            test     = @{ Bump = 'none'; Section = '' }
        }

        # Changelog layout: breaking changes first, under BreakingSection,
        # then every non-empty Section above, in this order.
        BreakingSection       = 'Breaking Changes'
        SectionOrder          = @('Added', 'Fixed', 'Performance', 'Reverted')

        # <type>[(<scope>)][!]: <description>
        HeaderPattern         = '^(?<type>[a-z]+)(?:\((?<scope>[^()\r\n]*)\))?(?<breaking>!)?: (?<description>\S.*)$'
        ScopePattern          = '^[a-z0-9]+(?:[-./][a-z0-9]+)*$'
        MaxHeaderLength       = 100
        BreakingFooterPattern = '^BREAKING[ -]CHANGE: '
    }

    Branch = @{
        # The type set of Conventional Branch 1.1.0 is fixed: purpose
        # prefixes plus the AI agent prefixes.
        Types              = @('feature', 'feat', 'bugfix', 'fix', 'hotfix', 'release', 'chore', 'ai', 'claude', 'codex', 'copilot', 'cursor')
        Trunk              = @('main', 'master', 'develop')
        # Lowercase letters, digits, hyphens and dots; separators never
        # doubled, adjacent or at either end.
        DescriptionPattern = '^[a-z0-9]+(?:[.-][a-z0-9]+)*$'
        # Documented project extension: Dependabot cannot rename its branches.
        ExemptPrefixes     = @('dependabot/')
    }
}
