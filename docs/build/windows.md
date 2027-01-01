# Build Colosseum on Windows

This guide covers a normal source build of the Windows desktop app using explicit, portable dependency locations.

## Requirements

Use Windows 10 or 11 with:

- Visual Studio 2022 C++ Build Tools with the MSVC desktop toolchain;
- CMake 3.16 or newer;
- Ninja;
- Qt 6.11.1, MSVC 2022 64-bit, with Quick, QML, Network, GUI, SQL, Concurrent, WebEngineQuick, WebChannel, and WebSockets. Install Qt Quick 3D and Qt Shader Tools for the Dexter Tribute;
- MpvQt built for the same MSVC toolchain;
- a libmpv development package containing `include/mpv/client.h` and `lib/mpv.lib`;
- libtorrent-rasterbar, Boost, and OpenSSL built for the same architecture/toolchain. The MSVC static build uses libtorrent 2.1.3, Boost 1.90 and OpenSSL 3. Build libtorrent with C++20, the DLL runtime and `-DBUILD_SHARED_LIBS=OFF -Dwebtorrent=OFF`. Install its CMake exports alongside the library so the app and shutdown probe use the same ABI flags.

Python 3 is useful for repository verification and catalogue tooling, but it is not required merely to compile the desktop executable. Release/runtime media features also use ffmpeg/ffprobe and the Stremio stream-server payload; the public release packager bundles those separately from compilation.

Catalogue databases are deployment artifacts rather than ordinary Git source. A source checkout can use local data database files; when a supported catalogue is absent, the catalogue-vault path can fetch the published database into per-user AppData and wake the corresponding surface when it becomes ready.

## Choose dependency prefixes

The examples below use `C:\colosseum-deps` only as a neutral illustration. Your dependencies may live anywhere. Pass their real paths explicitly when configuring the build.

Open a Visual Studio 2022 Developer PowerShell, change to the repository root, then define:
```powershell
$QtRoot = 'C:\Qt\6.11.1\msvc2022_64'
$Deps = 'C:\colosseum-deps'
$MpvQt = "$Deps\mpvqt"
$LibMpv = "$Deps\libmpv"
$Libtorrent = "$Deps\libtorrent"
$Boost = "$Deps\boost"
$OpenSsl = "$Deps\openssl"
```

Before configuring, verify that those prefixes contain the headers and libraries described above. All dependencies must match the 64-bit MSVC toolchain used by Qt. Boost headers must also match the version used to build libtorrent: mixing Asio layouts can link successfully and crash during shutdown. The Windows static-library fallback runs a session shutdown ABI probe during configuration and rejects an incompatible pair.

When switching an existing 2.0 build to 2.1, pass `-ULIBTORRENT_LIBRARY -ULIBTORRENT_INCLUDE_DIR` together with the new `-DLIBTORRENT_ROOT` on the first configure. Back up the previous resume files before running the new app. The [2.1 resume format](https://libtorrent.org/upgrade_to_2.1-ref.html) changes how piece completion is stored.

## Build MpvQt for native Theatre video

Windows CI and the installer build use KDE MpvQt 1.2.0 with the repository's Windows video patch. For the same path in a local build, prepare Extra CMake Modules (ECM) for the MSVC kit and run from the Colosseum repository root:

~~~powershell
$Ecm = "$Deps\ecm"
$Archive = "$Deps\mpvqt-1.2.0.tar.xz"
$Source = "$Deps\mpvqt-1.2.0"
$Patch = (Resolve-Path .\patches\mpvqt-1.2.0-windows-native-video.patch).Path
Invoke-WebRequest 'https://download.kde.org/stable/mpvqt/mpvqt-1.2.0.tar.xz' -OutFile $Archive
if ((Get-FileHash $Archive -Algorithm SHA256).Hash.ToLowerInvariant() -ne `
    '8660ad79c0d60fed77f29b36e1742841466af5405de702c81a121e6eeb625ebb') {
    throw 'MpvQt checksum mismatch'
}
tar -xf $Archive -C $Deps
if ($LASTEXITCODE -ne 0) { throw 'MpvQt extraction failed' }
git -C $Source apply $Patch
if ($LASTEXITCODE -ne 0) { throw 'MpvQt patch failed to apply' }
cmake -S $Source -B "$Deps\mpvqt-build" -G Ninja -DCMAKE_BUILD_TYPE=Release `
  "-DCMAKE_INSTALL_PREFIX=$MpvQt" "-DCMAKE_PREFIX_PATH=$QtRoot;$Ecm" `
  "-DLibmpv_INCLUDE_DIRS=$LibMpv/include" "-DLibmpv_LIBRARIES=$LibMpv/lib/mpv.lib" `
  -DBUILD_EXAMPLES=OFF
cmake --build "$Deps\mpvqt-build" --target install
~~~

Point MPVQT_PREFIX and the runtime DLL search path at this install. The packaged app uses the MpvQt DLL from that dependency alongside libmpv. Stock MpvQt remains supported for source builds and uses the embedded OpenGL presentation.

For an offline comparison, run the following with the directory containing both verified package DLLs and the PID of an already running Developer Edition from the selected build.

~~~powershell
.\dev.bat --check-mpv-parity "D:\verified-runtime" 1234
~~~

The check inspects loaded module paths and hashes the files on disk. It fails on a different executable, missing or duplicate modules, differing bytes or conflicting app-local copies. It never builds, launches, downloads or changes DLL selection. Ordinary launches still use the existing app-local custom libmpv 0.42.0 where installed. A mismatch with the packaged version is expected until both builds use the same verified binaries. See the [portable packaging instructions](../../tools/developer-edition/README.md#building-from-source) for optional verification against pinned DLL hashes.

## Configure

From the repository root:

```powershell
cmake -S native -B native/build-msvc -G Ninja `
  -DCMAKE_BUILD_TYPE=Release `
  "-DCMAKE_PREFIX_PATH=$QtRoot" `
  "-DMPVQT_PREFIX=$MpvQt" `
  "-DLIBMPV_PREFIX=$LibMpv" `
  "-DLIBTORRENT_ROOT=$Libtorrent" `
  "-DBOOST_ROOT=$Boost" `
  "-DBOOST_INCLUDE_DIR=$Boost" `
  "-DOPENSSL_MSVC_ROOT=$OpenSsl"
```
If CMake reports a missing package, fix the dependency prefix or toolchain mismatch before building.

Accounts remain optional for a normal desktop build. The public source intentionally compiles with no production account-service endpoint; local testing can set `COLOSSEUM_ACCOUNT_SERVICE_URL` at runtime.

## Build

```powershell
cmake --build native/build-msvc --target colosseum_runtime_ready lanista
```

Windows source builds default to Developer Edition and produce `native/build-msvc/colosseum-developer.exe`. For a Consumer Edition release build, configure a separate build directory with `-DCOLOSSEUM_DEVELOPER_EDITION=OFF`.

## Run from the source tree

Run `.\dev.bat` from the repository root. It builds Developer Edition and its Lanista CLI as needed with Ninja, uses `sccache` if it is on PATH, and launches the checkout's QML and JavaScript with reload on save. Set `QT_ROOT` for a different Qt location and `COLOSSEUM_DEV_BUILD_DIR` to reuse another build directory configured for this checkout.

For a compile without opening a window, use `python harness.py build --run`. It runs `.\dev.bat --build-only` and saves a build log. The local agent hook directs common direct Windows app build commands to this route.

For C++ hot reload, use CMake 3.19 or newer and point `LIVEPP_ROOT` at the licensed Live++ SDK's `LivePP` folder, which contains `API`, `Agent`, and `Broker`. The launcher also finds that folder at `%LOCALAPPDATA%\Live++ 2\SDK\LivePP`. The first Live++ build recompiles the app with debug symbols. Save a C++ function-body edit and press **Ctrl+Alt+F11** to apply it in the running app. If you change a Qt property or signal, change an object layout, or a patch fails, close the app and run `.\dev.bat --rebuild` for an ordinary build and launch with QML reload.

To run the already-built executable with QML reload directly:

```powershell
$env:PATH = "$QtRoot\bin;$env:PATH"
$env:COLOSSEUM_DEV = '1'
$env:QT_FORCE_STDERR_LOGGING = '1'
$env:QML_DISABLE_DISK_CACHE = '1'
& .\native\build-msvc\colosseum-developer.exe .\qml\Main.qml
```

This is a development launch, not an installed-release simulation.

## Deploy the Qt runtime for a standalone local build

`native/deploy-runtime.bat` currently assumes Qt is installed at `C:\Qt\6.11.1\msvc2022_64`. If your Qt prefix differs, run the equivalent commands directly:

```powershell
& "$QtRoot\bin\windeployqt.exe" --qmldir qml native\build-msvc\colosseum-developer.exe
New-Item -ItemType Directory -Force native\build-msvc\imageformats | Out-Null
Copy-Item "$QtRoot\plugins\imageformats\qwebp.dll" native\build-msvc\imageformats\qwebp.dll
```

The release installer additionally bundles the Stremio stream-server runtime and passes stricter clean-tree, exact-tag, signing, and packaging gates. Those maintainer release steps are intentionally separate from a contributor source build.

## Verification

A build is only compilation evidence. Run the tests or assembled-app journey relevant to the change you made, then report exactly what passed.

The repository's public verification references are indexed from [../README.md](../README.md). For contribution expectations, see [../../CONTRIBUTING.md](../../CONTRIBUTING.md).

## Player 2

Player 2 is experimental and not the default player. To include its in-app path, configure with `-DCOLOSSEUM_PLAYER2_IN_APP=ON` and set `COLOSSEUM_PLAYER2=1` when launching. Normal builds should use the default mpv/MpvQt player path.
