// BrowserDrawer — Feature 8: the in-player episode/source browser (spec 2026-07-08,
// mock-ratified: side drawer, season pills, auto-play best source).
// Self-contained like ShortcutsSheet: props in, signals out, its own Theme. The video
// keeps playing beside it. All derivations live in EpisodeBrowser.js (harness-tested);
// this file only renders and forwards taps.
import QtQuick
import QtQuick.Controls
import "EpisodeBrowser.js" as EpisodeBrowser
import "TheatreApi.js" as TheatreApi
import "Magnet.js" as Magnet
import "PlayerFocusContainment.js" as FocusContainment
import "SourceFilterRows.js" as SourceFilterRows

Item {
    id: drawer
    anchors.fill: parent
    visible: open
    z: 55   // above chrome, below the ? shortcuts sheet (60)

    property bool open: false
    property Item glassBackdrop: null
    property bool compactPanel: false
    // inputs from the player
    property var queue: []                // traveling episodeQueue (instant floor)
    property int queueIndex: -1
    property string nowId: ""             // root.mediaId
    property string mediaTitle: ""
    property string mediaYear: ""
    property string backdropUrl: ""
    property string subType: "series"
    property var candidates: []           // root.streamCandidates (normalized)
    property int currentStreamIndex: -1
    property var isDead: function(i) { return false }   // root.isStreamDead
    property string openTab: ""           // the page the opening button asked for ("" = default)
    property bool touchInput: false
    property bool localFile: false        // a downloaded file plays without any source list
    property bool searchingMore: false    // the player is still asking Nuvio

    signal episodePicked(var target)
    signal sourcePicked(int index)
    signal sourcesShown()
    signal dismissed()

    // ---- source filters (same rules as the title page's Sources sheet) ----
    property string providerFilter: "all"
    property string qualityFilter: "all"
    readonly property var providerOptions: SourceFilterRows.providerOptions(candidates)
    // A choice only counts while the current list still has rows for it.
    readonly property string activeProvider:
        providerOptions.some(function(o) { return o.key === providerFilter }) ? providerFilter : "all"
    readonly property string activeQuality: qualityCount(qualityFilter) > 0 ? qualityFilter : "all"
    readonly property var qualityOptions:
        SourceFilterRows.QUALITIES.filter(function(q) { return drawer.qualityCount(q) > 0 })
    readonly property var sourceRows: SourceFilterRows.pick(candidates, activeProvider, activeQuality)
    property var shownRows: []            // what the list draws: sourceRows, set without losing the place
    onSourceRowsChanged: showRows(true)

    function qualityCount(q) { return SourceFilterRows.pick(candidates, activeProvider, q).length }
    function providerCount(key) {
        for (var i = 0; i < providerOptions.length; ++i)
            if (providerOptions[i].key === key) return providerOptions[i].count
        return 0
    }
    function providerLabel(key) {
        if (key === "all") return qsTr("All sources")
        for (var i = 0; i < providerOptions.length; ++i)
            if (providerOptions[i].key === key) return providerOptions[i].label
        return key
    }
    // Late answers join the end of the list, so the reader keeps the place they scrolled to.
    function showRows(keepPlace) {
        var y = sourceList.contentY
        shownRows = sourceRows
        var now = shownRows.findIndex(function(r) { return r.index === drawer.currentStreamIndex })
        sourceList.currentIndex = now >= 0 ? now : (shownRows.length ? 0 : -1)
        sourceList.forceLayout()
        if (keepPlace) sourceList.contentY = Math.max(0, Math.min(y, sourceList.contentHeight - sourceList.height))
        else sourceList.positionViewAtBeginning()
    }

    focusPolicy: open ? Qt.TabFocus : Qt.NoFocus
    property var focusReturnItem: null
    function movePanelFocus(forward) {
        var w = drawer.Window.window
        var item = w ? w.activeFocusItem : null
        if (!item || !item.nextItemInFocusChain) return false
        var next = item.nextItemInFocusChain(forward)
        if (!next || next === item) return false
        next.forceActiveFocus(Qt.TabFocusReason)
        return true
    }
    function copySource(index) {
        if (index < 0 || index >= drawer.candidates.length) return false
        var row = drawer.candidates[index] || ({})
        var link = Magnet.linkFor({ "infoHash": row.infoHash, "filename": row.title })
        if (!link.length) return false
        Clipboard.copy(link)
        return true
    }
    Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) { drawer.dismissed(); event.accepted = true }
        else if (event.key === Qt.Key_Down && !episodeList.activeFocus && !sourceList.activeFocus) event.accepted = drawer.movePanelFocus(true)
        else if (event.key === Qt.Key_Up && !episodeList.activeFocus && !sourceList.activeFocus) event.accepted = drawer.movePanelFocus(false)
    }
    Keys.onTabPressed: function(event) { event.accepted = FocusContainment.move(drawer.Window.window, panel, true) }
    Keys.onBacktabPressed: function(event) { event.accepted = FocusContainment.move(drawer.Window.window, panel, false) }

    Theme { id: theme }

    readonly property bool hasEpisodes: subType === "series" && (queue.length > 0 || nowId.split(":").length >= 3)
    property string tab: "episodes"

    // ---- season metadata (ONE fetch per playback session, lazy on first Episodes view) ----
    property var videos: []
    property var seasonList: []
    property int activeSeason: -1
    property string metaState: "idle"     // idle | loading | ready | error
    property string loadedRootId: ""      // the series the cached meta belongs to (cache key)

    onOpenChanged: {
        if (!open) {
            if (drawer.focusReturnItem) {
                var target = drawer.focusReturnItem; drawer.focusReturnItem = null
                Qt.callLater(function() { if (target && target.visible && target.enabled && target.forceActiveFocus) target.forceActiveFocus(Qt.TabFocusReason) })
            }
            return
        }
        var w = drawer.Window.window; drawer.focusReturnItem = w ? w.activeFocusItem : null
        drawer.tab = hasEpisodes && openTab !== "sources" ? "episodes" : "sources"
        drawer.showPage()
        Qt.callLater(function() { (drawer.tab === "episodes" ? episodeList : sourceList).forceActiveFocus(Qt.PopupFocusReason) })
    }
    function showPage() {
        if (tab === "episodes") { ensureMeta(); return }
        showRows(false)
        sourcesShown()
    }

    // A NEW series invalidates the cached season metadata. This drawer instance persists
    // across shows and the fetch is "once per series", so without this a new show keeps the
    // previous one's seasons + episode list (One Piece's 23 seasons over Batman's 2). A same-
    // series episode change keeps the cache (root id unchanged) so browsing state survives.
    onNowIdChanged: {
        drawer.providerFilter = "all"
        drawer.qualityFilter = "all"
        if (EpisodeBrowser.seriesRootId(nowId) === drawer.loadedRootId)
            return
        drawer.metaState = "idle"
        drawer.videos = []
        drawer.seasonList = []
        drawer.activeSeason = -1
        drawer.loadedRootId = ""
        if (drawer.open && drawer.tab === "episodes")
            drawer.ensureMeta()
    }

    function ensureMeta() {
        if (metaState === "loading" || metaState === "ready")
            return
        var rootId = EpisodeBrowser.seriesRootId(nowId)
        if (!rootId.length || rootId === nowId) {   // no series shape in the id
            metaState = "error"
            return
        }
        metaState = "loading"
        if (typeof Extensions !== "undefined")
            TheatreApi.setExtensions(Extensions.installed())
        TheatreApi.loadMeta("series", rootId, function(meta) {
            if (EpisodeBrowser.seriesRootId(drawer.nowId) !== rootId) return
            var vids = (meta && meta.videos && meta.videos.length) ? meta.videos : []
            if (vids.length) {
                drawer.videos = vids
                drawer.seasonList = EpisodeBrowser.seasonsFrom(vids)
                var nowSeason = EpisodeBrowser.seasonOf(drawer.nowId)
                drawer.activeSeason = (nowSeason >= 0 && drawer.seasonList.indexOf(nowSeason) >= 0)
                                      ? nowSeason
                                      : (drawer.seasonList.length ? drawer.seasonList[0] : -1)
                drawer.metaState = "ready"
                drawer.loadedRootId = rootId
            } else {
                drawer.metaState = "error"
            }
        })
    }

    // rows for the list: fetched season when ready, else the traveling floor
    readonly property var episodeRows: {
        if (metaState === "ready" && activeSeason >= 0)
            return EpisodeBrowser.episodesFor(videos, activeSeason, EpisodeBrowser.seriesRootId(nowId))
        return EpisodeBrowser.floorRows(queue)
    }

    // Progress store revision poke so watched/progress states re-evaluate live.
    readonly property int progressRev: (typeof Progress !== "undefined") ? Progress.revision : 0

    function pickEpisode(row) {
        if (row.id === drawer.nowId) { drawer.dismissed(); return }
        var q, idx
        if (drawer.metaState === "ready" && drawer.activeSeason >= 0) {
            q = EpisodeBrowser.queueFrom(drawer.episodeRows,
                                         EpisodeBrowser.showTitleFrom(drawer.mediaTitle),
                                         drawer.backdropUrl)
            idx = row.queueIdx
        } else {
            q = drawer.queue
            idx = row.queueIdx
        }
        var target = Object.assign({}, q[idx])
        target.context = { "year": drawer.mediaYear, "episodeQueue": q, "episodeIndex": idx }
        drawer.episodePicked(target)
        drawer.dismissed()
    }

    // ---- tap-outside dismisses (the strip left of the panel) ----
    MouseArea {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: panel.left
        onClicked: drawer.dismissed()
    }

    Rectangle {
        id: panel
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: drawer.glassBackdrop ? Math.min(parent.width, Math.max(380, Math.min(460, Math.round(parent.width * 0.32))))
             : drawer.compactPanel ? parent.width
             : Math.min(parent.width, Math.max(480, Math.min(620, Math.round(parent.width * 0.40))))
        color: drawer.glassBackdrop ? "transparent" : Qt.rgba(0.04, 0.05, 0.07, 0.94)
        border.width: drawer.glassBackdrop ? 0 : 1
        border.color: Qt.rgba(1, 1, 1, 0.10)

        // Match Vault's inset glass. Only the episode/source list uses this
        // surface. The video and both HUDs remain full size underneath.
        Loader {
            anchors.fill: parent
            active: drawer.open && !!drawer.glassBackdrop
            sourceComponent: Glass {
                backdrop: drawer.glassBackdrop
                radius: theme.vaultRadius
                blurMax: 26
                scrim: drawer.tab === "episodes" ? 0.42 : 0.16
                track: panel.x + panel.y + drawer.x + drawer.y
            }
        }

        // slide-in (house motion): bind the offset to open-state, animate the transition.
        transform: Translate {
            id: slide
            x: drawer.open || drawer.glassBackdrop ? 0 : panel.width
            Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        }

        // click-swallower: taps on the panel body must never fall through to the video
        MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor }

        Column {
            id: header
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: 18
            spacing: 12

            // One page, named: Episodes and Sources each open from their own button.
            Item {
                width: parent.width
                height: drawer.compactPanel ? 48 : 34
                Text {
                    objectName: "playerBrowserTitle"
                    x: 2
                    anchors.verticalCenter: parent.verticalCenter
                    text: drawer.tab === "episodes" ? qsTr("Episodes") : qsTr("Sources")
                    color: theme.ink
                    font.family: theme.ui; font.pixelSize: 19
                    font.weight: Font.DemiBold
                }
                Rectangle {
                    id: closeDrawer
                    objectName: "playerBrowserCloseButton"
                    visible: drawer.compactPanel || !!drawer.glassBackdrop
                    anchors.right: parent.right
                    width: 48
                    height: 48
                    radius: 9
                    color: closeAction.hovered ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.05)
                    PlayerIcon { anchors.fill: parent; kind: "cancel"; ink: theme.ink }
                    KeyboardAction {
                        id: closeAction
                        anchors.fill: parent
                        accessibleName: drawer.tab === "episodes" ? qsTr("Close episodes") : qsTr("Close sources")
                        focusRadius: closeDrawer.radius
                        onTriggered: drawer.dismissed()
                    }
                }
            }


            // season pills â€” one composite Tab stop when multiple seasons are present.
            Flow {
                id: seasonStrip
                property int keyboardIndex: Math.max(0, drawer.seasonList.indexOf(drawer.activeSeason))
                width: parent.width
                spacing: 6
                visible: drawer.tab === "episodes" && drawer.metaState === "ready" && drawer.seasonList.length > 1
                focusPolicy: visible ? Qt.TabFocus : Qt.NoFocus
                Keys.onPressed: function(event) {
                    if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
                        var next = keyboardIndex + (event.key === Qt.Key_Left ? -1 : 1)
                        if (next >= 0 && next < drawer.seasonList.length) { keyboardIndex = next; event.accepted = true }
                    } else if (event.key === Qt.Key_Home) { keyboardIndex = 0; event.accepted = true }
                    else if (event.key === Qt.Key_End) { keyboardIndex = drawer.seasonList.length - 1; event.accepted = true }
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) { drawer.activeSeason = drawer.seasonList[keyboardIndex]; event.accepted = true }
                }
                Repeater {
                    model: drawer.seasonList
                    delegate: Rectangle {
                        id: seasonPill
                        required property int index
                        required property int modelData
                        width: pillText.implicitWidth + 20
                        height: 24
                        radius: 12
                        color: "transparent"
                        border.width: seasonStrip.activeFocus && seasonStrip.keyboardIndex === seasonPill.index ? 2 : 1
                        border.color: (seasonStrip.activeFocus && seasonStrip.keyboardIndex === seasonPill.index) || drawer.activeSeason === seasonPill.modelData ? Qt.rgba(212 / 255, 175 / 255, 55 / 255, 0.7) : theme.edge
                        Text {
                            id: pillText
                            anchors.centerIn: parent
                            text: seasonPill.modelData === 0 ? "Specials" : "S" + seasonPill.modelData
                            color: drawer.activeSeason === seasonPill.modelData ? theme.gold : theme.inkDim
                            font.family: theme.ui; font.pixelSize: 11
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: drawer.activeSeason = seasonPill.modelData }
                    }
                }
            }


            // Provider first, then resolution: the counts below answer for the provider above.
            SourceFilters {
                objectName: "playerSourceProviders"
                namePrefix: "playerSourceProvider_"
                width: parent.width
                phoneLayout: true
                outlined: true
                visible: drawer.tab === "sources" && drawer.providerOptions.length > 2
                options: drawer.providerOptions.map(function(o) { return o.key })
                selected: drawer.activeProvider
                countFor: function(key) { return drawer.providerCount(key) }
                labelFor: function(key) { return drawer.providerLabel(key) }
                onPicked: function(key) { drawer.providerFilter = key; drawer.showRows(false) }
            }
            SourceFilters {
                objectName: "playerSourceQualities"
                namePrefix: "playerSourceQuality_"
                width: parent.width
                phoneLayout: true
                visible: drawer.tab === "sources" && drawer.qualityOptions.length > 2
                options: drawer.qualityOptions
                selected: drawer.activeQuality
                countFor: function(q) { return drawer.qualityCount(q) }
                labelFor: function(q) { return q === "all" ? qsTr("All") : q }
                onPicked: function(q) { drawer.qualityFilter = q; drawer.showRows(false) }
            }
            Text {
                visible: drawer.tab === "sources" && drawer.searchingMore
                text: qsTr("Checking Nuvio…")
                color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
            }

            // honest fetch states
            Text {
                visible: drawer.tab === "episodes" && drawer.metaState === "loading"
                text: "Loading seasons…"
                color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
            }
            Row {
                visible: drawer.tab === "episodes" && drawer.metaState === "error" && drawer.queue.length > 0
                spacing: 8
                Text {
                    text: "Couldn't load other seasons."
                    color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                }
                Text {
                    text: "Retry"
                    color: theme.gold; font.family: theme.ui; font.pixelSize: 12
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onClicked: { drawer.metaState = "idle"; drawer.ensureMeta() } }
                    KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: "Retry seasons"; onTriggered: { drawer.metaState = "idle"; drawer.ensureMeta() } }
                }
            }
        }

        // ---- EPISODES list ----
        ListView {
            id: episodeList
            objectName: "playerEpisodeList"
            visible: drawer.tab === "episodes"
            anchors.top: header.bottom
            anchors.topMargin: 10
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 10
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: HouseScrollBar { flick: episodeList }
            model: drawer.open && visible ? drawer.episodeRows : []
            focusPolicy: visible ? Qt.TabFocus : Qt.NoFocus
            Keys.onPressed: function(event) { episodeKeyboard.handle(event) }
            delegate: Item {
                id: epRow
                required property var modelData
                readonly property string still: TheatreApi.normalizeArtUrl(modelData.thumbnail)
                readonly property bool showStill: still.length > 0 && width >= 280 && !stillImage.exhausted
                readonly property bool detailed: showStill || modelData.description.length > 0
                width: ListView.view.width
                height: detailed ? Math.max(stillImage.visible ? stillImage.height : 0, episodeCopy.height) + 22 : 46
                Accessible.name: episodeTitle.text
                Accessible.description: modelData.description
                readonly property var st: {
                    var _poke = drawer.progressRev
                    return EpisodeBrowser.rowState(
                        (typeof Progress !== "undefined") ? Progress.get("video", epRow.modelData.id) : ({}),
                        epRow.modelData.id, drawer.nowId)
                }
                Rectangle {
                    anchors.fill: parent
                    color: epRow.st.state === "now" ? Qt.rgba(212 / 255, 175 / 255, 55 / 255, 0.07)
                         : epMa.containsMouse ? Qt.rgba(1, 1, 1, 0.05) : "transparent"
                }
                Rectangle {
                    visible: epRow.st.state === "now"
                    anchors.left: parent.left; width: 2
                    anchors.top: parent.top; anchors.bottom: parent.bottom
                    color: theme.gold
                }
                RoundedPosterImage {
                    id: stillImage
                    objectName: "playerEpisodeStill"
                    visible: epRow.showStill
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(148, Math.round(epRow.width * 0.35))
                    height: Math.round(width * 9 / 16)
                    radius: 8
                    sources: epRow.still.length ? [epRow.still] : []
                    hovered: epMa.containsMouse
                }
                Column {
                    id: episodeCopy
                    x: epRow.showStill ? stillImage.x + stillImage.width + 12 : 12
                    width: parent.width - x - 16
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                    Text {
                        id: episodeTitle
                        width: parent.width
                        text: "E" + epRow.modelData.num + "  ·  " + epRow.modelData.title
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: epRow.st.state === "now" ? theme.gold : theme.ink
                        font.family: theme.ui; font.pixelSize: 14; font.weight: Font.DemiBold
                    }
                    Text {
                        objectName: "playerEpisodeSynopsis"
                        width: parent.width
                        text: epRow.modelData.description
                        visible: text.length > 0
                        textFormat: Text.PlainText
                        wrapMode: Text.WordWrap
                        maximumLineCount: epMa.containsMouse || (episodeList.activeFocus && epRow.ListView.isCurrentItem) ? 2147483647 : 3
                        elide: Text.ElideRight
                        color: "#dcffffff"
                        font.family: theme.ui; font.pixelSize: 12
                    }
                }
                Rectangle {
                    visible: epRow.st.frac > 0
                    x: 12
                    y: epRow.showStill ? stillImage.y + stillImage.height - 3 : parent.height - 5
                    width: epRow.showStill ? stillImage.width : episodeCopy.width
                    height: 3; radius: 2
                    color: "#80000000"
                    Rectangle {
                        width: parent.width * Math.min(1, epRow.st.frac)
                        height: parent.height
                        radius: 2; color: theme.gold
                    }
                }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1
                    color: Qt.rgba(1, 1, 1, 0.05) }
                MouseArea {
                    id: epMa
                    anchors.fill: parent; hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: drawer.pickEpisode(epRow.modelData)
                }
            }
        }

        KeyboardCollectionController {
            id: episodeKeyboard
            view: episodeList
            orientation: "vertical"
            count: episodeList.count
            onActivated: function(index) { if (index >= 0 && index < drawer.episodeRows.length) drawer.pickEpisode(drawer.episodeRows[index]) }
        }

        // ---- SOURCES list ----
        ListView {
            id: sourceList
            visible: drawer.tab === "sources"
            anchors.top: header.bottom
            anchors.topMargin: 10
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 10
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: HouseScrollBar { flick: sourceList }
            model: drawer.shownRows
            focusPolicy: visible ? Qt.TabFocus : Qt.NoFocus
            Keys.onPressed: function(event) {
                if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_C) {
                    event.accepted = !!sourceList.currentItem && sourceList.currentItem.copy()
                    return
                }
                sourceKeyboard.handle(event)
            }
            delegate: Item {
                id: srcRow
                required property var modelData     // {index, source}; index = place in the full list
                required property int index
                readonly property int candidateIndex: modelData.index
                readonly property string st: EpisodeBrowser.sourceRowState(
                    candidateIndex, drawer.currentStreamIndex, drawer.isDead(candidateIndex))
                function copy() {
                    if (!drawer.copySource(srcRow.candidateIndex)) return false
                    card.copied = true
                    copiedTimer.restart()
                    return true
                }
                width: ListView.view.width
                height: card.implicitHeight
                Rectangle {
                    visible: srcRow.st === "now"
                    anchors.fill: parent
                    color: Qt.rgba(theme.gold.r, theme.gold.g, theme.gold.b, 0.07)
                    Rectangle { width: 2; height: parent.height; color: theme.gold }
                }
                SourceRow {
                    id: card
                    width: parent.width
                    opacity: srcRow.st === "dead" ? 0.5 : 1
                    source: SourceFilterRows.displayRow(srcRow.modelData.source)
                    rowIndex: srcRow.index
                    primaryObjectName: "playerSourcePlay_" + srcRow.index
                    stackedMetadata: true
                    metaDetailsBelow: true
                    metaDetails: SourceFilterRows.details(srcRow.modelData.source)
                    episodeSource: drawer.hasEpisodes
                    season: Math.max(0, EpisodeBrowser.seasonOf(drawer.nowId))
                    keyboardSelected: sourceList.activeFocus && srcRow.ListView.isCurrentItem
                    copyAvailable: Magnet.linkFor({ "infoHash": srcRow.modelData.source.infoHash,
                                                    "filename": srcRow.modelData.source.title }).length > 0
                    copyAlwaysShown: drawer.touchInput
                    note: srcRow.st === "now" ? qsTr("Playing now") : srcRow.st === "dead" ? qsTr("Didn't start") : ""
                    activationEnabled: srcRow.st === "playable"
                    primaryReplacement: srcRow.st === "playable" ? null : srcRow.st === "now" ? playingMark : noMark
                    onActivated: if (srcRow.st === "playable") drawer.sourcePicked(srcRow.candidateIndex)
                    onCopyRequested: srcRow.copy()
                }
                Component { id: playingMark; PlayerIcon { width: 40; height: 40; iconSize: 20; kind: "audioLines"; ink: theme.gold } }
                Component { id: noMark; Item {} }
                Timer { id: copiedTimer; interval: 1200; onTriggered: card.copied = false }
            }
            KeyboardCollectionController {
                id: sourceKeyboard
                view: sourceList
                orientation: "vertical"
                count: sourceList.count
                onActivated: function(index) {
                    if (index < 0 || index >= drawer.shownRows.length) return
                    var at = drawer.shownRows[index].index
                    if (EpisodeBrowser.sourceRowState(at, drawer.currentStreamIndex, drawer.isDead(at)) === "playable") drawer.sourcePicked(at)
                }
            }
            footer: Text {
                visible: drawer.candidates.length === 0
                width: ListView.view ? ListView.view.width : 0
                horizontalAlignment: Text.AlignHCenter
                topPadding: 30
                text: drawer.localFile ? "This is a downloaded file — no live sources." : qsTr("No sources to switch to.")
                color: theme.inkDimmer
                font.family: theme.ui; font.pixelSize: 12
            }
        }

        ScrollGlide { flick: episodeList }
        ScrollGlide { flick: sourceList }
    }
}
