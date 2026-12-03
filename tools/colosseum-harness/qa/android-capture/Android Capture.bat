@echo off
rem Colosseum QA - Android capture. Double-click to open the window.
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0android-capture.ps1"
