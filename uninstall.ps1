#Requires -Version 7.0

<#
.SYNOPSIS
    Removes the AgyProfiles loader block from your PowerShell profile.
.DESCRIPTION
    Idempotently removes only the block between:
      # >>> agy-profiles >>>
      # <<< agy-profiles <<<
    without modifying any other content in your profile or deleting any saved profiles.
.PARAMETER ProfilePath
    Path to the PowerShell profile script to clean up. Defaults to $PROFILE.
.EXAMPLE
    ./uninstall.ps1
.EXAMPLE
    ./uninstall.ps1 -ProfilePath $PROFILE.CurrentUserAllHosts -WhatIf
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$ProfilePath = $PROFILE
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($ProfilePath)) {
    throw 'ProfilePath cannot be empty.'
}

$resolvedProfilePath = [System.IO.Path]::GetFullPath($ProfilePath)
if (-not (Test-Path -LiteralPath $resolvedProfilePath)) {
    Write-Host "[OK] Profile file not found (nothing to remove): $resolvedProfilePath" -ForegroundColor DarkGray
    return
}

$existingContent = [System.IO.File]::ReadAllText($resolvedProfilePath)
$pattern = '(?ms)(?:\r?\n)*^# >>> agy-profiles >>>.*?^# <<< agy-profiles <<<(?:\r?\n)*'

if ($existingContent -notmatch $pattern) {
    Write-Host "[OK] No agy-profiles block found in $resolvedProfilePath" -ForegroundColor DarkGray
    return
}

$match = [System.Text.RegularExpressions.Regex]::Match($existingContent, $pattern)
$hasBefore = $match.Index -gt 0
$hasAfter = ($match.Index + $match.Length) -lt $existingContent.Length
$replacement = if (-not $hasBefore) {
    ''
} elseif (-not $hasAfter) {
    [Environment]::NewLine
} else {
    "$([Environment]::NewLine)$([Environment]::NewLine)"
}
$newContent = $existingContent.Substring(0, $match.Index) + $replacement + $existingContent.Substring($match.Index + $match.Length)
if (-not [string]::IsNullOrEmpty($newContent) -and -not $newContent.EndsWith("`n")) {
    $newContent += [Environment]::NewLine
}

if ($PSCmdlet.ShouldProcess($resolvedProfilePath, 'Remove agy-profiles loader block from PowerShell profile')) {
    [System.IO.File]::WriteAllText($resolvedProfilePath, $newContent, [System.Text.UTF8Encoding]::new($false))
    Write-Host "[OK] Removed agy-profiles block from $resolvedProfilePath" -ForegroundColor Green
    Write-Host 'Note: Saved profiles in ~/.agy-profiles (or $env:AGY_PROFILES_ROOT) were not modified.' -ForegroundColor DarkGray
}
