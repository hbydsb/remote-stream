# Quick status of the whole auto-streaming stack
$ErrorActionPreference = 'SilentlyContinue'

$cfgPath = Join-Path $PSScriptRoot 'config.psd1'
$cfg = @{}
if (Test-Path $cfgPath) { $cfg = Import-PowerShellDataFile $cfgPath }

$adb     = if ($cfg.AdbPath) { $cfg.AdbPath } else { 'adb.exe' }
$boxIp   = if ($cfg.BoxIp) { $cfg.BoxIp } else { '192.168.1.11' }
$boxPort = if ($cfg.BoxPort) { $cfg.BoxPort } else { 5555 }
$box     = '{0}:{1}' -f $boxIp, $boxPort
$logDir  = if ($cfg.LogDir) { $cfg.LogDir } else { Join-Path $env:TEMP 'remote-stream' }
$log     = Join-Path $logDir 'box-autoconnect.log'
$tempDir = if ($cfg.TempDir) { $cfg.TempDir } else { Join-Path $env:TEMP 'adb' }
$env:TEMP = $tempDir
$env:TMP  = $tempDir

function Line($k, $v) { "{0,-22} {1}" -f $k, $v }

"=== Tasks ==="
foreach ($t in 'SunshinePortable','VDD-Startup','VDD-OnDemand') {
    $s = schtasks /query /tn $t /fo LIST 2>$null | Select-String 'Status' | Select-Object -First 1
    Line $t ($s -replace '.*:\s*', '')
}

"=== Autostart ==="
Line 'Run key' (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name BoxAutoConnect -EA SilentlyContinue).BoxAutoConnect

"=== Host ==="
$sun = Get-Process sunshine -EA SilentlyContinue
Line 'sunshine.exe' ($(if ($sun) { "running (pid $($sun.Id))" } else { 'NOT running' }))
Line 'port 47990' ($(if (Get-NetTCPConnection -LocalPort 47990 -State Listen -EA SilentlyContinue) { 'listening' } else { 'closed' }))
Add-Type -AssemblyName System.Windows.Forms
Line 'VirtualScreen' ("{0}x{1}" -f [System.Windows.Forms.SystemInformation]::VirtualScreen.Width, [System.Windows.Forms.SystemInformation]::VirtualScreen.Height)

"=== Box ==="
& $adb connect $box 2>$null | Out-Null
$dev = (& $adb devices 2>$null | Select-String ([regex]::Escape($box)) | Select-Object -First 1)
$adbState = 'offline/unauthorized'
if ($dev -match '\sdevice') { $adbState = 'device' }
Line 'adb state' $adbState
$act = & $adb -s $box shell dumpsys activity activities 2>$null | Select-String 'mResumedActivity' | Select-Object -First 1
$s = [string]$act
$activity = ''
if (-not [string]::IsNullOrEmpty($s)) { $activity = [regex]::Match($s, 'u0\s+(\S+)').Groups[1].Value }
Line 'activity' $activity
$up = & $adb -s $box shell cat /proc/uptime 2>$null
Line 'uptime' (($up -split ' ')[0])

"=== Watcher ==="
$w = Get-Process powershell -EA SilentlyContinue | Where-Object {
    ((Get-CimInstance Win32_Process -Filter "ProcessId=$($_.Id)" -EA SilentlyContinue).CommandLine) -like '*box-autoconnect*'
}
$wState = 'NOT running'
if ($w) { $wState = "running (pid $($w.Id -join ','))" }
Line 'watcher' $wState

"=== Last log lines ==="
Get-Content $log -Tail 15 -EA SilentlyContinue
