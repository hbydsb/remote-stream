# Deploy scripts from this repo to a runtime folder and register autostart.
# Usage:
#   powershell -ExecutionPolicy Bypass -File .\scripts\deploy.ps1
#   powershell -ExecutionPolicy Bypass -File .\scripts\deploy.ps1 -Dest C:\Tools\remote-stream
param(
    [string]$Dest = 'C:\Tools\remote-stream'
)

$ErrorActionPreference = 'Stop'

$repo = Split-Path -Parent $PSScriptRoot
$src  = Join-Path $repo 'scripts'

if (-not (Test-Path $Dest)) { New-Item -ItemType Directory -Force -Path $Dest | Out-Null }

$files = @(
    'box-autoconnect.ps1',
    'vdd-startup.ps1',
    'check-status.ps1',
    'box-autoconnect.vbs',
    'vdd-on.bat',
    'clock.html',
    'config.example.psd1',
    'DisplayConfig.cs',
    'CursorLock.cs',
    'cursorlock.vbs',
    'cursorlock.cfg.example',
    'build-cursorlock.ps1'
)

foreach ($f in $files) {
    $s = Join-Path $src $f
    if (Test-Path $s) {
        Copy-Item $s (Join-Path $Dest $f) -Force
        Write-Output "deployed: $f"
    } else {
        Write-Output "missing in repo: $f"
    }
}

# keep an existing config.psd1; create one from example only when absent
$cfgLive = Join-Path $Dest 'config.psd1'
if (-not (Test-Path $cfgLive)) {
    Copy-Item (Join-Path $src 'config.example.psd1') $cfgLive -Force
    Write-Output "config created from example: $cfgLive (edit it!)"
}

if (-not (Test-Path (Join-Path $Dest 'cursorlock.cfg'))) { Copy-Item (Join-Path $src 'cursorlock.cfg.example') (Join-Path $Dest 'cursorlock.cfg') -Force }

# autostart (no admin needed)
$reg = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$vbs = Join-Path $Dest 'box-autoconnect.vbs'
Set-ItemProperty -Path $reg -Name 'BoxAutoConnect' -Value ("wscript.exe `"$vbs`"")
Write-Output "autostart: $((Get-ItemProperty $reg).BoxAutoConnect)"

# adb prerequisites
$android = Join-Path $env:USERPROFILE '.android'
if (-not (Test-Path $android)) { New-Item -ItemType Directory -Force -Path $android | Out-Null; Write-Output "created: $android" }

$build = Join-Path $src 'build-cursorlock.ps1'
if (Test-Path $build) { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $build -Dest $Dest }
Write-Output 'done'
