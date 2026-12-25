# Vanta AI Agent Suite: shared helpers for the Windows PowerShell installers.
# Dot-sourced by install-desk.ps1, install-prime.ps1, install-suite.ps1, and
# uninstall-suite.ps1. Compatible with Windows PowerShell 5.1 and PowerShell 7.
# Tokens and secrets are never printed.

Set-StrictMode -Version 2.0

$script:VantaSuiteRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path

function Get-VantaManifest {
    param([string]$Path)
    if (-not $Path) { $Path = Join-Path $script:VantaSuiteRoot 'suite.manifest.json' }
    if (-not (Test-Path -LiteralPath $Path)) { throw "manifest not found: $Path" }
    return (Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json)
}

function Get-VantaHome {
    if ($env:USERPROFILE) { return $env:USERPROFILE }
    return $HOME
}

function Get-VantaPaths {
    $h = Get-VantaHome
    return [ordered]@{
        BinDir          = Join-Path $h '.local\bin'
        DeskBin         = Join-Path $h '.local\bin\vanta-desk.exe'
        DeskConfigDir   = Join-Path $h '.config\vanta-desk'
        DeskEnvFile     = Join-Path $h '.config\vanta-desk\gateway.env'
        DeskWrapper     = Join-Path $h '.config\vanta-desk\run-vanta-desk.ps1'
        DeskDataDir     = Join-Path $h '.local\share\vanta-desk'
        DeskAuditDb     = Join-Path $h '.local\share\vanta-desk\audit.db'
        GuardBin        = Join-Path $h '.local\bin\vanta-guard.exe'
        GuardConfigDir  = Join-Path $h '.config\vanta-guard'
        GuardEnvFile    = Join-Path $h '.config\vanta-guard\guard.env'
        GuardWrapper    = Join-Path $h '.config\vanta-guard\run-vanta-guard.ps1'
        GuardDataDir    = Join-Path $h '.local\share\vanta-guard'
        GuardAuditDb    = Join-Path $h '.local\share\vanta-guard\audit.db'
        PrimeConfigDir  = Join-Path $h '.config\vanta-prime'
        PrimeWrapper    = Join-Path $h '.config\vanta-prime\run-vanta-prime.ps1'
        PrimeDir        = Join-Path $h 'src\vanta-prime'
        PrimeHome       = Join-Path $h '.vanta-prime'
        PrimeTokenFile  = Join-Path $h '.vanta-prime\gateway.token'
        LogDir          = Join-Path $h '.local\state\vanta-suite'
        RollbackRoot    = Join-Path $h 'rollback'
    }
}

function Write-VantaLog {
    param([string]$Message)
    Write-Output $Message
}

function Test-VantaDryRun {
    # True when -DryRun was passed or -WhatIf is in effect.
    param([bool]$DryRun)
    if ($DryRun) { return $true }
    if ($WhatIfPreference) { return $true }
    return $false
}

function Get-VantaDeskTarget {
    $arch = $env:PROCESSOR_ARCHITEW6432
    if (-not $arch) { $arch = $env:PROCESSOR_ARCHITECTURE }
    if (-not $arch) { $arch = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString() }
    switch -Regex ("$arch") {
        '^(AMD64|x86_64|X64)$' { return 'x86_64-pc-windows-msvc' }
        '^ARM64$'         { return 'aarch64-pc-windows-msvc' }
        default           { throw "unsupported architecture: $arch" }
    }
}

function New-VantaRollbackDir {
    param([string]$Kind = 'windows')
    $p = Get-VantaPaths
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    return (Join-Path $p.RollbackRoot "vanta-suite-$Kind-$stamp")
}

function Backup-VantaPath {
    param(
        [string]$Path,
        [string]$Name,
        [string]$RollbackDir,
        [bool]$DryRun
    )
    if (-not (Test-Path -LiteralPath $Path)) { return }
    if (Test-VantaDryRun $DryRun) {
        Write-VantaLog "[dry-run] back up $Path -> $(Join-Path $RollbackDir $Name)"
        return
    }
    New-Item -ItemType Directory -Force -Path $RollbackDir | Out-Null
    Copy-Item -LiteralPath $Path -Destination (Join-Path $RollbackDir $Name) -Recurse -Force
    Write-VantaLog "  backup: $Path -> $(Join-Path $RollbackDir $Name)"
}

function Protect-VantaPath {
    # Restrict a file or directory to the current user (and SYSTEM), removing inherited ACEs.
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User
    $system = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-18')
    $isDir = (Get-Item -LiteralPath $Path -Force).PSIsContainer
    if ($isDir) {
        $acl = New-Object System.Security.AccessControl.DirectorySecurity
        $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($sid, 'FullControl', $inherit, 'None', 'Allow')))
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($system, 'FullControl', $inherit, 'None', 'Allow')))
    } else {
        $acl = New-Object System.Security.AccessControl.FileSecurity
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($sid, 'FullControl', 'Allow')))
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($system, 'FullControl', 'Allow')))
    }
    $acl.SetAccessRuleProtection($true, $false)
    Set-Acl -LiteralPath $Path -AclObject $acl
}

function New-VantaToken {
    $bytes = New-Object byte[] 32
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
    return (($bytes | ForEach-Object { $_.ToString('x2') }) -join '')
}

function Write-VantaTextFile {
    # Write UTF-8 without BOM and with LF line endings.
    param([string]$Path, [string]$Content)
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content, $enc)
}

function Read-VantaDeskToken {
    # Returns the token from gateway.env, or $null. Never prints it.
    param([string]$EnvFile)
    if (-not (Test-Path -LiteralPath $EnvFile)) { return $null }
    foreach ($line in (Get-Content -LiteralPath $EnvFile)) {
        if ($line -match '^\s*VANTA_DESK_GATEWAY_TOKEN\s*=\s*(.+?)\s*$') {
            return $Matches[1].Trim('"').Trim("'")
        }
    }
    return $null
}

function Get-VantaPowerShellExe {
    $exe = Join-Path $PSHOME 'powershell.exe'
    if (Test-Path -LiteralPath $exe) { return $exe }
    $exe = Join-Path $PSHOME 'pwsh.exe'
    if (Test-Path -LiteralPath $exe) { return $exe }
    return 'powershell.exe'
}

function Test-VantaScheduledTask {
    param([string]$Name)
    if (-not (Get-Command Get-ScheduledTask -ErrorAction SilentlyContinue)) { return $false }
    return [bool](Get-ScheduledTask -TaskName $Name -ErrorAction SilentlyContinue)
}

function Register-VantaScheduledTask {
    # Per-user logon task that runs a hidden PowerShell wrapper.
    param(
        [string]$Name,
        [string]$Wrapper,
        [string]$Description
    )
    $ps = Get-VantaPowerShellExe
    $arg = "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$Wrapper`""
    $action = New-ScheduledTaskAction -Execute $ps -Argument $arg
    $user = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) `
        -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $Name -Action $action -Trigger $trigger -Principal $principal `
        -Settings $settings -Description $Description -Force | Out-Null
}

function Wait-VantaHttp {
    param([string]$Url, [int]$Seconds = 60)
    for ($i = 0; $i -lt $Seconds; $i++) {
        try {
            $r = Invoke-WebRequest -UseBasicParsing -Uri $Url -TimeoutSec 5
            if ($r.StatusCode -ge 200 -and $r.StatusCode -lt 500) { return $true }
        } catch { }
        Start-Sleep -Seconds 1
    }
    return $false
}

function Find-VantaCommand {
    param([string]$Name, [string[]]$Candidates = @())
    $cmd = Get-Command $Name -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    foreach ($c in $Candidates) {
        if ($c -and (Test-Path -LiteralPath $c)) { return $c }
    }
    return $null
}
