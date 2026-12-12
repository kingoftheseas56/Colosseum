@echo off
title Colosseum Android QML Hot Reload
where py.exe >nul 2>&1
if errorlevel 1 goto python
py.exe -3 -u "%~dp0qml_hot_reload.py" %*
goto result
:python
python.exe -u "%~dp0qml_hot_reload.py" %*
:result
if errorlevel 1 pause
