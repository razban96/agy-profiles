#Requires -Version 7.0
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.0.0' }

BeforeAll {
    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    $script:ManifestPath = Join-Path $script:RepoRoot 'src\AgyProfiles\AgyProfiles.psd1'
    $script:InstallScript = Join-Path $script:RepoRoot 'install.ps1'
    $script:UninstallScript = Join-Path $script:RepoRoot 'uninstall.ps1'

    $script:OrigProfilesRoot = $env:AGY_PROFILES_ROOT
    $script:OrigActiveProfileEnv = $env:AGY_ACTIVE_PROFILE
    $script:OrigActiveProfileGlobal = $global:AgyActiveProfile
    $script:OrigPromptGlobal = $global:AgyOrigPrompt
    $script:OrigPromptFn = (Get-Item -LiteralPath Function:\prompt -ErrorAction SilentlyContinue)?.ScriptBlock
    $script:OrigAgyFn = (Get-Item -LiteralPath Function:\agy -ErrorAction SilentlyContinue)?.ScriptBlock

    Import-Module -Name $script:ManifestPath -Force -DisableNameChecking
}

AfterAll {
    if ($null -eq $script:OrigProfilesRoot) {
        Remove-Item Env:AGY_PROFILES_ROOT -ErrorAction SilentlyContinue
    } else {
        $env:AGY_PROFILES_ROOT = $script:OrigProfilesRoot
    }

    if ($null -eq $script:OrigActiveProfileEnv) {
        Remove-Item Env:AGY_ACTIVE_PROFILE -ErrorAction SilentlyContinue
    } else {
        $env:AGY_ACTIVE_PROFILE = $script:OrigActiveProfileEnv
    }

    $global:AgyActiveProfile = $script:OrigActiveProfileGlobal
    $global:AgyOrigPrompt = $script:OrigPromptGlobal

    if ($null -ne $script:OrigPromptFn) {
        Set-Item -Path Function:\prompt -Value $script:OrigPromptFn
    }
    if ($null -ne $script:OrigAgyFn) {
        Set-Item -Path Function:\agy -Value $script:OrigAgyFn
    } elseif (Test-Path -LiteralPath Function:\agy) {
        Remove-Item -LiteralPath Function:\agy -Force
    }
}

Describe 'AgyProfiles module manifest and exports' {
    It 'has a valid module manifest' {
        { Test-ModuleManifest -Path $script:ManifestPath -ErrorAction Stop } | Should -Not -Throw
    }

    It 'exports all expected public functions and the agy-status alias' {
        $mod = Get-Module -Name AgyProfiles
        $mod | Should -Not -BeNullOrEmpty

        $expectedFunctions = @(
            'agy-profile-init'
            'agy-profile'
            'agy-use'
            'agy-unuse'
            'agy-tab'
            'agy-win'
            'agy-profiles-status'
            'agy-profile-rm'
        )
        foreach ($fn in $expectedFunctions) {
            $mod.ExportedFunctions.Keys | Should -Contain $fn
        }

        $mod.ExportedAliases.Keys | Should -Contain 'agy-status'
        (Get-Alias -Name 'agy-status').Definition | Should -Be 'agy-profiles-status'
    }

    It 'keeps agy-profile without CmdletBinding so short flags pass through' {
        $cmd = Get-Command -Name agy-profile -Module AgyProfiles
        $cmd.CmdletBinding | Should -BeFalse
    }

    It 'honors AGY_PROFILES_ROOT override via Get-AgyProfilesRoot' {
        $customRoot = Join-Path $TestDrive 'custom-profiles-root'
        $prev = $env:AGY_PROFILES_ROOT
        try {
            $env:AGY_PROFILES_ROOT = $customRoot
            InModuleScope AgyProfiles {
                Get-AgyProfilesRoot
            } | Should -Be $customRoot
        } finally {
            if ($null -eq $prev) {
                Remove-Item Env:AGY_PROFILES_ROOT -ErrorAction SilentlyContinue
            } else {
                $env:AGY_PROFILES_ROOT = $prev
            }
        }
    }

    It 'returns the expected link specification structure from Get-AgyProfileLinkSpec' {
        $sampleProfile = Join-Path $TestDrive 'spec-profile'
        $spec = InModuleScope AgyProfiles -Parameters @{ ProfileDir = $sampleProfile } {
            param($ProfileDir)
            Get-AgyProfileLinkSpec -ProfileDir $ProfileDir
        }
        $spec.DstGemini | Should -Be (Join-Path $sampleProfile '.gemini')
        $spec.FileLinks.Count | Should -Be 3
        $spec.DirLinks.Count | Should -Be 2
        $spec.CliSettingsSrc | Should -Not -BeNullOrEmpty
        $spec.CliSettingsDst | Should -Be (Join-Path $sampleProfile '.gemini\antigravity-cli\settings.json')
    }
}

Describe 'Internal helper functions' {
    It 'compares normalized paths accurately with Test-AgyNormalizedPathEqual' {
        InModuleScope AgyProfiles {
            Test-AgyNormalizedPathEqual 'C:/Users/example/.gemini/' 'c:\users\example\.gemini' | Should -BeTrue
            Test-AgyNormalizedPathEqual '\\?\C:\Users\example\GEMINI.md' 'C:\Users\example\GEMINI.md' | Should -BeTrue
            Test-AgyNormalizedPathEqual '\??\C:\Users\example\skills\' 'C:/Users/example/skills' | Should -BeTrue
            Test-AgyNormalizedPathEqual 'C:\Users\example\a' 'C:\Users\example\b' | Should -BeFalse
            Test-AgyNormalizedPathEqual '' 'C:\Users\example\a' | Should -BeFalse
        }
    }

    It 'classifies read-only vs mutating args accurately with Test-AgyReadOnlyArgs' {
        InModuleScope AgyProfiles {
            Test-AgyReadOnlyArgs @() | Should -BeFalse
            Test-AgyReadOnlyArgs @('--version') | Should -BeTrue
            Test-AgyReadOnlyArgs @('--no-server', '--help') | Should -BeTrue
            Test-AgyReadOnlyArgs @('--no-server', 'login', '--status') | Should -BeTrue
            Test-AgyReadOnlyArgs @('--no-server', 'usage', '--json') | Should -BeTrue
            Test-AgyReadOnlyArgs @('models') | Should -BeTrue
            Test-AgyReadOnlyArgs @('login') | Should -BeFalse
            Test-AgyReadOnlyArgs @('--no-server', '-p', 'do work') | Should -BeFalse
            Test-AgyReadOnlyArgs @('chat') | Should -BeFalse
        }
    }
}

Describe 'agy-profile-init, Get-AgyProfileLinksHealth, and agy-profile-rm (isolated in TestDrive)' {
    BeforeEach {
        $script:FakeRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:FakeHome = Join-Path $script:FakeRoot 'home'
        $script:FakeProfiles = Join-Path $script:FakeRoot 'profiles'
        $script:FakeGemini = Join-Path $script:FakeHome '.gemini'
        $script:FakeSkills = Join-Path $script:FakeGemini 'skills'

        New-Item -ItemType Directory -Force -Path `
            $script:FakeProfiles,
            (Join-Path $script:FakeGemini 'config'),
            (Join-Path $script:FakeGemini 'antigravity-cli'),
            (Join-Path $script:FakeSkills 'sample-skill') | Out-Null

        Set-Content -LiteralPath (Join-Path $script:FakeGemini 'GEMINI.md') -Value '# Shared rules'
        Set-Content -LiteralPath (Join-Path $script:FakeGemini 'settings.json') -Value '{"shared":true}'
        Set-Content -LiteralPath (Join-Path $script:FakeGemini 'config\mcp_config.json') -Value '{"mcpServers":{}}'
        Set-Content -LiteralPath (Join-Path $script:FakeGemini 'antigravity-cli\settings.json') -Value '{"cli":"initial"}'
        Set-Content -LiteralPath (Join-Path $script:FakeSkills 'sample-skill\SKILL.md') -Value 'keep me safe'

        $env:AGY_PROFILES_ROOT = $script:FakeProfiles
        $env:AGY_TEST_FAKE_GEMINI = $script:FakeGemini
        $env:AGY_TEST_FAKE_SKILLS = $script:FakeSkills

        Mock -ModuleName AgyProfiles -CommandName Get-AgyProfileLinkSpec -MockWith {
            param([string]$ProfileDir)
            $dstGemini = Join-Path $ProfileDir '.gemini'
            $fakeGemini = $env:AGY_TEST_FAKE_GEMINI
            $fakeSkills = $env:AGY_TEST_FAKE_SKILLS
            [PSCustomObject]@{
                DstGemini      = $dstGemini
                FileLinks      = [ordered]@{
                    (Join-Path $dstGemini 'GEMINI.md')              = Join-Path $fakeGemini 'GEMINI.md'
                    (Join-Path $dstGemini 'settings.json')          = Join-Path $fakeGemini 'settings.json'
                    (Join-Path $dstGemini 'config\mcp_config.json') = Join-Path $fakeGemini 'config\mcp_config.json'
                }
                DirLinks       = [ordered]@{
                    (Join-Path $dstGemini 'skills')        = $fakeSkills
                    (Join-Path $dstGemini 'config\skills') = $fakeSkills
                }
                CliSettingsSrc = Join-Path $fakeGemini 'antigravity-cli\settings.json'
                CliSettingsDst = Join-Path $dstGemini 'antigravity-cli\settings.json'
            }
        }
    }

    AfterEach {
        Remove-Item Env:AGY_TEST_FAKE_GEMINI -ErrorAction SilentlyContinue
        Remove-Item Env:AGY_TEST_FAKE_SKILLS -ErrorAction SilentlyContinue
    }

    It 'creates directory junctions, linked/hardlinked/copied files, and copy-once cli settings' {
        agy-profile-init -Name 'work' -Quiet

        $profGemini = Join-Path $script:FakeProfiles 'work\.gemini'

        # Directory links must always be Junctions
        foreach ($relDir in @('skills', 'config\skills')) {
            $dirItem = Get-Item -LiteralPath (Join-Path $profGemini $relDir) -Force
            $dirItem.LinkType | Should -Be 'Junction'
            Test-Path -LiteralPath (Join-Path $profGemini "$relDir\sample-skill\SKILL.md") | Should -BeTrue
        }

        # File links exist (SymbolicLink, HardLink, or Copy fallback)
        foreach ($relFile in @('GEMINI.md', 'settings.json', 'config\mcp_config.json')) {
            $filePath = Join-Path $profGemini $relFile
            Test-Path -LiteralPath $filePath | Should -BeTrue
        }

        # antigravity-cli\settings.json is copy-once
        $cliDst = Join-Path $profGemini 'antigravity-cli\settings.json'
        $cliItem = Get-Item -LiteralPath $cliDst -Force
        $cliItem.LinkType | Should -BeNullOrEmpty
        Get-Content -LiteralPath $cliDst -Raw | Should -Match '"cli":"initial"'

        # Modifying local cli settings must not be overwritten by subsequent init
        Set-Content -LiteralPath $cliDst -Value '{"cli":"customized"}'
        agy-profile-init -Name 'work' -Quiet
        Get-Content -LiteralPath $cliDst -Raw | Should -Match '"cli":"customized"'
    }

    It 'reports OK when all links are healthy and WARN when replaced by a regular file' {
        agy-profile-init -Name 'work' -Quiet

        $healthBefore = InModuleScope AgyProfiles { Get-AgyProfileLinksHealth -Name 'work' }
        # When running without Developer Mode, Copy fallback may report WARN:*:copy;
        # SymbolicLink and HardLink both report OK (5/5...).
        $geminiMdDst = Join-Path $script:FakeProfiles 'work\.gemini\GEMINI.md'
        $geminiItem = Get-Item -LiteralPath $geminiMdDst -Force
        if ($geminiItem.LinkType) {
            $healthBefore | Should -Match '^OK \(5/5'
        } else {
            $healthBefore | Should -Match '^WARN:.*:copy'
        }

        # Replace GEMINI.md with a standalone regular file and ensure health reports WARN
        Remove-Item -LiteralPath $geminiMdDst -Force
        Set-Content -LiteralPath $geminiMdDst -Value 'standalone copy'

        $healthAfter = InModuleScope AgyProfiles { Get-AgyProfileLinksHealth -Name 'work' }
        $healthAfter | Should -Match '^WARN:.*GEMINI\.md:copy'
    }

    It 'backs up regular files with a .bak.<timestamp> suffix when -Relink is used' {
        agy-profile-init -Name 'work' -Quiet

        $geminiMdDst = Join-Path $script:FakeProfiles 'work\.gemini\GEMINI.md'
        Remove-Item -LiteralPath $geminiMdDst -Force
        Set-Content -LiteralPath $geminiMdDst -Value 'user customized content'

        agy-profile-init -Name 'work' -Relink -Quiet

        $backups = @(Get-ChildItem -LiteralPath (Split-Path $geminiMdDst -Parent) -Filter 'GEMINI.md.bak.*')
        $backups.Count | Should -Be 1
        Get-Content -LiteralPath $backups[0].FullName -Raw | Should -Match 'user customized content'
        Test-Path -LiteralPath $geminiMdDst | Should -BeTrue
    }

    It 'safely unlinks reparse points in agy-profile-rm WITHOUT deleting target directory contents' {
        agy-profile-init -Name 'work' -Quiet

        $targetSkillFile = Join-Path $script:FakeSkills 'sample-skill\SKILL.md'
        $targetGeminiMd = Join-Path $script:FakeGemini 'GEMINI.md'
        $targetSettings = Join-Path $script:FakeGemini 'settings.json'
        $targetMcp = Join-Path $script:FakeGemini 'config\mcp_config.json'

        Test-Path -LiteralPath $targetSkillFile | Should -BeTrue

        agy-profile-rm -Name 'work' -Confirm:$false

        # Profile directory is completely removed
        Test-Path -LiteralPath (Join-Path $script:FakeProfiles 'work') | Should -BeFalse

        # CRITICAL: real target directory and files MUST still be intact
        Test-Path -LiteralPath $targetSkillFile | Should -BeTrue
        Get-Content -LiteralPath $targetSkillFile -Raw | Should -Match 'keep me safe'
        Test-Path -LiteralPath $targetGeminiMd | Should -BeTrue
        Test-Path -LiteralPath $targetSettings | Should -BeTrue
        Test-Path -LiteralPath $targetMcp | Should -BeTrue
    }

    It 'refuses to remove default and rejects path traversal names' {
        { agy-profile-rm -Name 'default' -Confirm:$false } | Should -Throw "*default*"
        { agy-profile-rm -Name '..\escape' -Confirm:$false } | Should -Throw
        { agy-profile-rm -Name 'nested/name' -Confirm:$false } | Should -Throw
        { agy-profile-rm -Name '.' -Confirm:$false } | Should -Throw
    }
}

Describe 'agy-tab and agy-win -DryRun previews' {
    BeforeEach {
        $script:DryRunDir = Join-Path $TestDrive 'dryrun-work'
        New-Item -ItemType Directory -Force -Path $script:DryRunDir | Out-Null
    }

    It 'produces expected wt.exe preview for agy-tab -DryRun including -EncodedCommand for semicolon args' {
        $captured = @(agy-tab -Name 'work' -Dir $script:DryRunDir -AgyArgs @('-p', 'run tests; summarize') -DryRun 6>&1 | ForEach-Object { $_.ToString() })

        $captured.Count | Should -Be 1
        $line = $captured[0]
        $line | Should -Match '^DRYRUN: wt\.exe -w 0 new-tab --title "agy: work" -d '
        $line | Should -Match '-EncodedCommand ([A-Za-z0-9+/=]+)'

        $b64 = [regex]::Match($line, '-EncodedCommand ([A-Za-z0-9+/=]+)').Groups[1].Value
        $decoded = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($b64))
        $decoded | Should -Match "agy-use 'work' -Start -AgyArgs"
        $decoded | Should -Match 'run tests; summarize'
    }

    It 'produces expected wt.exe preview for agy-win -DryRun using -w new' {
        $captured = @(agy-win -Name 'personal' -Dir $script:DryRunDir -NoStart -DryRun 6>&1 | ForEach-Object { $_.ToString() })

        $captured.Count | Should -Be 1
        $line = $captured[0]
        $line | Should -Match '^DRYRUN: wt\.exe -w new new-tab --title "agy: personal" -d '
        $line | Should -Match "agy-use 'personal'"
    }
}

Describe 'agy-use and agy-unuse session binding' {
    BeforeEach {
        $script:BindProfiles = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Force -Path (Join-Path $script:BindProfiles 'client') | Out-Null
        $env:AGY_PROFILES_ROOT = $script:BindProfiles

        $script:SavedPrompt = (Get-Item -LiteralPath Function:\prompt -ErrorAction SilentlyContinue)?.ScriptBlock
        $script:SavedAgy = (Get-Item -LiteralPath Function:\agy -ErrorAction SilentlyContinue)?.ScriptBlock
        $script:SavedEnv = $env:AGY_ACTIVE_PROFILE
        $script:SavedGlobal = $global:AgyActiveProfile
        $script:SavedOrigPrompt = $global:AgyOrigPrompt
    }

    AfterEach {
        $global:AgyActiveProfile = $script:SavedGlobal
        $global:AgyOrigPrompt = $script:SavedOrigPrompt

        if ($null -eq $script:SavedEnv) {
            Remove-Item Env:AGY_ACTIVE_PROFILE -ErrorAction SilentlyContinue
        } else {
            $env:AGY_ACTIVE_PROFILE = $script:SavedEnv
        }

        if ($null -ne $script:SavedPrompt) {
            Set-Item -Path Function:\prompt -Value $script:SavedPrompt
        }
        if ($null -ne $script:SavedAgy) {
            Set-Item -Path Function:\agy -Value $script:SavedAgy
        } elseif (Test-Path -LiteralPath Function:\agy) {
            Remove-Item -LiteralPath Function:\agy -Force
        }
    }

    It 'binds Function:\agy, prompt, and AGY_ACTIVE_PROFILE then restores them cleanly on agy-unuse' {
        $sentinelPrompt = { 'BASE> ' }
        Set-Item -Path Function:\prompt -Value $sentinelPrompt
        $global:AgyOrigPrompt = $null
        if (Test-Path -LiteralPath Function:\agy) {
            Remove-Item -LiteralPath Function:\agy -Force
        }

        agy-use -Name 'client'

        $env:AGY_ACTIVE_PROFILE | Should -Be 'client'
        $global:AgyActiveProfile | Should -Be 'client'
        (Test-Path -LiteralPath Function:\agy) | Should -BeTrue
        (& (Get-Item Function:\prompt).ScriptBlock) | Should -Match '\[agy:client\]'
        (& (Get-Item Function:\prompt).ScriptBlock) | Should -Match 'BASE> '

        agy-unuse

        $env:AGY_ACTIVE_PROFILE | Should -BeNullOrEmpty
        $global:AgyActiveProfile | Should -BeNullOrEmpty
        (Test-Path -LiteralPath Function:\agy) | Should -BeFalse
        (& (Get-Item Function:\prompt).ScriptBlock) | Should -Be 'BASE> '
    }
}

Describe 'install.ps1 and uninstall.ps1 idempotency (isolated in TestDrive)' {
    It 'installs, updates idempotently, supports -Copy, and cleanly uninstalls' {
        $tmpProfile = Join-Path $TestDrive 'Microsoft.PowerShell_profile.ps1'
        $tmpModuleDir = Join-Path $TestDrive 'Modules\AgyProfiles'
        Set-Content -LiteralPath $tmpProfile -Value '# existing user profile line'

        # First install with -Copy
        & $script:InstallScript -ProfilePath $tmpProfile -ModuleInstallDir $tmpModuleDir -Copy
        Test-Path -LiteralPath (Join-Path $tmpModuleDir 'AgyProfiles.psd1') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $tmpModuleDir 'AgyProfiles.psm1') | Should -BeTrue

        $afterFirst = [System.IO.File]::ReadAllText($tmpProfile)
        $afterFirst | Should -Match '# existing user profile line'
        ([regex]::Matches($afterFirst, '# >>> agy-profiles >>>')).Count | Should -Be 1
        ([regex]::Matches($afterFirst, '# <<< agy-profiles <<<')).Count | Should -Be 1

        # Second install is idempotent (no duplicate marker block)
        & $script:InstallScript -ProfilePath $tmpProfile -ModuleInstallDir $tmpModuleDir -Copy
        $afterSecond = [System.IO.File]::ReadAllText($tmpProfile)
        $afterSecond | Should -Be $afterFirst

        # First uninstall removes only the marked block
        & $script:UninstallScript -ProfilePath $tmpProfile
        $afterUninstall = [System.IO.File]::ReadAllText($tmpProfile)
        $afterUninstall | Should -Match '# existing user profile line'
        $afterUninstall | Should -Not -Match '# >>> agy-profiles >>>'
        $afterUninstall | Should -Not -Match '# <<< agy-profiles <<<'

        # Second uninstall is idempotent
        & $script:UninstallScript -ProfilePath $tmpProfile
        [System.IO.File]::ReadAllText($tmpProfile) | Should -Be $afterUninstall
    }

    It 'respects -WhatIf without modifying the target profile' {
        $whatIfProfile = Join-Path $TestDrive 'whatif_profile.ps1'
        & $script:InstallScript -ProfilePath $whatIfProfile -WhatIf
        Test-Path -LiteralPath $whatIfProfile | Should -BeFalse
    }
}
