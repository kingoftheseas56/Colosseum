pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi

Item {
    id: reader
    objectName: "feriaOfflinePdf"
    required property var record
    required property var viewerPanel
    readonly property var document: record.pdf
    readonly property alias tools: pageTools
    property bool closingSession: false
    property bool documentReady: false
    property bool failed: false
    property int pageIndex: -1
    property int turns: 0
    property real zoomFactor: 1
    property bool fitWidth: false
    property size sheetSize: Qt.size(1, 1)
    readonly property int pageCount: document ? document.pageCount : 0
    readonly property point scrollPosition: Qt.point(viewport.contentX, viewport.contentY)
    readonly property bool sideways: !!(turns % 2)
    readonly property real displayWidth: sideways ? sheetSize.height : sheetSize.width
    readonly property real displayHeight: sideways ? sheetSize.width : sheetSize.height
    readonly property real ratio: {
        const w = Math.max(1, viewport.width - 34) / Math.max(1, displayWidth)
        const h = Math.max(1, viewport.height - 24) / Math.max(1, displayHeight)
        return zoomFactor * (fitWidth ? w : Math.min(w, h))
    }
    readonly property var match: pageTools.activeMatch && document ? document.result(pageTools.activeMatch - 1) : null
    readonly property bool turnKeys: visible && !closingSession && !number.activeFocus && !pageTools.findOpen
        && !outline.editing && !reviewUrl
    readonly property bool hasEscapeAction: !!reviewUrl || marks.selected || outline.visible
    readonly property bool compact: width < 610
    readonly property bool hasSelection: marks.selected
    function findSelection() {
        const text = marks.selection?.text?.trim() || ""
        return text.length <= 256 ? text : ""
    }
    property string reviewUrl: ""
    property var previous: []
    property var following: []
    property var targetPoint: null

    function showOutline() {
        if (outline.visible) dismissOutline()
        else { reviewUrl = ""; outline.show() }
    }
    function dismissOutline() {
        outline.visible = false
        forceActiveFocus()
    }
    function backStep() {
        if (reviewUrl) { reviewUrl = ""; forceActiveFocus() }
        else if (marks.selected) marks.clear()
        else if (outline.visible) outline.back()
    }
    function follow(link) {
        if (closingSession || !documentReady) return
        viewerPanel.notice = ""
        if (link.url) {
            reviewUrl = link.url
            cancelLink.forceActiveFocus()
        } else {
            if (compact) dismissOutline()
            go(link.page, link.point)
            forceActiveFocus()
        }
    }
    function currentLocation() {
        const point = sheet.mapFromItem(viewport, viewport.width / 2, viewport.height / 2)
        return { page: pageIndex, point: marks.point(point.x, point.y) }
    }
    function travel(forward) {
        const history = forward ? following : previous
        if (!history.length || !documentReady) return
        const to = history[history.length - 1]
        if (forward) {
            previous = previous.concat(currentLocation())
            following = following.slice(0, -1)
        } else {
            following = following.concat(currentLocation())
            previous = previous.slice(0, -1)
        }
        go(to.page, to.point, true)
        forceActiveFocus()
    }

    function go(index, point, restoring) {
        if (!document || index < 0 || index >= pageCount || closingSession) return
        if (!restoring && pageIndex >= 0 && documentReady && (point || index !== pageIndex)) {
            previous = previous.slice(-63).concat(currentLocation())
            following = []
        }
        reviewUrl = ""
        viewerPanel.notice = ""
        targetPoint = point || null
        marks.clear()
        if (pageIndex !== index) {
            marks.links = []
            documentReady = false
            failed = false
            pageIndex = index
            sheetSize = document.show(sheet, index)
            failed = sheetSize.width <= 0 || sheetSize.height <= 0
        }
        number.text = String(pageIndex + 1)
        Qt.callLater(scrollToResult)
    }
    function scrollToResult() {
        if (!visible || closingSession || pageIndex < 0) return
        if (targetPoint) {
            centerOn(sheet.mapToItem(viewport.contentItem, targetPoint.x * ratio, targetPoint.y * ratio))
        } else if (match && match.page === pageIndex) {
            reveal(highlight)
        } else centerOn(Qt.point(viewport.contentWidth / 2, 0))
    }
    function reveal(item) {
        centerOn(item.mapToItem(viewport.contentItem, item.width / 2, item.height / 2))
    }
    function centerOn(point) {
        viewport.contentX = Math.max(0, Math.min(viewport.contentWidth - viewport.width, point.x - viewport.width / 2))
        viewport.contentY = Math.max(0, Math.min(viewport.contentHeight - viewport.height, point.y - viewport.height / 2))
    }
    onMatchChanged: if (match && match.page !== undefined) go(match.page)
    onRatioChanged: Qt.callLater(scrollToResult)
    onTurnsChanged: Qt.callLater(scrollToResult)
    Component.onCompleted: go(0)
    Connections {
        target: reader.document
        function onRendered(index, ok) {
            if (reader.closingSession || index !== reader.pageIndex) return
            reader.documentReady = ok
            reader.failed = !ok
            marks.links = ok ? reader.document.links() : []
        }
    }
    Colosseum.Theme { id: theme }
    FeriaPageTools {
        id: pageTools; browser: reader; pdfMode: true
        onFindOpenChanged: if (findOpen) {
            marks.clear()
            reader.reviewUrl = ""
            outline.visible = false
        }
    }
    Shortcut { sequence: "Ctrl+Alt+O"; enabled: reader.turnKeys || outline.editing; onActivated: reader.showOutline() }
    Shortcut { sequence: "Ctrl+A"; enabled: reader.turnKeys && reader.documentReady && !reader.document?.protectedFile; onActivated: marks.selectAll() }
    Shortcut { sequence: "Ctrl+C"; enabled: reader.turnKeys && marks.selected; onActivated: reader.document.copySelection() }
    Shortcut { sequence: "Alt+Left"; enabled: reader.turnKeys; onActivated: reader.travel(false) }
    Shortcut { sequence: "Alt+Right"; enabled: reader.turnKeys; onActivated: reader.travel(true) }
    Shortcut { sequences: ["PgUp", "Left"]; enabled: reader.turnKeys; onActivated: reader.go(reader.pageIndex - 1) }
    Shortcut { sequences: ["PgDown", "Right"]; enabled: reader.turnKeys; onActivated: reader.go(reader.pageIndex + 1) }
    Shortcut { sequence: "Home"; enabled: reader.turnKeys; onActivated: reader.go(0) }
    Shortcut { sequence: "End"; enabled: reader.turnKeys; onActivated: reader.go(reader.pageCount - 1) }

    FeriaPdfOutline {
        id: outline
        anchors { left: parent.left; top: parent.top; bottom: linkBar.top; bottomMargin: 6 }
        width: visible ? (reader.compact ? reader.width : Math.min(280, Math.max(208, reader.width * 0.25))) : 0
        document: reader.document
        pageIndex: reader.pageIndex
        onJump: entry => reader.follow(entry)
        onDismissed: reader.dismissOutline()
    }
    Flickable {
        id: viewport
        objectName: "feriaLocalPdfViewport"
        anchors {
            top: parent.top; bottom: linkBar.top; bottomMargin: 6
            left: outline.right; leftMargin: outline.visible && !reader.compact ? 8 : 0; right: parent.right
        }
        visible: !reader.compact || !outline.visible
        contentWidth: Math.max(width, reader.displayWidth * reader.ratio + 34)
        contentHeight: Math.max(height, reader.displayHeight * reader.ratio + 24)
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        ScrollBar.vertical: Colosseum.HouseScrollBar { flick: viewport }
        Item {
            id: sheet
            objectName: "feriaLocalPdfSheet"
            x: (viewport.contentWidth - width) / 2
            y: (viewport.contentHeight - height) / 2
            width: reader.sheetSize.width * reader.ratio
            height: reader.sheetSize.height * reader.ratio
            rotation: reader.turns * 90
            visible: reader.documentReady
            Accessible.name: "Page " + (reader.pageIndex + 1) + " of " + reader.pageCount
            Accessible.role: Accessible.Graphic
            Rectangle { anchors.fill: parent; z: -2; color: "white" }
            Rectangle {
                id: highlight
                objectName: "feriaLocalPdfMatch"
                readonly property var result: reader.match?.page === reader.pageIndex ? reader.match : null
                visible: !!result
                x: result ? result.x * parent.width - 2 : 0
                y: result ? result.y * parent.height - 2 : 0
                width: result ? result.w * parent.width + 4 : 0
                height: result ? result.h * parent.height + 4 : 0
                color: "#75f0c44a"
                border.color: "#b98b13"
                radius: 2
            }
            FeriaPdfMarks {
                id: marks
                objectName: "feriaPdfMarks"
                anchors.fill: parent
                document: reader.document
                scaleFactor: reader.ratio
                onFollow: target => reader.follow(target)
                onReveal: link => reader.reveal(link)
                onPressedPage: {
                    reader.reviewUrl = ""
                    reader.viewerPanel.notice = ""
                    reader.forceActiveFocus()
                }
            }
        }
    }
    Text {
        anchors.centerIn: viewport
        text: reader.failed ? "Couldn’t render this page." : "Loading page…"
        visible: viewport.visible && !reader.documentReady
        color: theme.ink
        font.family: theme.ui
        font.pixelSize: 14
    }
    RowLayout {
        id: linkBar
        anchors { left: parent.left; right: parent.right; bottom: bar.top }
        height: visible ? 50 : 0
        visible: !!reader.reviewUrl
        spacing: 8
        Text {
            objectName: "feriaPdfReviewLink"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            textFormat: Text.PlainText
            text: reader.reviewUrl ? reader.viewerPanel.deck.policy.linkPreview(reader.reviewUrl) : ""
            color: theme.ink
            font.family: theme.ui; font.pixelSize: 13
            wrapMode: Text.WrapAnywhere
            elide: Text.ElideRight
            maximumLineCount: 2
        }
        AccountUi.AccountButton {
            id: cancelLink
            objectName: "feriaPdfCancelLink"
            implicitWidth: 72; implicitHeight: 34
            text: "Cancel"
            variant: "secondary"
            onClicked: reader.backStep()
        }
        AccountUi.AccountButton {
            objectName: "feriaPdfOpenLink"
            text: reader.viewerPanel.owner?.temporarySettings ? "Open private tab" : "Open tab"
            implicitWidth: Math.max(96, contentItem.implicitWidth + 24); implicitHeight: 34
            enabled: reader.viewerPanel.current && !!reader.reviewUrl
            onClicked: {
                const panel = reader.viewerPanel
                if (!panel.current || panel.view !== reader || !reader.reviewUrl) return
                const opened = panel.deck.openWebTab(!!panel.owner.temporarySettings, false, reader.reviewUrl)
                reader.reviewUrl = ""
                reader.forceActiveFocus()
                panel.notice = opened ? "Opened in a background tab." : "Couldn’t open this address."
            }
        }
    }
    RowLayout {
        id: bar
        anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
        height: 36
        spacing: reader.compact ? 3 : 8
        FeriaPageToolButton {
            objectName: "feriaLocalPdfOutline"
            iconSource: "../../assets/icons/lucide/book-open.svg"
            helpText: "Document outline (Ctrl+Alt+O)"
            onClicked: reader.showOutline()
        }
        FeriaPageToolButton {
            objectName: "feriaLocalPdfBack"
            iconSource: "../../assets/icons/lucide/arrow-left.svg"
            helpText: "Previous location (Alt+Left)"
            enabled: reader.previous.length && reader.documentReady
            visible: reader.width >= 445
            onClicked: reader.travel(false)
        }
        FeriaPageToolButton {
            objectName: "feriaLocalPdfForward"
            iconSource: "../../assets/icons/lucide/arrow-left.svg"
            iconRotation: 180
            helpText: "Next location (Alt+Right)"
            enabled: reader.following.length && reader.documentReady
            visible: reader.width >= 445
            onClicked: reader.travel(true)
        }
        FeriaPageToolButton {
            objectName: "feriaLocalPdfPrevious"
            iconSource: "../../assets/icons/lucide/chevron-left.svg"
            helpText: "Previous page (Page Up)"
            enabled: reader.pageIndex > 0
            onClicked: reader.go(reader.pageIndex - 1)
        }
        TextField {
            id: number
            objectName: "feriaLocalPdfPage"
            Accessible.name: "Go to page"
            Layout.preferredWidth: 60
            implicitHeight: 34
            selectByMouse: true
            validator: IntValidator { bottom: 1; top: reader.pageCount }
            color: theme.ink
            font.family: theme.ui; font.pixelSize: 14
            horizontalAlignment: TextInput.AlignHCenter
            verticalAlignment: TextInput.AlignVCenter
            background: Rectangle {
                radius: 8; color: theme.glassHi
                border.color: number.activeFocus ? theme.gold : theme.edge
            }
            onAccepted: { reader.go(Number(text) - 1); reader.forceActiveFocus() }
            onActiveFocusChanged: if (!activeFocus) text = String(reader.pageIndex + 1)
        }
        Text { text: "/ " + reader.pageCount; font.family: theme.ui; font.pixelSize: 14; color: theme.ink }
        FeriaPageToolButton {
            objectName: "feriaLocalPdfNext"
            iconSource: "../../assets/icons/lucide/chevron-right.svg"
            helpText: "Next page (Page Down)"
            enabled: reader.pageIndex + 1 < reader.pageCount
            onClicked: reader.go(reader.pageIndex + 1)
        }
        AccountUi.AccountButton {
            objectName: "feriaLocalPdfFit"
            visible: reader.width >= 370
            text: reader.fitWidth ? "Fit page" : "Fit width"
            variant: "secondary"
            implicitWidth: 92; implicitHeight: 34
            onClicked: { reader.zoomFactor = 1; reader.fitWidth = !reader.fitWidth }
        }
        FeriaPageToolButton {
            objectName: "feriaLocalPdfRotate"
            iconSource: "../../assets/icons/lucide/rotate-cw.svg"
            helpText: "Rotate clockwise"
            onClicked: reader.turns = (reader.turns + 1) % 4
        }
        AccountUi.AccountButton {
            objectName: "feriaLocalPdfCopy"
            text: "Copy"
            Accessible.name: "Copy selected text"
            visible: reader.width >= 500 && !reader.document?.protectedFile
            enabled: marks.selected
            variant: "secondary"
            implicitWidth: 66; implicitHeight: 34
            onClicked: reader.document.copySelection()
        }
    }
}
