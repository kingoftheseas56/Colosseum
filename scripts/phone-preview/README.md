# Colosseum phone preview (Laptop 1)

Double-click **Phone Portrait.cmd** (390×844) or **Phone Landscape.cmd** (844×390). The sizes are logical QML units. At launch, the script uses Win32 `GetMonitorInfoW` in a per-monitor DPI-aware v2 thread to read the primary display's physical pixel size and work area (excluding the taskbar). It reserves space for the native title bar and borders, then uses the largest scale at or below 1.0 (in 0.001 steps) that fits and preserves the exact QML size. Both defaults fit at 1.0 on Laptop 1 (1920×1080 physical pixels at 150% Windows scaling). You can move the window, but the scale and logical size stay fixed. To request a smaller scale limit, run `Launch-PhonePreview.ps1` directly in PowerShell with `-Orientation portrait -Scale 0.8`; add `-Verbose` to see the measured area and selected scale. To change orientation, close the preview and use the other launcher. Both launchers use the same preview profile, separate from normal Colosseum.

For a OnePlus 11R, run `"Phone Portrait.cmd" 413x924` or `"Phone Landscape.cmd" 924x413` from Command Prompt in this folder. The optional argument is `WxH`; the launcher passes it as `--phone-size=WxH` alongside `--phone-preview=portrait` or `--phone-preview=landscape`. Use the launcher rather than passing the raw switch to your normal profile.

**Save to reload.** The launchers run `native\build-msvc\colosseum-developer.exe` (the app `dev.bat` builds) and pass `qml\Main.qml`, both from the checkout containing the launcher. Edit `.qml` or `.js` files in that checkout's `qml\` tree. Dev mode recreates the window about 150 ms after a save, using the same phone switches and fixed size. It does not preserve navigation. This source launch needs neither a build nor a manifest refresh; the executable must already support `COLOSSEUM_DEV` live reload.

**Start on a page.** From Command Prompt in this folder, run `"Phone Portrait.cmd" -StartPage vault` or `"Phone Portrait.cmd" 413x924 -StartPage theatre`. The launcher passes `--start-page=<route>` to the app, which opens the same page on launch and after every reload. Routes are case-insensitive:

- Worlds: `home`, `tankoban`, `biblio`, `theatre`, `universes`, `vinyl` (when enabled).
- Pages: `vault`, `downloads`, `collections`, `extensions`, `historyStats` (Your Colosseum), `syncCenter`.

An unknown or unavailable route leaves the normal preview start page in place. Title detail and reader/player views need a media selection and aren't startup routes.

The launchers use `COLOSSEUM_APPDATA_TAG=phone-preview`, the same isolation mechanism as Lanista. The preview gets its own AppData, settings, and instance lock. On first use it takes a snapshot of the checkout's `wallpapers.ini` if present. It does not copy accounts, downloads, libraries or credentials; choose local use on first run if prompted. Changes to preview wallpaper, view and player settings do not write back to the checkout's settings files.

**What it does not cover:** This is the real Windows app using the shared Android browsing layout, not Android emulation. Vault is available, including its regular dock door. As on Android, Feria's locked world-map tile remains visible, but the browser does not open. Windows still supplies mouse and keyboard input, Vault's desktop folder flow, fonts, and playback/reader engines. Android system bars, back/IME integration, JNI, storage permissions, and device-specific rendering and performance still need a real device.
