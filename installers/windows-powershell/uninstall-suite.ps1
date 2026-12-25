#Requires -Version 5.1
<#
.SYNOPSIS
  Removes the Vanta Suite Scheduled Tasks and installed files for the current Windows user.

.DESCRIPTION
  Stops and unregisters the "Vanta Prime" and "Vanta Desk" Scheduled Tasks and
  removes their wrapper scripts and the installed vanta-desk.exe. The Vanta
  Prime checkout, the Vanta Prime home, the Vanta Desk audit database, and the
  gateway token file are preserved unless -Purge is passed. Everything removed
  is first copied to %USERPROFILE%\rollback\vanta-suite-windows-uninstall-<timestamp>\.
  Tokens are never printed.

.PARAMETER DryRun
  Print the planned actions without changing anything. -WhatIf does the same.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$DryRun,
    [switch]$Purge,
    [switch]$KeepDesk,
    [switch]$KeepPrime
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'VantaSuite.Common.ps1')

$IsDry = Test-VantaDryRun ([bool]$DryRun)
$Paths = Get-VantaPaths
$PrimeDir = $Paths.PrimeDir
if ($env:VANTA_PRIME_DIR) { $PrimeDir = $env:VANTA_PRIME_DIR }
$PrimeHome = $Paths.PrimeHome
if ($env:VANTA_HOME) { $PrimeHome = $env:VANTA_HOME }
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$BackupDir = Join-Path $Paths.RollbackRoot "vanta-suite-windows-uninstall-$stamp"

function Remove-VantaTask {
    param([string]$Name)
    if ($IsDry) { Write-VantaLog "[dry-run] stop and unregister Scheduled Task '$Name' (if present)"; return }
    if (Test-VantaScheduledTask -Name $Name) {
        Stop-ScheduledTask -TaskName $Name -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -TaskName $Name -Confirm:$false
        Write-VantaLog "Unregistered Scheduled Task '$Name'"
    }
}

function Remove-VantaInstalled {
    param([string]$Path, [string]$Name)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    if ($IsDry) { Write-VantaLog "[dry-run] back up $Path -> $(Join-Path $BackupDir $Name) and remove it"; return }
    New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
    Copy-Item -LiteralPath $Path -Destination (Join-Path $BackupDir $Name) -Recurse -Force
    Remove-Item -LiteralPath $Path -Recurse -Force
    Write-VantaLog "removed $Path (backup: $(Join-Path $BackupDir $Name))"
}

Write-VantaLog 'Vanta AI Agent Suite uninstaller (Windows)'

if (-not $KeepPrime) {
    Remove-VantaTask -Name 'Vanta Prime'
    Remove-VantaInstalled -Path $Paths.PrimeWrapper -Name 'run-vanta-prime.ps1'
} else {
    Write-VantaLog 'Keeping Vanta Prime (-KeepPrime)'
}

if (-not $KeepDesk) {
    Remove-VantaTask -Name 'Vanta Desk'
    Remove-VantaInstalled -Path $Paths.DeskWrapper -Name 'run-vanta-desk.ps1'
    Remove-VantaInstalled -Path $Paths.DeskBin -Name 'vanta-desk.exe'
} else {
    Write-VantaLog 'Keeping Vanta Desk (-KeepDesk)'
}

if ($Purge) {
    if (-not $KeepDesk) {
        Remove-VantaInstalled -Path $Paths.DeskEnvFile -Name 'gateway.env'
        Remove-VantaInstalled -Path $Paths.DeskDataDir -Name 'vanta-desk-data'
    }
    if (-not $KeepPrime) {
        Remove-VantaInstalled -Path $PrimeHome -Name 'vanta-prime-home'
        Remove-VantaInstalled -Path $PrimeDir -Name 'vanta-prime-checkout'
    }
} else {
    Write-VantaLog "preserved $($Paths.DeskDataDir) (audit database), $($Paths.DeskEnvFile), $PrimeHome, and $PrimeDir; pass -Purge to remove them"
}

Write-VantaLog 'Vanta Suite uninstall finished.'
