# Auto-connect watcher v4 - lazy host: nothing runs until the box shows up
#
# Flow:
#   PC logon -> watcher idles (Sunshine stopped, virtual display removed)
#   Box boots / Moonlight opened -> watcher detects it
#     -> enable virtual display (1920x1080@60)
#     -> start Sunshine (scheduled task, elevated)
#     -> drive Moonlight to resume streaming
#   Box offline > N min -> stop Sunshine (virtual display kept)
#
# Config: config.psd1 next to this script (see config.example.psd1)

$ErrorActionPreference = 'SilentlyContinue'

# ---- config ----
$cfgPath = Join-Path $PSScriptRoot 'config.psd1'
$cfg = @{}
if (Test-Path $cfgPath) { $cfg = Import-PowerShellDataFile $cfgPath }

$adb     = if ($cfg.AdbPath) { $cfg.AdbPath } else { 'adb.exe' }
$boxIp   = if ($cfg.BoxIp) { $cfg.BoxIp } else { '192.168.1.11' }
$boxPort = if ($cfg.BoxPort) { $cfg.BoxPort } else { 5555 }
$box     = '{0}:{1}' -f $boxIp, $boxPort
$logDir  = if ($cfg.LogDir) { $cfg.LogDir } else { Join-Path $env:TEMP 'remote-stream' }
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$log     = Join-Path $logDir 'box-autoconnect.log'
$vdd     = Join-Path $PSScriptRoot 'vdd-startup.ps1'
$sunshineExe = if ($cfg.SunshineExe) { $cfg.SunshineExe } else { Join-Path $PSScriptRoot 'sunshine.exe' }
$sunshineDir = if ($cfg.SunshineDir) { $cfg.SunshineDir } else { Split-Path $sunshineExe -Parent }
$idleTimeoutMin = if ($cfg.IdleTimeoutMin) { $cfg.IdleTimeoutMin } else { 10 }

$tempDir = if ($cfg.TempDir) { $cfg.TempDir } else { Join-Path $env:TEMP 'adb' }
New-Item -ItemType Directory -Force -Path $tempDir | Out-Null
$env:TEMP = $tempDir
$env:TMP  = $tempDir

if ((Test-Path $log) -and ((Get-Item $log).Length -gt 2MB)) { Move-Item $log "$log.old" -Force }

$runId = Get-Date -Format 'yyyyMMdd-HHmmss'
$script:phaseStart = Get-Date

function Log($msg) {
    $ts = Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff'
    Add-Content -Path $log -Value ("[{0}][{1}] {2}" -f $ts, $runId, $msg) -Encoding utf8
}

function Test-BoxOnline {
    return (Test-Connection -ComputerName $boxIp -Count 1 -Quiet -ErrorAction SilentlyContinue)
}

function Get-BoxActivity {
    $out = & $adb -s $box shell dumpsys activity activities 2>$null
    $line = $out | Select-String 'mResumedActivity' | Select-Object -First 1
    $s = [string]$line
    if ([string]::IsNullOrEmpty($s)) { return '' }
    $m = [regex]::Match($s, 'u0\s+(\S+)')
    if ($m.Success) { return $m.Groups[1].Value }
    return ''
}

function Wait-BootCompleted([int]$timeoutSec = 180) {
    $deadline = (Get-Date).AddSeconds($timeoutSec)
    $n = 0
    while ((Get-Date) -lt $deadline) {
        $n++
        $bc = & $adb -s $box shell getprop sys.boot_completed 2>$null
        if (([string]$bc).Trim() -eq '1') { Log "boot_completed after $n checks"; return $true }
        if ($n % 5 -eq 0) { Log "waiting boot_completed (check $n)" }
        Start-Sleep -Seconds 3
    }
    Log 'boot_completed TIMEOUT'
    return $false
}

function Test-Sunshine {
    return [bool](Get-NetTCPConnection -LocalPort 47990 -State Listen -ErrorAction SilentlyContinue)
}

function Start-Sunshine {
    if (Test-Sunshine) { Log 'Sunshine already listening'; return $true }
    Log 'starting sunshine.exe on demand'
    Start-Process -FilePath $sunshineExe -WorkingDirectory $sunshineDir -WindowStyle Hidden `
        -RedirectStandardOutput (Join-Path $logDir 'sunshine-out.txt') `
        -RedirectStandardError (Join-Path $logDir 'sunshine-err.txt') | Out-Null
    for ($i = 0; $i -lt 25; $i++) {
        Start-Sleep -Seconds 2
        if (Test-Sunshine) { Log ("Sunshine listening after {0} s" -f ($i*2+2)); return $true }
    }
    Log 'Sunshine FAILED to listen on 47990'
    return $false
}

function Test-VirtualDisplay {
    Add-Type -AssemblyName System.Windows.Forms
    return ([System.Windows.Forms.Screen]::AllScreens.Length -gt 1)
}

function Set-CursorLock([string]$mode) {
    # controls CursorLock.exe: lock virtual | lock physical | unlock
    $cmdFile = Join-Path $logDir 'cursorlock.cmd'
    Set-Content -Path $cmdFile -Value $mode -Encoding ASCII
    if (-not (Get-Process CursorLock -ErrorAction SilentlyContinue)) {
        $vbs = Join-Path $PSScriptRoot 'cursorlock.vbs'
        if (Test-Path $vbs) { Start-Process -FilePath 'wscript.exe' -ArgumentList $vbs | Out-Null }
    }
    Log ("cursorlock: " + $mode)
}

function Set-ScreenMode([string]$mode) {
    $v = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $vdd -Mode $mode 2>&1
    Log ("vdd[{0}]: {1}" -f $mode, (($v | Where-Object { $_ }) | Select-Object -Last 1))
}

function Prepare-Host {
    if (-not (Test-VirtualDisplay)) {
        Log 'virtual display missing -> running VDD-OnDemand task (elevated, no UAC)'
        schtasks /run /tn VDD-OnDemand | Out-Null
        for ($i = 0; $i -lt 15; $i++) {
            Start-Sleep -Seconds 2
            if (Test-VirtualDisplay) { Log ("virtual display appeared after {0} s" -f ($i*2+2)); break }
        }
    }
    # only-virtual-screen mode: every new window opens on the portable display
    Set-ScreenMode 'primary'
    Set-CursorLock 'lock virtual'
    return (Start-Sunshine)
}

function Teardown-Host {
    if (Get-Process sunshine -ErrorAction SilentlyContinue) {
        Get-Process sunshine -ErrorAction SilentlyContinue | Stop-Process -Force
        Log 'idle: Sunshine stopped'
    }
    Set-ScreenMode 'restore'
    Set-CursorLock 'unlock'
    # remove the virtual display as well; it is re-created on demand via VDD-OnDemand
    $v = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $vdd -Disable 2>&1
    Log ("vdd[disable]: " + (($v | Where-Object { $_ }) | Select-Object -Last 1))
}

function Start-Moonlight {
    for ($i = 1; $i -le 3; $i++) {
        & $adb -s $box shell monkey -p com.limelight -c android.intent.category.LAUNCHER 1 2>$null | Out-Null
        Start-Sleep -Seconds 6
        $act = Get-BoxActivity
        Log "launch attempt $i -> $act"
        if ($act -match 'com\.limelight') { return $true }
    }
    return $false
}

function Connect-Stream {
    if (-not (Start-Moonlight)) { Log 'Moonlight launch FAILED'; return $false }

    $act = Get-BoxActivity
    if ($act -match 'PcView') {
        & $adb -s $box shell input tap 281 200 2>$null | Out-Null
        Start-Sleep -Seconds 4
        $act = Get-BoxActivity
        Log "after tapping host -> $act"
    }

    if ($act -match 'AppView') {
        & $adb -s $box shell input keyevent 21 2>$null | Out-Null
        Start-Sleep -Milliseconds 300
        & $adb -s $box shell input keyevent 21 2>$null | Out-Null
        Start-Sleep -Milliseconds 300
        & $adb -s $box shell input keyevent --longpress 23 2>$null | Out-Null
        Start-Sleep -Seconds 2
        & $adb -s $box shell input tap 636 466 2>$null | Out-Null
        Start-Sleep -Seconds 8
        $act = Get-BoxActivity
        Log "after resume menu -> $act"
    }

    if ($act -notmatch 'com\.limelight/\.Game') {
        Log "not streaming (activity: $act) -> fallback direct tap"
        & $adb -s $box shell input keyevent 4 2>$null | Out-Null
        Start-Sleep -Seconds 1
        & $adb -s $box shell input tap 140 220 2>$null | Out-Null
        Start-Sleep -Seconds 8
        $act = Get-BoxActivity
    }

    Log "RESULT: $act"
    return ($act -match 'com\.limelight/\.Game')
}

# ---------------- main ----------------
Log '================ watcher v4 (lazy) started ================'
$adbVer = (& $adb version 2>&1 | Select-Object -First 1)
Log "adb: $adbVer"
& $adb start-server 2>&1 | Out-Null
$mon = [bool](Get-PnpDevice -Class Monitor -ErrorAction SilentlyContinue | Where-Object { $_.FriendlyName -eq 'Generic Monitor' -and $_.Status -eq 'OK' })
Log ("initial host: sunshine={0}, vdd_monitor={1}" -f (Test-Sunshine), $mon)

# startup cleanup: make sure we begin in the lazy state, unless the box is already streaming
& $adb connect $box 2>&1 | Out-Null
$bootAct = ''
if (Test-BoxOnline) { $bootAct = Get-BoxActivity }
if (($bootAct -match 'com\.limelight/\.Game') -and (Test-Sunshine) -and (Test-VirtualDisplay)) {
    Log 'box already streaming at startup - ensuring only-screen mode'
    Set-ScreenMode 'primary'
    Set-CursorLock 'lock virtual'
    $state = 'active'
} else {
    Log 'startup: enforcing lazy state (stop Sunshine; virtual display kept)'
    Teardown-Host
    $state = 'idle'
}

$lastNudge = Get-Date
$lastSeen = Get-Date

while ($true) {
    try {
        if (-not (Test-BoxOnline)) {
            if ($state -ne 'idle') {
                Log 'box OFFLINE -> idle'
                $state = 'idle'
            }
            if (((((Get-Date) - $lastSeen).TotalMinutes) -ge $idleTimeoutMin) -and (Get-Process sunshine -ErrorAction SilentlyContinue)) {
                Teardown-Host
                $lastSeen = Get-Date
            }
            Start-Sleep -Seconds 10
            continue
        }
        $lastSeen = Get-Date

        & $adb connect $box 2>&1 | Out-Null
        $devState = (& $adb devices 2>$null | Select-String ([regex]::Escape($box)) | Select-Object -First 1)
        if (-not ($devState -match '\sdevice')) { Start-Sleep -Seconds 4; continue }

        $uptime = [double]((& $adb -s $box shell cat /proc/uptime 2>$null) -split ' ')[0]
        $act = Get-BoxActivity
        $freshBoot = ($uptime -lt 900)
        $moonlightUp = ($act -match 'com\.limelight')

        if ($state -eq 'idle') {
            if ($freshBoot -or $moonlightUp) {
                Log ("TRIGGER: box present (uptime={0:N0}s, activity={1})" -f $uptime, $act)
                $script:phaseStart = Get-Date
                if ($freshBoot) { Wait-BootCompleted 180; Start-Sleep -Seconds 8 }

                if (-not (Prepare-Host)) {
                    Log 'host preparation FAILED -> restoring displays'
                    Set-ScreenMode 'restore'
                    Set-CursorLock 'unlock'
                    $state = 'failed'
                } elseif (Connect-Stream) {
                    $took = [int]((Get-Date) - $script:phaseStart).TotalSeconds
                    Log "SUCCESS: streaming after $took s"
                    $state = 'active'
                } else {
                    Log 'connect FAILED -> restoring displays, retry in 30 s'
                    Set-ScreenMode 'restore'
                    Set-CursorLock 'unlock'
                    $state = 'failed'
                }
                $lastNudge = Get-Date
            } else {
                Log ("box online but idle (uptime={0:N0}s, activity={1}) - staying lazy" -f $uptime, $act)
                $state = 'active'
            }
        }
        elseif ($state -eq 'failed') {
            Start-Sleep -Seconds 30
            Log 'retrying host prepare + connect'
            if ((Prepare-Host) -and (Connect-Stream)) { Log 'SUCCESS on retry'; $state = 'active' }
            $lastNudge = Get-Date
        }
        else {
            if (($act -match 'com\.limelight/\.(PcView|AppView)') -and (((Get-Date) - $lastNudge).TotalSeconds -gt 60)) {
                Log "Moonlight foreground but not streaming ($act) -> prepare+connect"
                if (Prepare-Host) { Connect-Stream | Out-Null }
                $lastNudge = Get-Date
            }
        }
    } catch {
        Log ("EXCEPTION: " + $_.Exception.Message)
    }

    Start-Sleep -Seconds 10
}
