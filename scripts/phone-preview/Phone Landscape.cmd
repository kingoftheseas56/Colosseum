@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Launch-PhonePreview.ps1" -Orientation landscape %*
if errorlevel 1 pause
