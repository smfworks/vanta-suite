# Exercise the generated credential checks without registering a task or starting Prime.
$ErrorActionPreference = 'Stop'
$source = Get-Content -Raw (Join-Path $PSScriptRoot '../installers/windows-powershell/install-prime.ps1')
$start = $source.IndexOf('`$guardEnvFile =')
$end = $source.IndexOf('`$env:VANTA_HOST =', $start)
$template = $source.Substring($start, $end - $start)
$profileBefore = $env:USERPROFILE
$tokenBefore = $env:VANTA_GUARD_TOKEN
$urlBefore = $env:VANTA_GUARD_URL
$temp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
try {
    $env:USERPROFILE = $temp
    $dir = New-Item -ItemType Directory -Force (Join-Path $temp '.config/vanta-guard')
    $file = Join-Path $dir.FullName 'guard.env'
    foreach ($SkipGuard in @($true, $false)) {
        $wrapper = [scriptblock]::Create($ExecutionContext.InvokeCommand.ExpandString($template))
        foreach ($value in @($null, '', ' ', 'fixture')) {
            Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue
            if ($null -ne $value) { Set-Content -LiteralPath $file -Value "VANTA_GUARD_TOKEN=$value" }
            $env:VANTA_GUARD_TOKEN = 'inherited'
            $blocked = $false
            try { & $wrapper } catch {
                if ($_.Exception.Message -ne 'Required Guard token unavailable') { throw }
                $blocked = $true
            }
            if ($blocked -ne (-not $SkipGuard -and $value -ne 'fixture')) { throw 'Unexpected startup decision' }
            if ($value -eq 'fixture' -and $env:VANTA_GUARD_TOKEN -ne $value) { throw 'Token missing' }
        }
    }
} finally {
    $env:USERPROFILE = $profileBefore
    $env:VANTA_GUARD_TOKEN = $tokenBefore
    $env:VANTA_GUARD_URL = $urlBefore
    Remove-Item -LiteralPath $temp -Recurse -Force
}
