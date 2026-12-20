@echo off
setlocal
rem Pass a clean PlutoBook v0.21.0 (a84dba6) checkout with the bundled geometry and hyphenation patch applied.
if "%~1"=="" exit /b 2
git -C "%~f1" apply --reverse --check "%~dp0plutobook-0.21.patch" || exit /b 1
rem First run downloads and compiles cairo/freetype/harfbuzz/icu/expat/fontconfig: slow.
rem Later runs only recompile what changed.
if not defined VSCMD_VER call "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat" >nul || exit /b 1
rem GNU patch (from Git for Windows) applies PlutoBook's subproject fixes; git apply chokes on them.
set "PATH=%PATH%;%ProgramFiles%\Git\usr\bin"
rem Plain cl: meson would otherwise wrap it in sccache, whose server port is blocked here.
set CC=cl
set CXX=cl
set MESON=python -m mesonbuild.mesonmain
cd /d "%~f1" || exit /b 1
if not exist build\build.ninja (
  %MESON% setup build --buildtype=release -Ddefault_library=static -Db_vscrt=md ^
    -Dcurl=disabled -Dturbojpeg=disabled -Dwebp=disabled ^
    -Dexamples=disabled -Dtests=disabled -Dtools=disabled ^
    -Dfreetype2:brotli=disabled -Dfreetype2:bzip2=disabled ^
    --wrap-mode=forcefallback || exit /b 1
)
%MESON% compile -C build || exit /b 1
echo PLUTOBOOK BUILD OK
