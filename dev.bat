@echo off
setlocal DisableDelayedExpansion
cd /d "%~dp0" || exit /b 1

if /i "%~1"=="--check-mpv-parity" goto :mpv_parity

set "COLOSSEUM_DEV_REBUILD="
set "COLOSSEUM_DEV_BUILD_ONLY="
set "COLOSSEUM_DEV_CONFIGURE_ONLY="
set "COLOSSEUM_DEV_SCOPED_BUILD="
if /i "%~1"=="--rebuild" set "COLOSSEUM_DEV_REBUILD=1"
if /i "%~1"=="--build-only" set "COLOSSEUM_DEV_BUILD_ONLY=1"
if /i "%~1"=="--configure-only" set "COLOSSEUM_DEV_CONFIGURE_ONLY=1"
if /i "%~1"=="--harness-build-targets" set "COLOSSEUM_DEV_SCOPED_BUILD=1"
if not "%~1"=="" if not defined COLOSSEUM_DEV_REBUILD if not defined COLOSSEUM_DEV_BUILD_ONLY if not defined COLOSSEUM_DEV_CONFIGURE_ONLY if not defined COLOSSEUM_DEV_SCOPED_BUILD (
  echo Usage: dev.bat [--build-only ^| --rebuild ^| --configure-only ^| --check-mpv-parity reference-dir pid] 1>&2
  exit /b 2
)

if not defined QT_ROOT set "QT_ROOT=C:\Qt\6.11.1\msvc2022_64"
if not defined COLOSSEUM_DEV_BUILD_DIR set "COLOSSEUM_DEV_BUILD_DIR=native\build-msvc"
if not defined CMAKE_BUILD_PARALLEL_LEVEL set "CMAKE_BUILD_PARALLEL_LEVEL=2"
if not defined LIVEPP_ROOT set "LIVEPP_ROOT=%LOCALAPPDATA%\Live++ 2\SDK\LivePP"
if exist "C:\Qt\Tools\CMake_64\bin\cmake.exe" set "PATH=C:\Qt\Tools\CMake_64\bin;%PATH%"
if exist "C:\Qt\Tools\Ninja\ninja.exe" set "PATH=C:\Qt\Tools\Ninja;%PATH%"
set "PATH=%QT_ROOT%\bin;%PATH%"

if /i not "%VSCMD_ARG_TGT_ARCH%"=="x64" (
  call :setup_msvc || exit /b 1
)

if defined COLOSSEUM_DEV_SCOPED_BUILD goto :build_targets

set "COLOSSEUM_LIVEPP_SDK="
if exist "%LIVEPP_ROOT%\API\x64\LPP_API_x64_CPP.h" if exist "%LIVEPP_ROOT%\Agent\x64\LPP_Agent_x64_CPP.dll" if exist "%LIVEPP_ROOT%\Broker\LPP_Broker.exe" (
  for %%I in ("%LIVEPP_ROOT%") do set "COLOSSEUM_LIVEPP_SDK=%%~fI"
)
if not defined COLOSSEUM_LIVEPP_SDK echo Live++ SDK unavailable. Using the ordinary Ninja build.

set "DEV_CMAKE_INCLUDE=%~dp0native\cmake\WindowsDevLivePP.cmake"
set "DEV_CMAKE_INCLUDE=%DEV_CMAKE_INCLUDE:\=/%"
set "DEV_QT_ROOT=%QT_ROOT:\=/%"
set "DEV_SDK_ROOT="
if defined COLOSSEUM_LIVEPP_SDK set "DEV_SDK_ROOT=%COLOSSEUM_LIVEPP_SDK:\=/%"
set "DEV_CMAKE_CACHE=%COLOSSEUM_DEV_BUILD_DIR%\CMakeCache.txt"
call :check_config
if not errorlevel 1 goto :configured

set "DEV_TESTING="
if defined COLOSSEUM_DEV_CONFIGURE_ONLY set "DEV_TESTING=-DBUILD_TESTING:BOOL=ON"
cmake -S native -B "%COLOSSEUM_DEV_BUILD_DIR%" -G Ninja ^
  -DCMAKE_BUILD_TYPE=Release -DCOLOSSEUM_DEVELOPER_EDITION:BOOL=ON "-DQt6_ROOT:PATH=%DEV_QT_ROOT%" ^
  -DCOLOSSEUM_NO_COMPILER_CACHE=OFF "-DCOLOSSEUM_CONTENT_API_URL:STRING=%COLOSSEUM_CONTENT_API_URL%" ^
  "-DCMAKE_PROJECT_colosseum_INCLUDE:FILEPATH=%DEV_CMAKE_INCLUDE%" ^
  "-DCOLOSSEUM_LIVEPP_SDK:PATH=%DEV_SDK_ROOT%" %DEV_TESTING%
if errorlevel 1 exit /b 1

:configured
if defined COLOSSEUM_DEV_CONFIGURE_ONLY exit /b 0
:build
cmake --build "%COLOSSEUM_DEV_BUILD_DIR%" --target colosseum_runtime_ready lanista
if errorlevel 1 (
  echo Build failed. Check the output above. 1>&2
  exit /b 1
)
if not defined COLOSSEUM_VINYL_PYTHON if not exist "%COLOSSEUM_DEV_BUILD_DIR%\scripts\vinyl\runtime\python.exe" (
  powershell.exe -NoProfile -NonInteractive -File "%~dp0scripts\vinyl\prepare-runtime.ps1" -Destination "%COLOSSEUM_DEV_BUILD_DIR%\scripts\vinyl\runtime"
  if errorlevel 1 echo Vinyl catalogue runtime unavailable. Local playback remains available. 1>&2
)
if defined COLOSSEUM_DEV_BUILD_ONLY exit /b 0

for /f "tokens=1,* delims==" %%K in ('findstr /b /l /c:"MPVQT_PREFIX:PATH=" /c:"LIBMPV_PREFIX:PATH=" "%DEV_CMAKE_CACHE%"') do if exist "%%L\bin" call :add_to_path "%%L\bin"
set "COLOSSEUM_DEV=1"
set "QT_FORCE_STDERR_LOGGING=1"
set "QML_DISABLE_DISK_CACHE=1"
set "COLOSSEUM_LIVEPP_RUNTIME="
if not defined COLOSSEUM_DEV_REBUILD if defined COLOSSEUM_LIVEPP_SDK (
  set "COLOSSEUM_LIVEPP_RUNTIME=%COLOSSEUM_LIVEPP_SDK%"
  echo Save C++ changes and press Ctrl+Alt+F11 to patch this session.
)
echo QML and JavaScript reload on save.
"%COLOSSEUM_DEV_BUILD_DIR%\colosseum-developer.exe" "%~dp0qml\Main.qml"
exit /b %ERRORLEVEL%

:mpv_parity
if not defined COLOSSEUM_DEV_BUILD_DIR set "COLOSSEUM_DEV_BUILD_DIR=native\build-msvc"
if "%~2"=="" exit /b 2
if "%~3"=="" exit /b 2
python "%~dp0tools\developer-edition\mpv_runtime.py" "%COLOSSEUM_DEV_BUILD_DIR%" "%~2" "%~3"
exit /b %ERRORLEVEL%

:build_targets
REM Harness supplies exact targets from the validated CMake graph.
if not defined COLOSSEUM_DEV_HARNESS_CMAKE exit /b 2
if not defined COLOSSEUM_DEV_HARNESS_TARGETS exit /b 2
"%COLOSSEUM_DEV_HARNESS_CMAKE%" --build "%COLOSSEUM_DEV_BUILD_DIR%" --target %COLOSSEUM_DEV_HARNESS_TARGETS%
exit /b %ERRORLEVEL%

:check_config
if not exist "%DEV_CMAKE_CACHE%" exit /b 1
if defined COLOSSEUM_DEV_CONFIGURE_ONLY (
  findstr /x /l /c:"BUILD_TESTING:BOOL=ON" "%DEV_CMAKE_CACHE%" >nul || exit /b 1
)
for %%V in (
  "CMAKE_GENERATOR:INTERNAL=Ninja"
  "CMAKE_BUILD_TYPE:STRING=Release"
  "COLOSSEUM_DEVELOPER_EDITION:BOOL=ON"
  "Qt6_ROOT:PATH=%DEV_QT_ROOT%"
  "COLOSSEUM_NO_COMPILER_CACHE:BOOL=OFF"
  "COLOSSEUM_CONTENT_API_URL:STRING=%COLOSSEUM_CONTENT_API_URL%"
  "CMAKE_PROJECT_colosseum_INCLUDE:FILEPATH=%DEV_CMAKE_INCLUDE%"
  "COLOSSEUM_LIVEPP_SDK:PATH=%DEV_SDK_ROOT%"
) do findstr /x /l /c:%%V "%DEV_CMAKE_CACHE%" >nul || exit /b 1
exit /b 0

:add_to_path
set "PATH=%~1;%PATH%"
exit /b 0

:setup_msvc
set "VS_INSTALL="
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if exist "%VSWHERE%" for /f "usebackq delims=" %%I in (`call "%VSWHERE%" -latest -products * -version "[17.0,18.0)" -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VS_INSTALL=%%I"
if defined VS_INSTALL (
  call "%VS_INSTALL%\VC\Auxiliary\Build\vcvars64.bat" >nul
  exit /b
)
echo Visual Studio 2022 x64 C++ Build Tools were not found. 1>&2
exit /b 1
