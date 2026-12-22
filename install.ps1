#Requires -Version 7.0

<#
.SYNOPSIS
    Installs the AgyProfiles PowerShell module loader block into your PowerShell profile.
.DESCRIPTION
    Idempotently adds or updates a clearly marked block:
      # >>> agy-profiles >>>
      ...
      # <<< agy-profiles <<<
    in the target profile file (defaults to $PROFILE, CurrentUserCurrentHost).
    By default, imports directly from this repository's src/AgyProfiles directory.
    Pass -Copy to copy the module files into a user PSModulePath directory (or -ModuleInstallDir).
.PARAMETER ProfilePath
    Path to the PowerShell profile script to update. Defaults to $PROFILE.
.PARAMETER ModuleInstallDir
    Directory containing (or, with -Copy, receiving) AgyProfiles.psd1 and AgyProfiles.psm1.
    Defaults to '<repo>/src/AgyProfiles' (without -Copy) or the first user PSModulePath entry
    under $HOME joined with 'AgyProfiles' (with -Copy).
.PARAMETER Copy
    Copies AgyProfiles.psd1 and AgyProfiles.psm1 into ModuleInstallDir before wiring the profile.
.EXAMPLE
    ./install.ps1
.EXAMPLE
    ./install.ps1 -Copy
.EXAMPLE
    ./install.ps1 -ProfilePath $PROFILE.CurrentUserAllHosts -WhatIf
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$ProfilePath = $PROFILE,
    [string]$ModuleInstallDir,
    [switch]$Copy
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$sourceDir = Join-Path $PSScriptRoot 'src\AgyProfiles'
if (-not (Test-Path -LiteralPath (Join-Path $sourceDir 'AgyProfiles.psd1'))) {
    throw "Module source not found at '$sourceDir'."
}

if ([string]::IsNullOrWhiteSpace($ModuleInstallDir)) {
    if ($Copy) {
        $userModulesRoot = ($env:PSModulePath -split [System.IO.Path]::PathSeparator |
            Where-Object { $_ -and $_.StartsWith($HOME, [System.StringComparison]::OrdinalIgnoreCase) } |
            Select-Object -First 1)
        if (-not $userModulesRoot) {
            $userModulesRoot = Join-Path $HOME 'Documents\PowerShell\Modules'
        }
        $ModuleInstallDir = Join-Path $userModulesRoot 'AgyProfiles'
    } else {
        $ModuleInstallDir = $sourceDir
    }
}

$resolvedModuleDir = [System.IO.Path]::GetFullPath($ModuleInstallDir)

if ($Copy) {
    if ($PSCmdlet.ShouldProcess($resolvedModuleDir, "Copy AgyProfiles module files from '$sourceDir'")) {
        New-Item -ItemType Directory -Force -Path $resolvedModuleDir | Out-Null
        Copy-Item -LiteralPath (Join-Path $sourceDir 'AgyProfiles.psd1') -Destination (Join-Path $resolvedModuleDir 'AgyProfiles.psd1') -Force
        Copy-Item -LiteralPath (Join-Path $sourceDir 'AgyProfiles.psm1') -Destination (Join-Path $resolvedModuleDir 'AgyProfiles.psm1') -Force
        Write-Host "[COPY] Module installed to $resolvedModuleDir" -ForegroundColor Cyan
    }
}

$manifestPath = Join-Path $resolvedModuleDir 'AgyProfiles.psd1'
$escapedManifest = $manifestPath -replace "'", "''"

$markerStart = '# >>> agy-profiles >>>'
$markerEnd = '# <<< agy-profiles <<<'
$block = @(
    $markerStart
    "if (Test-Path -LiteralPath '$escapedManifest') {"
    "    Import-Module -Name '$escapedManifest' -DisableNameChecking -ErrorAction Stop"
    '}'
    $markerEnd
) -join [Environment]::NewLine

if ([string]::IsNullOrWhiteSpace($ProfilePath)) {
    throw 'ProfilePath cannot be empty.'
}
$resolvedProfilePath = [System.IO.Path]::GetFullPath($ProfilePath)
$profileDir = Split-Path -Path $resolvedProfilePath -Parent

$existingContent = ''
if (Test-Path -LiteralPath $resolvedProfilePath) {
    $existingContent = [System.IO.File]::ReadAllText($resolvedProfilePath)
}

$pattern = '(?ms)^# >>> agy-profiles >>>.*?^# <<< agy-profiles <<<\r?\n?'
if ($existingContent -match $pattern) {
    $safeReplacement = ("$block$([Environment]::NewLine)").Replace('$', '$$')
    $newContent = [System.Text.RegularExpressions.Regex]::Replace($existingContent, $pattern, $safeReplacement)
} elseif ([string]::IsNullOrWhiteSpace($existingContent)) {
    $newContent = "$block$([Environment]::NewLine)"
} else {
    $trimmed = $existingContent.TrimEnd()
    $newContent = "$trimmed$([Environment]::NewLine)$([Environment]::NewLine)$block$([Environment]::NewLine)"
}

if ($existingContent -eq $newContent) {
    Write-Host "[OK] agy-profiles block already up to date in $resolvedProfilePath" -ForegroundColor DarkGray
    return
}

if ($PSCmdlet.ShouldProcess($resolvedProfilePath, 'Write agy-profiles loader block to PowerShell profile')) {
    if (-not (Test-Path -LiteralPath $profileDir)) {
        New-Item -ItemType Directory -Force -Path $profileDir | Out-Null
    }
    [System.IO.File]::WriteAllText($resolvedProfilePath, $newContent, [System.Text.UTF8Encoding]::new($false))
    Write-Host "[OK] Updated $resolvedProfilePath" -ForegroundColor Green
    Write-Host "Restart PowerShell or run: . '$resolvedProfilePath'" -ForegroundColor DarkGray
}
