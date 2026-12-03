# VDD helper v5: virtual display + primary-screen switching
#
# Usage:
#   vdd-startup.ps1                 -> extend: virtual 1920x1080@60 on the right, physical primary
#   vdd-startup.ps1 -Mode primary   -> primary: virtual becomes the primary display (new windows open there)
#   vdd-startup.ps1 -Mode restore   -> restore: physical back to primary, virtual on the right
#   vdd-startup.ps1 -Disable        -> restore (if needed) then remove the virtual display
#
# Position/primary changes use SetDisplayConfig (the same API the Windows Settings app uses),
# because ChangeDisplaySettingsEx ignores CDS_SET_PRIMARY on this GPU driver.

param(
    [ValidateSet('extend', 'primary', 'restore')]
    [string]$Mode = 'extend',
    [switch]$Disable
)

$ErrorActionPreference = 'SilentlyContinue'

$cfgPath = Join-Path $PSScriptRoot 'config.psd1'
$cfg = @{}
if (Test-Path $cfgPath) { $cfg = Import-PowerShellDataFile $cfgPath }
$di = if ($cfg.VddInstaller) { $cfg.VddInstaller } else { Join-Path $PSScriptRoot 'deviceinstaller64.exe' }
$logDir = if ($cfg.LogDir) { $cfg.LogDir } else { $PSScriptRoot }

# ---- SetDisplayConfig helper ----
$helper = Join-Path $PSScriptRoot 'DisplayConfig.cs'
if (-not ('SDC' -as [type])) {
    if (Test-Path $helper) { Add-Type -Path $helper } else { Write-Output 'vdd: DisplayConfig.cs missing'; exit 1 }
}

# use the helper's own enumeration: map name -> position/width via GetDisplayConfig
function Get-Paths {
    $map = @{}
    $desc = [SDC]::Describe()
    foreach ($line in ($desc -split "`n")) {
        if ($line -match '(\\\\.\\DISPLAY\d+)\s+pos=(-?\d+),(-?\d+)\s+(\d+)x(\d+)') {
            $map[$Matches[1]] = [pscustomobject]@{
                Name = $Matches[1]; X = [int]$Matches[2]; Y = [int]$Matches[3]
                W = [int]$Matches[4]; H = [int]$Matches[5]
            }
        }
    }
    return $map
}

function Find-Virtual($map) {
    foreach ($k in $map.Keys) { if ($map[$k].W -ne 2560) { return $map[$k] } }
    return $null
}

function Find-Physical($map, $virtual) {
    foreach ($k in $map.Keys) { if ($k -ne $virtual.Name) { return $map[$k] } }
    return $null
}

function Ensure-VirtualMonitor {
    $mon = Get-PnpDevice -Class Monitor -ErrorAction SilentlyContinue |
        Where-Object { $_.FriendlyName -eq 'Generic Monitor' -and $_.Status -eq 'OK' } |
        Select-Object -First 1
    if (-not $mon) {
        & $di enableidd 1 2>&1 | Out-Null
        Start-Sleep -Seconds 5
    }
}

function Apply-Only($virtual) {
    $r = [SDC]::OnlyDisplay($virtual.Name)
    Write-Output "vdd: only-display -> $r"
}

# ---------------- commands ----------------

if ($Disable) {
    $map = Get-Paths
    $v = Find-Virtual $map
    $p = if ($v) { Find-Physical $map $v } else { $null }
    if ($v -and $p) { [void][SDC]::SetPositions($p.Name, 0, 0, $v.Name, $p.W, 0) }
    & $di enableidd 0 2>&1 | Out-Null
    Start-Sleep -Seconds 4
    Write-Output 'vdd: disabled'
    exit 0
}

Ensure-VirtualMonitor
$map = Get-Paths
$virtual = Find-Virtual $map
if (-not $virtual) { Write-Output 'vdd: virtual display not found'; exit 1 }
$physical = Find-Physical $map $virtual

if ($Mode -eq 'primary') {
    if ($physical) {
        $r = [SDC]::SetPositions($virtual.Name, 0, 0, $physical.Name, $virtual.W, 0)
        Write-Output ("vdd: primary switch -> {0} (virtual {1} at 0,0; physical at {2},0)" -f $r, $virtual.Name, $virtual.W)
    } else {
        Write-Output 'vdd: no physical display, nothing to switch'
    }
    exit 0
}

if ($Mode -eq 'restore' -or $Mode -eq 'extend') {
    if ($physical) {
        $r = [SDC]::SetPositions($physical.Name, 0, 0, $virtual.Name, $physical.W, 0)
        Write-Output ("vdd: restore -> {0} (physical {1} at 0,0; virtual at {2},0)" -f $r, $physical.Name, $physical.W)
    } else {
        Write-Output 'vdd: no physical display, virtual stays'
    }
    exit 0
}

exit 0
