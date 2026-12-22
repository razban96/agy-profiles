#Requires -Version 7.0

<#
.SYNOPSIS
    Isolated multi-account profile manager for Google Antigravity CLI (agy) on Windows.
.DESCRIPTION
    Provides isolated profiles under $env:AGY_PROFILES_ROOT (default: ~/.agy-profiles)
    by redirecting USERPROFILE/HOME, enabling AGY_CLI_FORCE_FILE_TOKEN_STORAGE=1,
    and passing --no-server while sharing skills and global config files.
#>

$script:AgyHardLinkHelperReady = $false

function Initialize-AgyHardLinkHelper {
    if ($script:AgyHardLinkHelperReady -or -not $IsWindows) { return }
    if (-not ('AgyProfiles.NativeFileId' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace AgyProfiles
{
    public static class NativeFileId
    {
        private const uint FILE_SHARE_READ = 0x00000001;
        private const uint FILE_SHARE_WRITE = 0x00000002;
        private const uint FILE_SHARE_DELETE = 0x00000004;
        private const uint OPEN_EXISTING = 3;
        private const uint FILE_FLAG_BACKUP_SEMANTICS = 0x02000000;

        [StructLayout(LayoutKind.Sequential)]
        private struct FILETIME
        {
            public uint dwLowDateTime;
            public uint dwHighDateTime;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct BY_HANDLE_FILE_INFORMATION
        {
            public uint FileAttributes;
            public FILETIME CreationTime;
            public FILETIME LastAccessTime;
            public FILETIME LastWriteTime;
            public uint VolumeSerialNumber;
            public uint FileSizeHigh;
            public uint FileSizeLow;
            public uint NumberOfLinks;
            public uint FileIndexHigh;
            public uint FileIndexLow;
        }

        [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern SafeFileHandle CreateFileW(
            string lpFileName,
            uint dwDesiredAccess,
            uint dwShareMode,
            IntPtr lpSecurityAttributes,
            uint dwCreationDisposition,
            uint dwFlagsAndAttributes,
            IntPtr hTemplateFile);

        [DllImport("kernel32.dll", SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        private static extern bool GetFileInformationByHandle(
            SafeFileHandle hFile,
            out BY_HANDLE_FILE_INFORMATION lpFileInformation);

        public static bool AreSameFile(string pathA, string pathB)
        {
            if (string.IsNullOrWhiteSpace(pathA) || string.IsNullOrWhiteSpace(pathB))
                return false;

            using (var hA = CreateFileW(pathA, 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, IntPtr.Zero, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, IntPtr.Zero))
            using (var hB = CreateFileW(pathB, 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, IntPtr.Zero, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, IntPtr.Zero))
            {
                if (hA.IsInvalid || hB.IsInvalid)
                    return false;

                BY_HANDLE_FILE_INFORMATION infoA;
                BY_HANDLE_FILE_INFORMATION infoB;
                if (!GetFileInformationByHandle(hA, out infoA) || !GetFileInformationByHandle(hB, out infoB))
                    return false;

                return infoA.VolumeSerialNumber == infoB.VolumeSerialNumber &&
                       infoA.FileIndexHigh == infoB.FileIndexHigh &&
                       infoA.FileIndexLow == infoB.FileIndexLow;
            }
        }
    }
}
'@ -ErrorAction Stop
    }
    $script:AgyHardLinkHelperReady = $true
}

function Get-AgyProfilesRoot {
    if (-not [string]::IsNullOrWhiteSpace($env:AGY_PROFILES_ROOT)) {
        return $env:AGY_PROFILES_ROOT
    }
    Join-Path $HOME '.agy-profiles'
}

function Get-AgyProfileNames {
    $root = Get-AgyProfilesRoot
    if (-not (Test-Path -LiteralPath $root)) { return @() }
    @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^[a-zA-Z0-9_-]+$' } |
        Sort-Object Name |
        ForEach-Object { $_.Name })
}

function Get-AgyExePath {
    $cmd = Get-Command agy.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    return 'agy.exe'
}

function Get-AgyProfileLinkSpec {
    param([Parameter(Mandatory = $true)][string]$ProfileDir)

    $srcGemini = Join-Path $HOME '.gemini'
    $srcSkills = Join-Path $HOME '.agents\skills'
    if (-not (Test-Path -LiteralPath $srcSkills)) {
        $srcSkills = Join-Path $srcGemini 'skills'
    }

    $geminiMdTarget = Join-Path $srcGemini 'GEMINI.md'
    $geminiMdItem = Get-Item -LiteralPath $geminiMdTarget -Force -ErrorAction SilentlyContinue
    if ($geminiMdItem -and $geminiMdItem.LinkTarget -and [System.IO.Path]::IsPathRooted($geminiMdItem.LinkTarget) -and (Test-Path -LiteralPath $geminiMdItem.LinkTarget)) {
        $geminiMdTarget = $geminiMdItem.LinkTarget
    }

    $dstGemini = Join-Path $ProfileDir '.gemini'
    [PSCustomObject]@{
        DstGemini      = $dstGemini
        FileLinks      = [ordered]@{
            (Join-Path $dstGemini 'GEMINI.md')              = $geminiMdTarget
            (Join-Path $dstGemini 'settings.json')          = Join-Path $srcGemini 'settings.json'
            (Join-Path $dstGemini 'config\mcp_config.json') = Join-Path $srcGemini 'config\mcp_config.json'
        }
        DirLinks       = [ordered]@{
            (Join-Path $dstGemini 'skills')        = $srcSkills
            (Join-Path $dstGemini 'config\skills') = $srcSkills
        }
        CliSettingsSrc = Join-Path $srcGemini 'antigravity-cli\settings.json'
        CliSettingsDst = Join-Path $dstGemini 'antigravity-cli\settings.json'
    }
}

function Test-AgyNormalizedPathEqual {
    param([string]$A, [string]$B)
    if ([string]::IsNullOrWhiteSpace($A) -or [string]::IsNullOrWhiteSpace($B)) { return $false }
    $na = ($A -replace '/', '\') -replace '^(\\\\\?\\|\\\?\?\\)', ''
    $nb = ($B -replace '/', '\') -replace '^(\\\\\?\\|\\\?\?\\)', ''
    if ($na.Length -gt 3) { $na = $na.TrimEnd('\') }
    if ($nb.Length -gt 3) { $nb = $nb.TrimEnd('\') }
    return ($na -ieq $nb)
}

function Test-AgySameVolume {
    param(
        [Parameter(Mandatory = $true)][string]$PathA,
        [Parameter(Mandatory = $true)][string]$PathB
    )
    try {
        $rootA = [System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath($PathA))
        $rootB = [System.IO.Path]::GetPathRoot([System.IO.Path]::GetFullPath($PathB))
        if ([string]::IsNullOrWhiteSpace($rootA) -or [string]::IsNullOrWhiteSpace($rootB)) {
            return $false
        }
        return ($rootA -ieq $rootB)
    } catch {
        return $false
    }
}

function Test-AgyPrivilegeError {
    param([System.Management.Automation.ErrorRecord]$ErrorRecord)
    if (-not $ErrorRecord) { return $false }

    $ex = $ErrorRecord.Exception
    while ($null -ne $ex) {
        if ($ex -is [System.UnauthorizedAccessException]) { return $true }
        if ($ex -is [System.ComponentModel.Win32Exception]) {
            # ERROR_ACCESS_DENIED (5), ERROR_PRIVILEGE_NOT_HELD (1314)
            if ($ex.NativeErrorCode -in @(5, 1314)) { return $true }
        }
        if ($ex.Message -match 'privilege|administrator|admin|symbolic\s*link|developer\s+mode|not\s+held') {
            return $true
        }
        $ex = $ex.InnerException
    }
    return $false
}

function Test-AgyHardLinkMatch {
    param(
        [Parameter(Mandatory = $true)][string]$LinkPath,
        [Parameter(Mandatory = $true)][string]$TargetPath
    )
    if (-not (Test-Path -LiteralPath $LinkPath) -or -not (Test-Path -LiteralPath $TargetPath)) {
        return $false
    }
    if (-not $IsWindows) { return $false }
    try {
        Initialize-AgyHardLinkHelper
        return [AgyProfiles.NativeFileId]::AreSameFile($LinkPath, $TargetPath)
    } catch {
        return $false
    }
}

function New-AgyFileLink {
    param(
        [Parameter(Mandatory = $true)][string]$LinkPath,
        [Parameter(Mandatory = $true)][string]$TargetPath
    )
    try {
        New-Item -ItemType SymbolicLink -Path $LinkPath -Target $TargetPath -ErrorAction Stop | Out-Null
        return 'SymbolicLink'
    } catch {
        if (-not (Test-AgyPrivilegeError -ErrorRecord $_)) {
            throw
        }
        if (Test-AgySameVolume -PathA $LinkPath -PathB $TargetPath) {
            try {
                New-Item -ItemType HardLink -Path $LinkPath -Target $TargetPath -ErrorAction Stop | Out-Null
                return 'HardLink'
            } catch {
                # Fall through to copy if HardLink is unsupported on this filesystem
                $null = $_
            }
        }
        Copy-Item -LiteralPath $TargetPath -Destination $LinkPath -Force -ErrorAction Stop
        return 'Copy'
    }
}

function Get-AgyProfileLinksHealth {
    param([Parameter(Mandatory = $true)][string]$Name)

    if ($Name -eq 'default') { return 'system' }
    $profileDir = Join-Path (Get-AgyProfilesRoot) $Name
    if (-not (Test-Path -LiteralPath $profileDir)) { return 'missing' }

    $spec = Get-AgyProfileLinkSpec -ProfileDir $profileDir
    $ok = 0
    $hardLinks = 0
    $total = $spec.FileLinks.Count + $spec.DirLinks.Count
    $issues = @()

    foreach ($entry in $spec.FileLinks.GetEnumerator()) {
        $label = Split-Path $entry.Key -Leaf
        $item = Get-Item -LiteralPath $entry.Key -Force -ErrorAction SilentlyContinue
        if (-not $item) { $issues += "${label}:missing"; continue }
        if (-not $item.LinkType) { $issues += "${label}:copy"; continue }

        if ($item.LinkType -eq 'HardLink') {
            if (Test-AgyHardLinkMatch -LinkPath $entry.Key -TargetPath $entry.Value) {
                $ok++
                $hardLinks++
            } else {
                $issues += "${label}:badlink"
            }
            continue
        }

        if (-not (Test-AgyNormalizedPathEqual $item.LinkTarget $entry.Value) -or -not (Test-Path -LiteralPath $entry.Key)) {
            $issues += "${label}:badlink"; continue
        }
        $ok++
    }

    foreach ($entry in $spec.DirLinks.GetEnumerator()) {
        $parentName = Split-Path (Split-Path $entry.Key -Parent) -Leaf
        $label = if ($parentName -eq 'config') { 'config\skills' } else { 'skills' }
        $item = Get-Item -LiteralPath $entry.Key -Force -ErrorAction SilentlyContinue
        if (-not $item) { $issues += "${label}:missing"; continue }
        if (-not $item.LinkType) { $issues += "${label}:copy"; continue }
        if (-not (Test-AgyNormalizedPathEqual $item.LinkTarget $entry.Value) -or -not (Test-Path -LiteralPath $entry.Key)) {
            $issues += "${label}:badlink"; continue
        }
        $ok++
    }

    if ($issues.Count -eq 0) {
        if ($hardLinks -gt 0) {
            return "OK ($ok/$total, $hardLinks hardlink)"
        }
        return "OK ($ok/$total)"
    }
    return "WARN: $($issues -join ', ')"
}

function Test-AgyReadOnlyArgs {
    param([string[]]$AgyArgs)
    if (-not $AgyArgs -or $AgyArgs.Count -eq 0) { return $false }

    $readOnlySubcmds = @('usage', 'conversations', 'models', 'agents', 'agent', 'mcp', 'changelog', 'help', 'server')
    for ($i = 0; $i -lt $AgyArgs.Count; $i++) {
        $tok = $AgyArgs[$i]
        if ($tok -in @('--no-server', '--server')) { continue }
        if ($tok -in @('--version', '--help', '-h')) { return $true }
        if ($tok -eq 'login') { return ($AgyArgs -contains '--status' -or $AgyArgs -contains '--help' -or $AgyArgs -contains '-h') }
        if ($tok -in $readOnlySubcmds) { return $true }
        if ($tok.StartsWith('-')) { continue }
        return $false
    }
    return $false
}

function agy-profile-init {
    [CmdletBinding(DefaultParameterSetName = 'Single')]
    param(
        [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Single')]
        [ValidatePattern('^[a-zA-Z0-9_-]+$')]
        [string]$Name,

        [Parameter(Mandatory = $true, ParameterSetName = 'All')]
        [switch]$All,

        [switch]$Relink,
        [switch]$Quiet
    )

    $targets = if ($All) {
        $existingNames = Get-AgyProfileNames
        if ($existingNames.Count -eq 0) {
            if (-not $Quiet) { Write-Host "No profiles found in $(Get-AgyProfilesRoot)." -ForegroundColor DarkGray }
            return
        }
        $existingNames
    } else {
        if ($Name -eq 'default') {
            if (-not $Quiet) { Write-Host "[SKIP] 'default' uses the system ~/.gemini directory." -ForegroundColor DarkGray }
            return
        }
        @($Name)
    }

    $timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $showedHardLinkTip = $false

    foreach ($profName in $targets) {
        if (-not $Quiet -and $All) {
            Write-Host "`n=== Profile: $profName ===" -ForegroundColor Cyan
        }

        $profileDir = Join-Path (Get-AgyProfilesRoot) $profName
        $spec = Get-AgyProfileLinkSpec -ProfileDir $profileDir

        New-Item -ItemType Directory -Force -Path `
            $spec.DstGemini,
            (Join-Path $spec.DstGemini 'config'),
            (Join-Path $spec.DstGemini 'antigravity-cli') | Out-Null

        foreach ($entry in $spec.FileLinks.GetEnumerator()) {
            $linkPath = $entry.Key
            $targetPath = $entry.Value
            if (-not (Test-Path -LiteralPath $targetPath)) {
                if (-not $Quiet) { Write-Host "[SKIP] Missing source: $targetPath" -ForegroundColor DarkGray }
                continue
            }

            $existing = Get-Item -LiteralPath $linkPath -Force -ErrorAction SilentlyContinue
            if ($null -ne $existing) {
                $isGoodLink = $false
                if ($existing.LinkType -eq 'HardLink') {
                    $isGoodLink = Test-AgyHardLinkMatch -LinkPath $linkPath -TargetPath $targetPath
                } elseif ($existing.LinkType) {
                    $isGoodLink = (Test-AgyNormalizedPathEqual $existing.LinkTarget $targetPath) -and (Test-Path -LiteralPath $linkPath)
                }

                if ($isGoodLink) {
                    if (-not $Quiet) {
                        $tag = if ($existing.LinkType -eq 'HardLink') { 'HardLinked' } else { 'Linked' }
                        Write-Host "[OK] ${tag}: $linkPath" -ForegroundColor DarkGray
                    }
                    continue
                }
                if (-not $Relink) {
                    $kind = if ($existing.LinkType) { 'link mismatch/broken' } else { 'regular file (not linked)' }
                    if (-not $Quiet) {
                        Write-Host "[WARN] ${kind}: $linkPath (run 'agy-profile-init $profName -Relink')" -ForegroundColor Yellow
                    }
                    continue
                }

                $bakNote = ''
                if ($existing.LinkType) {
                    Remove-Item -LiteralPath $linkPath -Force
                } else {
                    $bakPath = "$linkPath.bak.$timestamp"
                    Move-Item -LiteralPath $linkPath -Destination $bakPath -Force
                    $bakNote = " (backup: $(Split-Path $bakPath -Leaf))"
                }

                $mode = New-AgyFileLink -LinkPath $linkPath -TargetPath $targetPath
                if (-not $Quiet) {
                    switch ($mode) {
                        'SymbolicLink' {
                            Write-Host "[RELINK] $linkPath -> $targetPath$bakNote" -ForegroundColor Green
                        }
                        'HardLink' {
                            Write-Host "[HARDLINK] $linkPath -> $targetPath$bakNote" -ForegroundColor Cyan
                            if (-not $showedHardLinkTip) {
                                Write-Host 'Tip: Enable Windows Developer Mode if you prefer live symbolic links.' -ForegroundColor DarkGray
                                $showedHardLinkTip = $true
                            }
                        }
                        'Copy' {
                            Write-Host "[WARN] Copied (enable Windows Developer Mode for live symlinks): $linkPath$bakNote" -ForegroundColor Yellow
                        }
                    }
                }
                continue
            }

            $mode = New-AgyFileLink -LinkPath $linkPath -TargetPath $targetPath
            if (-not $Quiet) {
                switch ($mode) {
                    'SymbolicLink' {
                        Write-Host "[LINK] $linkPath -> $targetPath" -ForegroundColor Green
                    }
                    'HardLink' {
                        Write-Host "[HARDLINK] $linkPath -> $targetPath" -ForegroundColor Cyan
                        if (-not $showedHardLinkTip) {
                            Write-Host 'Tip: Enable Windows Developer Mode if you prefer live symbolic links.' -ForegroundColor DarkGray
                            $showedHardLinkTip = $true
                        }
                    }
                    'Copy' {
                        Write-Host "[WARN] Copied (enable Windows Developer Mode for live symlinks): $linkPath" -ForegroundColor Yellow
                    }
                }
            }
        }

        foreach ($entry in $spec.DirLinks.GetEnumerator()) {
            $linkPath = $entry.Key
            $targetPath = $entry.Value
            if (-not (Test-Path -LiteralPath $targetPath)) {
                if (-not $Quiet) { Write-Host "[SKIP] Missing source: $targetPath" -ForegroundColor DarkGray }
                continue
            }

            $existing = Get-Item -LiteralPath $linkPath -Force -ErrorAction SilentlyContinue
            if ($null -ne $existing) {
                $isGoodLink = $existing.LinkType -and (Test-AgyNormalizedPathEqual $existing.LinkTarget $targetPath) -and (Test-Path -LiteralPath $linkPath)
                if ($isGoodLink) {
                    if (-not $Quiet) { Write-Host "[OK] Junction: $linkPath" -ForegroundColor DarkGray }
                    continue
                }
                if (-not $Relink) {
                    $kind = if ($existing.LinkType) { 'junction mismatch/broken' } else { 'regular directory (not junction)' }
                    if (-not $Quiet) {
                        Write-Host "[WARN] ${kind}: $linkPath (run 'agy-profile-init $profName -Relink')" -ForegroundColor Yellow
                    }
                    continue
                }
                if ($existing.Attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint)) {
                    [System.IO.Directory]::Delete($linkPath, $false)
                    New-Item -ItemType Junction -Path $linkPath -Target $targetPath | Out-Null
                    if (-not $Quiet) { Write-Host "[RELINK] $linkPath -> $targetPath" -ForegroundColor Green }
                } else {
                    $bakPath = "$linkPath.bak.$timestamp"
                    Move-Item -LiteralPath $linkPath -Destination $bakPath -Force
                    New-Item -ItemType Junction -Path $linkPath -Target $targetPath | Out-Null
                    if (-not $Quiet) { Write-Host "[RELINK] $linkPath -> $targetPath (backup: $(Split-Path $bakPath -Leaf))" -ForegroundColor Green }
                }
                continue
            }

            New-Item -ItemType Junction -Path $linkPath -Target $targetPath | Out-Null
            if (-not $Quiet) { Write-Host "[JUNCTION] $linkPath -> $targetPath" -ForegroundColor Green }
        }

        if (-not (Test-Path -LiteralPath $spec.CliSettingsSrc)) {
            if (-not $Quiet) { Write-Host "[SKIP] Missing source: $($spec.CliSettingsSrc)" -ForegroundColor DarkGray }
        } elseif ($null -ne (Get-Item -LiteralPath $spec.CliSettingsDst -Force -ErrorAction SilentlyContinue)) {
            if (-not $Quiet) { Write-Host "[OK] Exists: $($spec.CliSettingsDst)" -ForegroundColor DarkGray }
        } else {
            Copy-Item -LiteralPath $spec.CliSettingsSrc -Destination $spec.CliSettingsDst
            if (-not $Quiet) { Write-Host "[COPY] $($spec.CliSettingsDst)" -ForegroundColor Cyan }
        }
    }
}

# Intentionally omits [CmdletBinding()] so short flags (-p, -c, -i, -r) pass through to agy.exe.
function agy-profile {
    param([string]$Name)

    if ([string]::IsNullOrWhiteSpace($Name)) {
        $all = @('default') + @(Get-AgyProfileNames)
        Write-Host "Available agy profiles: $($all -join ', ')" -ForegroundColor Cyan
        Write-Host 'Usage:' -ForegroundColor DarkGray
        Write-Host '  agy-profile <name> [agy args...]     Run one agy command under <name>'
        Write-Host '  agy-use <name> [-Start]              Bind this terminal window to <name>'
        Write-Host '  agy-tab <name> [-Dir path] [-NoStart] Open a new Windows Terminal tab'
        Write-Host '  agy-win <name> [-Dir path] [-NoStart] Open a new Windows Terminal window'
        Write-Host '  agy-status                           Check email, quota & links for all profiles'
        Write-Host '  agy-profile-init -All -Relink        Repair symlinks/junctions on all profiles'
        Write-Host '  agy-profile-rm <name>                Safely unlink and delete a profile'
        return
    }

    if ($Name -ne 'default' -and $Name -notmatch '^[a-zA-Z0-9_-]+$') {
        throw 'Usage: agy-profile <name> [agy args...] (name must match ^[a-zA-Z0-9_-]+$)'
    }

    $agyArgs = @($args)
    $agyExe = Get-AgyExePath

    $invokeArgs = @()
    if ($agyArgs -notcontains '--no-server' -and $agyArgs -notcontains '--server') {
        $invokeArgs += '--no-server'
    }
    if ($agyArgs.Count -gt 0) {
        $invokeArgs += $agyArgs
    }

    $origUserProfile = $env:USERPROFILE
    $origHome = $env:HOME
    $origForceFile = $env:AGY_CLI_FORCE_FILE_TOKEN_STORAGE
    $origTitle = $null
    try { $origTitle = $Host.UI.RawUI.WindowTitle } catch { $null = $_ }

    if ($Name -eq 'default') {
        try {
            Remove-Item Env:AGY_CLI_FORCE_FILE_TOKEN_STORAGE -ErrorAction SilentlyContinue
            try { $Host.UI.RawUI.WindowTitle = 'agy [default]' } catch { $null = $_ }
            & $agyExe @invokeArgs
        }
        finally {
            if ($null -eq $origForceFile) {
                Remove-Item Env:AGY_CLI_FORCE_FILE_TOKEN_STORAGE -ErrorAction SilentlyContinue
            } else {
                $env:AGY_CLI_FORCE_FILE_TOKEN_STORAGE = $origForceFile
            }
            if ($null -ne $origTitle) { try { $Host.UI.RawUI.WindowTitle = $origTitle } catch { $null = $_ } }
        }
        return
    }

    $profileDir = Join-Path (Get-AgyProfilesRoot) $Name
    if (-not (Test-Path -LiteralPath $profileDir)) {
        if (Test-AgyReadOnlyArgs -AgyArgs $agyArgs) {
            Write-Host "Profile '$Name' does not exist yet. Run 'agy-profile $Name login' to create it." -ForegroundColor Yellow
            return
        }
        agy-profile-init -Name $Name -Quiet
    }

    try {
        $env:USERPROFILE = $profileDir
        $env:HOME = $profileDir
        $env:AGY_CLI_FORCE_FILE_TOKEN_STORAGE = '1'
        try { $Host.UI.RawUI.WindowTitle = "agy [$Name]" } catch { $null = $_ }
        & $agyExe @invokeArgs
    }
    finally {
        $env:USERPROFILE = $origUserProfile
        $env:HOME = $origHome
        if ($null -eq $origForceFile) {
            Remove-Item Env:AGY_CLI_FORCE_FILE_TOKEN_STORAGE -ErrorAction SilentlyContinue
        } else {
            $env:AGY_CLI_FORCE_FILE_TOKEN_STORAGE = $origForceFile
        }
        if ($null -ne $origTitle) { try { $Host.UI.RawUI.WindowTitle = $origTitle } catch { $null = $_ } }
    }
}

function agy-unuse {
    $global:AgyActiveProfile = $null
    Remove-Item Env:AGY_ACTIVE_PROFILE -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath Function:\agy) {
        Remove-Item -LiteralPath Function:\agy -Force
    }
    if ($null -ne $global:AgyOrigPrompt) {
        Set-Item -Path Function:\prompt -Value $global:AgyOrigPrompt
        $global:AgyOrigPrompt = $null
    }
    try { $Host.UI.RawUI.WindowTitle = 'PowerShell' } catch { $null = $_ }
    Write-Host 'Cleared active agy profile binding.' -ForegroundColor DarkGray
}

function agy-use {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$Name,

        [switch]$Start,

        [string[]]$AgyArgs = @()
    )

    if ($Name -in @('off', 'clear', 'none')) {
        agy-unuse
        return
    }

    if ($Name -ne 'default' -and $Name -notmatch '^[a-zA-Z0-9_-]+$') {
        throw "Invalid profile name '$Name'. Use 'default', 'off', or match ^[a-zA-Z0-9_-]+$."
    }

    if ($Name -ne 'default') {
        $profileDir = Join-Path (Get-AgyProfilesRoot) $Name
        if (-not (Test-Path -LiteralPath $profileDir)) {
            if ($Start) {
                agy-profile-init -Name $Name -Quiet
            } else {
                Write-Host "Profile '$Name' does not exist yet. Run 'agy-profile-init $Name' or 'agy-use $Name -Start'." -ForegroundColor Yellow
                return
            }
        }
    }

    $global:AgyActiveProfile = $Name
    $env:AGY_ACTIVE_PROFILE = $Name

    function global:agy {
        agy-profile $global:AgyActiveProfile @args
    }

    if ($null -eq $global:AgyOrigPrompt) {
        $existingPrompt = Get-Item -LiteralPath Function:\prompt -ErrorAction SilentlyContinue
        if ($existingPrompt -and $existingPrompt.ScriptBlock) {
            $global:AgyOrigPrompt = $existingPrompt.ScriptBlock
        }
    }

    function global:prompt {
        $basePrompt = if ($null -ne $global:AgyOrigPrompt) {
            & $global:AgyOrigPrompt
        } else {
            "PS $($executionContext.SessionState.Path.CurrentLocation)$('>' * ($nestedPromptLevel + 1)) "
        }
        if ([string]::IsNullOrWhiteSpace($global:AgyActiveProfile)) {
            return $basePrompt
        }
        $tag = if ($Host.UI.SupportsVirtualTerminal) {
            "$([char]27)[36m[agy:$($global:AgyActiveProfile)]$([char]27)[0m "
        } else {
            "[agy:$($global:AgyActiveProfile)] "
        }
        if ($basePrompt.StartsWith("`r`n")) {
            return "`r`n$tag" + $basePrompt.Substring(2)
        }
        if ($basePrompt.StartsWith("`n")) {
            return "`n$tag" + $basePrompt.Substring(1)
        }
        return "$tag$basePrompt"
    }

    try { $Host.UI.RawUI.WindowTitle = "agy: $Name" } catch { $null = $_ }
    Write-Host "Active agy profile: $Name (type 'agy' for commands, 'agy-unuse' to reset)." -ForegroundColor Cyan

    if ($Start) {
        agy-profile $Name @AgyArgs
    }
}

function Invoke-AgyTerminalLaunch {
    param(
        [string[]]$Names,
        [string]$Dir,
        [switch]$NewWindow,
        [switch]$Split,
        [switch]$NoStart,
        [string[]]$AgyArgs,
        [switch]$DryRun
    )

    $wtCmd = Get-Command wt.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $wtCmd -and -not $DryRun) {
        throw 'Windows Terminal (wt.exe) not found in PATH.'
    }

    $resolvedDir = [System.IO.Path]::GetFullPath($Dir)
    if (-not (Test-Path -LiteralPath $resolvedDir)) {
        throw "Directory not found: $resolvedDir"
    }
    if ($resolvedDir.Length -gt 3) {
        $resolvedDir = $resolvedDir.TrimEnd('\')
    }

    $moduleManifest = (Join-Path $PSScriptRoot 'AgyProfiles.psd1') -replace "'", "''"

    $firstLaunch = $true
    foreach ($profName in $Names) {
        if ($profName -ne 'default' -and $profName -notmatch '^[a-zA-Z0-9_-]+$') {
            throw "Invalid profile name '$profName'."
        }

        $windowId = if ($NewWindow -and $firstLaunch) { 'new' } else { '0' }
        $subCmd = if ($Split -and -not $firstLaunch) { 'split-pane' } elseif ($Split -and $Names.Count -eq 1) { 'split-pane' } else { 'new-tab' }
        $title = "agy: $profName"

        $startFlag = if ($NoStart) { '' } else { ' -Start' }
        $pwshArgs = if ($AgyArgs -and $AgyArgs.Count -gt 0 -and -not $NoStart) {
            $quotedArgs = ($AgyArgs | ForEach-Object { "'" + ($_ -replace "'", "''") + "'" }) -join ','
            $script = "if (-not (Get-Command agy-use -ErrorAction SilentlyContinue)) { Import-Module '$moduleManifest' -DisableNameChecking -ErrorAction Stop }; agy-use '$profName' -Start -AgyArgs @($quotedArgs)"
            $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($script))
            @('-NoExit', '-EncodedCommand', $encoded)
        } else {
            @('-NoExit', '-Command', "agy-use '$profName'$startFlag")
        }

        $wtArgs = @('-w', $windowId, $subCmd, '--title', $title, '-d', $resolvedDir, 'pwsh.exe') + $pwshArgs

        if ($DryRun) {
            $preview = ($wtArgs | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join ' '
            Write-Host "DRYRUN: wt.exe $preview" -ForegroundColor Yellow
        } else {
            $psi = [System.Diagnostics.ProcessStartInfo]::new($wtCmd.Source)
            $psi.UseShellExecute = $false
            foreach ($a in $wtArgs) {
                [void]$psi.ArgumentList.Add($a)
            }
            $null = [System.Diagnostics.Process]::Start($psi)
            if ($Names.Count -gt 1) {
                Start-Sleep -Milliseconds 250
            }
        }
        $firstLaunch = $false
    }
}

function agy-tab {
    [CmdletBinding(DefaultParameterSetName = 'Single')]
    param(
        [Parameter(Mandatory = $true, Position = 0, ParameterSetName = 'Single')]
        [string]$Name,

        [Parameter(Mandatory = $true, ParameterSetName = 'All')]
        [switch]$All,

        [Parameter(ParameterSetName = 'All')]
        [switch]$IncludeDefault,

        [string]$Dir = $PWD.Path,
        [switch]$Split,
        [switch]$NoStart,
        [string[]]$AgyArgs = @(),
        [switch]$DryRun
    )

    $names = if ($All) {
        $list = @()
        if ($IncludeDefault) { $list += 'default' }
        $list += @(Get-AgyProfileNames)
        if ($list.Count -eq 0) {
            Write-Host "No profiles found in $(Get-AgyProfilesRoot)." -ForegroundColor Yellow
            return
        }
        $list
    } else {
        @($Name)
    }

    Invoke-AgyTerminalLaunch -Names $names -Dir $Dir -Split:$Split -NoStart:$NoStart -AgyArgs $AgyArgs -DryRun:$DryRun
}

function agy-win {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [string]$Name,

        [string]$Dir = $PWD.Path,
        [switch]$NoStart,
        [string[]]$AgyArgs = @(),
        [switch]$DryRun
    )

    Invoke-AgyTerminalLaunch -Names @($Name) -Dir $Dir -NewWindow -NoStart:$NoStart -AgyArgs $AgyArgs -DryRun:$DryRun
}

function Start-AgyChildCommand {
    param(
        [Parameter(Mandatory = $true)][string]$ExePath,
        [Parameter(Mandatory = $true)][string]$ProfileName,
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )

    $psi = [System.Diagnostics.ProcessStartInfo]::new($ExePath)
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8

    if ($ProfileName -eq 'default') {
        $null = $psi.Environment.Remove('AGY_CLI_FORCE_FILE_TOKEN_STORAGE')
    } else {
        $profileDir = Join-Path (Get-AgyProfilesRoot) $ProfileName
        $psi.Environment['USERPROFILE'] = $profileDir
        $psi.Environment['HOME'] = $profileDir
        $psi.Environment['AGY_CLI_FORCE_FILE_TOKEN_STORAGE'] = '1'
    }

    foreach ($a in $Arguments) {
        [void]$psi.ArgumentList.Add($a)
    }

    $proc = [System.Diagnostics.Process]::Start($psi)
    [PSCustomObject]@{
        ProfileName = $ProfileName
        Process     = $proc
        StdoutTask  = $proc.StandardOutput.ReadToEndAsync()
        StderrTask  = $proc.StandardError.ReadToEndAsync()
    }
}

function Complete-AgyChildCommand {
    param($Handle, [int]$TimeoutMs = 15000)

    $exited = $Handle.Process.WaitForExit($TimeoutMs)
    if (-not $exited) {
        try { $Handle.Process.Kill($true) } catch { $null = $_ }
        return [PSCustomObject]@{
            ProfileName = $Handle.ProfileName
            ExitCode    = -1
            TimedOut    = $true
            Output      = ''
        }
    }

    $out = $Handle.StdoutTask.GetAwaiter().GetResult()
    $err = $Handle.StderrTask.GetAwaiter().GetResult()
    $exit = $Handle.Process.ExitCode
    $Handle.Process.Dispose()

    [PSCustomObject]@{
        ProfileName = $Handle.ProfileName
        ExitCode    = $exit
        TimedOut    = $false
        Output      = (($out, $err | Where-Object { $_ }) -join "`n").Trim()
    }
}

function Format-AgyBucketSummary {
    param($Bucket)
    if (-not $Bucket) { return '-' }
    $pct = '{0}%' -f [math]::Round([double]$Bucket.remaining_fraction * 100)
    if ($Bucket.reset_time) {
        try {
            $localReset = ([datetime]::Parse($Bucket.reset_time, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind)).ToLocalTime()
            return "$pct ($($localReset.ToString('dd.MM HH:mm')))"
        } catch {
            $null = $_
        }
    }
    return $pct
}

function agy-profiles-status {
    [CmdletBinding()]
    param(
        [string[]]$Name,
        [switch]$SkipUsage,
        [int]$TimeoutSec = 15
    )

    $exe = Get-AgyExePath
    $targets = if ($Name -and $Name.Count -gt 0) {
        $Name
    } else {
        @('default') + @(Get-AgyProfileNames)
    }

    $timeoutMs = [Math]::Max(3, $TimeoutSec) * 1000
    $loginHandles = @()
    foreach ($t in $targets) {
        $loginHandles += Start-AgyChildCommand -ExePath $exe -ProfileName $t -Arguments @('--no-server', 'login', '--status')
    }

    $authMap = @{}
    $signedInTargets = @()
    foreach ($h in $loginHandles) {
        $res = Complete-AgyChildCommand -Handle $h -TimeoutMs $timeoutMs
        if ($res.TimedOut) {
            $authMap[$res.ProfileName] = 'timeout'
        } elseif ($res.ExitCode -eq 0 -and $res.Output -match 'Signed in as\s+([^\s(]+)') {
            $authMap[$res.ProfileName] = $Matches[1]
            $signedInTargets += $res.ProfileName
        } else {
            $authMap[$res.ProfileName] = 'signed out'
        }
    }

    $usageMap = @{}
    if (-not $SkipUsage -and $signedInTargets.Count -gt 0) {
        $usageHandles = @()
        foreach ($t in $signedInTargets) {
            $usageHandles += Start-AgyChildCommand -ExePath $exe -ProfileName $t -Arguments @('--no-server', 'usage', '--json')
        }
        foreach ($h in $usageHandles) {
            $res = Complete-AgyChildCommand -Handle $h -TimeoutMs $timeoutMs
            $usageMap[$res.ProfileName] = $res
        }
    }

    $rows = foreach ($t in $targets) {
        $gWeek = '-'
        $g5h = '-'
        $cg = '-'

        if ($usageMap.ContainsKey($t)) {
            $uRes = $usageMap[$t]
            if ($uRes.TimedOut) {
                $gWeek = 'timeout'
            } elseif ($uRes.ExitCode -eq 0) {
                try {
                    $jsonLine = ($uRes.Output -split "`r?`n" | Where-Object { $_.Trim().StartsWith('{') } | Select-Object -Last 1)
                    $parsed = $jsonLine | ConvertFrom-Json -ErrorAction Stop
                    foreach ($grp in @($parsed.command.data.groups)) {
                        if ($grp.name -match 'Gemini') {
                            $wb = $grp.buckets | Where-Object { $_.window -eq 'weekly' -or $_.name -match 'Weekly' } | Select-Object -First 1
                            $hb = $grp.buckets | Where-Object { $_.window -match 'five|5' -or $_.name -match 'Five Hour' } | Select-Object -First 1
                            $gWeek = Format-AgyBucketSummary $wb
                            $g5h = Format-AgyBucketSummary $hb
                        } elseif ($grp.name -match 'Claude|GPT') {
                            $wb = $grp.buckets | Where-Object { $_.window -eq 'weekly' -or $_.name -match 'Weekly' } | Select-Object -First 1
                            $hb = $grp.buckets | Where-Object { $_.window -match 'five|5' -or $_.name -match 'Five Hour' } | Select-Object -First 1
                            $cgParts = @()
                            if ($wb) { $cgParts += ('W:{0}%' -f [math]::Round([double]$wb.remaining_fraction * 100)) }
                            if ($hb) { $cgParts += ('5h:{0}%' -f [math]::Round([double]$hb.remaining_fraction * 100)) }
                            if ($cgParts.Count -gt 0) { $cg = $cgParts -join ' ' }
                        }
                    }
                } catch {
                    $gWeek = 'parse error'
                }
            } else {
                $gWeek = 'error'
            }
        }

        [PSCustomObject]@{
            Profile   = if ($global:AgyActiveProfile -eq $t) { "* $t" } else { $t }
            Account   = $authMap[$t]
            Weekly    = $gWeek
            FiveHour  = $g5h
            ClaudeGPT = $cg
            Links     = Get-AgyProfileLinksHealth -Name $t
        }
    }

    $rows | Format-Table -AutoSize
}

Set-Alias -Name agy-status -Value agy-profiles-status

function agy-profile-rm {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidatePattern('^[a-zA-Z0-9_-]+$')]
        [string]$Name
    )

    if ($Name -eq 'default') {
        throw "Refusing to remove the 'default' system profile."
    }

    $root = [System.IO.Path]::GetFullPath((Get-AgyProfilesRoot)).TrimEnd('\', '/')
    $profileDir = [System.IO.Path]::GetFullPath((Join-Path $root $Name))
    $sep = [System.IO.Path]::DirectorySeparatorChar
    if (-not $profileDir.StartsWith("$root$sep", [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Resolved path '$profileDir' is outside '$root'."
    }
    if (-not (Test-Path -LiteralPath $profileDir)) {
        Write-Host "Profile '$Name' does not exist." -ForegroundColor DarkGray
        return
    }

    if (-not $PSCmdlet.ShouldProcess($profileDir, "Unlink all symlinks/junctions and delete profile '$Name'")) {
        return
    }

    # Unlink all reparse points without ever traversing into their targets
    $stack = [System.Collections.Generic.Stack[string]]::new()
    $stack.Push($profileDir)
    while ($stack.Count -gt 0) {
        $current = $stack.Pop()
        foreach ($entry in Get-ChildItem -LiteralPath $current -Force -ErrorAction Stop) {
            if ($entry.Attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint)) {
                if ($entry.PSIsContainer) {
                    [System.IO.Directory]::Delete($entry.FullName, $false)
                    Write-Host "[UNLINK DIR] $($entry.FullName)" -ForegroundColor DarkYellow
                } else {
                    Remove-Item -LiteralPath $entry.FullName -Force
                    Write-Host "[UNLINK FILE] $($entry.FullName)" -ForegroundColor DarkYellow
                }
            } elseif ($entry.PSIsContainer) {
                $stack.Push($entry.FullName)
            }
        }
    }

    # Double-check zero reparse points remain before recursive delete
    $checkStack = [System.Collections.Generic.Stack[string]]::new()
    $checkStack.Push($profileDir)
    while ($checkStack.Count -gt 0) {
        $current = $checkStack.Pop()
        foreach ($entry in Get-ChildItem -LiteralPath $current -Force -ErrorAction Stop) {
            if ($entry.Attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint)) {
                throw "Safety abort: reparse point still present at '$($entry.FullName)'."
            }
            if ($entry.PSIsContainer) { $checkStack.Push($entry.FullName) }
        }
    }

    Remove-Item -LiteralPath $profileDir -Recurse -Force
    if ($global:AgyActiveProfile -eq $Name) {
        agy-unuse
    }
    Write-Host "Removed profile '$Name' safely." -ForegroundColor Green
}

$script:AgyProfileCompleter = {
    param($commandName, $parameterName, $wordToComplete, $commandAst, $fakeBoundParameters)
    $null = $parameterName, $commandAst, $fakeBoundParameters
    $candidates = @('default') + @(Get-AgyProfileNames)
    if ($commandName -eq 'agy-use') { $candidates += 'off' }
    $candidates | Where-Object { $_ -like "$wordToComplete*" } | ForEach-Object {
        [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', "agy profile '$_'")
    }
}

Register-ArgumentCompleter -CommandName 'agy-profile-init', 'agy-profile-rm', 'agy-use', 'agy-tab', 'agy-win', 'agy-profiles-status', 'agy-status' -ParameterName 'Name' -ScriptBlock $script:AgyProfileCompleter
Register-ArgumentCompleter -CommandName 'agy-profile' -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    $null = $cursorPosition
    if ($commandAst.CommandElements.Count -le 2) {
        $candidates = @('default') + @(Get-AgyProfileNames)
        $candidates | Where-Object { $_ -like "$wordToComplete*" } | ForEach-Object {
            [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', "agy profile '$_'")
        }
    }
}

Export-ModuleMember -Function @(
    'agy-profile-init'
    'agy-profile'
    'agy-use'
    'agy-unuse'
    'agy-tab'
    'agy-win'
    'agy-profiles-status'
    'agy-profile-rm'
) -Alias 'agy-status'
