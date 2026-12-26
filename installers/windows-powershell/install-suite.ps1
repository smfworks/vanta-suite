#Requires -Version 5.1
<#
.SYNOPSIS
  Installs the pinned Vanta Desk and Vanta Prime releases for the current Windows user.

.DESCRIPTION
  Runs install-desk.ps1 (pinned, SHA-256 verified Vanta Desk release, Scheduled
  Task "Vanta Desk", 127.0.0.1:18790) and then install-prime.ps1 (pinned Vanta
  Prime release, Scheduled Task "Vanta Prime", 127.0.0.1:18789, wired to Vanta
  Desk). Existing tokens are never rotated. Tokens are never printed.

.PARAMETER DryRun
  Print the planned actions without changing anything. -WhatIf does the same.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$DryRun,
    [switch]$NoStart,
    [switch]$SkipDesk,
    [switch]$SkipGuard,
    [switch]$SkipPrime,
    [switch]$SkipBuild,
    [string]$PrimeDir,
    [string]$Manifest
)

$ErrorActionPreference = 'Stop'

$common = @{}
if ($DryRun) { $common.DryRun = $true }
if ($WhatIfPreference) { $common.WhatIf = $true }
if ($NoStart) { $common.NoStart = $true }
if ($Manifest) { $common.Manifest = $Manifest }

Write-Output 'Vanta AI Agent Suite installer (Windows)'

if ($SkipDesk) {
    Write-Output 'Skipping Vanta Desk (-SkipDesk)'
} else {
    & (Join-Path $PSScriptRoot 'install-desk.ps1') @common
}

if ($SkipGuard) {
    Write-Output 'Skipping Vanta Guard (-SkipGuard)'
} else {
    & (Join-Path $PSScriptRoot 'install-guard.ps1') @common
}

if ($SkipPrime) {
    Write-Output 'Skipping Vanta Prime (-SkipPrime)'
} else {
    $primeArgs = @{}
    foreach ($k in $common.Keys) { $primeArgs[$k] = $common[$k] }
    if ($SkipGuard) { $primeArgs.SkipGuard = $true }
    if ($SkipBuild) { $primeArgs.SkipBuild = $true }
    if ($PrimeDir) { $primeArgs.PrimeDir = $PrimeDir }
    & (Join-Path $PSScriptRoot 'install-prime.ps1') @primeArgs
}

Write-Output 'Vanta Suite install finished.'
