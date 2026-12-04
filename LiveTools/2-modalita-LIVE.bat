@echo off
rem Disattiva Wi-Fi, webcam, GPU, HDD ecc. prima di suonare
net session >nul 2>&1
if %errorlevel% neq 0 (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0modalita-live.ps1" -Modo Live
echo.
pause