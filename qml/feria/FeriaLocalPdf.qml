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

    function go(index) {
        if (!document || index < 0 || index >= pageCount || closingSession) return
        if (pageIndex !== index) {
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
        const selected = match && match.page === pageIndex
        const point = selected ? highlight.mapToItem(viewport.contentItem, highlight.width / 2, highlight.height / 2)
                               : Qt.point(viewport.contentWidth / 2, 0)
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
        }
    }
    Colosseum.Theme { id: theme }
    FeriaPageTools { id: pageTools; browser: reader; pdfMode: true }
    Shortcut { sequences: ["PgUp", "Left"]; enabled: reader.turnKeys; onActivated: reader.go(reader.pageIndex - 1) }
    Shortcut { sequences: ["PgDown", "Right"]; enabled: reader.turnKeys; onActivated: reader.go(reader.pageIndex + 1) }
    Shortcut { sequence: "Home"; enabled: reader.turnKeys; onActivated: reader.go(0) }
    Shortcut { sequence: "End"; enabled: reader.turnKeys; onActivated: reader.go(reader.pageCount - 1) }

    Flickable {
        id: viewport
        objectName: "feriaLocalPdfViewport"
        anchors { top: parent.top; bottom: bar.top; bottomMargin: 6; left: parent.left; right: parent.right }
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
        }
    }
    Text {
        anchors.centerIn: viewport
        text: reader.failed ? "Couldn’t render this page." : "Loading page…"
        visible: !reader.documentReady
        color: theme.ink
        font.family: theme.ui
        font.pixelSize: 14
    }
    RowLayout {
        id: bar
        anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
        height: 36
        spacing: 8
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
    }
}
