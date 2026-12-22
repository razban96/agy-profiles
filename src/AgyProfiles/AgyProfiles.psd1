@{
    RootModule        = 'AgyProfiles.psm1'
    ModuleVersion     = '1.0.0'
    GUID              = '54288a4e-8e45-4e77-af56-eec5e005526c'
    Author            = 'razban96'
    CompanyName       = 'Community'
    Copyright         = '(c) 2026 razban96. All rights reserved.'
    Description       = 'Isolated multi-account profile manager for Google Antigravity CLI (agy) on Windows.'
    PowerShellVersion = '7.0'

    FunctionsToExport = @(
        'agy-profile-init'
        'agy-profile'
        'agy-use'
        'agy-unuse'
        'agy-tab'
        'agy-win'
        'agy-profiles-status'
        'agy-profile-rm'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @(
        'agy-status'
    )

    PrivateData       = @{
        PSData = @{
            Tags         = @('Antigravity', 'agy', 'CLI', 'Profiles', 'MultiAccount', 'Windows', 'PowerShell')
            LicenseUri   = 'https://github.com/razban96/agy-profiles/blob/main/LICENSE'
            ProjectUri   = 'https://github.com/razban96/agy-profiles'
            ReleaseNotes = 'Initial public release with symlink/hardlink/copy fallback, safe reparse-point removal, and Windows Terminal launcher support.'
        }
    }
}
