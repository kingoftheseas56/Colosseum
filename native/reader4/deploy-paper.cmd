@echo off
setlocal
set "OUT=%~dp0..\build-msvc\Reader4"
"%~1\bin\qsb.exe" --qt6 -o "%OUT%\paper.frag.qsb" "%~dp0paper.frag" || exit /b 1
"%~1\bin\qsb.exe" --qt6 -o "%OUT%\contents.frag.qsb" "%~dp0contents.frag" || exit /b 1
"%~1\bin\qsb.exe" --qt6 -o "%OUT%\leather.frag.qsb" "%~dp0leather.frag" || exit /b 1
rem Static texture generated once at build time using Pillow and numpy.
python "%~dp0grain.py" "%OUT%\grain.png" || exit /b 1
copy /y "%~dp0PaperBook.qml" "%OUT%\" >nul || exit /b 1
copy /y "%~dp0NativeReader.qml" "%OUT%\" >nul || exit /b 1
