import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic
import "EssentialInstall.js" as EssentialInstall
import "vinyl" as Vinyl

Item {
    id: root
    objectName: "mangaChapterSeriesView"
    readonly property bool phoneNarrow: width < 760

    property Item backdrop
    property string seriesId: ""              // canonical Colosseum identity (mal:N)
    property string sourceSeriesId: ""        // Tankoyomi provider identity
    property string publicationLabel: "Manga"
    property string seriesTitle: ""
    property string banner: ""
    property string cover: ""
    property string author: ""
    property string status: ""
    property int year: 0
    property string synopsis: ""
    property var genres: []
    property real score: 0
    property var chapters: []
    property var downloader: (typeof Downloads !== "undefined") ? Downloads : null
    property string pendingReadChapterId: ""
    property string pendingReadChapterError: ""
    property bool readModeAvailable: false
    property bool readLive: false
    property var collectionEntry: null
    property var chapterLanguages: []
    property string selectedChapterLanguage: "en"
    property bool hasSeriesLanguageOverride: false
    property string continueChapterId: ""
    property string continueChapterLabel: ""
    readonly property string continueChapterMetadata: {
        var label = String(root.continueChapterLabel || "").trim()
        var pageMatch = label.match(/(?:^|[·])\s*p(?:age)?\.?\s*(\d+)\s*$/i)
        var chapter = label.replace(/^continue\s+/i, "")
                .replace(/\s*[·]\s*p(?:age)?\.?\s*\d+\s*$/i, "").trim()
        if (chapter.toLowerCase() === "saved chapter" || chapter.toLowerCase() === "chapter") chapter = ""
        var details = []
        if (chapter.length) details.push(chapter)
        if (pageMatch && pageMatch.length > 1) details.push(qsTr("Page %1").arg(pageMatch[1]))
        return details.join(" · ") || qsTr("Saved position")
    }
    property bool continueChapterReady: false
    property bool loading: false
    property string errorText: ""
    property bool sourceEnabled: true
    property var tankoyomiEntry: null
    readonly property string sourcePrompt: !tankoyomiEntry ? qsTr("Download the Tankoyomi extension to read here")
        : !tankoyomiEntry.enabled ? qsTr("Enable Tankoyomi to read here")
        : vaultFilesAvailable ? qsTr("Enable Weeb Central in Tankoyomi to read here")
        : qsTr("Enable a source in Tankoyomi to read here")
    property bool vaultFilesAvailable: false
    signal vaultFilesRequested()
    property bool allowTankobanMode: true
    // See downloaded (series-page filter owned by MangaSeries): the header toggle, plus
    // the empty-mode notice when this mode holds none of the series' downloads.
    property bool downloadedAvailable: false
    property bool seeDownloaded: false
    property string downloadedEmptyText: ""
    property string downloadedSwitchText: ""
    signal seeDownloadedToggled()
    readonly property bool extensionGateVisible: !root.sourceEnabled

    signal backRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal closeRequested()
    signal tankobanRequested()
    signal chapterLanguageRequested(string code)
    signal chapterDefaultLanguageRequested()
    signal languageSettingsRequested()
    signal readChapterRequested(string chapterId, string chapterLabel)
    signal readModeRequested(bool live)
    signal continueChapterRequested()
    signal openExtensionsRequested()

    function requestExtensions() {
        // The series listens for registry changes and loads this chapter list once enabled.
        if (!EssentialInstall.request(root, root.Window.window, "colosseum.well.tankoyomi"))
            root.openExtensionsRequested()
    }

    property var titleNavigator: null
    property var chapterTitles: ({})
    property bool cinematicAvailable: false
    signal cinematicRequested(string chapterId, string chapterLabel)
    property bool cinematicPicked: false        // chosen beside Download; chapters then open in the player
    readonly property bool cinematicMode: cinematicPicked && cinematicAvailable
    property int volumeCount: 0
    property real savedProgress: 0
    property int savedPage: 0
    property bool newest: false
    property bool selecting: false
    property var selected: ({})
    property string query: ""
    readonly property real inset: phoneNarrow ? 14 : theme.margin
    readonly property var keyboardContinue: scroll.headerItem?.primary || null
    readonly property var titleKeyboardSections: [scroll.headerItem, scroll]
    readonly property var sorted: (chapters || []).slice().sort((a,b) => Number(a.number) - Number(b.number))
    readonly property var filtered: {
        const needle = query.trim().toLowerCase()
        const list = needle ? sorted.filter(c => /^\d+(?:\.\d+)?$/.test(needle)
            ? String(c.number) === needle : (label(c) + " " + title(c)).toLowerCase().includes(needle)) : sorted.slice()
        return newest ? list.reverse() : list
    }
    function label(c) { return String(c.name || c.label || qsTr("Chapter %1").arg(c.number ?? "")) }
    function title(c) {
        const key = String(c.number ?? "")
        // A floating-point source number cannot disambiguate e.g. 315.10 and 315.1.
        const exact = typeof c.number === "string" || Number.isInteger(c.number)
        return String((exact && selectedChapterLanguage === "en" && chapterTitles[key]) || c.title || label(c))
    }
    function openRow(c) {
        if (selecting) {
            const next = Object.assign({}, selected)
            if (next[c.id]) delete next[c.id]
            else next[c.id] = c
            selected = next
        } else if (cinematicMode) cinematicRequested(String(c.id), label(c))
        else readChapterRequested(String(c.id), label(c))
    }
    function clearSelection() { selecting = false; selected = ({}) }
    function batch() {
        for (const id of Object.keys(selected)) {
            const state = downloader.statusOf(id)?.state
            if (!["done","downloading","queued"].includes(state))
                downloader.downloadChapter(id, seriesId, seriesTitle, label(selected[id]))
        }
        clearSelection()
    }
    onSeriesIdChanged: { cinematicPicked = false; removalDialog.close(); clearSelection(); query = ""; scroll.positionViewAtBeginning() }
    onChaptersChanged: clearSelection()
    onVisibleChanged: if (!visible) { removalDialog.close(); clearSelection() }
    onReadLiveChanged: clearSelection()
    Theme { id: theme }
    Vinyl.VinylBackdrop { anchors.fill: parent; source: root.banner || root.cover }
    Image {
        id: wallpaper
        anchors.fill: parent; visible: false
        source: root.visible ? root.banner || root.cover : ""
        asynchronous: true; sourceSize.width: 1400; fillMode: Image.PreserveAspectCrop
    }
    Vinyl.VinylWallpaperFrost { id: frostLayer; wallpaper: wallpaper }
    // Bound the glass texture to the viewport even for thousands of chapters.
    Vinyl.VinylFrostedSurface {
        objectName: "mangaChapterGlass"
        frost: frostLayer; radius: 16
        visible: scroll.count > 0
        x: root.inset
        y: Math.max(0, -scroll.contentY)
        width: Math.max(0,root.width - x*2)
        height: Math.max(0, Math.min(root.height-y, scroll.contentHeight - (scroll.contentY-scroll.originY) - y - 60))
        Rectangle { anchors.fill: parent; radius: 16; color: "#99080a10" }
    }
    component Tool: KeyboardAction {
        property string label
        property bool marked: false
        accessibleName: label
        height: 36; width: Math.min(root.width-2*root.inset, toolText.implicitWidth + 22)
        Rectangle {
            anchors.fill: parent; radius: 12
            color: parent.marked ? theme.gold : parent.interactionActive ? theme.glassHi : "#660b0d12"
            border.color: theme.edge
        }
        Text {
            id: toolText
            anchors.centerIn: parent; width: Math.min(implicitWidth,parent.width - 14)
            text: parent.label; elide: Text.ElideRight; font.family: theme.ui; font.pixelSize: 12
            color: parent.marked ? "#191407" : theme.ink
        }
    }
    ListView {
        id: scroll
        objectName: "mangaChapterScroll"
        anchors.fill: parent; clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: root.visible ? root.filtered : []
        currentIndex: -1
        onWidthChanged: if (atYBeginning) Qt.callLater(positionViewAtBeginning)
        onCountChanged: if (root.query || atYBeginning) Qt.callLater(positionViewAtBeginning)
        footer: Item { width: 1; height: 60 }
        header: Column {
            width: scroll.width
            property alias primary: sharedHeader.keyboardPrimary
            MangaSeriesSharedHeader {
                id: sharedHeader
                titleNavigator: root.titleNavigator
                width: parent.width
                chapterCount: root.chapters.length
                volumeCount: root.volumeCount
                primaryLabel: root.continueChapterReady ? root.continueChapterLabel
                    : root.sourceEnabled && root.sorted.length ? qsTr("Read Chapter %1").arg(root.sorted[0].number ?? "1") : ""
                onPrimaryRequested: {
                    if (root.continueChapterReady && root.cinematicMode) root.cinematicRequested(root.continueChapterId, "")
                    else if (root.continueChapterReady) root.continueChapterRequested()
                    else if (root.sorted.length) root.openRow(root.sorted[0])
                }
                tankobanMode: false
                allowTankobanMode: root.allowTankobanMode
                publicationLabel: root.publicationLabel
                seriesTitle: root.seriesTitle
                banner: root.banner
                cover: root.cover
                author: root.author
                status: root.status
                year: root.year
                score: root.score
                synopsis: root.synopsis
                collectionEntry: root.collectionEntry
                chapterLanguages: root.chapterLanguages
                selectedChapterLanguage: root.selectedChapterLanguage
                hasSeriesLanguageOverride: root.hasSeriesLanguageOverride
                downloadedAvailable: root.downloadedAvailable
                seeDownloaded: root.seeDownloaded
                onSeeDownloadedToggled: root.seeDownloadedToggled()
                onChapterDefaultLanguageRequested: root.chapterDefaultLanguageRequested()
                onLanguageSettingsRequested: root.languageSettingsRequested()
                onBackRequested: root.backRequested()
                onMinimizeRequested: root.minimizeRequested()
                onFullscreenRequested: root.fullscreenRequested()
                onCloseRequested: root.closeRequested()
                onTankobanRequested: root.tankobanRequested()
                onChapterLanguageRequested: (code) => root.chapterLanguageRequested(code)
            }


            Column {
                width: Math.max(0,parent.width - 2*root.inset)
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 10
                Flow {
                    width: parent.width; spacing: 8
                    Text {
                        text: qsTr("Chapters") + "  " + root.filtered.length
                        font.family: theme.display; font.pixelSize: root.phoneNarrow ? 20 : 25
                        color: theme.ink; height: 36; verticalAlignment: Text.AlignVCenter
                    }
                    TextField {
                        objectName: "mangaChapterSearch"
                        width: root.phoneNarrow ? 130 : 170; height: 36
                        placeholderText: qsTr("Find chapter"); placeholderTextColor: theme.inkDimmer
                        text: root.query; onTextEdited: root.query = text
                        color: theme.ink; font.family: theme.ui; font.pixelSize: 13; leftPadding: 12
                        background: Rectangle { radius: 12; color: "#660b0d12"; border.color: parent.activeFocus ? theme.gold : theme.edge }
                        onAccepted: if (scroll.count) { scroll.currentIndex = 0; scroll.positionViewAtIndex(0,ListView.Contain); scroll.currentItem?.focusRow() }
                    }
                    ComboBox {
                        id: languageCombo
                        objectName: "mangaLanguageCombo"
                        visible: root.chapterLanguages.length > 0
                        width: 144; height: 36
                        model: [{ "code": "", "label": "Use preferred language" }].concat(root.chapterLanguages)
                        textRole: "label"
                        currentIndex: root.hasSeriesLanguageOverride
                            ? sharedHeader.languageIndex(root.selectedChapterLanguage) + 1 : 0
                        displayText: {
                            var languageIndex = sharedHeader.languageIndex(root.selectedChapterLanguage)
                            var name = languageIndex >= 0 && root.chapterLanguages[languageIndex]
                                ? String(root.chapterLanguages[languageIndex].label || "English") : "Unavailable"
                            return root.hasSeriesLanguageOverride ? name : "Default · " + name
                        }
                        Keys.onPressed: event => {
                            if (root.titleNavigator?.handleTitleChoice(event, languageCombo)) event.accepted = true
                        }
                        onActivated: function(index) {
                            if (index === 0) root.chapterDefaultLanguageRequested()
                            else if (index > 0 && root.chapterLanguages[index - 1])
                                root.chapterLanguageRequested(String(root.chapterLanguages[index - 1].code || ""))
                        }
                        contentItem: Text {
                            leftPadding: 10; rightPadding: 24; verticalAlignment: Text.AlignVCenter
                            text: languageCombo.displayText
                            color: languageCombo.enabled ? theme.ink : theme.inkDimmer
                            font.family: theme.ui; font.pixelSize: 12; elide: Text.ElideRight
                        }
                        indicator: Text {
                            x: languageCombo.width - width - 9; anchors.verticalCenter: parent.verticalCenter
                            text: "⌄"; visible: languageCombo.enabled; color: theme.inkDim
                            font.family: theme.ui; font.pixelSize: 12
                        }
                        background: Rectangle {
                            radius: 7; color: Qt.rgba(1,1,1, languageCombo.enabled ? .045 : .018)
                            border.width: 1; border.color: languageCombo.activeFocus ? theme.gold : Qt.rgba(1,1,1,.07)
                        }
                    }

                    Tool {
                        objectName: "mangaLanguageSettingsShortcut"
                        visible: languageCombo.visible
                        label: qsTr("Language settings")
                        onTriggered: root.languageSettingsRequested()
                    }
                    Tool {
                        objectName: "mangaChapterOrder"
                        label: root.newest ? qsTr("Newest") : qsTr("Oldest")
                        onTriggered: root.newest = !root.newest
                    }
                    Tool {
                        visible: !!root.downloader && root.sourceEnabled && !root.readLive && root.chapters.length > 0
                        label: root.selecting ? qsTr("Cancel") : qsTr("Select")
                        onTriggered: root.selecting ? root.clearSelection() : root.selecting = true
                    }
                    Tool {
                        visible: root.selecting && Object.keys(root.selected).length > 0
                        label: qsTr("Download (%1)").arg(Object.keys(root.selected).length)
                        marked: true; onTriggered: root.batch()
                    }
                    MangaChapterReadMode {
                        visible: root.readModeAvailable && root.chapters.length > 0
                        readLive: root.readLive
                        onModeRequested: live => { root.cinematicPicked = false; root.readModeRequested(live) }
                        cinematicOffered: root.cinematicAvailable
                        cinematic: root.cinematicMode
                        onCinematicModeRequested: { root.readModeRequested(false); root.cinematicPicked = true }
                    }
                    Tool {
                        visible: root.vaultFilesAvailable; label: qsTr("Files")
                        onTriggered: root.vaultFilesRequested()
                    }
                    Tool {
                        visible: root.extensionGateVisible && !root.seeDownloaded
                        label: root.sourcePrompt; onTriggered: root.requestExtensions()
                    }
                    Tool {
                        objectName: "mangaDownloadedSwitchMode"
                        visible: !!root.downloadedSwitchText; label: root.downloadedSwitchText
                        onTriggered: root.tankobanRequested()
                    }
                }
                Text {
                    objectName: "mangaChapterSavedUnavailable"
                    visible: !!root.continueChapterId && !root.continueChapterReady
                    width: parent.width; wrapMode: Text.Wrap; color: theme.inkDim
                    text: qsTr("Saved chapter unavailable on this device · choose a source below")
                }
                Text {
                    width: parent.width; wrapMode: Text.Wrap; color: theme.inkDim
                    visible: !scroll.count || root.loading || !!root.errorText
                    text: root.downloadedEmptyText || (root.loading ? qsTr("Loading chapters…")
                          : root.errorText || (root.query ? qsTr("No matching chapters") : qsTr("No chapters available")))
                }
                Item { width: 1; height: 4 }
            }
        }
        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property real gutter: root.inset + (root.phoneNarrow ? 6 : 16)
            width: scroll.width; height: track.height
            readonly property string chapterId: String(modelData.id || "")
            readonly property string chapterLabel: root.label(modelData)
            property string dlState: "none"
            property int dlDone: 0
            property int dlTotal: 0
            readonly property bool inFlight: dlState === "queued" || dlState === "downloading"
            readonly property bool needsDownload: ["missing","partial","offline"].includes(dlState)
            function focusRow() { track.forceActiveFocus() }
            function refreshStatus() {
                const st = root.downloader?.statusOf(chapterId) || ({})
                dlState = st.state || "none"; dlDone = st.done || 0; dlTotal = st.total || 0
            }
            function download() {
                root.downloader.downloadChapter(chapterId, root.seriesId, root.seriesTitle, chapterLabel)
            }
            Component.onCompleted: refreshStatus()
            Connections {
                target: root.downloader
                ignoreUnknownSignals: true
                function onProgress(id,done,total) {
                    if (String(id) !== row.chapterId) return
                    row.dlState = "downloading"; row.dlDone = done; row.dlTotal = total
                }
                function onFinished(id) { if (String(id) === row.chapterId) row.refreshStatus() }
                function onFailed(id,reason) { if (String(id) === row.chapterId) row.dlState = "error" }
                function onRemoved(id) { if (String(id) === row.chapterId) row.refreshStatus() }
            }
            readonly property bool current: !!chapterId && root.continueChapterId === chapterId
            readonly property string detail: {
                if (chapterId && chapterId === root.pendingReadChapterId) return root.pendingReadChapterError || qsTr("Opening…")
                if (inFlight) return dlTotal ? qsTr("Downloading %1%").arg(Math.round(dlDone*100/dlTotal)) : qsTr("Queued…")
                if (dlState === "error") return qsTr("Download failed · Retry")
                if (needsDownload) return dlState === "offline" ? qsTr("Download drive unavailable") : dlState === "partial" ? qsTr("Download incomplete") : qsTr("Download missing")
                if (current && root.savedPage > 0) return qsTr("Page %1").arg(root.savedPage)
                return modelData.vaultSource ? qsTr("My Source") : dlState === "done" ? qsTr("Downloaded") : ""
            }
            VinylTrackRow {
                id: track
                pageData: null; trackIndex: row.index
                x: row.gutter
                width: row.width - 2 * row.gutter - (trailing.visible || root.selecting ? 44 : 0)
                chapter: ({
                    id: row.chapterId, label: row.chapterLabel, title: root.title(row.modelData),
                    number: row.modelData.number == null ? "" : String(row.modelData.number).padStart(2,"0"),
                    detail: row.detail, current: row.current, fraction: Math.max(0, Math.min(1,root.savedProgress))
                })
                onChapterActivated: root.openRow(row.modelData)
            }
            Tool {
                visible: root.selecting; width: 40
                anchors.right: parent.right; anchors.rightMargin: row.gutter; anchors.verticalCenter: parent.verticalCenter
                marked: !!root.selected[row.chapterId]; label: marked ? "✓" : "+"
                onTriggered: root.openRow(row.modelData)
            }
            Item {
                id: trailing
                visible: !root.selecting && !root.readLive && (root.sourceEnabled || row.dlState === "done")
                anchors.right: parent.right; anchors.rightMargin: row.gutter
                anchors.verticalCenter: parent.verticalCenter
                width: root.phoneNarrow ? 44 : 38
                height: root.phoneNarrow ? 44 : 38
                z: 1
                Rectangle { anchors.fill: parent; radius: 19; color: trailingAction.interactionActive ? theme.glassHi : "transparent" }
                Text {
                    anchors.centerIn: parent
                    text: row.dlState === "done" ? "✓"
                        : row.inFlight ? "✕" : (row.dlState === "error" || row.needsDownload) ? "↻" : "↓"
                    color: row.dlState === "done" ? theme.gold : (trailingAction.interactionActive ? theme.gold : theme.inkDim)
                    font.pixelSize: 16
                }
                KeyboardAction {
                    id: trailingAction
                    objectName: "mangaChapterDownload_" + row.chapterId
                    anchors.fill: parent
                    focusRadius: 19
                    accessibleName: row.dlState === "done" ? qsTr("Remove download of %1").arg(row.chapterLabel)
                        : row.inFlight ? qsTr("Cancel download of %1").arg(row.chapterLabel)
                        : row.needsDownload ? qsTr("Download %1 again").arg(row.chapterLabel)
                        : qsTr("Download %1").arg(row.chapterLabel)
                    ToolTip.text: accessibleName
                    ToolTip.visible: hovered && !pressed && !removalDialog.visible
                    ToolTip.delay: 450
                    onTriggered: {
                        if (!root.downloader) return
                        row.refreshStatus()
                        if (row.dlState === "done") removalDialog.request(row.chapterId, row.chapterLabel, trailingAction)
                        else if (row.inFlight) root.downloader.cancelDownload(row.chapterId)
                        else row.download()
                    }
                }
            }


        }
    }
    HouseScrollBar { flick: scroll }
    Vinyl.VinylWorldButton {
        objectName: "mangaChaptersTop"
        anchors.right: parent.right; anchors.rightMargin: root.inset
        anchors.bottom: parent.bottom; anchors.bottomMargin: 24
        visible: scroll.contentY > 0
        label: qsTr("Top of page")
        symbol: "arrowUp"
        onTriggered: { scroll.cancelFlick(); scroll.positionViewAtBeginning() }
    }
    ScrollGlide { flick: scroll }
    TankobanChapterRemovalDialog { id: removalDialog; downloader: root.downloader }
}
