$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
function Read([string]$rel) { Get-Content -Raw -LiteralPath (Join-Path $root $rel) }
function Has([string]$text, [string]$needle, [string]$label) {
    if (-not $text.Contains($needle)) { throw "missing capture surface: $label" }
}

$tanko = Read "qml/TankobanWorld.qml"
Has $tanko 'objectName: "tankobanWorld"' "Tankoban root"
Has $tanko 'tabPrefix: "tankobanTab"' "Tankoban tab namespace"

$theatre = Read "qml/TheatreWorld.qml"
Has $theatre 'objectName: "theatreWorld"' "Theatre root"
Has $theatre 'objectName: "theatreDiscoverPage"' "Theatre discover page"
Has $theatre 'objectName: "theatreCatalogPage"' "Theatre catalogue page"

$worldTabs = Read "qml/WorldTabBar.qml"
Has $worldTabs 'delegate: NavigationPill {' "WorldTabBar pill delegate"
Has $worldTabs 'active: modelData.key === tabs.currentTab' "WorldTabBar selected tab"
Has (Read "qml/NavigationPill.qml") 'readonly property bool activeState: active' "WorldTabBar active-state seam"

$tabs = Read "qml/TheatreTabBar.qml"
Has $tabs 'objectName: "theatreTabBar"' "Theatre tab bar"
Has $tabs 'property string tabPrefix: "theatreTab"' "Theatre tab prefix"
Has $tabs 'key: "movies"' "Theatre Movies entry"
Has $tabs 'objectName: entry ? tabs.tabPrefix + "_" + entry.key' "Theatre tab pills"
Has $tabs 'readonly property bool activeState: !!entry && tabs.currentTab === entry.key' "Theatre active-state seam"

$account = Read "qml/account/AccountCenter.qml"
Has $account 'objectName: "accountCenterRail_" + modelData.id' "Account Centre rail"

$reader = Read "qml/reader2/Harness.qml"
Has $reader 'objectName: "reader2HarnessShell"' "Reader2 capture shell"
$shelf = Read "qml/reader2/HarnessShelf.qml"
Has $shelf 'objectName: "reader2HarnessBook_" + index' "Reader2 capture book"
Write-Host "LANISTA_CAPTURE_SURFACES_OK"
