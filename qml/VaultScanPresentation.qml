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
    // The scanner publishes as fast as it can. Keep one scene on screen and
    // sample just one successor near the end of the hold, never a queue to drain.
    property SceneArt front: first
    readonly property SceneArt standby: front === first ? second : first
    property real blend: 1
    property string previousTitle: ""
    property bool mounted: false
    readonly property var activity: front.sample.title || ({})
    readonly property string titleKey: activity.key || ""
    readonly property bool current: !!titleKey && titleKey === scan?.title?.key
    readonly property var titleProgress: current ? library?.titleScanProgress?.[titleKey] || ({}) : ({})
    readonly property string showPhase: front.sample.showPhase || ""
    readonly property bool matching: !!titleProgress.matching || front.sample.catalogue === true
    readonly property bool finished: front.sample.finished === true
    property var counts: ({})
    readonly property bool knownTotal: !!counts.complete && counts.discovered > 0
    readonly property bool compact: width < 620
    readonly property bool portrait: width < height * 0.85
    readonly property int gutter: compact ? 20 : Math.min(104, Math.round(width * 0.065))
    readonly property int total: showPhase ? Number(front.sample.fileTotal) || 0 : Number(titleProgress.total) || 0
    readonly property int done: showPhase ? Number(front.sample.fileDone) || 0 : Number(titleProgress.done) || 0
    readonly property bool determinate: current && total > 0 && !matching && !finished && done < total
    readonly property string phase: !current && titleKey ? qsTr("Indexing your library")
        : scan?.showPhase === "identify" ? qsTr("Identifying show")
        : showPhase === "poster" ? qsTr("Show identified")
        : showPhase === "catalogue" ? qsTr("Loading the Theatre catalogue")
        : showPhase === "files" ? (total ? qsTr("Checking local episodes") : qsTr("Reading local files"))
        : scan?.catalogue ? qsTr("Loading the Theatre catalogue")
        : titleProgress.matching ? qsTr("Identifying manga series")
        : finished ? qsTr("Title indexed")
        : library?.scanPhase === "privacy" ? qsTr("Preparing folder selection")
        : library?.scanPhase === "discovering" ? qsTr("Reading folders")
        : total > 0 && done >= total ? qsTr("Saving to Vault")
        : qsTr("Indexing files")
    readonly property var titleFacts: front.facts
    readonly property string sceneTitle: titleKey ? titleFacts.title || activity.title || "" : ""
    property var recentFacts: ({})
    Theme { id: theme }
    FontMetrics {
        id: captionMetrics
        font.family: theme.ui
        font.pixelSize: theme.vaultCaption
    }

    function takeFocus() { leave.forceActiveFocus(Qt.OtherFocusReason) }
    function sampleScene(scene, data) {
        const key = data.title.key
        const changed = key !== scene.key
        if (data.showPhase) {
            scene.facts = {title: data.title.title, cover: data.showCover || (!changed && scene.facts.cover) || "",
                           backdrop: data.showBackdrop,
                           kind: "video", show: true}
        } else if (changed || scene.sample.showPhase || (data.finished && !scene.sample.finished)) {
            const facts = adapter.call("folderScanTitle", [key, true], {})
            if (changed || facts.cover || !scene.facts.cover) scene.facts = facts
        }
        scene.sample = data
    }
    function updateRecent() {
        const key = front.sample.recentKey
        if (!recentFacts.title && key && key !== titleKey)
            recentFacts = adapter.call("folderScanTitle", [key, false], {})
    }
    function beginHold() {
        recentFacts = {}
        updateRecent()
        prepare.restart()
        hold.restart()
    }
    function considerScene() {
        if (!mounted || !visible || !scan?.title?.key || scan.showPhase === "identify") return
        if (!titleKey) {
            sampleScene(front, scan)
            beginHold()
        } else if (front.key === scan.title.key) {
            sampleScene(front, scan)
            updateRecent()
        } else if (!prepare.running && !dissolve.running && (!standby.key || standby.key === scan.title.key)) {
            sampleScene(standby, scan)
            if (!artTimeout.running) artTimeout.start()
            Qt.callLater(presentNext)
        }
    }
    function presentNext() {
        if (!mounted || !visible || hold.running || dissolve.running || !standby.key || !standby.ready) return
        artTimeout.stop()
        previousTitle = sceneTitle
        blend = reducedMotion ? 1 : 0
        front = standby
        if (!reducedMotion) dissolve.start()
        else finishDissolve()
    }
    function finishDissolve() {
        standby.clear()
        previousTitle = ""
        beginHold()
    }
    function refreshArtwork(scene) {
        if (!scene.key || scene.ready) return
        const facts = adapter.call("folderScanTitle", [scene.key, true], {})
        if (facts.cover) scene.facts = Object.assign({}, scene.facts, facts)
    }
    function readCounts() {
        counts = library?.scanCounts || ({})
    }
    function collectionText() {
        const done = counts.processed || 0
        if (knownTotal) return qsTr("%L1 of %L2 files processed").arg(done).arg(counts.discovered)
        if (done) return qsTr("%Ln files processed", "", done)
        return counts.discovered > 0 ? qsTr("%Ln files found", "", counts.discovered) : ""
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
        if (titleKey && !current) return ""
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

    Component.onCompleted: {
        mounted = true
        readCounts()
        considerScene()
        takeFocus()
    }
    onScanChanged: considerScene()
    onVisibleChanged: if (visible) { considerScene(); Qt.callLater(presentNext) }
    Connections {
        target: page.library
        ignoreUnknownSignals: true
        function onChanged() {
            if (page.visible && page.titleKey && !refresh.running) refresh.start()
        }
        function onBrowseArtworkReady(key, coverUrl) {
            for (const scene of [first, second]) {
                if (!scene.sample.showPhase && key === scene.key && coverUrl)
                    scene.facts = Object.assign({}, scene.facts, {cover: coverUrl})
            }
        }
    }
    Timer {
        id: refresh
        interval: 800
        onTriggered: if (page.visible) {
            page.refreshArtwork(page.front)
            if (!dissolve.running) page.refreshArtwork(page.standby)
        }
    }
    Timer { interval: 350; running: page.visible; repeat: true; onTriggered: page.readCounts() }
    Timer { id: prepare; interval: 3800; onTriggered: page.considerScene() }
    Timer { id: hold; interval: 5000; onTriggered: page.presentNext() }
    Timer {
        id: artTimeout
        interval: 2500
        onTriggered: {
            if (!page.standby.ready) {
                // Keep the previous title and its poster together while a
                // missing or slow candidate is replaced by a newer one.
                page.standby.clear()
                page.considerScene()
            } else page.presentNext()
        }
    }
    NumberAnimation {
        id: dissolve
        target: page
        property: "blend"
        from: 0; to: 1
        duration: 950
        easing.type: Easing.InOutSine
        onFinished: page.finishDissolve()
    }

    component SceneArt: Item {
        id: scene
        anchors.fill: parent
        property var sample: ({})
        property var facts: ({})
        readonly property string key: sample.title?.key || ""
        readonly property bool active: page.front === scene
        readonly property bool showingBackdrop: backdrop.status === Image.Ready && poster.status !== Image.Ready
        readonly property bool ready: poster.status === Image.Ready
        onReadyChanged: {
            if (!ready) return
            if (!active) Qt.callLater(page.presentNext)
            else if (hold.running && !dissolve.running) {
                // A late first poster deserves the full viewing time, too.
                prepare.restart()
                hold.restart()
            }
        }
        function clear() { sample = {}; facts = {} }
        z: active ? 1 : 0
        opacity: active ? page.blend : page.blend < 1 ? 1 : 0

        Rectangle { anchors.fill: parent; color: theme.vaultBackdrop }
        // A soft wash made from this same cover keeps the poster in focus.
        Image {
            anchors.fill: parent
            source: poster.source
            sourceSize.width: 14
            asynchronous: true
            smooth: true
            fillMode: Image.PreserveAspectCrop
            opacity: scene.ready ? 0.32 : 0
            Behavior on opacity { enabled: scene.active && !page.reducedMotion; NumberAnimation { duration: 440 } }
            Accessible.ignored: true
        }
        Image {
            id: backdrop
            objectName: scene.active ? "vaultScanBackdrop" : ""
            anchors.fill: parent
            source: scene.facts.show ? scene.facts.backdrop || "" : ""
            sourceSize.width: 1600
            asynchronous: true
            fillMode: Image.PreserveAspectCrop
            opacity: scene.showingBackdrop ? 1 : 0
            Behavior on opacity {
                enabled: scene.active && !page.reducedMotion
                NumberAnimation { duration: 650; easing.type: Easing.OutCubic }
            }
            Accessible.ignored: true
        }
        Image {
            id: poster
            objectName: scene.active ? "vaultScanArtwork" : ""
            anchors.top: parent.top
            anchors.topMargin: page.height < 450 ? 52 : Math.max(70, Math.round(page.height * 0.085))
            anchors.horizontalCenter: page.portrait ? parent.horizontalCenter : undefined
            anchors.right: page.portrait ? undefined : parent.right
            anchors.rightMargin: Math.round(page.width * 0.075)
            width: page.portrait ? page.width * 0.9 : page.width * 0.43
            height: Math.max(0, page.portrait
                ? Math.min(captions.y - anchors.topMargin - 18, width * 1.44)
                : page.height - anchors.topMargin - Math.round(page.height * 0.07))
            horizontalAlignment: page.portrait ? Image.AlignHCenter : Image.AlignRight
            verticalAlignment: Image.AlignTop
            source: scene.facts.cover || ""
            sourceSize.height: 1120
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity {
                enabled: scene.active && !page.reducedMotion
                NumberAnimation { duration: 360; easing.type: Easing.OutCubic }
            }
            Accessible.ignored: true
        }
    }
    Item {
        anchors.fill: parent
        SceneArt { id: first }
        SceneArt { id: second }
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
            GradientStop { position: 0.76; color: "#2906090e" }
            GradientStop { position: 1; color: "#8706090e" }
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
        id: captions
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.leftMargin: page.gutter
        anchors.bottomMargin: Math.max(page.height < 450 ? 18 : 36, page.dockInset + 16)
        width: Math.min(page.width - 2 * page.gutter, page.portrait ? page.width : page.width * 0.44, 840)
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
            opacity: page.blend
            text: page.mediaLabel()
            textFormat: Text.PlainText
            font.family: theme.ui
            font.weight: Font.DemiBold
            font.pixelSize: theme.vaultCaption
            font.letterSpacing: 1
            color: theme.vaultImportBrass
            elide: Text.ElideRight
        }
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.ceil(titleMetrics.lineSpacing * title.maximumLineCount)
            visible: !!page.sceneTitle
            FontMetrics { id: titleMetrics; font: title.font }
            component Heading: Text {
                anchors.fill: parent
                textFormat: Text.PlainText
                font.family: theme.display
                font.pixelSize: Math.max(29, Math.min(page.width * 0.073, page.height * 0.13, 100))
                color: theme.vaultImportIvory
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            Heading {
                text: page.previousTitle
                opacity: Math.max(0, 1 - page.blend * 2)
                Accessible.ignored: true
            }
            Heading {
                id: title
                objectName: "vaultScanTitle"
                text: page.sceneTitle
                opacity: Math.max(0, page.blend * 2 - 1)
            }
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
                text: [page.phase, page.current && page.finished ? page.resultText(page.titleFacts) : page.progressText()].filter(Boolean).join(" · ")
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                color: page.current && page.finished ? theme.vaultImportReady : theme.vaultImportIvory
                font.family: theme.ui
                font.pixelSize: page.compact ? theme.vaultBody : theme.vaultBody + 1
                FontMetrics { id: phaseMetrics; font: phaseLabel.font }
            }
            VaultScanProgress {
                objectName: "vaultScanTitleProgress"
                Layout.fillWidth: true
                implicitHeight: 4
                indeterminate: !page.knownTotal
                to: page.knownTotal ? page.counts.discovered : 1
                value: page.knownTotal ? page.counts.processed : 0
                accent: theme.vaultImportBrass
                reducedMotion: page.reducedMotion
                Accessible.name: page.collectionText() || page.phase
            }
            Text {
                objectName: "vaultScanRecentlyIndexed"
                Layout.fillWidth: true
                Layout.preferredHeight: Math.ceil(captionMetrics.lineSpacing)
                text: [page.collectionText(), page.recentFacts.title
                       ? qsTr("Just indexed · %1").arg(page.recentFacts.title) : ""].filter(Boolean).join(" · ")
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: theme.vaultImportReady
                font.family: theme.ui
                font.pixelSize: theme.vaultCaption
            }
        }
    }
}
