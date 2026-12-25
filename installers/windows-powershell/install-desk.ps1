#Requires -Version 5.1
<#
.SYNOPSIS
  Installs the pinned Vanta Desk release for the current Windows user.

.DESCRIPTION
  Downloads the pinned Vanta Desk release zip for this architecture, verifies
  its SHA-256 against suite.manifest.json (fails closed on a mismatch),
  installs %USERPROFILE%\.local\bin\vanta-desk.exe, creates the gateway token
  file %USERPROFILE%\.config\vanta-desk\gateway.env only if it is absent, and
  registers the per-user logon Scheduled Task "Vanta Desk" that serves on
  127.0.0.1:18790 only.

  Safe and idempotent: existing files are backed up to
  %USERPROFILE%\rollback\vanta-suite-windows-<timestamp>\ before they are
  replaced, and an existing gateway token is never rotated. Secret files are
  ACL-restricted to the current user. Tokens are never printed.

.PARAMETER DryRun
  Print the planned actions without changing anything. -WhatIf does the same.

.PARAMETER NoStart
  Install files and register the task, but do not start it.

.PARAMETER Manifest
  Path to an alternate suite.manifest.json.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$DryRun,
    [switch]$NoStart,
    [string]$Manifest
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'VantaSuite.Common.ps1')

$IsDry = Test-VantaDryRun ([bool]$DryRun)
$Paths = Get-VantaPaths
$TaskName = 'Vanta Desk'
$M = Get-VantaManifest -Path $Manifest

$Desk = $M.components.'vanta-desk'
$Target = Get-VantaDeskTarget
$Asset = $Desk.assets.$Target
if (-not $Asset) { throw "manifest has no asset for $Target" }
$ExpectedSha = "$($Asset.sha256)".ToLowerInvariant()
if ($ExpectedSha -notmatch '^[0-9a-f]{64}$') { throw "manifest checksum for $Target is not a SHA-256 hex digest" }
if ("$($Desk.bind)" -ne '127.0.0.1:18790') { throw 'manifest vanta-desk bind must be 127.0.0.1:18790' }
$Url = "$($Desk.release.base_url)/$($Asset.file)"
$RollbackDir = New-VantaRollbackDir

Write-VantaLog 'Vanta Desk installer (Windows)'
Write-VantaLog "  vanta-desk:   $($Desk.release.tag) ($Target)"
Write-VantaLog "  archive:      $Url"
Write-VantaLog "  sha256:       $ExpectedSha"
Write-VantaLog "  bind:         $($Desk.bind)"
Write-VantaLog "  rollback dir: $RollbackDir"

$InstalledVersion = ''
if (Test-Path -LiteralPath $Paths.DeskBin) {
    try { $InstalledVersion = (& $Paths.DeskBin version 2>$null | Select-Object -First 1) } catch { $InstalledVersion = '' }
}
$BinCurrent = ($InstalledVersion -and "$InstalledVersion".Contains("$($Desk.release.version)"))

if ($IsDry) {
    if ($BinCurrent) {
        Write-VantaLog "[dry-run] keep $($Paths.DeskBin) (already $($Desk.release.version))"
    } else {
        Write-VantaLog "[dry-run] download $($Asset.file), verify SHA-256 (fail closed on mismatch), install $($Paths.DeskBin)"
        Backup-VantaPath -Path $Paths.DeskBin -Name 'vanta-desk.exe' -RollbackDir $RollbackDir -DryRun $true
    }
    if (Test-Path -LiteralPath $Paths.DeskEnvFile) {
        Write-VantaLog "[dry-run] keep existing $($Paths.DeskEnvFile) (token unchanged)"
    } else {
        Write-VantaLog "[dry-run] create $($Paths.DeskEnvFile) with a new random token, ACL restricted to the current user"
    }
    Write-VantaLog "[dry-run] write wrapper $($Paths.DeskWrapper)"
    Write-VantaLog "[dry-run] register per-user logon Scheduled Task '$TaskName' (loopback 127.0.0.1:18790)"
    if ($NoStart) { Write-VantaLog "[dry-run] skip starting '$TaskName' (-NoStart)" }
    else { Write-VantaLog "[dry-run] start '$TaskName' and check http://127.0.0.1:18790/healthz" }
    Write-VantaLog '[dry-run] no changes made'
    return
}

# ---------------------------------------------------------------- binary
if ($BinCurrent) {
    Write-VantaLog "Keeping $($Paths.DeskBin) (already $InstalledVersion)"
} else {
    Backup-VantaPath -Path $Paths.DeskBin -Name 'vanta-desk.exe' -RollbackDir $RollbackDir -DryRun $false
    $Work = Join-Path ([System.IO.Path]::GetTempPath()) ("vanta-suite-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $Work | Out-Null
    try {
        $Zip = Join-Path $Work $Asset.file
        Write-VantaLog "Downloading $($Asset.file)"
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -UseBasicParsing -Uri $Url -OutFile $Zip
        $ActualSha = (Get-FileHash -LiteralPath $Zip -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($ActualSha -ne $ExpectedSha) {
            throw "SHA-256 mismatch for $($Asset.file): expected $ExpectedSha, got $ActualSha. Refusing to install."
        }
        Write-VantaLog 'SHA-256 verified'
        $Extract = Join-Path $Work 'extract'
        Expand-Archive -LiteralPath $Zip -DestinationPath $Extract -Force
        $Exe = Get-ChildItem -LiteralPath $Extract -Recurse -Filter 'vanta-desk.exe' | Select-Object -First 1
        if (-not $Exe) { throw "vanta-desk.exe not found in $($Asset.file)" }
        New-Item -ItemType Directory -Force -Path $Paths.BinDir | Out-Null
        Copy-Item -LiteralPath $Exe.FullName -Destination ($Paths.DeskBin + '.new') -Force
        Move-Item -LiteralPath ($Paths.DeskBin + '.new') -Destination $Paths.DeskBin -Force
        Write-VantaLog "Installed $($Paths.DeskBin)"
    } finally {
        Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# ---------------------------------------------------------------- token
New-Item -ItemType Directory -Force -Path $Paths.DeskConfigDir | Out-Null
Protect-VantaPath -Path $Paths.DeskConfigDir
if ((Test-Path -LiteralPath $Paths.DeskEnvFile) -and ((Get-Item -LiteralPath $Paths.DeskEnvFile).Length -gt 0)) {
    Protect-VantaPath -Path $Paths.DeskEnvFile
    Write-VantaLog "Keeping existing $($Paths.DeskEnvFile) (token unchanged)"
} else {
    $Token = New-VantaToken
    if ($Token.Length -ne 64) { throw 'failed to generate a gateway token' }
    Write-VantaTextFile -Path $Paths.DeskEnvFile -Content "VANTA_DESK_GATEWAY_TOKEN=$Token`n"
    $Token = $null
    Protect-VantaPath -Path $Paths.DeskEnvFile
    Write-VantaLog "Created $($Paths.DeskEnvFile) with a new gateway token (ACL restricted to the current user)"
}
New-Item -ItemType Directory -Force -Path $Paths.DeskDataDir | Out-Null
New-Item -ItemType Directory -Force -Path $Paths.LogDir | Out-Null

# ---------------------------------------------------------------- wrapper
$Wrapper = @"
# Vanta Desk Scheduled Task wrapper (loopback only). Generated by install-desk.ps1.
`$ErrorActionPreference = 'Continue'
`$envFile = Join-Path `$env:USERPROFILE '.config\vanta-desk\gateway.env'
if (-not (Test-Path -LiteralPath `$envFile)) { exit 1 }
foreach (`$line in (Get-Content -LiteralPath `$envFile)) {
    if (`$line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*`$') {
        [Environment]::SetEnvironmentVariable(`$Matches[1], `$Matches[2].Trim('"'), 'Process')
    }
}
`$dataDir = Join-Path `$env:USERPROFILE '.local\share\vanta-desk'
New-Item -ItemType Directory -Force -Path `$dataDir | Out-Null
`$logDir = Join-Path `$env:USERPROFILE '.local\state\vanta-suite'
New-Item -ItemType Directory -Force -Path `$logDir | Out-Null
`$exe = Join-Path `$env:USERPROFILE '.local\bin\vanta-desk.exe'
& `$exe serve --bind 127.0.0.1:18790 --audit-db (Join-Path `$dataDir 'audit.db') *>> (Join-Path `$logDir 'vanta-desk.log')
exit `$LASTEXITCODE
"@
if (Test-Path -LiteralPath $Paths.DeskWrapper) {
    Backup-VantaPath -Path $Paths.DeskWrapper -Name 'run-vanta-desk.ps1' -RollbackDir $RollbackDir -DryRun $false
}
Write-VantaTextFile -Path $Paths.DeskWrapper -Content ($Wrapper + "`n")
Write-VantaLog "Wrote $($Paths.DeskWrapper)"

# ---------------------------------------------------------------- task
Register-VantaScheduledTask -Name $TaskName -Wrapper $Paths.DeskWrapper -Description 'Vanta Desk loopback gateway (127.0.0.1:18790)'
Write-VantaLog "Registered Scheduled Task '$TaskName'"

if ($NoStart) {
    Write-VantaLog "Skipped starting '$TaskName' (-NoStart)"
    return
}
Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
Start-ScheduledTask -TaskName $TaskName
if (-not (Wait-VantaHttp -Url 'http://127.0.0.1:18790/healthz' -Seconds 30)) {
    throw "Vanta Desk did not answer http://127.0.0.1:18790/healthz (see $($Paths.LogDir)\vanta-desk.log)"
}
Write-VantaLog 'http://127.0.0.1:18790/healthz OK'
Write-VantaLog 'Vanta Desk install complete.'
