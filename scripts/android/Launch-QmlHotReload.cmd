@echo off
title Colosseum Android QML Hot Reload
python.exe -c "import sys; exit(sys.version_info < (3, 9))" >nul 2>&1
if errorlevel 1 goto py
python.exe -u "%~dp0qml_hot_reload.py" %*
goto result
:py
py.exe -3 -c "import sys; exit(sys.version_info < (3, 9))" >nul 2>&1
if errorlevel 1 (
    echo A working Python 3.9 or newer is required.
    pause
    exit /b 1
)
py.exe -3 -u "%~dp0qml_hot_reload.py" %*
:result
if errorlevel 1 pause
