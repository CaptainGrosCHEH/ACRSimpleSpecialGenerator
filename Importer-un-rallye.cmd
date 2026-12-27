@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0partage.ps1" -Action Importer -Zip "%~1"
echo.
pause
