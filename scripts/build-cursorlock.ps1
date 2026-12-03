# Build CursorLock.exe from CursorLock.cs using the .NET Framework compiler.
# Usage: powershell -ExecutionPolicy Bypass -File .\scripts\build-cursorlock.ps1 -Dest C:\Tools\remote-stream
param(
    [string]$Dest = 'C:\Tools\remote-stream'
)

$ErrorActionPreference = 'Stop'
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { throw "csc.exe not found: $csc" }
if (-not (Test-Path $Dest)) { New-Item -ItemType Directory -Force -Path $Dest | Out-Null }

$src = Join-Path $PSScriptRoot 'CursorLock.cs'
$out = Join-Path $Dest 'CursorLock.exe'

& $csc /nologo /target:winexe "/out:$out" /r:System.Windows.Forms.dll /r:System.Drawing.dll $src
if ($LASTEXITCODE -ne 0) { throw "compile failed ($LASTEXITCODE)" }
Write-Output "built: $out"
