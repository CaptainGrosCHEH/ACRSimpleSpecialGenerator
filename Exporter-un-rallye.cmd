@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0partage.ps1" -Action Exporter
echo.
pause
