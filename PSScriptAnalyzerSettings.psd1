@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # Interactive CLI output uses colored status messages
        'PSAvoidUsingWriteHost'
        # Ergonomic CLI command names (agy-profile, agy-use, agy-tab, etc.)
        'PSUseApprovedVerbs'
        # Public profile command uses plural noun (agy-profiles-status)
        'PSUseSingularNouns'
        # agy-use / agy-unuse share active profile state with global:agy and global:prompt
        'PSAvoidGlobalVars'
    )
}
