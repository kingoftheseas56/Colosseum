// ContinueTile — THE Continue tile. One component, two variants (spec: haven docs/superpowers/
// specs/2026-07-05-colosseum-continue-tiles-design.md · ratified mock
// agents/colosseum-continue-tiles-mock.html, rev 2):
//
//   "home"   340×148 landscape glass — badge + info column beside a 112px art slot.
//            Needs `backdrop` (+`track`) for the live Glass blur.
//   "world"  132×196 portrait cover — ALL metadata inside the tile over a bottom scrim
//            (Hemanth 2026-07-05: nothing floats outside a card).
//
// Shared everywhere: clamped gold progress, 46px resume circle, whole-tile hover (film + gold
// edge), corner remove, ✓ watched face, and the reliable cover pipeline — instant
// c1→c2 gradient beneath, decode-capped async cover fading in over 220ms, ONE retry on error,
// gradient persists on failure so a tile never renders blank or broken. AniList title-fallback
// runs for manga ONLY (coverless western comics keep the gradient — they were being searched
// on AniList as manga).
//
// The center control resumes; the rest of the thumbnail opens details for every medium.

import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import "ContinueCovers.js" as ContinueCovers
import "ContinueVideoPresentation.js" as VideoPresentation
import "CatalogueVisualMetrics.js" as Metrics

Item {
    id: tile
    readonly property string ambientArtwork: displayedCover
    objectName: "continueTile_" + tile.variant + "_" + tile.kind + "_" + String(tile.entry.id || "")

    property bool downloadTile: false
    function followArtwork() {
        if (visible && displayedCover && Window.window?.followPoster) Window.window.followPoster(displayedCover, tile)
    }
    readonly property alias pointerInside: artworkHover.hovered
    HoverHandler { id: artworkHover; onHoveredChanged: if (hovered) tile.followArtwork() }
    onEffectiveKeyboardFocusedChanged: if (effectiveKeyboardFocused) followArtwork()
    property string variant: "world"      // "home" | "world"
    property var entry: ({})              // Progress record: id/kind/title|caption/sub/cover/c1/c2/progress/watched
    property bool primaryMangaResumeEnabled: true // false for Collection bookmarks
    property Item backdrop: null          // home only (Glass requires a backdrop)
    property real track: 0                // home only — scroll offset for the live blur
    // Arc 41 collection owners and Android/TV composite rails use different public seams.
    // Keep both source-compatible and collapse them to one effective focus contract here.
    property bool collectionManaged: false
    property bool collectionSelected: false
    property bool focusManagedByCollection: false
    property bool keyboardFocused: false
    readonly property bool effectiveCollectionManaged: collectionManaged || focusManagedByCollection
    readonly property bool effectiveKeyboardFocused: collectionSelected || keyboardFocused
    property bool keyboardContextOpen: false
    property int keyboardContextIndex: 0
    property Item keyboardContextReturn: null
    property string detailOpenState: ""
    property string resumeOpenState: ""
    readonly property bool detailOpenAllowed: detailOpenState !== "pending" && detailOpenState !== "unavailable"
    readonly property bool resumeOpenAllowed: resumeOpenState !== "pending" && resumeOpenState !== "unavailable"

    signal resumeRequested()
    signal detailRequested()
    signal removeRequested()

    readonly property bool isHome: variant === "home"
    readonly property int homeArtWidth: 112
    readonly property bool touchRemove: (isHome || downloadTile)
        && (Qt.platform.os === "android" || tile.Window.window?.androidHost === true)
        && tile.Window.window?.televisionMode !== true
    readonly property string kind: entry.kind !== undefined ? entry.kind : ""
    readonly property bool isReadAlong: kind === "book" && !!entry.resume?.readAlongKey
    readonly property bool isCinematic: (isMangaReading || kind === "comic") && entry.resume?.cinematic === true
    readonly property bool isMangaReading: kind === "manga" || kind === "tankoban"
    readonly property var videoPresentation: {
        var catalog = typeof ImdbCatalog !== "undefined" ? ImdbCatalog : null;
        var revision = catalog && catalog.revision !== undefined ? catalog.revision : 0;
        return VideoPresentation.forEntry(entry, catalog);
    }
    readonly property string label: (entry.title !== undefined && ("" + entry.title).length)
                                    ? entry.title : (entry.caption !== undefined && ("" + entry.caption).length
                                                     ? entry.caption : videoPresentation.title || "")
    readonly property string sub: entry.sub !== undefined ? entry.sub : ""
    // optional source tag (comics: GetComics) — shown in the badge when set
    readonly property string source: entry.source !== undefined ? ("" + entry.source) : ""
    readonly property real prog: Math.max(0, Math.min(1, entry.progress !== undefined ? Number(entry.progress) : 0))
    readonly property bool watched: entry.watched === true
    readonly property color c1: entry.c1 !== undefined ? entry.c1 : (videoPresentation.c1 || "#444")
    readonly property color c2: entry.c2 !== undefined ? entry.c2 : (videoPresentation.c2 || "#111")
    property string cover: entry.cover || entry.resume?.book?.cover || videoPresentation.cover || ""
    property string recoveredCover: ""
    readonly property string displayedCover: recoveredCover || cover
    function recoverCover(failed) {
        if (kind !== "book" && kind !== "manga") return
        const row = downloadTile ? entry : ContinueCovers.downloaded(
            typeof LocalDownloads !== "undefined" ? LocalDownloads : null, entry)
        const fallback = row.localArt || ""
        if (!failed && row.cover) recoveredCover = row.cover
        else if (fallback && failed !== fallback) recoveredCover = fallback
        else if (!failed && kind === "manga") {
            const current = entry
            ContinueCovers.fetch(label, function(u) {
                if (tile && tile.entry === current && !tile.cover) tile.recoveredCover = u
            })
        }
    }
    function refreshCover() {
        recoveredCover = ""
        if (!cover) recoverCover("")
    }
    Timer { id: coverRefresh; interval: 0; onTriggered: tile.refreshCover() }
    onEntryChanged: coverRefresh.restart()

    // "world" tiles share the catalogue gallery poster geometry (148x222) so Continue reads as one
    // family with the shelves below it; "home" keeps its 340x148 landscape glass card.
    readonly property int worldW: Metrics.gallery.posterWidth
    readonly property int worldH: Math.round(Metrics.gallery.posterWidth * Metrics.gallery.posterRatio)
    width: isHome ? 340 : worldW
    height: isHome ? 148 : worldH

    Theme { id: theme }

    Component.onCompleted: coverRefresh.restart()

    function activatePrimary() {
        if (detailOpenAllowed) tile.detailRequested()
    }
    function activateResumeControl() {
        if (!resumeOpenAllowed) return
        if (isMangaReading && !primaryMangaResumeEnabled) tile.activatePrimary()
        else tile.resumeRequested()
    }
    function openAccessibility(state, ordinary) {
        if (state === "pending") return qsTr("Opening %1").arg(label)
        if (state === "retry") return qsTr("Try again: %1").arg(ordinary)
        if (state === "unavailable") return qsTr("%1 unavailable").arg(ordinary)
        return ordinary
    }

    function badgeFor(k) {
        return ({ video: "VIDEO", manga: "MANGA", comic: "COMIC", book: "BOOK" })[k]
               || (k ? k.toUpperCase() : "")
    }
    function openKeyboardContext(invoker) {
        tile.keyboardContextReturn = invoker || null
        tile.keyboardContextIndex = 0
        tile.keyboardContextOpen = true
        Qt.callLater(function() { contextFocus.forceActiveFocus(Qt.PopupFocusReason) })
    }
    function closeKeyboardContext(restoreFocus) {
        tile.keyboardContextOpen = false
        const target = tile.keyboardContextReturn
        tile.keyboardContextReturn = null
        if (restoreFocus !== false && target)
            Qt.callLater(function() { if (target.visible && target.enabled) target.forceActiveFocus(Qt.PopupFocusReason) })
    }
    function activateKeyboardContext(index) {
        const target = tile.keyboardContextReturn
        tile.keyboardContextOpen = false
        tile.keyboardContextReturn = null
        if (index === 0) tile.activatePrimary()
        else if (index === 1) tile.activateResumeControl()
        else if (index === 2) tile.removeRequested()
        if (target) Qt.callLater(function() { if (target.visible && target.enabled) target.forceActiveFocus(Qt.PopupFocusReason) })
    }

    // ── the reliable cover: gradient instantly, cover fades over it, one retry, never blank ──
    component CoverArt: Item {
        property real decodeW: 264
        property real decodeH: 392
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: tile.c1 }
                GradientStop { position: 1; color: tile.c2 }
            }
        }
        Image {
            id: art
            property bool retried: false
            anchors.fill: parent
            source: tile.displayedCover
            asynchronous: true
            cache: true
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: parent.decodeW; sourceSize.height: parent.decodeH
            opacity: status === Image.Ready ? (tile.watched ? 0.72 : 1) : 0
            Behavior on opacity { NumberAnimation { duration: 220 } }
            onStatusChanged: if (status === Image.Error && tile.displayedCover) {
                const failed = tile.displayedCover
                tile.recoverCover(failed)
                if (tile.displayedCover === failed && !retried) {
                    retried = true
                    source = ""
                    source = Qt.binding(function() { return tile.displayedCover })
                }
            }
        }
    }

    // ═════════════════ HOME variant — landscape glass card ═════════════════
    Loader {
        anchors.fill: parent
        active: tile.isHome && tile.backdrop !== null
        sourceComponent: Glass { backdrop: tile.backdrop; track: tile.track; radius: 14 }
    }
    Item {
        visible: tile.isHome
        anchors.fill: parent
        // art slot — masked so the cover honors the card's 14px left corners (audit fix: Home art
        // was unclipped). Same mask pattern Glass uses; right edge extends past the mask radius
        // so only the outer corners round.
        Item {
            id: homeArtMask
            width: tile.homeArtWidth; height: tile.height
            visible: false
            layer.enabled: true
            Rectangle { anchors.fill: parent; anchors.rightMargin: -14; radius: 14; color: "white" }
        }
        Item {
            width: tile.homeArtWidth; height: parent.height
            CoverArt { anchors.fill: parent; decodeW: 224; decodeH: 296 }
            layer.enabled: true
            layer.effect: MultiEffect { maskEnabled: true; maskSource: homeArtMask }
        }
        // info column — badge pinned top, title/sub/progress pinned bottom (no fragile spacers)
        Item {
            anchors.left: parent.left; anchors.leftMargin: tile.homeArtWidth + 15
            anchors.right: parent.right; anchors.rightMargin: 15
            anchors.top: parent.top; anchors.topMargin: 14
            anchors.bottom: parent.bottom; anchors.bottomMargin: 12
            Text {
                anchors.top: parent.top
                objectName: "continueBadge_" + tile.variant + "_" + tile.kind + "_" + String(tile.entry.id || "")
                text: tile.badgeFor(tile.kind) + (tile.source.length ? " · " + tile.source : "")
                color: theme.gold
                font.family: theme.ui; font.pixelSize: 9; font.letterSpacing: 1.3
            }
            Column {
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                Text {
                    width: parent.width
                    text: tile.label; color: theme.ink
                    font.family: theme.ui; font.pixelSize: 15; font.weight: Font.DemiBold
                    elide: Text.ElideRight; maximumLineCount: 1
                }
                Text {
                    width: parent.width
                    text: tile.sub; color: theme.inkDim
                    font.family: theme.ui; font.pixelSize: 12
                    elide: Text.ElideRight; maximumLineCount: 1
                    topPadding: 4; bottomPadding: 8
                }
                Rectangle {
                    width: parent.width; height: 4; radius: 2; color: Qt.rgba(1, 1, 1, 0.2)
                    Rectangle { width: parent.width * tile.prog; height: parent.height; radius: 2; color: theme.gold }
                }
            }
        }
    }

    // ═════════════════ WORLD variant — portrait cover tile (catalogue finish) ═════════════════
    // Two cheap offset depth plates behind the art (match the gallery posters; flat rounded rects,
    // NO GPU blur), deepening slightly on hover.
    Rectangle {
        visible: !tile.isHome
        x: 0; y: 3; width: tile.width; height: tile.height; radius: 13
        color: Qt.rgba(0, 0, 0, rootMa.containsMouse ? 0.42 : 0.28)
        Behavior on color { ColorAnimation { duration: 200 } }
    }
    Rectangle {
        visible: !tile.isHome
        x: -2; y: rootMa.containsMouse ? 11 : 7; width: tile.width + 4; height: tile.height; radius: 15
        color: Qt.rgba(0, 0, 0, rootMa.containsMouse ? 0.20 : 0.10)
        Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: 200 } }
    }
    // The in-tile content (cover + scrim + title/sub + progress) rendered through ONE rounded mask,
    // so the corners are GENUINELY cropped — the old rectangular clip let cover art paint over the
    // border. Keeps the Continue cover pipeline (c1/c2 gradient + one retry) and all in-tile metadata.
    Item {
        id: worldContent
        visible: !tile.isHome
        anchors.fill: parent
        layer.enabled: true
        layer.effect: MultiEffect { maskEnabled: true; maskSource: worldMask; maskThresholdMin: 0.5 }
        CoverArt { anchors.fill: parent; decodeW: 296; decodeH: 444 }
        // bottom scrim keeps the in-tile metadata readable over ANY cover art
        Rectangle {
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: 82
            gradient: Gradient {
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 0.4; color: Qt.rgba(0, 0, 0, 0.35) }
                GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.82) }
            }
        }
        Text {   // title — inside the tile
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            anchors.leftMargin: 9; anchors.rightMargin: 9
            anchors.bottomMargin: tile.sub.length > 0 ? 26 : 12
            text: tile.label; color: "#ffffff"
            font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold
            wrapMode: Text.WordWrap; elide: Text.ElideRight; maximumLineCount: 2
            style: Text.Outline; styleColor: Qt.rgba(0, 0, 0, 0.85)
        }
        Text {   // chapter / episode / percent — inside the tile (Hemanth 2026-07-05)
            visible: tile.sub.length > 0
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            anchors.leftMargin: 9; anchors.rightMargin: 9; anchors.bottomMargin: 11
            text: tile.sub; color: Qt.rgba(0.97, 0.97, 0.96, 0.78)
            font.family: theme.ui; font.pixelSize: 11
            elide: Text.ElideRight; maximumLineCount: 1
        }
        Rectangle {   // progress — full bottom edge
            visible: !tile.downloadTile
            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
            height: 4; color: Qt.rgba(1, 1, 1, 0.2)
            Rectangle { width: parent.width * tile.prog; height: parent.height; color: theme.gold }
        }
    }
    // stable rounded mask source (no animation) — a texture provider, not drawn directly
    Item {
        id: worldMask
        visible: false
        anchors.fill: parent
        layer.enabled: true
        Rectangle { anchors.fill: parent; radius: 12; color: "black" }
    }
    // resting inset edge: 1px white 8% (the gold 2px hover edge is the shared hover rect below)
    Rectangle {
        visible: !tile.isHome
        anchors.fill: parent
        radius: 12; color: "transparent"
        border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.08)
    }

    // ── shared: whole-tile hover / remote focus (film + gold edge) ──
    Rectangle {
        anchors.fill: parent
        anchors.margins: tile.effectiveKeyboardFocused ? -4 : 0
        radius: tile.isHome ? 14 : 12
        color: rootMa.containsMouse ? Qt.rgba(1, 1, 1, tile.isHome ? 0.05 : 0.10) : "transparent"
        border.width: tile.effectiveKeyboardFocused ? 4 : (tile.isHome ? 1 : 2)
        border.color: tile.effectiveKeyboardFocused ? theme.gold
                     : (rootMa.containsMouse ? (tile.isHome ? Qt.rgba(0.94, 0.77, 0.29, 0.55) : theme.gold)
                                             : "transparent")
        z: tile.effectiveKeyboardFocused ? 10000 : 0
        Behavior on color { ColorAnimation { duration: 120 } }
    }
    MouseArea {   // thumbnail opens details; the center control resumes
        id: rootMa
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: tile.detailOpenAllowed ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: tile.activatePrimary()
    }
    KeyboardAction {
        id: detailKeyboardAction
        objectName: tile.entry && tile.entry.id !== undefined
                     ? "continueDetail_" + String(tile.entry.id) : ""
        anchors.fill: parent
        pointerEnabled: false
        focusEnabled: !tile.effectiveCollectionManaged
        contextEnabled: true
        accessibleName: tile.openAccessibility(tile.detailOpenState, qsTr("Open details for %1").arg(tile.label))
        focusRadius: tile.isHome ? 14 : 12
        onTriggered: tile.activatePrimary()
        onContextRequested: tile.openKeyboardContext(detailKeyboardAction)
    }
    Rectangle {
        id: detailOpenMark
        visible: tile.detailOpenState.length > 0
        anchors.top: parent.top; anchors.left: parent.left; anchors.margins: 8
        width: 28; height: 28; radius: 14
        color: Qt.rgba(0, 0, 0, 0.72)
        PlayerIcon {
            anchors.fill: parent
            kind: tile.detailOpenState === "unavailable" ? "warning" : "retry"
            ink: tile.detailOpenState === "retry" ? theme.gold : theme.inkDim
            iconSize: 15
            Accessible.ignored: true
            RotationAnimator on rotation {
                running: detailOpenMark.visible && tile.detailOpenState === "pending"
                from: 0; to: 360; duration: 900; loops: Animation.Infinite
            }
        }
    }
    Rectangle {
        anchors.fill: parent
        radius: tile.isHome ? 14 : 12
        visible: tile.effectiveCollectionManaged && tile.effectiveKeyboardFocused && !tile.keyboardContextOpen
        color: "transparent"; border.width: 2; border.color: theme.gold; z: 9000
    }

    // ── shared: ✓ watched face ──
    Rectangle {
        visible: tile.watched
        anchors.top: parent.top; anchors.left: parent.left; anchors.margins: 8
        height: 20; radius: 10
        width: watchedRow.implicitWidth + 16
        color: Qt.rgba(0, 0, 0, 0.62)
        border.width: 1; border.color: Qt.rgba(0.94, 0.77, 0.29, 0.5)
        Row {
            id: watchedRow; anchors.centerIn: parent; spacing: 4
            Text { text: "✓"; color: theme.gold; font.pixelSize: 10; font.weight: Font.DemiBold }
            Text { visible: tile.isHome; text: "WATCHED"; color: theme.gold
                   font.family: theme.ui; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 0.6 }
        }
        HoverHandler { id: watchedBadgeHover; enabled: !tile.isHome && tile.watched }
    }

    // ── shared: 46px resume circle — centered on the art ──
    Rectangle {
        id: resumeButton
        width: 46; height: 46; radius: 23
        x: ((tile.isHome ? tile.homeArtWidth : parent.width) - width) / 2
        anchors.verticalCenter: parent.verticalCenter
        color: rbHov.hovered ? Qt.rgba(0, 0, 0, 0.80) : Qt.rgba(0, 0, 0, 0.55)
        border.width: 1.5; border.color: Qt.rgba(1, 1, 1, 0.9)
        scale: rbHov.hovered ? 1.08 : 1.0
        Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutBack } }
        Image {
            anchors.centerIn: parent
            width: tile.kind === "video" ? 18 : 21; height: width
            visible: tile.resumeOpenState.length === 0
            source: tile.isReadAlong ? "../assets/icons/read-along.svg"
                  : tile.isCinematic ? "../assets/icons/cinematic-reading.svg"
                  : tile.kind === "video" || tile.kind === "music" ? "../assets/icons/play.svg"
                  : tile.kind === "book"  ? "../assets/icons/books.svg"
                  : "../assets/icons/manga.svg"
            fillMode: Image.PreserveAspectFit
        }
        PlayerIcon {
            id: resumeOpenMark
            anchors.fill: parent
            visible: tile.resumeOpenState.length > 0
            kind: tile.resumeOpenState === "unavailable" ? "warning" : "retry"
            ink: tile.resumeOpenState === "retry" ? theme.gold : theme.inkDim
            iconSize: 21
            Accessible.ignored: true
            RotationAnimator on rotation {
                running: resumeOpenMark.visible && tile.resumeOpenState === "pending"
                from: 0; to: 360; duration: 900; loops: Animation.Infinite
            }
        }
        HoverHandler { id: rbHov }
        MouseArea {
            anchors.fill: parent
            cursorShape: tile.resumeOpenAllowed ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: tile.activateResumeControl()
        }
        KeyboardAction {
            id: resumeKeyboardAction
            objectName: tile.entry && tile.entry.id !== undefined
                        ? "continueResume_" + String(tile.entry.id) : ""
            anchors.fill: parent
            pointerEnabled: false
            // A managed tile leaves focus on the rail; TV OK calls the same
            // activateResumeControl() on the selected tile. The mouse area above stays live.
            focusEnabled: !tile.effectiveCollectionManaged
            accessibleName: tile.openAccessibility(tile.resumeOpenState, tile.isReadAlong ? qsTr("Resume Read Along for %1").arg(tile.label)
                : tile.isCinematic ? qsTr("Resume Cinematic Reading of %1").arg(tile.label) : qsTr("Resume %1").arg(tile.label))
            focusRadius: resumeButton.radius
            onTriggered: tile.activateResumeControl()
        }
    }

    // ── shared: corner remove (always visible on touch and download tiles) ──
    Rectangle {
        id: removeBtn
        width: 24; height: 24; radius: 12
        anchors.top: parent.top; anchors.topMargin: 8
        anchors.right: parent.right
        // Keep the touch affordance on Home artwork even when the card extends past the rail viewport.
        anchors.rightMargin: tile.touchRemove && tile.isHome ? tile.width - tile.homeArtWidth + 8 : 8
        color: rmMa.containsMouse ? Qt.rgba(0, 0, 0, 0.85) : Qt.rgba(0, 0, 0, 0.62)
        border.width: 1; border.color: theme.edge
        opacity: tile.touchRemove || tile.downloadTile || rootMa.containsMouse
                 || rmMa.containsMouse || removeKeyboardAction.activeFocus ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 150 } }
        Image { anchors.centerIn: parent; visible: tile.downloadTile
                width: 15; height: 15; source: tile.downloadTile ? "../assets/icons/download-trash.svg" : "" }
        Text { anchors.centerIn: parent; visible: !tile.downloadTile; text: "✕"
               color: rmMa.containsMouse ? theme.ink : theme.inkDim; font.pixelSize: 11 }
        KeyboardAction {
            id: removeKeyboardAction
            objectName: tile.entry && tile.entry.id !== undefined
                        ? "continueRemove_" + String(tile.entry.id) : ""
            anchors.fill: parent
            pointerEnabled: false
            focusEnabled: !tile.effectiveCollectionManaged
            accessibleName: tile.downloadTile ? qsTr("Manage downloads for %1").arg(tile.label) : "Remove " + tile.label + " from Continue"
            focusRadius: removeBtn.radius
            onTriggered: tile.removeRequested()
        }
    }
    MouseArea {
        id: rmMa
        anchors.top: parent.top
        anchors.topMargin: tile.touchRemove ? 0 : removeBtn.anchors.topMargin
        anchors.right: removeBtn.right
        // The top 44 units clear the centered Resume target even on a 148-unit square cover.
        width: tile.touchRemove ? 44 : removeBtn.width
        height: tile.touchRemove ? 44 : removeBtn.height
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: tile.removeRequested()
    }

    Rectangle {
        id: keyboardContextMenu
        visible: tile.keyboardContextOpen
        width: Math.min(190, tile.width - 12); height: 112; radius: 10
        anchors.centerIn: parent; color: Qt.rgba(0.04, 0.04, 0.055, 0.98)
        border.width: 1; border.color: theme.edge; z: 10050
        FocusScope {
            id: contextFocus
            anchors.fill: parent
            Keys.onPressed: (event) => {
                if (event.key === Qt.Key_Escape) { tile.closeKeyboardContext(true); event.accepted = true; return }
                if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) { event.accepted = true; return }
                if (event.key === Qt.Key_Up) tile.keyboardContextIndex = (tile.keyboardContextIndex + 2) % 3
                else if (event.key === Qt.Key_Down) tile.keyboardContextIndex = (tile.keyboardContextIndex + 1) % 3
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                    tile.activateKeyboardContext(tile.keyboardContextIndex); event.accepted = true; return
                } else return
                event.accepted = true
            }
            Column {
                anchors.fill: parent; anchors.margins: 6; spacing: 2
                Repeater {
                    model: ["Open details", tile.isMangaReading && !tile.primaryMangaResumeEnabled
                                              ? "Open series" : "Resume", "Remove"]
                    delegate: Rectangle {
                        required property string modelData
                        required property int index
                        width: parent ? parent.width : 0; height: 31; radius: 6
                        color: contextFocus.activeFocus && tile.keyboardContextIndex === index ? Qt.rgba(1,1,1,0.12) : "transparent"
                        Text { anchors.centerIn: parent; text: modelData; color: theme.ink; font.family: theme.ui; font.pixelSize: 12 }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: tile.activateKeyboardContext(index) }
                    }
                }
            }
        }
    }

    Accessible.role: Accessible.Button
    Accessible.name: "Open details for " + tile.label
                     + (tile.sub.length ? " — " + tile.sub : "")
}
