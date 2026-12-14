@echo off
setlocal DisableDelayedExpansion
"%~dp0native\build-msvc\scripts\vinyl\runtime\python.exe" -I -B -X utf8 "%~dp0developer\colosseum_dev.py" %*
exit /b %errorlevel%
