pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

FocusScope {
    id: page
    objectName: "vaultScanPresentation"
    required property var adapter
    required property var scan
    clip: true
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
    readonly property bool showingBackdrop: backdrop.status === Image.Ready
        && (showPhase !== "poster" || poster.status !== Image.Ready)
    readonly property bool compact: width < 620
    readonly property bool portrait: width < height * 0.85
    readonly property int gutter: compact ? 20 : Math.min(104, Math.round(width * 0.065))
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
    readonly property var titleFacts: showPhase
        ? {title: activity.title, cover: scan.showCover, backdrop: scan.showBackdrop, kind: "video", show: true}
        : localFacts
    readonly property string sceneTitle: titleKey && showPhase !== "identify" ? titleFacts.title || activity.title || "" : ""
    property var localFacts: ({})
    property var recentFacts: ({})
    Theme { id: theme }
    FontMetrics {
        id: captionMetrics
        font.family: theme.ui
        font.pixelSize: theme.vaultCaption
    }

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

    Rectangle { anchors.fill: parent; color: theme.vaultBackdrop }
    Image {
        anchors.fill: parent
        source: "../assets/extensions/colosseum-night-cc0-1920x1080.jpg"
        sourceSize.width: 1600
        asynchronous: true
        fillMode: Image.PreserveAspectCrop
        opacity: poster.status === Image.Ready ? 0.28 : 1
        Behavior on opacity { enabled: !page.reducedMotion; NumberAnimation { duration: 440 } }
        Accessible.ignored: true
    }
    Image {
        id: backdrop
        objectName: "vaultScanBackdrop"
        anchors.fill: parent
        source: page.sceneTitle ? page.titleFacts.backdrop || "" : ""
        sourceSize.width: 1600
        asynchronous: true
        fillMode: Image.PreserveAspectCrop
        opacity: page.showingBackdrop ? 1 : 0
        scale: page.reducedMotion ? 1 : 1.04 - 0.04 * opacity
        Behavior on opacity {
            enabled: !page.reducedMotion
            NumberAnimation { duration: 650; easing.type: Easing.OutCubic }
        }
        Accessible.ignored: true
    }
    Image {
        id: poster
        objectName: "vaultScanArtwork"
        anchors.top: parent.top
        anchors.topMargin: page.portrait ? 52 : Math.round(page.height * 0.067)
        anchors.horizontalCenter: page.portrait ? parent.horizontalCenter : undefined
        anchors.right: page.portrait ? undefined : parent.right
        anchors.rightMargin: Math.round(page.width * 0.09)
        width: page.portrait ? page.width * 0.9 : page.width * 0.50
        height: page.portrait ? Math.min(page.height * 0.63, width * 1.44) : page.height * 0.86
        horizontalAlignment: page.portrait ? Image.AlignHCenter : Image.AlignRight
        verticalAlignment: Image.AlignTop
        source: page.sceneTitle ? page.titleFacts.cover || "" : ""
        sourceSize.height: 1120
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        opacity: status === Image.Ready && !page.showingBackdrop ? 1 : 0
        transform: Translate { y: page.reducedMotion ? 0 : 10 * (1 - poster.opacity) }
        Behavior on opacity {
            enabled: !page.reducedMotion
            NumberAnimation { duration: 360; easing.type: Easing.OutCubic }
        }
        Accessible.ignored: true

        function reportReady() {
            if (visible && opacity === 1 && status === Image.Ready && page.showPhase === "poster"
                    && source.toString() === page.titleFacts.cover)
                page.adapter.call("importShowPosterReady", [page.titleKey], null)
        }
        onStatusChanged: reportReady()
        onOpacityChanged: if (opacity === 1) reportReady()
        onVisibleChanged: if (visible) reportReady()
        Connections {
            target: page
            function onTitleFactsChanged() { Qt.callLater(poster.reportReady) }
        }
    }

    Rectangle {
        anchors.fill: parent
        visible: !page.portrait
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "#da06090e" }
            GradientStop { position: 0.34; color: "#8806090e" }
            GradientStop { position: 0.68; color: "#0806090e" }
        }
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#8806090e" }
            GradientStop { position: 0.22; color: "#0006090e" }
            GradientStop { position: page.portrait ? 0.44 : 0.54; color: "#0006090e" }
            GradientStop { position: 0.76; color: "#7606090e" }
            GradientStop { position: 1; color: "#fa06090e" }
        }
    }

    RowLayout {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: page.gutter
        anchors.rightMargin: page.gutter
        anchors.topMargin: page.height < 450 ? 10 : 24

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

    ColumnLayout {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: page.gutter
        anchors.bottomMargin: Math.max(page.height < 450 ? 18 : 36, page.dockInset + 16)
        width: Math.min(page.width - 2 * page.gutter, page.compact ? page.width : page.width * 0.57, 840)
        spacing: page.height < 450 ? 5 : 10

        Image {
            visible: !page.sceneTitle
            Layout.preferredWidth: Math.min(page.width < 620 ? 275 : 425, parent.width)
            Layout.preferredHeight: Layout.preferredWidth * 116 / 665
            source: "../assets/icons/colosseum-wordmark.svg"
            sourceSize.width: 850
            fillMode: Image.PreserveAspectFit
            Accessible.name: qsTr("Colosseum")
        }
        Text {
            objectName: "vaultScanOpening"
            Layout.fillWidth: true
            visible: !page.sceneTitle
            text: qsTr("Indexing your library")
            textFormat: Text.PlainText
            font.family: theme.display
            font.pixelSize: page.compact ? 23 : page.height < 450 ? 26 : 34
            color: theme.vaultImportIvory
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
        // Reserve the active scene's text rows so wrapping cannot lift the heading.
        Text {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.ceil(captionMetrics.lineSpacing)
            visible: !!page.sceneTitle
            text: page.mediaLabel()
            textFormat: Text.PlainText
            font.family: theme.ui
            font.weight: Font.DemiBold
            font.pixelSize: theme.vaultCaption
            font.letterSpacing: 1
            color: theme.vaultImportBrass
            elide: Text.ElideRight
        }
        Text {
            id: title
            objectName: "vaultScanTitle"
            Layout.fillWidth: true
            Layout.preferredHeight: Math.ceil(titleMetrics.lineSpacing * maximumLineCount)
            visible: !!page.sceneTitle
            text: page.sceneTitle
            textFormat: Text.PlainText
            font.family: theme.display
            font.pixelSize: Math.max(29, Math.min(page.width * 0.073, page.height * 0.13, 100))
            FontMetrics { id: titleMetrics; font: title.font }
            color: theme.vaultImportIvory
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.maximumWidth: 540
            Layout.topMargin: page.height < 450 ? 1 : 5
            spacing: page.height < 450 ? 5 : 8

            Text {
                id: phaseLabel
                objectName: "vaultScanPhase"
                Layout.fillWidth: true
                Layout.preferredHeight: Math.ceil(phaseMetrics.lineSpacing * maximumLineCount)
                text: [page.phase, page.finished ? page.resultText(page.titleFacts) : page.progressText()].filter(Boolean).join(" · ")
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                color: page.finished ? theme.vaultImportReady : theme.vaultImportIvory
                font.family: theme.ui
                font.pixelSize: page.compact ? theme.vaultBody : theme.vaultBody + 1
                FontMetrics { id: phaseMetrics; font: phaseLabel.font }
            }
            VaultScanProgress {
                objectName: "vaultScanTitleProgress"
                Layout.fillWidth: true
                implicitHeight: 4
                indeterminate: !page.determinate && !page.finished
                to: Math.max(1, page.total)
                value: page.finished ? to : page.done
                accent: page.finished ? theme.vaultImportReady : theme.vaultImportBrass
                reducedMotion: page.reducedMotion
                Accessible.name: page.phase
            }
            Text {
                objectName: "vaultScanRecentlyIndexed"
                Layout.fillWidth: true
                Layout.preferredHeight: Math.ceil(captionMetrics.lineSpacing)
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
