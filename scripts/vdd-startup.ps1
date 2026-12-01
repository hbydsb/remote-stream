# VDD helper v2: ensure the usbmmidd virtual display exists and is 1920x1080@60
# Usage: powershell -File vdd-startup.ps1 [-Disable]
#   (no args)  -> enable virtual monitor if missing + set 1920x1080@60
#   -Disable   -> remove the virtual monitor

param([switch]$Disable)

$ErrorActionPreference = 'SilentlyContinue'

$cfgPath = Join-Path $PSScriptRoot 'config.psd1'
$cfg = @{}
if (Test-Path $cfgPath) { $cfg = Import-PowerShellDataFile $cfgPath }
$di = if ($cfg.VddInstaller) { $cfg.VddInstaller } else { Join-Path $PSScriptRoot 'deviceinstaller64.exe' }

function Get-VirtualMonitor {
    Get-PnpDevice -Class Monitor -ErrorAction SilentlyContinue |
        Where-Object { $_.FriendlyName -eq 'Generic Monitor' -and $_.Status -eq 'OK' } |
        Select-Object -First 1
}

if ($Disable) {
    & $di enableidd 0 2>&1 | Out-Null
    Start-Sleep -Seconds 4
    Add-Type -AssemblyName System.Windows.Forms
    $w = [System.Windows.Forms.SystemInformation]::VirtualScreen.Width
    $n = (Get-PnpDevice -Class Monitor -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'OK' } | Measure-Object).Count
    Write-Output "vdd: disabled (virtualscreen=$w, ok_monitors=$n)"
    exit 0
}

if (-not (Get-VirtualMonitor)) {
    & $di enableidd 1 2>&1 | Out-Null
    Start-Sleep -Seconds 5
}

$code = @'
using System;
using System.Runtime.InteropServices;
public static class DV {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion; public short dmDriverVersion; public short dmSize; public short dmDriverExtra;
        public int dmFields; public int dmPositionX; public int dmPositionY; public int dmDisplayOrientation; public int dmDisplayFixedOutput;
        public short dmColor; public short dmDuplex; public short dmYResolution; public short dmTTOption; public short dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels; public int dmBitsPerPel; public int dmPelsWidth; public int dmPelsHeight;
        public int dmDisplayFlags; public int dmDisplayFrequency; public int dmICMMethod; public int dmICMIntent;
        public int dmMediaType; public int dmDitherType; public int dmReserved1; public int dmReserved2;
        public int dmPanningWidth; public int dmPanningHeight;
    }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern bool EnumDisplaySettings(string dev, int mode, ref DEVMODE dm);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int ChangeDisplaySettingsEx(string dev, ref DEVMODE dm, IntPtr hwnd, uint flags, IntPtr param);
}
'@
Add-Type -TypeDefinition $code

function Get-Mode($name) {
    $dm = New-Object DV+DEVMODE
    $dm.dmSize = [System.Runtime.InteropServices.Marshal]::SizeOf($dm)
    if ([DV]::EnumDisplaySettings($name, -1, [ref]$dm)) { return "$($dm.dmPelsWidth)x$($dm.dmPelsHeight)@$($dm.dmDisplayFrequency)" }
    return $null
}

# find the virtual display: the active display that is NOT 2560x1440 (physical panel)
$virtual = $null
foreach ($i in 1..30) {
    $n = "\\.\DISPLAY$i"
    $m = Get-Mode $n
    if (-not $m) { continue }
    if ($m -notmatch '^2560x1440@') { $virtual = $n; break }
}

if (-not $virtual) {
    Write-Output 'vdd: virtual display not found'
    exit 1
}

$cur = Get-Mode $virtual
if ($cur -eq '1920x1080@60') {
    Write-Output "vdd: $virtual already 1920x1080@60"
    exit 0
}

$best = $null
for ($mode = 0; $mode -lt 300; $mode++) {
    $dm = New-Object DV+DEVMODE
    $dm.dmSize = [System.Runtime.InteropServices.Marshal]::SizeOf($dm)
    if (-not [DV]::EnumDisplaySettings($virtual, $mode, [ref]$dm)) { break }
    if ($dm.dmPelsWidth -eq 1920 -and $dm.dmPelsHeight -eq 1080 -and $dm.dmDisplayFrequency -eq 60 -and $dm.dmBitsPerPel -eq 32) { $best = $dm; break }
}
if (-not $best) { Write-Output "vdd: 1920x1080@60 not available on $virtual (current $cur)"; exit 1 }

$best.dmFields = 0x80000 -bor 0x100000 -bor 0x40000 -bor 0x10000
$rc = [DV]::ChangeDisplaySettingsEx($virtual, [ref]$best, [IntPtr]::Zero, 0x1, [IntPtr]::Zero)
Write-Output "vdd: $virtual $cur -> 1920x1080@60 rc=$rc"
