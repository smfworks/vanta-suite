#Requires -Version 5.1
<#
.SYNOPSIS
  Installs or updates the pinned Vanta Prime release for the current Windows user.

.DESCRIPTION
  Clones or updates Vanta Prime at the release tag pinned in suite.manifest.json
  into %USERPROFILE%\src\vanta-prime, checks that the tag resolves to the pinned
  commit, builds it with pnpm, initializes %USERPROFILE%\.vanta-prime if needed,
  and registers the per-user logon Scheduled Task "Vanta Prime" that serves on
  127.0.0.1:18789 only.

  When the Vanta Desk gateway token file
  %USERPROFILE%\.config\vanta-desk\gateway.env exists, the task wrapper loads it
  and sets VANTA_DESK_URL=http://127.0.0.1:18790, so Vanta Prime is wired to
  Vanta Desk.

  Safe and idempotent: existing files are backed up to
  %USERPROFILE%\rollback\vanta-suite-windows-<timestamp>\ before they are
  replaced. An existing Vanta Prime home or token is never rotated or removed.
  Tokens are never printed.

.PARAMETER DryRun
  Print the planned actions without changing anything. -WhatIf does the same.

.PARAMETER NoStart
  Install files and register the task, but do not start it.

.PARAMETER SkipBuild
  Do not run pnpm install/build (reuse an existing build).

.PARAMETER PrimeDir
  Vanta Prime checkout directory (default %USERPROFILE%\src\vanta-prime).

.PARAMETER Manifest
  Path to an alternate suite.manifest.json.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [switch]$DryRun,
    [switch]$NoStart,
    [switch]$SkipBuild,
    [string]$PrimeDir,
    [string]$Manifest
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'VantaSuite.Common.ps1')

$IsDry = Test-VantaDryRun ([bool]$DryRun)
$Paths = Get-VantaPaths
if (-not $PrimeDir) {
    if ($env:VANTA_PRIME_DIR) { $PrimeDir = $env:VANTA_PRIME_DIR } else { $PrimeDir = $Paths.PrimeDir }
}
$PrimeHome = $Paths.PrimeHome
if ($env:VANTA_HOME) { $PrimeHome = $env:VANTA_HOME }
$TaskName = 'Vanta Prime'
$M = Get-VantaManifest -Path $Manifest
$Prime = $M.components.'vanta-prime'
$Tag = "$($Prime.source.tag)"
$Commit = "$($Prime.source.commit)".ToLowerInvariant()
if ($Commit -notmatch '^[0-9a-f]{40}$') { throw 'manifest vanta-prime commit is not a full SHA' }
if ("$($Prime.bind)" -ne '127.0.0.1:18789') { throw 'manifest vanta-prime bind must be 127.0.0.1:18789' }
$GitUrl = $env:VANTA_PRIME_GIT_URL
if (-not $GitUrl) { $GitUrl = "https://github.com/$($Prime.repository).git" }
$RollbackDir = New-VantaRollbackDir

$Git = Find-VantaCommand 'git'
$Node = Find-VantaCommand 'node'
$Pnpm = $null
if ($env:PNPM_BIN -and (Test-Path -LiteralPath $env:PNPM_BIN)) { $Pnpm = $env:PNPM_BIN }
if (-not $Pnpm) {
    $candidates = @()
    if ($env:APPDATA) { $candidates += (Join-Path $env:APPDATA 'npm\pnpm.cmd') }
    if ($env:LOCALAPPDATA) { $candidates += (Join-Path $env:LOCALAPPDATA 'pnpm\pnpm.exe') }
    $Pnpm = Find-VantaCommand 'pnpm' $candidates
}

if (-not $Git) { throw 'git is required but was not found on PATH' }
if (-not $Node) {
    if ($IsDry) { $Node = '(node not found)' } else { throw 'Node.js >= 22 is required but node was not found on PATH' }
}
if (-not $SkipBuild -and -not $Pnpm) {
    if ($IsDry) { $Pnpm = '(pnpm not found)' }
    else { throw 'pnpm >= 9 is required but was not found. Install it (npm install -g pnpm) or set PNPM_BIN.' }
}
if ((Test-Path -LiteralPath $Node)) {
    $NodeMajor = [int](& $Node -p "process.versions.node.split('.')[0]")
    if ($NodeMajor -lt 22) { throw "Node.js >= 22 is required (found $(& $Node -v))" }
}

Write-VantaLog 'Vanta Prime installer (Windows)'
Write-VantaLog "  vanta-prime:  $Tag @ $Commit"
Write-VantaLog "  checkout:     $PrimeDir"
Write-VantaLog "  home:         $PrimeHome"
Write-VantaLog "  node:         $Node"
Write-VantaLog "  pnpm:         $(if ($SkipBuild) { 'skipped (-SkipBuild)' } else { $Pnpm })"
Write-VantaLog "  bind:         $($Prime.bind)"
if (Read-VantaDeskToken -EnvFile $Paths.DeskEnvFile) {
    Write-VantaLog '  vanta-desk:   token file present; wrapper will wire VANTA_DESK_URL=http://127.0.0.1:18790'
} else {
    Write-VantaLog "  vanta-desk:   no token file at $($Paths.DeskEnvFile); Vanta Prime starts without the Desk wiring"
}
Write-VantaLog "  rollback dir: $RollbackDir"

$CurrentCommit = ''
if (Test-Path -LiteralPath $PrimeDir) {
    if (-not (Test-Path -LiteralPath (Join-Path $PrimeDir '.git'))) {
        throw "$PrimeDir exists but is not a git checkout; move it aside or pass -PrimeDir"
    }
    $CurrentCommit = (& $Git -C $PrimeDir rev-parse HEAD).Trim().ToLowerInvariant()
    $dirty = (& $Git -C $PrimeDir status --porcelain --untracked-files=no | Out-String).Trim()
    if ($dirty) { throw "$PrimeDir has uncommitted changes to tracked files; refusing to change it" }
}
$SourceCurrent = ($CurrentCommit -eq $Commit)

if ($IsDry) {
    if (-not (Test-Path -LiteralPath $PrimeDir)) {
        Write-VantaLog "[dry-run] git clone $GitUrl $PrimeDir and check out $Tag"
    } elseif (-not $SourceCurrent) {
        Write-VantaLog "[dry-run] fetch and check out $Tag in $PrimeDir (currently $CurrentCommit)"
    } else {
        Write-VantaLog "[dry-run] keep $PrimeDir (already at $Tag)"
    }
    if (-not $SkipBuild) { Write-VantaLog "[dry-run] cd $PrimeDir; pnpm install --frozen-lockfile; pnpm build" }
    if (Test-Path -LiteralPath (Join-Path $PrimeHome 'gateway.token')) {
        Write-VantaLog "[dry-run] keep existing $PrimeHome (already initialized)"
    } else {
        Write-VantaLog "[dry-run] node packages/cli/dist/bin.js init --home $PrimeHome"
    }
    Write-VantaLog "[dry-run] write wrapper $($Paths.PrimeWrapper)"
    Write-VantaLog "[dry-run] register per-user logon Scheduled Task '$TaskName' (loopback 127.0.0.1:18789)"
    if ($NoStart) { Write-VantaLog "[dry-run] skip starting '$TaskName' (-NoStart)" }
    else { Write-VantaLog "[dry-run] start '$TaskName' and check http://127.0.0.1:18789/health" }
    Write-VantaLog '[dry-run] no changes made'
    return
}

# ---------------------------------------------------------------- source
if (-not (Test-Path -LiteralPath $PrimeDir)) {
    $parent = Split-Path -Parent $PrimeDir
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
    Write-VantaLog "Cloning $GitUrl"
    & $Git clone --quiet $GitUrl $PrimeDir
    if ($LASTEXITCODE -ne 0) { throw "git clone failed: $GitUrl" }
}
if (-not $SourceCurrent) {
    & $Git -C $PrimeDir fetch --quiet --tags origin
    if ($LASTEXITCODE -ne 0) { throw 'git fetch failed' }
    $tagCommit = (& $Git -C $PrimeDir rev-parse -q --verify "refs/tags/$Tag^{commit}" 2>$null)
    if (-not $tagCommit) { throw "tag $Tag not found in $PrimeDir" }
    $tagCommit = "$tagCommit".Trim().ToLowerInvariant()
    if ($tagCommit -ne $Commit) { throw "tag $Tag points to $tagCommit, manifest pins $Commit" }
    if ($CurrentCommit) {
        New-Item -ItemType Directory -Force -Path $RollbackDir | Out-Null
        Write-VantaTextFile -Path (Join-Path $RollbackDir 'vanta-prime-previous-commit.txt') -Content "$CurrentCommit`n"
        Write-VantaLog "  backup: previous checkout commit $CurrentCommit recorded in $RollbackDir"
    }
    & $Git -C $PrimeDir checkout --quiet --detach $Commit
    if ($LASTEXITCODE -ne 0) { throw "git checkout $Commit failed" }
}
$Actual = (& $Git -C $PrimeDir rev-parse HEAD).Trim().ToLowerInvariant()
if ($Actual -ne $Commit) { throw "checkout is at $Actual, expected $Commit" }
Write-VantaLog "Vanta Prime source at $Actual"

# ---------------------------------------------------------------- build
$CliBin = Join-Path $PrimeDir 'packages\cli\dist\bin.js'
if (-not $SkipBuild) {
    if ((-not $SourceCurrent) -or (-not (Test-Path -LiteralPath $CliBin))) {
        Write-VantaLog 'Installing dependencies and building Vanta Prime'
        Push-Location $PrimeDir
        try {
            & $Pnpm install --frozen-lockfile
            if ($LASTEXITCODE -ne 0) { throw 'pnpm install failed' }
            & $Pnpm build
            if ($LASTEXITCODE -ne 0) { throw 'pnpm build failed' }
        } finally { Pop-Location }
    } else {
        Write-VantaLog 'Build output present and source unchanged; skipping build'
    }
}
if (-not (Test-Path -LiteralPath $CliBin)) { throw "build output missing: $CliBin" }

# ---------------------------------------------------------------- init
$PrimeToken = Join-Path $PrimeHome 'gateway.token'
if (Test-Path -LiteralPath $PrimeToken) {
    Write-VantaLog "Keeping existing $PrimeHome (already initialized)"
} else {
    & $Node $CliBin init --home $PrimeHome | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'vanta init failed' }
    Write-VantaLog "Initialized $PrimeHome"
}
if (Test-Path -LiteralPath $PrimeHome) { Protect-VantaPath -Path $PrimeHome }
if (Test-Path -LiteralPath $PrimeToken) { Protect-VantaPath -Path $PrimeToken }

# ---------------------------------------------------------------- wrapper
New-Item -ItemType Directory -Force -Path $Paths.PrimeConfigDir | Out-Null
Protect-VantaPath -Path $Paths.PrimeConfigDir
New-Item -ItemType Directory -Force -Path $Paths.LogDir | Out-Null
$NodeLiteral = $Node.Replace("'", "''")
$PrimeDirLiteral = $PrimeDir.Replace("'", "''")
$PrimeHomeLiteral = $PrimeHome.Replace("'", "''")
$Wrapper = @"
# Vanta Prime Scheduled Task wrapper (loopback only). Generated by install-prime.ps1.
# Loads the Vanta Desk gateway token from gateway.env when present. Never prints it.
`$ErrorActionPreference = 'Continue'
`$node = '$NodeLiteral'
`$primeDir = '$PrimeDirLiteral'
`$primeHome = '$PrimeHomeLiteral'
`$env:PATH = (Split-Path -Parent `$node) + ';' + `$env:PATH
`$envFile = Join-Path `$env:USERPROFILE '.config\vanta-desk\gateway.env'
if (Test-Path -LiteralPath `$envFile) {
    foreach (`$line in (Get-Content -LiteralPath `$envFile)) {
        if (`$line -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*`$') {
            [Environment]::SetEnvironmentVariable(`$Matches[1], `$Matches[2].Trim('"'), 'Process')
        }
    }
    if (`$env:VANTA_DESK_GATEWAY_TOKEN) {
        if (-not `$env:VANTA_DESK_URL) { `$env:VANTA_DESK_URL = 'http://127.0.0.1:18790' }
        if (-not `$env:VANTA_DESK_TOKEN) { `$env:VANTA_DESK_TOKEN = `$env:VANTA_DESK_GATEWAY_TOKEN }
    }
}
`$guardEnvFile = Join-Path $env:USERPROFILE '.config\vanta-guard\guard.env'
if (Test-Path -LiteralPath $guardEnvFile) {
    foreach ($line in Get-Content -LiteralPath $guardEnvFile) {
        if ($line -match '^VANTA_GUARD_TOKEN=(.+)
`$env:VANTA_PORT = '18789'
`$logDir = Join-Path `$env:USERPROFILE '.local\state\vanta-suite'
New-Item -ItemType Directory -Force -Path `$logDir | Out-Null
& `$node (Join-Path `$primeDir 'packages\cli\dist\bin.js') start --foreground --home `$primeHome --host 127.0.0.1 --port 18789 *>> (Join-Path `$logDir 'vanta-prime.log')
exit `$LASTEXITCODE
"@
if (Test-Path -LiteralPath $Paths.PrimeWrapper) {
    Backup-VantaPath -Path $Paths.PrimeWrapper -Name 'run-vanta-prime.ps1' -RollbackDir $RollbackDir -DryRun $false
}
Write-VantaTextFile -Path $Paths.PrimeWrapper -Content ($Wrapper + "`n")
Write-VantaLog "Wrote $($Paths.PrimeWrapper)"

# ---------------------------------------------------------------- task
Register-VantaScheduledTask -Name $TaskName -Wrapper $Paths.PrimeWrapper -Description 'Vanta Prime loopback gateway (127.0.0.1:18789)'
Write-VantaLog "Registered Scheduled Task '$TaskName'"

if ($NoStart) {
    Write-VantaLog "Skipped starting '$TaskName' (-NoStart)"
    return
}
Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
Start-ScheduledTask -TaskName $TaskName
if (-not (Wait-VantaHttp -Url 'http://127.0.0.1:18789/health' -Seconds 90)) {
    throw "Vanta Prime did not answer http://127.0.0.1:18789/health (see $($Paths.LogDir)\vanta-prime.log)"
}
Write-VantaLog 'http://127.0.0.1:18789/health OK'
Write-VantaLog 'Vanta Prime install complete. Operator Console: http://127.0.0.1:18789/#/activity/desk'
) {
            $env:VANTA_GUARD_TOKEN = $Matches[1].Trim()
            if (-not $env:VANTA_GUARD_URL) { $env:VANTA_GUARD_URL = 'http://127.0.0.1:18791' }
        }
    }
}
$env:VANTA_HOST = '127.0.0.1'
`$env:VANTA_PORT = '18789'
`$logDir = Join-Path `$env:USERPROFILE '.local\state\vanta-suite'
New-Item -ItemType Directory -Force -Path `$logDir | Out-Null
& `$node (Join-Path `$primeDir 'packages\cli\dist\bin.js') start --foreground --home `$primeHome --host 127.0.0.1 --port 18789 *>> (Join-Path `$logDir 'vanta-prime.log')
exit `$LASTEXITCODE
"@
if (Test-Path -LiteralPath $Paths.PrimeWrapper) {
    Backup-VantaPath -Path $Paths.PrimeWrapper -Name 'run-vanta-prime.ps1' -RollbackDir $RollbackDir -DryRun $false
}
Write-VantaTextFile -Path $Paths.PrimeWrapper -Content ($Wrapper + "`n")
Write-VantaLog "Wrote $($Paths.PrimeWrapper)"

# ---------------------------------------------------------------- task
Register-VantaScheduledTask -Name $TaskName -Wrapper $Paths.PrimeWrapper -Description 'Vanta Prime loopback gateway (127.0.0.1:18789)'
Write-VantaLog "Registered Scheduled Task '$TaskName'"

if ($NoStart) {
    Write-VantaLog "Skipped starting '$TaskName' (-NoStart)"
    return
}
Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
Start-ScheduledTask -TaskName $TaskName
if (-not (Wait-VantaHttp -Url 'http://127.0.0.1:18789/health' -Seconds 90)) {
    throw "Vanta Prime did not answer http://127.0.0.1:18789/health (see $($Paths.LogDir)\vanta-prime.log)"
}
Write-VantaLog 'http://127.0.0.1:18789/health OK'
Write-VantaLog 'Vanta Prime install complete. Operator Console: http://127.0.0.1:18789/#/activity/desk'
