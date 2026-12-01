@echo off
set SCRIPT_DIR=%~dp0
set LOG=%SCRIPT_DIR%vdd-on.log

net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Requesting administrator rights, please click YES on the UAC prompt...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

echo ==== run ==== > %LOG%
echo [1/2] enabling virtual display 1920x1080@60 ... >> %LOG%
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%vdd-startup.ps1" >> %LOG% 2>&1

echo [2/2] registering scheduled task VDD-OnDemand ... >> %LOG%
schtasks /create /tn "VDD-OnDemand" /tr "powershell.exe -NoProfile -ExecutionPolicy Bypass -File \"%SCRIPT_DIR%vdd-startup.ps1\"" /sc once /st 23:59 /sd 2030/12/30 /rl highest /f >> %LOG% 2>&1
schtasks /query /tn "VDD-OnDemand" /fo LIST >> %LOG% 2>&1

type %LOG%
echo.
echo Done. Log written to %LOG%
pause
