// Theme — the Colosseum design tokens (one source of truth for the skin).
// Glass is the constant material; GOLD is a SPARING accent (active / focus / progress only) —
// never a fill-everywhere. Instantiate where needed: `Theme { id: theme }`.
// (No qmldir / singleton yet — the concrete token-kit is an open doctrine seam, deliberately TBD.)

import QtQuick

QtObject {
    // Android system text preference (WT-04). Custom UI fonts use logical pixels, so the
    // retained PlatformRuntime fontScale notification (Activity Configuration.fontScale,
    // independent of the startup density/visual zoom) is applied explicitly. Desktop and any
    // host without the Android runtime keep 1, so desktop typography is unchanged.
    readonly property real fontScale: typeof PlatformRuntime !== "undefined" && PlatformRuntime
        && PlatformRuntime.android === true && typeof PlatformRuntime.fontScale === "number"
        && PlatformRuntime.fontScale > 0 ? PlatformRuntime.fontScale : 1
    function fontSize(base) { return Math.round(base * fontScale) }

    // accent — used sparingly: active pill, focus ring, progress, primary CTA
    readonly property color gold: "#f0c44a"
    readonly property color nuvioAccent: "#a3c3ff"

    // World switcher app tiles (the taskbar keeps its glass faces).
    readonly property color worldTankobanTile: "#f0c44a"
    readonly property color worldTankobanTileDeep: "#8a6414"
    readonly property color worldBiblioTile: "#a86b3c"
    readonly property color worldBiblioTileDeep: "#4a2a16"
    readonly property color worldTheatreTile: "#e8c46a"
    readonly property color worldTheatreTileDeep: "#7a5a1a"
    readonly property color worldVinylTile: "#d6444d"
    readonly property color worldVinylTileDeep: "#6a1a20"
    readonly property color worldFeriaTile: "#9b5ff0"
    readonly property color worldFeriaTileDeep: "#42207a"
    readonly property color worldTileInk: "#1a1408"
    // Dock app tiles: the permanent residents wear the world-tile material (approved 2026-12-18).
    readonly property color dockVaultTile: "#c4815f"        // terracotta
    readonly property color dockVaultTileDeep: "#5a2a1a"
    readonly property color dockDownloadsTile: "#8fae95"    // patina
    readonly property color dockDownloadsTileDeep: "#2e4a38"
    // Launcher tray tiles: muted hues no world or dock app uses.
    readonly property var trayTiles: ({
        media:          ["#6a8cc4", "#26385e"],   // cobalt
        wallpaper:      ["#b47a96", "#4f2a3d"],   // mauve
        watchParty:     ["#5ea3a0", "#1f4846"],   // teal
        extensions:     ["#7d80b8", "#2f3060"],   // indigo
        activity:       ["#a3a35e", "#4a4a1e"],   // olive laurel
        sync:           ["#7fb3d0", "#2a4f66"],   // sky
        dlna:           ["#a39a88", "#48423a"],   // stone
        developerTools: ["#868b94", "#33363c"],   // graphite
        index:          ["#a86b3c", "#4a2a16"],   // Biblio's own brown
        downloads:      ["#8fae95", "#2e4a38"],   // patina, as on the dock
        account:        ["#a39a88", "#48423a"]    // stone
    })

    // ink
    readonly property color ink: "#f7f7f5"
    readonly property color inkDim: "#c9c8d0"
    readonly property color inkDimmer: "#9a99a5"

    // glass material constants
    readonly property color edge: Qt.rgba(1, 1, 1, 0.18)
    readonly property color glassTint: Qt.rgba(1, 1, 1, 0.10)
    readonly property color glassHi: Qt.rgba(1, 1, 1, 0.14)
    readonly property color glassSubtle: Qt.rgba(1, 1, 1, 0.06)
    readonly property color edgeSubtle: Qt.rgba(1, 1, 1, 0.12)
    readonly property color edgeHi: Qt.rgba(1, 1, 1, 0.44)
    readonly property color vinylBackground: "#000000"

    // Biblio world wash — the guide HTML's --biblio-top/--bottom navy stage
    // behind book-detail surfaces (pages 12 / 31). A wash, not chrome gold.
    readonly property color biblioWashTop: "#0c0f18"
    readonly property color biblioWashBottom: "#06070b"

    // type
    // Android has no Segoe UI; use bundled Selawik (SIL OFL, metric-compatible, assets/fonts/selawik).
    // Other platforms unchanged. `hud` reuses the same face so the player HUD matches.
    readonly property bool _useSelawik: Qt.platform.os === "android"
    readonly property FontLoader _selawikRegular: FontLoader { source: _useSelawik ? "../assets/fonts/selawik/Selawik-Regular.ttf" : "" }
    readonly property FontLoader _selawikLight: FontLoader { source: _useSelawik ? "../assets/fonts/selawik/Selawik-Light.ttf" : "" }
    readonly property FontLoader _selawikSemilight: FontLoader { source: _useSelawik ? "../assets/fonts/selawik/Selawik-Semilight.ttf" : "" }
    readonly property FontLoader _selawikSemibold: FontLoader { source: _useSelawik ? "../assets/fonts/selawik/Selawik-Semibold.ttf" : "" }
    readonly property FontLoader _selawikBold: FontLoader { source: _useSelawik ? "../assets/fonts/selawik/Selawik-Bold.ttf" : "" }
    readonly property string _androidUiFont: _useSelawik && _selawikRegular.name !== "" ? _selawikRegular.name : "Segoe UI"
    readonly property string ui: _androidUiFont
    readonly property string display: "Fraunces"   // editorial serif — bundled at assets/fonts, loaded in Main.qml
    // player HUD face: Segoe UI — Harbor's EFFECTIVE Windows face. Harbor declares Switzer/Inter
    // but ships neither, so its system-ui resolves to Segoe UI on Windows; matching that is the
    // parity target Hemanth approved (2026-07-19 Harbor player polish). A system font: always
    // present, no bundling, and no "<Name> Variable" registration trap. The whole player HUD
    // follows this token. Registration gate: tests/test_hud_font_registration_p0.ps1.
    readonly property string hud: _androidUiFont   // Selawik on Android, Segoe UI elsewhere

    // layout
    readonly property int margin: 54
    readonly property int extensionCardWidth: 208
    readonly property int extensionCardHeight: 182
    readonly property int extensionCardArtHeight: 98

    // Vault library: locked desktop composition, shared by its small view components.
    readonly property color vaultSurface: "#1a1b22"
    readonly property color vaultSurfaceHi: "#2c2f3a"
    readonly property color vaultImportBase: "#10121b"
    readonly property color vaultImportPanel: "#1a1b22"
    readonly property color vaultImportInset: "#252a38"
    readonly property color vaultImportEdge: "#383f52"
    readonly property color vaultImportMuted: "#adb6ca"
    readonly property color vaultImportBrass: "#a3c3ff"
    readonly property color vaultImportIvory: "#d9e5ff"
    readonly property color vaultImportInk: "#111827"
    readonly property color vaultImportReady: "#a9b7a4"
    readonly property color vaultBackdrop: "#06070b"
    readonly property color vaultScrim: Qt.rgba(0, 0, 0, 0.40)
    readonly property color vaultGoldInk: "#1a1408"
    readonly property color vaultHealthy: "#5fd38a"
    readonly property color vaultVeilTop: Qt.rgba(6 / 255, 7 / 255, 11 / 255, 0.55)
    readonly property color vaultVeilBottom: Qt.rgba(6 / 255, 7 / 255, 11 / 255, 0.82)
    readonly property int vaultRadius: 18
    readonly property int vaultGap: 16
    readonly property int vaultPosterWidth: 140
    readonly property int vaultMotionDuration: 220
    readonly property int vaultSidebarWidth: 248
    readonly property int vaultSidebarInset: 16
    readonly property int vaultSidebarTop: 84
    readonly property int vaultDockClearance: 96
    readonly property int vaultContentLeft: 296
    readonly property int vaultContentRight: 40
    readonly property int vaultSheetWidth: 400
    readonly property int vaultRowHeight: 38
    readonly property int vaultControlRadius: 10
    readonly property int vaultSectionGap: 28
    readonly property int vaultSmall: 11
    readonly property int vaultCaption: 12
    readonly property int vaultBody: 14
    readonly property int vaultSectionTitle: 24
    readonly property int vaultPageTitle: 40
}
