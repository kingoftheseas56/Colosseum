pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

FocusScope {
    id: page
    objectName: "vaultFolderImport"
    required property var adapter
    required property string folder
    property string displayPath: ""
    property string volume: ""
    property string outcome: ""
    property bool rescan: false
    property var titleScans: ({})
    property var titles: []
    property bool loadingTitles: true
    property var selectedTitle: null
    property var localFiles: []
    readonly property var library: adapter.library
    readonly property var source: (adapter.roots || []).find(row => row.path === folder) || ({})
    readonly property bool scanning: !!library?.scanning && library.scanningRoot === folder
    readonly property bool cataloguePending: titles.some(title => title.waitingForCatalogue)
    readonly property bool discovering: scanning && library.scanPhase === "discovering"
    readonly property var rows: {
        const visibleKeys = new Set(titles.map(title => title.key))
        const prefix = folder.endsWith("/") ? folder : folder + "/"
        const pending = Object.keys(titleScans).filter(key => !visibleKeys.has(key)
            && (key === folder || key.startsWith(prefix)))
        return titles.concat(pending.map(key => ({key: key, title: key.split("/").pop(), provisional: true})))
    }
    readonly property string heading: selectedTitle ? qsTr("Files kept local")
        : outcome === "failed" ? qsTr("Indexing could not finish")
        : outcome === "cancelled" ? qsTr("Indexing stopped")
        : loadingTitles || scanning || cataloguePending ? qsTr("Indexing") : rescan ? qsTr("Folder indexed") : qsTr("Folder added")
    readonly property string sourceLabel: volume || source.name || folder
    readonly property int fileCount: Number(source.fileCount ?? titles.reduce((count, title) => count + title.count, 0))
    signal titleRequested(var title)
    signal fileRequested(string path)
    signal sourcesRequested()
    signal retryRequested()

    Theme { id: theme }
    component ImportButton: VaultLibraryButton { matte: true }

    function queueRefresh() {
        if (!refresh.running) refresh.start()
    }
    function showLocal(title) {
        selectedTitle = title
        localFiles = adapter.call("folderImportLocalFiles", [folder, title.key], [])
        list.positionViewAtBeginning()
        backButton.forceActiveFocus(Qt.OtherFocusReason)
    }
    function handleBack() {
        if (!selectedTitle) return false
        selectedTitle = null
        localFiles = []
        list.positionViewAtBeginning()
        sourcesButton.forceActiveFocus(Qt.OtherFocusReason)
        return true
    }
    function mediaType(title) {
        if (title.kind === "video") return title.show ? qsTr("Show") : qsTr("Film")
        if (title.kind === "book") return qsTr("Book")
        if (title.kind === "comic") return qsTr("Manga")
        if (title.kind === "audio") return title.audiobook ? qsTr("Audiobook") : qsTr("Music")
        return ""
    }

    onFolderChanged: {
        loadingTitles = true
        titles = []
        selectedTitle = null
        localFiles = []
        queueRefresh()
    }
    onScanningChanged: queueRefresh()
    Component.onCompleted: queueRefresh()
    Connections {
        target: page.library
        ignoreUnknownSignals: true
        function onChanged() { page.queueRefresh() }
    }
    Timer {
        id: refresh
        interval: page.loadingTitles ? 1 : 350
        onTriggered: {
            page.titles = page.adapter.call("folderImportTitles", [page.folder], [])
            page.loadingTitles = false
            if (page.selectedTitle)
                page.localFiles = page.adapter.call("folderImportLocalFiles", [page.folder, page.selectedTitle.key], [])
        }
    }
    Keys.onEscapePressed: event => { event.accepted = page.handleBack() }

    Rectangle {
        anchors.fill: parent
        radius: theme.vaultRadius
        color: theme.vaultImportBase
        border.color: theme.vaultImportEdge
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: page.width < 530 ? 12 : 23
        spacing: 12
        RowLayout {
            Layout.fillWidth: true
            ImportButton {
                id: backButton
                objectName: "vaultImportBackToResults"
                visible: !!page.selectedTitle
                text: qsTr("Back")
                onClicked: page.handleBack()
            }
            Text {
                objectName: "vaultImportHeading"
                Layout.fillWidth: true
                text: page.heading
                font.family: theme.display
                font.pixelSize: page.width < 530 ? theme.vaultSectionTitle : theme.vaultPageTitle
                color: theme.ink
                wrapMode: Text.Wrap
            }
            VaultLibraryButton {
                id: sourcesButton
                objectName: "vaultImportSources"
                text: qsTr("Sources")
                coolPalette: true
                centerContent: true
                implicitWidth: implicitContentWidth + 20
                implicitHeight: Qt.platform.os === "android" ? 44 : 30
                onClicked: page.sourcesRequested()
            }
        }
        Text {
            Layout.fillWidth: true
            text: page.selectedTitle ? page.selectedTitle.title
                : page.discovering ? qsTr("Finding supported files · %Ln found so far", "", page.library.scanDone)
                : page.source.offline === true ? qsTr("Drive not connected · %1").arg(page.sourceLabel)
                : page.scanning && page.fileCount === 0 ? qsTr("Indexing files on %1").arg(page.sourceLabel)
                : qsTr("%Ln supported files", "", page.fileCount) + " · " + page.sourceLabel
            textFormat: Text.PlainText
            font.family: theme.ui
            font.pixelSize: theme.vaultBody
            color: theme.vaultImportMuted
            wrapMode: Text.Wrap
        }
        Text {
            Layout.fillWidth: true
            text: page.discovering && page.library?.scanFolder ? page.library.scanFolder : page.displayPath || page.folder
            textFormat: Text.PlainText
            elide: Text.ElideMiddle
            font.family: theme.ui
            font.pixelSize: theme.vaultCaption
            color: theme.vaultImportMuted
            Accessible.description: text
        }
        ImportButton {
            objectName: "vaultImportRetry"
            visible: page.outcome.length > 0 && !page.scanning && page.source.offline !== true
            text: qsTr("Rescan")
            onClicked: page.retryRequested()
        }
        Text {
            Layout.fillWidth: true
            visible: !page.loadingTitles && !page.scanning && !page.selectedTitle && !page.rows.length && !page.outcome && !page.fileCount
            text: page.source.offline === true ? qsTr("Reconnect the drive to access this folder.")
                : qsTr("Vault found no supported files in this folder.")
            font.family: theme.ui
            font.pixelSize: theme.vaultBody
            color: theme.vaultImportMuted
            wrapMode: Text.Wrap
        }
        ListView {
            id: list
            objectName: "vaultImportTitles"
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 8
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: page.selectedTitle ? page.localFiles : page.rows
            ScrollBar.vertical: HouseScrollBar { flick: list }
            delegate: Rectangle {
                id: card
                required property var modelData
                required property int index
                readonly property var scan: page.selectedTitle ? null : page.titleScans[modelData.key]
                readonly property bool pendingCatalogue: !!modelData.waitingForCatalogue
                readonly property int total: Number(scan?.total) || 0
                readonly property int done: Number(scan?.done) || 0
                readonly property bool indexed: !scan && !pendingCatalogue && !modelData.provisional
                readonly property bool canShowLocal: !page.selectedTitle && indexed && modelData.local > 0
                    && (modelData.show || !modelData.identityId && modelData.kind === "video")
                readonly property bool canOpenTitle: !page.selectedTitle && indexed && !modelData.away
                    && (modelData.theatreReady || modelData.kind !== "video")
                width: Math.max(0, list.width - 10)
                height: details.implicitHeight + 24
                radius: theme.vaultControlRadius
                border.color: theme.vaultImportEdge
                color: theme.vaultImportPanel
                ColumnLayout {
                    id: details
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 7
                    Text {
                        objectName: "vaultImportTitle_" + card.index
                        Layout.fillWidth: true
                        text: card.modelData.name || card.modelData.title
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        font.family: theme.ui
                        font.pixelSize: theme.vaultBody
                        font.weight: Font.DemiBold
                        color: theme.ink
                    }
                    Text {
                        objectName: "vaultImportTitleStatus_" + card.index
                        Layout.fillWidth: true
                        text: {
                            if (page.selectedTitle) return card.modelData.error || card.modelData.path
                            if (card.pendingCatalogue) return qsTr("Loading the Theatre catalogue")
                            if (card.scan?.matching) return qsTr("Matching series")
                            if (card.scan?.finishing) return qsTr("Finishing indexing")
                            if (card.scan || card.modelData.provisional) {
                                if (!card.total) return qsTr("Finding files")
                                const status = qsTr("%L1 of %L2 files indexed · %L3%")
                                    .arg(card.done).arg(card.total).arg(Math.min(100, Math.floor(100 * card.done / card.total)))
                                const seconds = Number(card.scan?.seconds) || 0
                                return seconds > 0 ? status + " · " + (seconds < 60
                                    ? (seconds === 1 ? qsTr("About 1 second left") : qsTr("About %Ln seconds left", "", seconds))
                                    : (seconds === 60 ? qsTr("About 1 minute left")
                                        : qsTr("About %Ln minutes left", "", Math.ceil(seconds / 60)))) : status
                            }
                            if (card.modelData.show && card.modelData.theatreReady) {
                                const linked = card.modelData.linked === 1 ? qsTr("1 episode linked")
                                    : qsTr("%Ln episodes linked", "", card.modelData.linked)
                                const local = card.modelData.local === 1 ? qsTr("1 file kept local")
                                    : qsTr("%Ln files kept local", "", card.modelData.local)
                                return card.modelData.local > 0 ? linked + " · "
                                    + local : linked
                            }
                            const count = card.modelData.count === 1 ? qsTr("1 local file")
                                : qsTr("%Ln local files", "", card.modelData.count)
                            return [page.mediaType(card.modelData), count,
                                card.modelData.away ? qsTr("Drive not connected")
                                  : card.canShowLocal ? qsTr("No confirmed catalogue match")
                                  : card.canOpenTitle ? qsTr("Ready") : ""].filter(Boolean).join(" · ")
                        }
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: card.canOpenTitle ? theme.vaultImportReady : theme.vaultImportMuted
                        font.family: theme.ui
                        font.pixelSize: theme.vaultCaption
                    }
                    VaultScanProgress {
                        Layout.fillWidth: true
                        visible: !page.selectedTitle && (!!card.scan || card.pendingCatalogue)
                        accent: theme.vaultImportBrass
                        indeterminate: card.total <= 0 || card.pendingCatalogue || !!card.scan?.finishing
                        to: Math.max(1, card.total)
                        value: card.done
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 7
                        visible: card.canOpenTitle || card.canShowLocal || !!page.selectedTitle
                        ImportButton {
                            objectName: "vaultOpenImportedTitle_" + card.index
                            visible: card.canOpenTitle
                            primary: true
                            text: card.modelData.theatreReady ? qsTr("Open in Theatre") : qsTr("Open title")
                            onClicked: page.titleRequested(card.modelData)
                        }
                        ImportButton {
                            objectName: "vaultReviewImportLocal_" + card.index
                            visible: card.canShowLocal
                            text: qsTr("Review local files (%L1)").arg(card.modelData.local)
                            onClicked: page.showLocal(card.modelData)
                        }
                        ImportButton {
                            objectName: "vaultOpenImportedFile_" + card.index
                            visible: !!page.selectedTitle
                            enabled: !card.modelData.away && !card.modelData.error
                            text: qsTr("Open file")
                            onClicked: page.fileRequested(card.modelData.path)
                        }
                    }
                }
            }
        }
    }
}
