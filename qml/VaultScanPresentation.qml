pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

FocusScope {
    id: page
    objectName: "vaultScanPresentation"
    required property var adapter
    required property var scan
    property string sourceLabel: ""
    property string displayPath: ""
    property real dockInset: 0
    property bool reducedMotion: false
    signal leaveRequested()

    readonly property var library: adapter.library
    readonly property var activity: scan?.title || ({})
    readonly property string titleKey: activity.key || ""
    readonly property string recentKey: scan?.recentKey === titleKey ? "" : scan?.recentKey || ""
    readonly property var titleProgress: library?.titleScanProgress?.[titleKey] || ({})
    readonly property string showPhase: scan?.showPhase || ""
    readonly property bool matching: !!titleProgress.matching || scan?.catalogue === true
    readonly property bool finished: scan?.finished === true
    readonly property bool compact: width < 620
    readonly property bool stacked: compact && height >= 500
    readonly property int total: showPhase ? Number(scan.fileTotal) || 0 : Number(titleProgress.total) || 0
    readonly property int done: showPhase ? Number(scan.fileDone) || 0 : Number(titleProgress.done) || 0
    readonly property bool determinate: total > 0 && !matching && !finished && done < total
    readonly property string phase: showPhase === "identify" ? qsTr("Identifying show")
        : showPhase === "poster" ? qsTr("Show identified")
        : showPhase === "catalogue" ? qsTr("Loading the Theatre catalogue")
        : showPhase === "files" ? (total ? qsTr("Checking local episodes") : qsTr("Reading local files"))
        : scan?.catalogue ? qsTr("Loading the Theatre catalogue")
        : titleProgress.matching ? qsTr("Identifying manga series")
        : finished ? qsTr("Indexing complete")
        : library?.scanPhase === "privacy" ? qsTr("Preparing folder selection")
        : library?.scanPhase === "discovering" ? qsTr("Reading folders")
        : total > 0 && done >= total ? qsTr("Saving to Vault")
        : qsTr("Indexing files")
    readonly property string detail: showPhase ? (scan.file || displayPath || sourceLabel) : finished ? resultText(titleFacts)
        : matching ? (displayPath || sourceLabel)
        : activity.file || (library?.scanningRoot === scan?.root ? library?.scanFolder : "") || displayPath
    readonly property var titleFacts: showPhase ? {title: activity.title, cover: scan.showCover, kind: "video", show: true} : localFacts
    property var localFacts: ({})
    property var recentFacts: ({})
    Theme { id: theme }

    function takeFocus() { leave.forceActiveFocus(Qt.OtherFocusReason) }
    function refreshTitle() {
        if (showPhase) return
        localFacts = titleKey ? adapter.call("folderScanTitle", [titleKey, true], {}) : {}
    }
    function mediaLabel() {
        switch (titleFacts.kind || activity.kind) {
        case "video": return titleFacts.show ? qsTr("TV series") : titleFacts.theatreReady ? qsTr("Film") : qsTr("Video")
        case "comic": return qsTr("Manga")
        case "book": return qsTr("Book")
        case "audio": return titleFacts.audiobook ? qsTr("Audiobook") : qsTr("Audio")
        default: return ""
        }
    }
    function resultText(facts) {
        if (!facts.count) return ""
        if (facts.show && facts.theatreReady) {
            const linked = facts.linked === 1 ? qsTr("1 episode linked") : qsTr("%Ln episodes linked", "", facts.linked)
            const local = facts.local === 1 ? qsTr("1 file kept local") : qsTr("%Ln files kept local", "", facts.local)
            return facts.local > 0 ? qsTr("%1 · %2").arg(linked).arg(local) : linked
        }
        if (facts.theatreReady) return qsTr("Linked to Theatre")
        if (!facts.identityId)
            return facts.count === 1 ? qsTr("1 file kept local") : qsTr("%Ln files kept local", "", facts.count)
        return facts.count === 1 ? qsTr("1 file indexed") : qsTr("%Ln files indexed", "", facts.count)
    }
    function progressText() {
        if (!titleKey && library?.scanningRoot === scan?.root && library?.scanPhase === "discovering"
                && library.scanDone > 0)
            return library.scanDone === 1 ? qsTr("1 file found") : qsTr("%Ln files found", "", library.scanDone)
        if (!determinate)
            return !matching && !finished && done > 0
                ? (done === 1 ? qsTr("1 file indexed") : qsTr("%Ln files indexed", "", done)) : ""
        const count = qsTr("%L1 of %L2 files · %L3%").arg(done).arg(total).arg(Math.floor(100 * done / total))
        const seconds = showPhase ? 0 : Number(titleProgress.seconds) || 0
        if (!seconds) return count
        const minutes = Math.ceil(seconds / 60)
        const remaining = seconds === 1 ? qsTr("About 1 second left for this title")
            : seconds < 60 ? qsTr("About %Ln seconds left for this title", "", seconds)
            : minutes === 1 ? qsTr("About 1 minute left for this title")
            : qsTr("About %Ln minutes left for this title", "", minutes)
        return qsTr("%1 · %2").arg(count).arg(remaining)
    }

    onShowPhaseChanged: if (!showPhase) refreshTitle()
    onTitleKeyChanged: refreshTitle()
    onFinishedChanged: if (finished) refreshTitle()
    onRecentKeyChanged: recentFacts = recentKey ? adapter.call("folderScanTitle", [recentKey, false], {}) : {}
    Component.onCompleted: {
        refreshTitle()
        takeFocus()
    }
    Connections {
        target: page.library
        ignoreUnknownSignals: true
        function onChanged() { if (page.visible && !page.finished && !refresh.running) refresh.start() }
        function onBrowseArtworkReady(key, coverUrl) {
            if (!page.showPhase && key === page.titleKey) page.localFacts = Object.assign({}, page.localFacts, {cover: coverUrl})
        }
    }
    Timer { id: refresh; interval: 220; onTriggered: page.refreshTitle() }

    Rectangle { anchors.fill: parent; color: theme.vaultImportBase }
    Image {
        anchors.fill: parent
        source: "../assets/wallpaper/colosseum-tide.jpg"
        sourceSize: Qt.size(1280, 800)
        asynchronous: true
        fillMode: Image.PreserveAspectCrop
        opacity: page.titleKey ? 0.13 : 0.27
        Accessible.ignored: true
    }
    Image {
        anchors.fill: parent
        source: page.titleFacts.backdrop || ""
        asynchronous: true
        sourceSize.width: 1440
        fillMode: Image.PreserveAspectCrop
        opacity: status === Image.Ready ? 0.68 : 0
        Behavior on opacity { enabled: !page.reducedMotion; NumberAnimation { duration: 420 } }
        Accessible.ignored: true
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#ad121210" }
            GradientStop { position: 0.45; color: "#30121210" }
            GradientStop { position: 1; color: theme.vaultImportBase }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: page.compact ? 22 : Math.round(page.width * 0.065)
        anchors.rightMargin: anchors.leftMargin
        anchors.topMargin: page.height < 450 ? 12 : 26
        anchors.bottomMargin: Math.max(20, page.dockInset + 14)
        spacing: page.height < 450 ? 8 : 14

        RowLayout {
            Layout.fillWidth: true
            VaultLibraryButton {
                id: leave
                objectName: "vaultLeaveScan"
                text: qsTr("Leave Vault")
                iconPath: "../assets/icons/lucide/arrow-left.svg"
                matte: true
                quiet: true
                onClicked: page.leaveRequested()
            }
            Item { Layout.fillWidth: true }
            VaultLibraryButton {
                objectName: "vaultStopIndexing"
                visible: !!page.library?.scanCanCancel
                text: qsTr("Stop scan")
                matte: true
                quiet: true
                onClicked: page.adapter.cancelScan()
            }
        }
        Item { Layout.fillHeight: true; Layout.minimumHeight: 0 }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignHCenter
            visible: !page.titleKey
            spacing: 15
            Image {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: Math.min(300, page.width * 0.7)
                Layout.preferredHeight: Layout.preferredWidth * 0.175
                source: "../assets/icons/colosseum-wordmark.svg"
                sourceSize.width: 600
                fillMode: Image.PreserveAspectFit
                Accessible.name: qsTr("Colosseum")
            }
            Text {
                objectName: "vaultScanOpening"
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: qsTr("Scanning %1").arg(page.sourceLabel || qsTr("folder"))
                textFormat: Text.PlainText
                font.family: theme.display
                font.pixelSize: page.compact ? 28 : 40
                color: theme.vaultImportIvory
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                maximumLineCount: 2
            }
        }
        Item { visible: !page.titleKey; Layout.fillHeight: true; Layout.minimumHeight: 0 }
        GridLayout {
            Layout.fillWidth: true
            visible: !!page.titleKey
            columns: page.stacked ? 1 : 2
            columnSpacing: page.compact ? 14 : 28
            rowSpacing: 16
            Image {
                id: poster
                objectName: "vaultScanArtwork"
                Layout.row: 0
                Layout.column: 0
                Layout.alignment: page.stacked ? Qt.AlignHCenter : Qt.AlignBottom
                Layout.preferredHeight: Math.min(page.compact ? 188 : 284, page.height * 0.38)
                Layout.preferredWidth: Layout.preferredHeight * 2 / 3
                visible: source.toString().length > 0 && status !== Image.Error
                source: page.titleFacts.cover || ""
                sourceSize: Qt.size(460, 690)
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                function reportReady() {
                    if (visible && opacity === 1 && status === Image.Ready && page.showPhase === "poster"
                            && source.toString() === page.titleFacts.cover)
                        page.adapter.call("importShowPosterReady", [page.titleKey], null)
                }
                onStatusChanged: reportReady()
                onOpacityChanged: if (opacity === 1) reportReady()
                Connections {
                    target: page
                    function onTitleFactsChanged() { Qt.callLater(poster.reportReady) }
                }
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { enabled: !page.reducedMotion; NumberAnimation { duration: 360 } }
                Accessible.ignored: true
            }
            ColumnLayout {
                Layout.row: page.stacked ? 1 : 0
                Layout.column: page.stacked ? 0 : 1
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignBottom
                spacing: 7
                Text {
                    Layout.fillWidth: true
                    text: [page.mediaLabel(), page.sourceLabel].filter(Boolean).join(" · ")
                    textFormat: Text.PlainText
                    font.family: theme.ui
                    font.pixelSize: theme.vaultCaption
                    color: theme.vaultImportBrass
                    elide: Text.ElideRight
                }
                Text {
                    objectName: "vaultScanTitle"
                    Layout.fillWidth: true
                    visible: page.showPhase !== "identify"
                    text: page.titleFacts.title || page.activity.title || ""
                    textFormat: Text.PlainText
                    font.family: theme.display
                    font.pixelSize: page.compact ? 30 : Math.min(64, page.width * 0.05)
                    color: theme.vaultImportIvory
                    wrapMode: Text.Wrap
                    maximumLineCount: page.height < 480 ? 2 : 3
                    elide: Text.ElideRight
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: page.height < 450 ? 4 : 10
            spacing: 7
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: theme.vaultImportEdge }
            Text {
                objectName: "vaultScanPhase"
                Layout.fillWidth: true
                text: [page.phase, page.progressText()].filter(Boolean).join(" · ")
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: page.finished ? theme.vaultImportReady : theme.vaultImportIvory
                font.family: theme.ui
                font.pixelSize: theme.vaultBody
            }
            VaultScanProgress {
                objectName: "vaultScanTitleProgress"
                Layout.fillWidth: true
                implicitHeight: 3
                indeterminate: !page.determinate && !page.finished
                to: Math.max(1, page.total)
                value: page.finished ? to : page.done
                accent: page.finished ? theme.vaultImportReady : theme.vaultImportBrass
                reducedMotion: page.reducedMotion
                Accessible.name: page.phase
            }
            Text {
                objectName: "vaultScanFile"
                Layout.fillWidth: true
                visible: text.length > 0
                text: page.detail
                textFormat: Text.PlainText
                elide: Text.ElideMiddle
                Accessible.description: text
                color: theme.vaultImportMuted
                font.family: theme.ui
                font.pixelSize: theme.vaultCaption
            }
            Text {
                objectName: "vaultScanRecentlyIndexed"
                Layout.fillWidth: true
                visible: text.length > 0
                text: page.recentFacts.title ? qsTr("Just indexed · %1").arg(page.recentFacts.title) : ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: theme.vaultImportReady
                font.family: theme.ui
                font.pixelSize: theme.vaultCaption
            }
        }
    }
}
