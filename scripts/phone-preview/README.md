# Colosseum phone preview (Laptop 1)

Double-click **Phone Portrait.cmd** (390×844) or **Phone Landscape.cmd** (844×390). The sizes are logical QML units. The launcher scales the window to fit the 1280×720 laptop display without laying out the app at a smaller size. Drag the window edges to switch between portrait and landscape layouts. Close the preview before starting a second one; both launchers use the same preview profile, separate from normal Colosseum.

For a OnePlus 11R, run `"Phone Portrait.cmd" 413x924` or `"Phone Landscape.cmd" 924x413` from Command Prompt in this folder. The optional argument is `WxH`; the launcher passes it as `--phone-size=WxH` alongside `--phone-preview=portrait` or `--phone-preview=landscape`. Use the launcher rather than passing the raw switch to your normal profile.

**Save to reload.** The launchers use the existing `D:\Colosseum-master-build\native\build-msvc\colosseum.exe` and pass `qml\Main.qml` from the checkout containing the launcher. Edit `.qml` or `.js` files in that checkout's `qml\` tree. Dev mode recreates the window about 150 ms after a save, using the same phone switches and starting size. It does not preserve navigation or resized window geometry. This source launch needs neither a build nor a manifest refresh; the executable must already support `COLOSSEUM_DEV` live reload.

**Start on a page.** From Command Prompt in this folder, run `"Phone Portrait.cmd" -StartPage vault` or `"Phone Portrait.cmd" 413x924 -StartPage theatre`. The launcher passes `--start-page=<route>` to the app, which opens the same page on launch and after every reload. Routes are case-insensitive:

- Worlds: `home`, `tankoban`, `biblio`, `theatre`, `universes`, `vinyl` (when enabled).
- Pages: `vault`, `downloads`, `collections`, `extensions`, `historyStats` (Your Colosseum), `syncCenter`.

An unknown or unavailable route leaves the normal preview start page in place. Title detail and reader/player views need a media selection and aren't startup routes.

The launchers use `COLOSSEUM_APPDATA_TAG=phone-preview`, the same isolation mechanism as Lanista. The preview gets its own AppData, settings, and instance lock. On first use it takes a snapshot of the checkout's `wallpapers.ini` if present. It does not copy accounts, downloads, libraries or credentials; choose local use on first run if prompted. Changes to preview wallpaper, view and player settings do not write back to the checkout's settings files.

**What it does not cover:** This is the real Windows app using the shared Android browsing layout, not Android emulation. Vault is available, including its regular dock door. As on Android, Feria's locked world-map tile remains visible, but the browser does not open. Windows still supplies mouse and keyboard input, Vault's desktop folder flow, fonts, and playback/reader engines. Android system bars, back/IME integration, JNI, storage permissions, and device-specific rendering and performance still need a real device. The scale is for Laptop 1's display and is set at launch; dragging the window changes its logical viewport, not the scale.
