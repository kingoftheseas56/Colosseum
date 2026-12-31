import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic
import QtQuick.Controls.impl
import QtQuick.Shapes
import "EssentialInstall.js" as EssentialInstall
import "MangaVolumes.js" as Vol
import "vinyl" as Vinyl

Item {
    id: root
    objectName: "mangaChapterSeriesView"
    readonly property bool phoneNarrow: width < 760
    readonly property bool phoneTouchTargets: phoneNarrow && root.Window.window?.["narrowPortrait"] === true

    property Item backdrop
    property string seriesId: ""              // canonical Colosseum identity (mal:N)
    property string sourceSeriesId: ""        // Folio provider identity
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
    property bool readLiveAvailable: false     // Read streams a chapter that is not on this device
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
    readonly property string sourcePrompt: !tankoyomiEntry ? qsTr("Download the Folio extension to read here")
        : !tankoyomiEntry.enabled ? qsTr("Enable Folio to read here")
        : vaultFilesAvailable ? qsTr("Enable Weeb Central in Folio to read here")
        : qsTr("Enable a source in Folio to read here")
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
    signal chapterRequested()
    property int chapterCount: chapters.length
    signal chapterLanguageRequested(string code)
    signal chapterDefaultLanguageRequested()
    signal languageSettingsRequested()
    signal readChapterRequested(string chapterId, string chapterLabel)
    signal continueChapterRequested()
    signal openExtensionsRequested()

    function requestExtensions() {
        // The series listens for registry changes and loads this chapter list once enabled.
        if (!EssentialInstall.request(root, root.Window.window, "colosseum.well.tankoyomi"))
            root.openExtensionsRequested()
    }

    // Comics use this same page: issues in place of chapters, collected editions in place of volumes.
    property bool comic: false
    property bool editionsShown: false
    property bool batchAvailable: true
    property var collectionReference: null
    property real contentBottomInset: 0
    property string setupText: ""              // what is missing before downloads work
    property bool retryAvailable: false
    signal setupRequested()
    signal retryRequested()
    function dismissRemoval() {
        if (!removalDialog.visible) return false
        removalDialog.close()
        return true
    }
    property var titleNavigator: null
    property var chapterTitles: ({})
    property bool cinematicAvailable: false
    signal cinematicRequested(string chapterId, string chapterLabel)
    property var volumeMetadata: ({})          // volume -> title and chapter range
    property var volumeCovers: ({})            // volume -> cover
    property var chapterFacts: ({})            // chapter number -> opening line, picture, wiki page
    property int volumeCount: 0
    property real savedProgress: 0
    property int savedPage: 0
    property bool newest: false
    property bool selecting: false
    property var selected: ({})
    property string query: ""
    readonly property real inset: phoneNarrow ? 14 : theme.margin
    readonly property var keyboardContinue: scroll.headerItem?.primary || null
    readonly property var titleKeyboardSections: [scroll]   // the header is inside it
    // Comics arrive in reading order: an issue #0 can come out years after #1.
    readonly property var sorted: comic ? chapters || [] : (chapters || []).slice().sort((a,b) => Number(a.number) - Number(b.number))
    readonly property var filtered: {
        const needle = query.trim().toLowerCase()
        const list = needle ? sorted.filter(c => /^\d+(?:\.\d+)?$/.test(needle)
            ? String(c.number) === needle : (label(c) + " " + title(c)).toLowerCase().includes(needle)) : sorted.slice()
        return newest ? list.reverse() : list
    }
    readonly property var ranges: Vol.chapterRanges(volumeMetadata, volumeCovers)
    readonly property var layout: Vol.chapterRows(filtered, ranges, volumeCount)
    readonly property var rows: layout.rows
    readonly property var groups: layout.groups
    readonly property string backdropCover: cover || banner
    readonly property string factsCredit: {
        for (const key of Object.keys(chapterFacts || {})) {
            const page = String(chapterFacts[key].sourceUrl || "")
            if (/^https:\/\/[a-z0-9-]+\.fandom\.com\//.test(page)) return page.split("/").slice(0, 3).join("/")
        }
        return ""
    }
    function fact(c) { return (chapterFacts || {})[String(c.number ?? "")] || c }   // comic rows bring their own
    function label(c) { return String(c.name || c.label || (comic ? qsTr("Issue %1") : qsTr("Chapter %1")).arg(c.number ?? "")) }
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
        } else readChapterRequested(String(c.id), label(c))
    }
    function groupPicked(group) { return group.items.length > 0 && group.items.every(c => !!selected[c.id]) }
    function pickGroup(group) {
        const next = Object.assign({}, selected), drop = groupPicked(group)
        for (const c of group.items) {
            if (drop) delete next[c.id]
            else next[c.id] = c
        }
        selected = next
    }
    function clearSelection() { selecting = false; selected = ({}) }
    function downloadAll(list) {
        for (const c of list) {
            const state = downloader.statusOf(String(c.id))?.state
            if (!["done","downloading","queued"].includes(state))
                downloader.downloadChapter(String(c.id), seriesId, seriesTitle, label(c))
        }
    }
    function batch() { downloadAll(Object.values(selected)); clearSelection() }
    onSeriesIdChanged: { removalDialog.close(); clearSelection(); query = ""; scroll.positionViewAtBeginning() }
    onChaptersChanged: clearSelection()
    onVisibleChanged: if (!visible) { removalDialog.close(); clearSelection() }
    Theme { id: theme }
    MouseArea { anchors.fill: parent; visible: root.comic }   // the comic pages have nothing else to stop clicks
    Vinyl.VinylBackdrop { anchors.fill: parent; source: root.backdropCover }
    component Tool: KeyboardAction {
        property string label
        property bool marked: false
        accessibleName: label
        height: 38; width: Math.min(root.width-2*root.inset, toolText.implicitWidth + 22)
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
        model: root.visible ? root.rows : []
        currentIndex: -1
        keyNavigationEnabled: false              // or Down lands on a row's shell, not its button
        onWidthChanged: if (atYBeginning) Qt.callLater(positionViewAtBeginning)
        onCountChanged: if (root.query || atYBeginning) Qt.callLater(positionViewAtBeginning)
        footer: Item {
            width: scroll.width; height: 96 + root.contentBottomInset
            Text {
                objectName: "mangaChapterCredit"
                visible: root.factsCredit.length > 0 && scroll.count > 0
                x: root.inset; y: 22; width: parent.width - 2 * x
                text: qsTr("Chapter pictures and descriptions from %1 · CC BY-SA").arg(root.factsCredit.replace("https://", ""))
                color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 11; elide: Text.ElideRight
                KeyboardAction {
                    anchors.fill: parent; anchors.margins: -5
                    accessibleName: parent.text
                    onTriggered: Qt.openUrlExternally(root.factsCredit)
                }
            }
        }
        header: Column {
            width: scroll.width
            property alias primary: sharedHeader.keyboardPrimary
            MangaSeriesSharedHeader {
                id: sharedHeader
                titleNavigator: root.titleNavigator
                width: parent.width
                chapterCount: root.chapterCount
                volumeCount: root.volumeCount
                primaryLabel: root.continueChapterReady ? root.continueChapterLabel
                    : !root.sourceEnabled || !root.sorted.length || (root.editionsShown && root.allowTankobanMode) ? ""
                    : root.comic ? qsTr("Read %1").arg(root.label(root.sorted[0]))
                    : qsTr("Read Chapter %1").arg(root.sorted[0].number ?? "1")
                onPrimaryRequested: {
                    if (root.continueChapterReady) root.continueChapterRequested()
                    else if (root.sorted.length)
                        root.readChapterRequested(String(root.sorted[0].id), root.label(root.sorted[0]))
                }
                comic: root.comic
                collectionReference: root.collectionReference
                tankobanMode: root.editionsShown
                onChapterRequested: root.chapterRequested()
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
                Item {
                    width: parent.width
                    height: tools.height + (root.phoneNarrow ? 4 : 14)
                    Text {
                        visible: !root.phoneNarrow
                        anchors.verticalCenter: tools.verticalCenter
                        text: root.editionsShown ? qsTr("Collected Editions") : root.comic ? qsTr("Issues") : qsTr("Chapters")
                        font.family: theme.display; font.pixelSize: 26; color: theme.ink
                    }
                    Flow {
                        id: tools
                        y: parent.height - height
                        width: parent.width; spacing: 6
                        layoutDirection: root.phoneNarrow ? Qt.LeftToRight : Qt.RightToLeft
                        Row {
                            id: chapterTools
                            spacing: 6
                            readonly property real actionWidth: [batchAction, languageCombo, orderAction, selectAction]
                                .reduce((total, action) => total + (action.visible ? action.width + spacing : 0), 0)
                            RoundIconButton {
                                id: batchAction
                                objectName: "mangaChapterBatch"
                                visible: root.selecting && Object.keys(root.selected).length > 0
                                label: qsTr("Download selected")
                                iconSource: "../assets/icons/lucide/download.svg"
                                caption: String(Object.keys(root.selected).length)
                                marked: true; onTriggered: root.batch()
                            }
                            TextField {
                                objectName: "mangaChapterSearch"
                                width: root.phoneTouchTargets ? Math.max(0, Math.min(130, tools.width - chapterTools.actionWidth))
                                    : root.phoneNarrow ? 130 : 162
                                height: 38
                                leftPadding: 33; rightPadding: 8
                                placeholderText: Accessible.name; placeholderTextColor: theme.inkDim
                                text: root.query; onTextEdited: root.query = text
                                color: theme.ink; font.family: theme.ui; font.pixelSize: 12; selectByMouse: true
                                Accessible.name: root.editionsShown ? qsTr("Find edition") : root.comic ? qsTr("Find issue") : qsTr("Find chapter")
                                background: Rectangle {
                                    radius: height / 2; color: Qt.rgba(1, 1, 1, .10)
                                    border.color: parent.activeFocus ? theme.gold : theme.edge
                                }
                                Image {
                                    x: 12; anchors.verticalCenter: parent.verticalCenter
                                    width: 14; height: 14; sourceSize: Qt.size(28, 28)
                                    source: "../assets/icons/search.svg"
                                }
                                onAccepted: {
                                    const first = root.rows.findIndex(r => !r.heading)
                                    if (first < 0) return
                                    scroll.currentIndex = first; scroll.positionViewAtIndex(first, ListView.Contain)
                                    scroll.currentItem?.focusRow()
                                }
                            }
                            ComboBox {
                                id: languageCombo
                                objectName: "mangaLanguageCombo"
                                visible: root.chapterLanguages.length > 0
                                width: root.phoneTouchTargets ? 44 : 38; height: width; padding: 0
                                // The settings door is the menu's last line, so arrows and OK reach it too.
                                model: [{ "code": "", "label": qsTr("Use preferred language") }].concat(root.chapterLanguages,
                                        [{ "code": "settings", "label": qsTr("Language settings") }])
                                textRole: "label"
                                readonly property int chosen: root.hasSeriesLanguageOverride
                                    ? sharedHeader.languageIndex(root.selectedChapterLanguage) + 1 : 0
                                currentIndex: chosen
                                displayText: {
                                    var languageIndex = sharedHeader.languageIndex(root.selectedChapterLanguage)
                                    var name = languageIndex >= 0 && root.chapterLanguages[languageIndex]
                                        ? String(root.chapterLanguages[languageIndex].label || "English") : "Unavailable"
                                    return root.hasSeriesLanguageOverride ? name : "Default · " + name
                                }
                                Accessible.name: qsTr("Language: %1").arg(displayText)
                                ToolTip.text: Accessible.name
                                ToolTip.visible: hovered && !popup.visible
                                ToolTip.delay: 450
                                Keys.onPressed: event => {
                                    if (root.titleNavigator?.handleTitleChoice(event, languageCombo)) event.accepted = true
                                }
                                onActivated: function(index) {
                                    if (index === 0) root.chapterDefaultLanguageRequested()
                                    else if (index === count - 1) root.languageSettingsRequested()
                                    else if (index > 0 && root.chapterLanguages[index - 1])
                                        root.chapterLanguageRequested(String(root.chapterLanguages[index - 1].code || ""))
                                    currentIndex = Qt.binding(() => languageCombo.chosen)
                                }
                                contentItem: Item {
                                    IconImage {
                                        anchors.centerIn: parent
                                        width: 17; height: 17; sourceSize: Qt.size(48, 48)
                                        source: "../assets/icons/lucide/languages.svg"; color: theme.ink
                                    }
                                }
                                indicator: null
                                background: Rectangle {
                                    radius: height / 2
                                    color: languageCombo.hovered || languageCombo.popup.visible ? Qt.rgba(1,1,1,.24) : Qt.rgba(1,1,1,.10)
                                    border.color: languageCombo.activeFocus ? theme.gold : theme.edge
                                }
                                delegate: ItemDelegate {
                                    id: choice
                                    required property var modelData
                                    required property int index
                                    readonly property bool settings: index === languageCombo.count - 1
                                    readonly property bool current: index === languageCombo.chosen
                                    width: ListView.view ? ListView.view.width : 200
                                    height: settings ? 47 : 38; topPadding: settings ? 9 : 0; bottomPadding: 0
                                    highlighted: languageCombo.highlightedIndex === index
                                    contentItem: Text {
                                        text: choice.modelData.label; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight
                                        rightPadding: 22
                                        color: choice.current ? theme.gold : theme.ink; font.family: theme.ui; font.pixelSize: 13
                                    }
                                    background: Item {
                                        Rectangle { visible: choice.settings; y: 4; width: parent.width; height: 1; color: Qt.rgba(1,1,1,.12) }
                                        Rectangle {
                                            anchors.fill: parent; anchors.topMargin: choice.settings ? 9 : 0
                                            radius: 8; color: choice.highlighted || choice.hovered ? Qt.rgba(1,1,1,.11) : "transparent"
                                        }
                                        MediaControlIcon {
                                            visible: choice.current; symbol: "check"; color: theme.gold; width: 16; height: 16
                                            anchors.right: parent.right; anchors.rightMargin: 10; anchors.verticalCenter: parent.verticalCenter
                                        }
                                    }
                                }
                                popup: Popup {
                                    x: root.phoneNarrow ? Math.min(0, root.width - languageCombo.mapToItem(root, 0, 0).x - width - 8)
                                                        : languageCombo.width - width
                                    y: languageCombo.height + 8
                                    width: 220; padding: 6
                                    implicitHeight: Math.min(contentItem.implicitHeight + 12, 340)
                                    contentItem: ListView {
                                        clip: true; implicitHeight: contentHeight
                                        model: languageCombo.popup.visible ? languageCombo.delegateModel : null
                                        currentIndex: languageCombo.highlightedIndex
                                    }
                                    background: Rectangle { radius: 12; color: "#f517181e"; border.color: theme.edge }
                                }
                            }
                            RoundIconButton {
                                id: orderAction
                                objectName: "mangaChapterOrder"
                                label: root.newest ? qsTr("Newest first") : qsTr("Oldest first")
                                symbol: "arrowDown"; symbolRotation: root.newest ? 180 : 0
                                onTriggered: root.newest = !root.newest
                            }
                            RoundIconButton {
                                id: selectAction
                                objectName: "mangaChapterSelect"
                                visible: root.batchAvailable && !!root.downloader && root.sourceEnabled && root.chapters.length > 0
                                label: root.selecting ? qsTr("Stop selecting") : root.comic ? qsTr("Select issues") : qsTr("Select chapters")
                                symbol: "check"; marked: root.selecting
                                onTriggered: root.selecting ? root.clearSelection() : root.selecting = true
                            }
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
                            objectName: "comicSourceExtensionsAction"
                            visible: !!root.setupText; label: root.setupText
                            onTriggered: root.setupRequested()
                        }
                        Tool {
                            visible: root.retryAvailable; label: qsTr("Retry")
                            onTriggered: root.retryRequested()
                        }
                        Tool {
                            objectName: "mangaDownloadedSwitchMode"
                            visible: !!root.downloadedSwitchText; label: root.downloadedSwitchText
                            onTriggered: root.tankobanRequested()
                        }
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
                    text: root.downloadedEmptyText || (root.loading ? root.comic ? qsTr("Loading issues…") : qsTr("Loading chapters…")
                          : root.errorText || (root.query ? qsTr("Nothing matches") : root.editionsShown ? qsTr("No collected editions listed")
                             : root.comic ? qsTr("No issues listed") : qsTr("No chapters available")))
                }
                Item { width: 1; height: 4 }
            }
        }
        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property bool heading: modelData.heading
            // A row on its way out can outlive the list it came from by a moment.
            readonly property var group: root.groups[modelData.group] || ({ key: "", range: null, fresh: false, items: [] })
            readonly property var chapter: modelData.chapter || ({})
            readonly property var fact: heading ? ({}) : root.fact(chapter)
            readonly property string groupCover: String(group.range?.cover || "")
            readonly property bool ownWash: root.comic && !!fact.image
            readonly property string washArt: ownWash ? fact.image : groupCover || root.backdropCover
            readonly property real side: root.phoneNarrow ? 14 : 36
            readonly property int barHeight: root.phoneNarrow ? 160 : 134
            readonly property bool last: modelData.position === group.items.length - 1
            width: scroll.width
            height: heading ? headingLoader.height : barHeight
            readonly property string chapterId: String(chapter.id || "")
            readonly property string chapterLabel: heading ? "" : root.label(chapter)
            readonly property string chapterTitle: heading ? "" : root.title(chapter)
            readonly property bool named: chapterTitle !== chapterLabel
            property string dlState: "none"
            property real dlDone: 0                 // comics count bytes, past what an int holds
            property real dlTotal: 0
            readonly property bool inFlight: dlState === "queued" || dlState === "downloading"
            readonly property bool needsDownload: ["missing","partial","offline"].includes(dlState)
            readonly property bool onDevice: dlState === "done"
            readonly property bool reachable: onDevice || root.sourceEnabled
            function focusRow() { track.forceActiveFocus() }
            function refreshStatus() {
                if (heading) return
                const st = root.downloader?.statusOf(chapterId) || ({})
                dlState = st.state || "none"; dlDone = st.done || 0; dlTotal = st.total || 0
            }
            function download() {
                root.downloader.downloadChapter(chapterId, root.seriesId, root.seriesTitle, chapterLabel)
            }
            Component.onCompleted: refreshStatus()
            Connections {
                target: row.heading ? null : root.downloader
                ignoreUnknownSignals: true
                function onProgress(id,done,total) {
                    if (String(id) !== row.chapterId) return
                    row.dlState = "downloading"; row.dlDone = done; row.dlTotal = total
                }
                function onFinished(id) { if (String(id) === row.chapterId) row.refreshStatus() }
                function onFailed(id,reason) { if (String(id) === row.chapterId) row.dlState = "error" }
                function onRemoved(id) { if (String(id) === row.chapterId) row.refreshStatus() }
                function onThumbReady(id,url) { if (String(id) === row.chapterId) page.firstPage = String(url || "") }
            }
            readonly property bool current: !!chapterId && root.continueChapterId === chapterId
            readonly property string detail: {
                if (chapterId && chapterId === root.pendingReadChapterId) return root.pendingReadChapterError || qsTr("Opening…")
                if (inFlight) return dlTotal ? qsTr("Downloading %1%").arg(Math.round(dlDone*100/dlTotal)) : qsTr("Queued…")
                if (dlState === "error") return qsTr("Download failed · Retry")
                if (needsDownload) return dlState === "offline" ? qsTr("Download drive unavailable") : dlState === "partial" ? qsTr("Download incomplete") : qsTr("Download missing")
                if (current && root.savedPage > 0) return qsTr("Page %1").arg(root.savedPage)
                return chapter.vaultSource ? qsTr("My Source") : String(chapter.meta || "")
            }

            Loader {
                id: headingLoader
                active: row.heading; x: root.inset; width: parent.width - 2 * x
                sourceComponent: Item {
                    objectName: "mangaChapterVolume_" + (row.group.range?.token ?? row.group.key)
                    readonly property var volume: row.group.range
                    height: volumeCover.visible ? (root.phoneNarrow ? 146 : 180) : row.group.name ? 104 : 128
                    Image {
                        id: volumeCover
                        visible: row.groupCover.length > 0 && status !== Image.Error
                        x: row.side; anchors.bottom: parent.bottom; anchors.bottomMargin: 20
                        width: root.phoneNarrow ? 64 : 80; height: Math.round(width * 1.575)
                        source: row.groupCover; sourceSize: Qt.size(206, 309)
                        asynchronous: true; fillMode: Image.PreserveAspectFit
                    }
                    Column {
                        anchors.left: parent.left
                        anchors.leftMargin: volumeCover.visible ? volumeCover.x + volumeCover.width + (root.phoneNarrow ? 16 : 32) : row.side
                        anchors.right: volumeActions.left; anchors.rightMargin: 24
                        anchors.bottom: parent.bottom; anchors.bottomMargin: 20
                        spacing: 6
                        Text {
                            width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText
                            text: {
                                if (row.group.name) return String(row.group.items.length)
                                if (!volume) return row.group.fresh ? qsTr("Not in a volume yet") : qsTr("Volume not known")
                                const span = qsTr("Ch. %1").arg(volume.start === volume.end ? volume.start : volume.start + "–" + volume.end)
                                return volume.title ? qsTr("Volume %1").arg(volume.token) + "  ·  " + span : span
                            }
                            color: "#ffe09b"; font.family: theme.ui; font.pixelSize: 13; font.weight: Font.Bold
                        }
                        Text {
                            width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                            text: volume ? volume.title || qsTr("Volume %1").arg(volume.token)
                                : row.group.name ? row.group.name : row.group.fresh ? qsTr("New chapters") : qsTr("Other chapters")
                            textFormat: Text.PlainText
                            color: theme.ink; font.family: theme.display; font.pixelSize: root.phoneNarrow ? 22 : 32
                        }
                    }
                    Row {
                        id: volumeActions
                        anchors.right: parent.right; anchors.rightMargin: row.side
                        anchors.bottom: parent.bottom; anchors.bottomMargin: 20
                        RoundIconButton {
                            objectName: "mangaVolumeChaptersDownload_" + (volume?.token ?? row.group.key)
                            visible: root.batchAvailable && !root.selecting && !!root.downloader && root.sourceEnabled
                            implicitHeight: 42; rest: "#8013141a"
                            label: qsTr("Download these chapters")
                            iconSource: "../assets/icons/lucide/download.svg"
                            onTriggered: root.downloadAll(row.group.items)
                        }
                        RoundIconButton {
                            objectName: "mangaVolumeChaptersSelect_" + (volume?.token ?? row.group.key)
                            visible: root.selecting
                            implicitHeight: 42; rest: "#8013141a"
                            marked: root.groupPicked(row.group)
                            label: qsTr("Select these chapters")
                            symbol: "check"; ink: marked ? theme.ink : Qt.rgba(1,1,1,.3)
                            onTriggered: root.pickGroup(row.group)
                        }
                    }
                }
            }

            Item {
                id: bar
                visible: !row.heading
                x: root.inset; width: parent.width - 2 * x; height: parent.height
                Rectangle { anchors.fill: parent; color: "#1b1b20" }
                MangaCoverWash {
                    anchors.fill: parent
                    cover: row.heading ? "" : row.washArt
                    spanHeight: (row.ownWash ? 6 : row.group.items.length) * row.barHeight   // a cover squeezed into one bar streaks
                    spanOffset: row.ownWash ? 2 * row.barHeight : Math.max(0, row.modelData.position) * row.barHeight
                }
                Rectangle {
                    anchors.fill: parent
                    visible: barHover.hovered || track.activeFocus
                    color: Qt.rgba(1, 1, 1, .055)
                }
                Rectangle { visible: !row.last; anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Qt.rgba(1,1,1,.12) }
                HoverHandler { id: barHover }

                KeyboardAction {
                    id: track
                    objectName: "mangaChapterRow_" + row.chapterId
                    anchors.left: parent.left; anchors.top: parent.top
                    anchors.right: root.phoneNarrow ? parent.right : buttons.left
                    height: root.phoneNarrow ? parent.height - 56 : parent.height
                    focusRadius: 4; focusInset: -4
                    accessibleName: row.named ? row.chapterLabel + ", " + row.chapterTitle : row.chapterLabel
                    accessibleDescription: row.detail
                    onTriggered: root.openRow(row.chapter)
                }
                Rectangle {
                    id: page
                    // The wiki's own picture, else the chapter's first page once the row settles on screen.
                    property string firstPage: ""
                    property string refused: ""         // a wiki picture that would not load
                    readonly property string wiki: String(row.fact.image || "")
                    readonly property string picture: wiki && wiki !== refused ? wiki : firstPage
                    x: row.side; y: root.phoneNarrow ? 14 : 13
                    width: root.phoneNarrow ? 56 : 72; height: Math.round(width * 1.5)
                    radius: 4; clip: true; color: "#4b333239"
                    Image {
                        anchors.fill: parent; source: row.heading ? "" : row.washArt
                        sourceSize: Qt.size(12, 18); fillMode: Image.PreserveAspectCrop; asynchronous: true
                    }
                    Image {
                        id: picture
                        objectName: "mangaChapterPicture"
                        anchors.fill: parent; source: page.picture
                        sourceSize: Qt.size(216, 0); asynchronous: true; fillMode: Image.PreserveAspectFit
                        onStatusChanged: if (status === Image.Error && page.picture === page.wiki) page.refused = page.wiki
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 400 } }
                    }
                    Timer {
                        interval: 500
                        running: !row.heading && row.reachable && !!root.downloader && !page.firstPage
                            && (!page.wiki || page.wiki === page.refused)
                        onTriggered: if (root.downloader.fetchThumb)
                            root.downloader.fetchThumb(root.sourceSeriesId || root.seriesId, row.chapterId)
                    }
                }
                Column {
                    anchors.left: page.right; anchors.leftMargin: root.phoneNarrow ? 16 : 40
                    anchors.right: root.phoneNarrow ? parent.right : buttons.left
                    anchors.rightMargin: root.phoneNarrow ? row.side : 28
                    y: root.phoneNarrow ? 14 : Math.round((parent.height - height) / 2)
                    spacing: 5
                    Text {
                        visible: text.length > 0
                        width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText
                        text: [row.named ? row.chapterLabel : "", row.detail].filter(Boolean).join("  ·  ")
                        color: "#ffe09b"; font.family: theme.ui; font.pixelSize: 13; font.weight: Font.Bold
                    }
                    Text {
                        width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText
                        text: row.chapterTitle
                        color: theme.ink; font.family: theme.display; font.pixelSize: root.phoneNarrow ? 18 : 22
                    }
                    Text {
                        objectName: "mangaChapterOpening"
                        visible: text.length > 0
                        width: Math.min(690, parent.width)
                        text: root.selectedChapterLanguage === "en" ? String(row.fact.opening || "") : ""
                        textFormat: Text.PlainText; wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                        lineHeight: 1.1; color: theme.inkDim; font.family: theme.ui; font.pixelSize: 13
                    }
                    Item {
                        visible: row.current && root.savedProgress > 0
                        width: root.phoneNarrow ? 96 : 124; height: 7
                        Rectangle {
                            y: 4; width: parent.width; height: 3; radius: 1.5; color: "#55dddddd"
                            Rectangle {
                                width: parent.width * Math.max(0, Math.min(1, root.savedProgress)); height: 3; radius: 1.5
                                color: theme.gold
                            }
                        }
                    }
                }
                Row {
                    id: buttons
                    readonly property int actionSize: root.phoneTouchTargets ? 44 : 42
                    anchors.right: parent.right; anchors.rightMargin: row.side
                    y: root.phoneNarrow ? parent.height - height - 12 : Math.round((parent.height - height) / 2)
                    spacing: 8
                    RoundIconButton {
                        objectName: "mangaChapterPick_" + row.chapterId
                        visible: root.selecting
                        implicitHeight: 42; rest: "#8013141a"
                        marked: !!root.selected[row.chapterId]
                        label: qsTr("Select %1").arg(row.chapterLabel)
                        symbol: "check"; ink: Qt.rgba(1,1,1,.3)
                        onTriggered: root.openRow(row.chapter)
                    }
                    RoundIconButton {
                        objectName: "mangaChapterRead_" + row.chapterId
                        visible: !root.selecting
                        implicitHeight: buttons.actionSize; iconSize: 19; rest: "#8013141a"
                        marked: row.current && root.continueChapterReady
                        label: marked ? qsTr("Continue") : !row.onDevice && root.readLiveAvailable && !row.chapter.vaultSource
                            ? qsTr("Read Live") : qsTr("Read")
                        iconSource: "../assets/icons/comic-book.svg"
                        onTriggered: marked ? root.continueChapterRequested() : root.openRow(row.chapter)
                    }
                    RoundIconButton {
                        id: downloadAction
                        objectName: "mangaChapterDownload_" + row.chapterId
                        visible: !root.selecting && row.reachable && !!root.downloader
                        implicitHeight: buttons.actionSize; iconSize: 19; rest: "#8013141a"
                        label: row.onDevice ? qsTr("Remove download of %1").arg(row.chapterLabel)
                            : row.inFlight ? qsTr("Cancel download of %1").arg(row.chapterLabel)
                            : row.needsDownload ? qsTr("Download %1 again").arg(row.chapterLabel)
                            : qsTr("Download %1").arg(row.chapterLabel)
                        tipAllowed: !removalDialog.visible
                        symbol: row.onDevice ? "check" : row.inFlight ? "cancel"
                            : row.dlState === "error" || row.needsDownload ? "retry" : ""
                        iconSource: "../assets/icons/lucide/download.svg"
                        ink: row.onDevice ? theme.gold : theme.ink
                        onTriggered: {
                            row.refreshStatus()
                            if (row.onDevice) removalDialog.request(row.chapterId, row.chapterLabel, downloadAction)
                            else if (row.inFlight) root.downloader.cancelDownload(row.chapterId)
                            else row.download()
                        }
                        Shape {
                            anchors.fill: parent; visible: row.inFlight
                            preferredRendererType: Shape.CurveRenderer
                            ShapePath {
                                strokeColor: theme.gold; strokeWidth: 2; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                PathAngleArc {
                                    centerX: downloadAction.width / 2; centerY: downloadAction.height / 2
                                    radiusX: centerX - 1; radiusY: centerY - 1; startAngle: -90
                                    sweepAngle: 360 * Math.max(.03, row.dlTotal ? row.dlDone / row.dlTotal : 0)
                                }
                            }
                        }
                    }
                    RoundIconButton {
                        objectName: "mangaChapterCinematic_" + row.chapterId
                        visible: !root.selecting && root.cinematicAvailable && row.reachable
                        implicitHeight: buttons.actionSize; iconSize: 19; rest: "#8013141a"
                        label: qsTr("Cinematic Reading")
                        iconSource: "../assets/icons/cinematic-reading.svg"
                        onTriggered: root.cinematicRequested(row.chapterId, row.chapterLabel)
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
