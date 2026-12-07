@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Launch-PhonePreview.ps1" -Orientation portrait %*
if errorlevel 1 pause
