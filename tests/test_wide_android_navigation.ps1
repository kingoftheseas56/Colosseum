param([string]$RootOverride = "")
$ErrorActionPreference = "Stop"

$root = if ($RootOverride) { $RootOverride } else { Split-Path -Parent $PSScriptRoot }
$mainPath = Join-Path $root "qml\Main.qml"
$hostPath = Join-Path $root "qml\PhoneShellHost.qml"
$phoneBarPath = Join-Path $root "qml\PhoneWorldTabBar.qml"
$manifestPath = Join-Path $root "native\platform\android\AndroidManifest.xml"
$cmakePath = Join-Path $root "tests\CMakeLists.txt"
foreach ($path in @($mainPath, $hostPath, $phoneBarPath, $manifestPath, $cmakePath)) {
    if (-not (Test-Path $path)) { throw "MISSING FILE: $path" }
}
$main = Get-Content $mainPath -Raw
$shell = (Get-Content $hostPath -Raw) -replace '\s+', ' '
$phoneBar = Get-Content $phoneBarPath -Raw
$manifest = Get-Content $manifestPath -Raw
$cmake = Get-Content $cmakePath -Raw

function Need([bool]$condition, [string]$message) {
    if (-not $condition) { throw $message }
}

$fullPageMatch = [regex]::Match(
    $main,
    'readonly property bool fullWindowPageOpen:(?<body>[\s\S]*?)\r?\n\s*readonly property'
)
Need ($fullPageMatch.Success) `
    'Main.qml must expose one full-window-page authority for tap-opened pages.'
$fullPageBody = $fullPageMatch.Groups['body'].Value
$fullPageLayers = @(
    'theatreSeriesLayer',
    'bookLayer',
    'audiobookFlow',
    'seriesLayer',
    'westernLayer',
    'comicSeriesLayer',
    'locgPublisherLayer',
    'comicIndexLayer',
    'comicBoardLayer',
    'genreLayer',
    'genreIndexLayer',
    'biblioGenreLayer',
    'biblioGenreIndexLayer',
    'theatreGenreLayer',
    'theatreGenreIndexLayer',
    'searchLayer',
    'worldSearchLayer',
    'universeLayer',
    'onePieceArcLayer',
    'continueSeeAllLayer'
)
foreach ($layer in $fullPageLayers) {
    Need ($fullPageBody.Contains("$layer.active")) `
        "Full-window navigation suppression must include $layer."
}
Need ($fullPageBody.Contains('vaultLayer.open') -and $fullPageBody.Contains('collectionsPanel.showing')) `
    'Vault and Collections must suppress browsing navigation while open.'
Need ($fullPageBody.Contains('universeLayer.active && !universeLayer.parkedForVinyl')) `
    'A Universe parked behind Vinyl must release the foreground.'
Need (-not $fullPageBody.Contains('downloadsLayer.active')) `
    'Downloads/Profile must keep Android shell navigation visible.'

Need ($main.Contains('fullWindowPageOpen: win.fullWindowPageOpen') -and $shell.Contains('phonePresentation: host.androidHost && !host.desktopPresentation')) `
    'PhoneShellHost must follow the main window foreground and presentation.'
Need ($shell.Contains('host.phonePresentation && host.window && host.window.width < 840 && !host.window.immersiveSurfaceOpen && !host.phoneImeVisible && !host.fullWindowPageOpen')) `
    'Narrow Android navigation must remain below the shared 840 dp breakpoint.'
Need ($shell.Contains('host.phonePresentation && host.window && host.window.width >= 840 && !host.window.immersiveSurfaceOpen && !host.phoneImeVisible && !host.fullWindowPageOpen')) `
    'Wide Android navigation must own the same breakpoint without a gap.'
Need ($shell.Contains('host.wideWorldNavigationVisible ? wideWorldRail.width : 0') -and $main.Contains('wideWorldNavigationLeftInset: phoneShell.wideWorldNavigationLeftInset')) `
    'Wide shell content must reserve the actual rail width only while the rail is visible.'

Need ($phoneBar.Contains('readonly property real navigationBottomPadding: SafeArea.margins.bottom')) `
    'Phone shell bottom padding must come from the real Qt safe-area inset.'
Need (-not $phoneBar.Contains('navigationBottomPadding: 48')) `
    'Phone shell must not retain the obsolete fixed 48 px navigation padding.'
Need ($phoneBar.Contains('anchors.bottomMargin: root.navigationBottomPadding + 8')) `
    'Phone tab content must keep the existing 8 px spacing above the real safe-area inset.'

$registryBindings = ([regex]::Matches($shell, 'worlds: host\.window \? host\.window\.worldDefinitions : \[\]')).Count
Need ($registryBindings -ge 2) `
    'Both narrow and wide Android navigation must use the one worldDefinitions registry.'
$activeBindings = ([regex]::Matches($shell, 'activeTab: profileLayer\.active \? "Profile" : \(host\.worldStack\.current \|\| "Home"\)')).Count
Need ($activeBindings -ge 2) `
    'Both Android navigation presentations must share the same active-tab authority.'

Need ($main.Contains('anchors.leftMargin: win.wideWorldNavigationLeftInset')) `
    'World/profile content must reserve the wide rail instead of rendering underneath it.'
Need ($shell.Contains('target: host.topbar property: "x" value: host.wideWorldNavigationLeftInset + adaptive.pageMargin')) `
    'Home top chrome must begin to the right of the wide rail.'
Need ($shell.Contains('target: host.contentCol property: "width" value: host.page.width - adaptive.pageMargin * 2')) `
    'Home content width must derive from the rail-adjusted viewport.'

Need ($manifest.Contains('android:screenOrientation="fullUser"')) `
    'The activity must remain rotation-capable; S1-E switches shell presentation from live viewport width.'
Need (-not $manifest.Contains('android:screenOrientation="portrait"')) `
    'S1-E must not lock the Android shell to portrait.'

Need ($cmake.Contains('add_test(NAME colosseum.wide_android_navigation_contract')) `
    'CTest must register the S1-E wide-navigation contract.'
Need ($cmake.Contains('test_wide_android_navigation.ps1')) `
    'CTest registration must invoke this exact S1-E contract script.'

Write-Host "wide Android navigation contract: PASS"
