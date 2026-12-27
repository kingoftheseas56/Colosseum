pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs as Dialogs
import ".." as Colosseum
import "../account" as AccountUi

Dialog {
    id: pane
    objectName: "feriaPageCapture"
    required property var deck
    required property bool presented
    readonly property var page: deck ? deck.activeBrowser : null
    readonly property var requests: page ? page.browserRequests : null
    readonly property bool available: !!(presented && page && page.visible && !page.secondaryPane
        && page.documentReady && page.siteOrigin && !page.rendererLost && !page.fullScreenActive
        && !page.closingSession && !page.loading && !page.replacementLoadPending
        && !deck.quiescing && requests && !requests.current
        && !requests.fileTicket && !requests.printTicket && !requests.archiveTicket)
    property var job: null
    property var owner: null
    property int generation: -1
    property int documentId: -1
    property string address: ""
    readonly property bool current: !!(available && page === owner && deck.accountStore
        && generation === deck.accountStore.browserGeneration && documentId === page.navigationGeneration
        && address === String(page.url))
    readonly property bool ready: !!(current && job && !job.failed && !scroll.running && preview.status === Image.Ready)
    readonly property bool full: !!job?.fullPage
    readonly property bool scrolling: scroll.running
    FeriaScrollCapture { id: scroll; panel: pane; surface: documentImage }
    readonly property int pixelWidth: ready ? job.pixels.width : 0
    readonly property int pixelHeight: ready ? job.pixels.height : 0
    readonly property rect entire: Qt.rect(0, 0, pixelWidth, pixelHeight)
    property rect region: Qt.rect(0, 0, 0, 0)
    readonly property rect selection: region.width && region.height ? region : entire
    readonly property bool cropped: selection.width !== pixelWidth || selection.height !== pixelHeight
    property string problem: ""
    signal message(string text)

    function begin() {
        if (!available || visible || job) return false
        owner = page
        generation = deck.accountStore.browserGeneration
        documentId = page.navigationGeneration
        address = String(page.url)
        page.pageTools.closeFind(false, true)
        if (current) job = deck.policy.capturePage(page)
        if (!job) { release(); return false }
        open()
        return true
    }
    function resetSelection() {
        region = Qt.rect(0, 0, 0, 0)
        problem = ""
    }
    function release() {
        scroll.abort("")
        if (picker.visible) picker.close()
        const old = job
        job = null
        if (old) old.discard()
        resetSelection()
        owner = null
        address = ""
        generation = documentId = -1
    }
    function save(url) {
        if (!ready || !visible || !job.save(url, selection)) {
            problem = "Choose a writable local PNG file."
            return false
        }
        close()
        message("Screenshot saved.")
        return true
    }
    function copy() {
        if (!ready || !visible || !job.copy(selection)) {
            problem = "Couldn’t copy this image."
            return
        }
        close()
        message("Screenshot copied.")
    }
    // Drop the pixels immediately when the source page changes. This also
    // invalidates any return from a native file chooser opened by this preview.
    onCurrentChanged: if (!current && job) {
        scroll.abort("")
        const old = job
        job = null
        old.discard()
        Qt.callLater(function() { if (pane.visible && !pane.job) pane.close() })
    }
    onClosed: {
        const restore = current
        release()
        if (restore && available) page.forceActiveFocus()
    }
    onOpened: area.forceActiveFocus()
    onReadyChanged: if (ready && visible) area.forceActiveFocus()
    Binding {
        target: pane.owner ? pane.owner.pageTools : null
        property: "suspended"
        value: true
        when: pane.visible && !!pane.owner
    }
    Timer {
        interval: 10000
        running: pane.visible && !pane.ready && !scroll.running && !!pane.job && !pane.job.failed
        onTriggered: if (!pane.ready) { pane.close(); pane.message("Couldn’t capture the visible page.") }
    }
    Dialogs.FileDialog {
        id: picker
        title: "Save screenshot"
        nameFilters: ["PNG image (*.png)"]
        defaultSuffix: "png"
        fileMode: Dialogs.FileDialog.SaveFile
        onAccepted: if (pane.visible && pane.ready) pane.save(selectedFile)
    }
    Shortcut { sequence: "Ctrl+C"; enabled: pane.visible && pane.ready && !picker.visible; onActivated: pane.copy() }
    Shortcut { sequence: "Ctrl+S"; enabled: pane.visible && pane.ready && !picker.visible; onActivated: picker.open() }
    Shortcut { sequence: "Ctrl+A"; enabled: pane.visible && pane.ready && !picker.visible; onActivated: pane.resetSelection() }

    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape
    x: 0; y: 0
    width: parent ? parent.width : 0
    height: parent ? parent.height : 0
    padding: 16
    Colosseum.Theme { id: theme }
    background: Rectangle { color: theme.biblioWashTop }
    component Action: AccountUi.AccountButton {
        variant: "secondary"
        implicitWidth: Math.max(64, contentItem.implicitWidth + 24)
        implicitHeight: 38
    }
    component Label: Text {
        textFormat: Text.PlainText
        font.family: theme.ui
        font.pixelSize: 14
        color: theme.ink
        elide: Text.ElideRight
        Layout.minimumWidth: 0
    }
    contentItem: ColumnLayout {
        spacing: 12
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Label { text: "Screenshot"; color: theme.gold; font.pixelSize: 18; font.weight: Font.DemiBold }
            Label {
                Layout.fillWidth: true
                text: pane.owner ? pane.owner.siteOrigin : ""
                color: theme.inkDim
            }
            Action {
                objectName: "feriaCaptureFullPage"
                text: scroll.running ? "Stop" : pane.full ? "Visible area" : "Full page"
                enabled: scroll.running || (pane.ready && (pane.full || !!pane.owner?.settings.javascriptEnabled))
                Accessible.description: "Scroll through this page, then restore your position. Requires JavaScript."
                ToolTip.visible: hovered
                ToolTip.text: !enabled ? "Requires JavaScript and a loaded page."
                    : pane.full ? "Return to your original screenshot" : "Scroll through this page, then restore your position"
                onClicked: {
                    if (scroll.running) scroll.abort("Full-page capture stopped.")
                    else if (pane.full) { pane.resetSelection(); pane.job.cancelDocument(); area.forceActiveFocus() }
                    else scroll.start()
                }
            }
            Label {
                objectName: "feriaCaptureDimensions"
                visible: pane.ready
                text: pane.selection.width + " × " + pane.selection.height + " px"
            }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: theme.glassSubtle
            radius: 8
            clip: true
            Image {
                id: preview
                objectName: "feriaCapturePreview"
                anchors.fill: parent
                fillMode: Image.PreserveAspectFit
                visible: !pane.full && !scroll.running
                cache: false
                source: pane.job ? pane.job.preview : ""
            }
            Item {
                id: documentImage
                objectName: "feriaCaptureDocument"
                anchors.fill: parent
                visible: pane.full && !scroll.running
                readonly property real fit: Math.min(width / Math.max(1, pane.pixelWidth),
                                                    height / Math.max(1, pane.pixelHeight))
            }
            Item {
                id: area
                objectName: "feriaCaptureArea"
                visible: pane.ready
                width: pane.full ? documentImage.fit * pane.pixelWidth : preview.paintedWidth
                height: pane.full ? documentImage.fit * pane.pixelHeight : preview.paintedHeight
                anchors.centerIn: preview
                clip: true
                Accessible.name: "Drag to select a region. Shift and arrow keys resize. Arrows move. Ctrl+A resets."
                Accessible.role: Accessible.Graphic
                readonly property real dx: width / Math.max(1, pane.pixelWidth)
                readonly property real dy: height / Math.max(1, pane.pixelHeight)
                Keys.onPressed: event => {
                    const x = event.key === Qt.Key_Left ? -1 : event.key === Qt.Key_Right ? 1 : 0
                    const y = event.key === Qt.Key_Up ? -1 : event.key === Qt.Key_Down ? 1 : 0
                    if (!x && !y) return
                    let r = Qt.rect(pane.selection.x, pane.selection.y, pane.selection.width, pane.selection.height)
                    const step = (event.modifiers & Qt.ControlModifier) ? 1 : 10
                    if (event.modifiers & Qt.ShiftModifier) {
                        r.width = Math.min(pane.pixelWidth - r.x, Math.max(1, r.width + step * x))
                        r.height = Math.min(pane.pixelHeight - r.y, Math.max(1, r.height + step * y))
                    } else {
                        r.x = Math.min(pane.pixelWidth - r.width, Math.max(0, r.x + step * x))
                        r.y = Math.min(pane.pixelHeight - r.height, Math.max(0, r.y + step * y))
                    }
                    pane.region = r
                    event.accepted = true
                }
                Item {
                    id: crop
                    visible: pane.cropped
                    x: Math.round(pane.selection.x * area.dx)
                    y: Math.round(pane.selection.y * area.dy)
                    width: Math.round((pane.selection.x + pane.selection.width) * area.dx) - x
                    height: Math.round((pane.selection.y + pane.selection.height) * area.dy) - y
                    component Mask: Rectangle { color: "#99000000" }
                    Mask { width: area.width; x: -crop.x; y: -crop.y; height: crop.y }
                    Mask { width: area.width; x: -crop.x; y: crop.height; height: area.height - crop.y - crop.height }
                    Mask { width: crop.x; x: -width; height: crop.height }
                    Mask { width: area.width - crop.x - crop.width; x: crop.width; height: crop.height }
                    Rectangle {
                        anchors.fill: parent
                        color: "transparent"
                        border.width: 2
                        border.color: theme.gold
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.CrossCursor
                    property point start
                    function point(px, py) {
                        return Qt.point(Math.round(Math.max(0, Math.min(width, px)) / area.dx),
                                        Math.round(Math.max(0, Math.min(height, py)) / area.dy))
                    }
                    function dragTo(px, py) {
                        const end = point(px, py)
                        pane.region = Qt.rect(Math.min(start.x, end.x), Math.min(start.y, end.y),
                                              Math.abs(start.x - end.x), Math.abs(start.y - end.y))
                    }
                    onPressed: mouse => {
                        area.forceActiveFocus()
                        start = point(mouse.x, mouse.y)
                        pane.resetSelection()
                    }
                    onPositionChanged: mouse => { if (pressed) dragTo(mouse.x, mouse.y) }
                    onReleased: mouse => dragTo(mouse.x, mouse.y)
                }
            }
            Label {
                anchors.centerIn: parent
                visible: !pane.ready
                text: scroll.running ? scroll.progress : (pane.job && pane.job.failed) || preview.status === Image.Error
                    ? "Couldn’t capture this page." : "Capturing page…"
            }
        }
        Label {
            Layout.fillWidth: true
            color: theme.inkDim
            wrapMode: Text.Wrap
            text: pane.problem || (scroll.running ? "Scrolling the page. Fixed headers or moving objects can appear more than once."
                : pane.page && pane.page.temporarySettings
                ? "Private tab. Saved images and clipboard copies can remain after closing."
                : "Drag to crop. Use Shift and arrows to resize, or arrows to move the selection.")
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Action {
                objectName: "feriaCaptureReset"
                text: "Reset"
                enabled: pane.ready && pane.cropped
                onClicked: { pane.resetSelection(); area.forceActiveFocus() }
            }
            Item { Layout.fillWidth: true }
            Action { objectName: "feriaCaptureCancel"; text: "Cancel"; variant: "link"; onClicked: pane.close() }
            Action { objectName: "feriaCaptureCopy"; text: "Copy"; enabled: pane.ready; onClicked: pane.copy() }
            Action {
                objectName: "feriaCaptureSave"
                text: "Save PNG"
                variant: "primary"
                enabled: pane.ready
                onClicked: picker.open()
            }
        }
    }
}
