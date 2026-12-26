pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine
import ".." as Colosseum
import "../account" as AccountUi

Popup {
    id: panel
    objectName: "feriaPrintPanel"
    required property var requests
    readonly property var document: requests.printDocument
    readonly property int pageCount: document ? document.pageCount : 0
    readonly property bool waiting: requests.printing || refresh.running
    readonly property bool busy: !!(document && document.busy)
    readonly property bool usePrinter: destination.currentIndex === 1
    property string selectedPrinter: ""
    readonly property bool deviceReady: device.currentIndex >= 0 && !!document
        && !!selectedPrinter && device.currentText === selectedPrinter
    readonly property bool validSelection: !!document && document.acceptsPages(range.text)
    readonly property bool canSubmit: !waiting && !busy && !!pageCount && (!usePrinter
        || (deviceReady && validSelection && copies.acceptableInput))
    property int page: 1
    property bool canPrint: false
    property bool submitting: false
    property bool dirty: false
    property string notice: ""
    readonly property var sizes: [WebEngineView.A4, WebEngineView.Letter, WebEngineView.Legal,
                                  WebEngineView.A3, WebEngineView.A5]
    parent: Overlay.overlay
    x: parent ? Math.round((parent.width - width) / 2) : 0
    y: parent ? Math.round((parent.height - height) / 2) : 0
    width: parent ? Math.min(1200, parent.width) : 1000
    height: parent ? Math.min(920, parent.height) : 700
    modal: true
    dim: true
    focus: true
    closePolicy: submitting ? Popup.NoAutoClose : Popup.CloseOnEscape
    padding: width < 820 ? 14 : 24
    background: Rectangle { color: theme.biblioWashTop; border.color: theme.edge; radius: 14 }
    Colosseum.Theme { id: theme }

    onOpened: {
        paper.forceActiveFocus()
        requestPreview()
    }
    onClosed: if (requests.printPanel === panel) requests.endPrint()
    function requestPreview() {
        dirty = false
        notice = ""
        requests.renderPrint(sizes[paper.currentIndex],
            orientation.currentIndex === 1 ? WebEngineView.Landscape : WebEngineView.Portrait,
            graphics.checked, headers.checked, margins.checked)
    }
    function changeOptions() {
        dirty = true
        if (!requests.printing) refresh.restart()
    }
    Timer {
        id: refresh
        interval: 200
        onTriggered: panel.requestPreview()
    }
    Connections {
        target: panel.requests
        function onPrintingChanged() {
            if (!panel.requests.printing && panel.dirty) refresh.restart()
        }
        function onPrintDocumentChanged() {
            if (panel.requests.printDocument) panel.canPrint = panel.requests.printDocument.canPrint
            if (panel.requests.printDocument && panel.usePrinter) panel.requests.printDocument.discover()
        }
    }
    onPageCountChanged: if (pageCount > 0) page = Math.max(1, Math.min(pageCount, page))
    Connections {
        target: panel.document
        function onSubmitted(ok) {
            panel.submitting = false
            if (ok) {
                panel.requests.message(qsTr("Sent to the printer."))
                panel.close()
            } else panel.notice = qsTr("The printer did not accept this job.")
        }
    }

    component Caption: Text {
        textFormat: Text.PlainText
        font.family: theme.ui
        font.pixelSize: 13
        color: theme.ink
        elide: Text.ElideRight
        Layout.minimumWidth: 0
    }
    component Choice: FeriaBrowserPicker {
        currentIndex: 0
        onActivated: panel.changeOptions()
    }
    component Action: AccountUi.AccountButton {
        implicitWidth: Math.max(76, contentItem.implicitWidth + 28)
        implicitHeight: 36
        Accessible.name: text
    }
    component Field: TextField {
        implicitHeight: 36
        leftPadding: 10
        rightPadding: 10
        color: theme.ink
        placeholderTextColor: theme.inkDim
        font.family: theme.ui
        font.pixelSize: 13
        selectByMouse: true
        background: Rectangle {
            color: theme.glassTint
            border.color: parent.activeFocus ? theme.gold : theme.edge
            radius: 8
        }
    }

    contentItem: ColumnLayout {
        objectName: "feriaPrintPreview"
        spacing: 14
        RowLayout {
            Layout.fillWidth: true
            Caption {
                text: qsTr("Print")
                font.family: theme.display
                font.pixelSize: 28
                font.weight: Font.DemiBold
            }
            Caption {
                Layout.fillWidth: true
                text: panel.requests.printTicket?.origin || ""
                color: theme.inkDim
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideMiddle
            }
        }
        RowLayout {
            spacing: 22
            Layout.fillHeight: true
            Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 90
                spacing: 8
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 10
                    color: "#23252b"
                    clip: true
                    Item {
                        id: sheet
                        objectName: "feriaPrintSheet"
                        anchors.fill: parent
                        anchors.margins: 12
                        readonly property size sourceSize: panel.document && panel.page <= panel.pageCount
                            ? panel.document.preview(sheet, panel.page) : Qt.size(0, 0)
                        Accessible.role: Accessible.Graphic
                        Accessible.name: qsTr("Print preview for page %1").arg(panel.page)
                    }
                    Caption {
                        anchors.centerIn: parent
                        width: Math.max(0, parent.width - 24)
                        horizontalAlignment: Text.AlignHCenter
                        visible: sheet.sourceSize.width <= 0
                        text: panel.waiting ? qsTr("Preparing preview…") : qsTr("Preview unavailable")
                        wrapMode: Text.WordWrap
                    }
                }
                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    FeriaPageToolButton {
                        objectName: "feriaPrintPrevious"
                        iconSource: "../../assets/icons/lucide/arrow-left.svg"
                        helpText: qsTr("Previous page")
                        enabled: panel.page > 1 && !!panel.pageCount
                        onClicked: --panel.page
                    }
                    Caption {
                        objectName: "feriaPrintPageCount"
                        text: panel.pageCount ? qsTr("%1 of %2").arg(panel.page).arg(panel.pageCount) : "—"
                        horizontalAlignment: Text.AlignHCenter
                    }
                    FeriaPageToolButton {
                        objectName: "feriaPrintNext"
                        iconSource: "../../assets/icons/lucide/arrow-left.svg"
                        iconRotation: 180
                        helpText: qsTr("Next page")
                        enabled: panel.page < panel.pageCount
                        onClicked: ++panel.page
                    }
                }
            }
            ColumnLayout {
                Layout.preferredWidth: panel.width >= 800 ? 308 : 258
                Layout.minimumWidth: Math.min(240, panel.width * 0.50)
                Layout.maximumWidth: Layout.preferredWidth
                Layout.fillWidth: false
                Layout.fillHeight: true
                spacing: 12
                Flickable {
                    id: scroll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentWidth: width
                    contentHeight: choices.implicitHeight + 4
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true
                    ScrollBar.vertical: Colosseum.HouseScrollBar { flick: scroll }
                    function reveal(item) {
                        if (!visible || !item.activeFocus) return
                        const y = item.mapToItem(choices, 0, 0).y
                        if (y < contentY) contentY = Math.max(0, y - 4)
                        else if (y + item.height + 4 > height + contentY)
                            contentY = Math.min(contentHeight - height, y + item.height + 4 - height)
                    }
                    ColumnLayout {
                        id: choices
                        width: Math.max(0, scroll.width - 14)
                        spacing: 6
                        enabled: !panel.submitting && !panel.busy
                        Caption { text: qsTr("Destination") }
                        FeriaBrowserPicker {
                            id: destination
                            objectName: "feriaPrintDestination"
                            label: qsTr("Destination")
                            currentIndex: 0
                            model: panel.canPrint ? [qsTr("Save as PDF"), qsTr("Printer")] : [qsTr("Save as PDF")]
                            onActiveFocusChanged: scroll.reveal(this)
                            onActivated: if (currentIndex === 1 && panel.document) panel.document.discover()
                        }
                        FeriaBrowserPicker {
                            id: device
                            objectName: "feriaPrintDevice"
                            visible: panel.usePrinter
                            label: qsTr("Printer")
                            model: panel.document ? panel.document.devices : []
                            currentIndex: panel.document ? panel.document.devices.indexOf(panel.selectedPrinter) : -1
                            onActivated: panel.selectedPrinter = currentText
                            onActiveFocusChanged: scroll.reveal(this)
                            displayText: panel.deviceReady ? currentText : panel.busy
                                ? qsTr("Looking for printers…") : count ? qsTr("Choose a printer") : qsTr("No printers found")
                        }
                        RowLayout {
                            visible: panel.usePrinter
                            Layout.fillWidth: true
                            spacing: 8
                            Caption { text: qsTr("Pages"); Layout.fillWidth: true }
                            Caption { text: qsTr("Copies"); Layout.preferredWidth: 60 }
                        }
                        RowLayout {
                            visible: panel.usePrinter
                            Layout.fillWidth: true
                            spacing: 8
                            Field {
                                id: range
                                objectName: "feriaPrintRange"
                                Layout.fillWidth: true
                                Layout.minimumWidth: 64
                                placeholderText: qsTr("All, or 1, 3-5")
                                maximumLength: 512
                                Accessible.name: qsTr("Pages to print. Leave blank for all pages.")
                                onActiveFocusChanged: scroll.reveal(this)
                            }
                            Field {
                                id: copies
                                Layout.preferredWidth: 60
                                text: "1"
                                maximumLength: 2
                                validator: IntValidator { bottom: 1; top: 20 }
                                Accessible.name: qsTr("Copies, from 1 to 20")
                                onActiveFocusChanged: scroll.reveal(this)
                            }
                        }
                        Caption {
                            visible: panel.usePrinter && !panel.waiting && !!panel.pageCount
                                && (!panel.validSelection || !copies.acceptableInput)
                            Layout.fillWidth: true
                            color: theme.gold
                            text: !panel.validSelection ? qsTr("Check page numbers.") : qsTr("Choose 1 to 20 copies.")
                        }
                        FeriaBrowserCheckBox {
                            id: grayscale
                            visible: panel.usePrinter
                            text: qsTr("Black and white")
                            onActiveFocusChanged: scroll.reveal(this)
                        }
                        Caption { text: qsTr("Paper size"); Layout.topMargin: 8 }
                        Choice {
                            id: paper
                            objectName: "feriaPrintPaper"
                            label: qsTr("Paper size")
                            model: ["A4", qsTr("Letter"), qsTr("Legal"), "A3", "A5"]
                            onActiveFocusChanged: scroll.reveal(this)
                        }
                        Caption { text: qsTr("Layout"); Layout.topMargin: 8 }
                        Choice {
                            id: orientation
                            objectName: "feriaPrintLayout"
                            label: qsTr("Layout")
                            model: [qsTr("Portrait"), qsTr("Landscape")]
                            onActiveFocusChanged: scroll.reveal(this)
                        }
                        FeriaBrowserCheckBox {
                            id: graphics
                            objectName: "feriaPrintGraphics"
                            Layout.topMargin: 6
                            text: qsTr("Background graphics")
                            onClicked: panel.changeOptions()
                            onActiveFocusChanged: scroll.reveal(this)
                        }
                        FeriaBrowserCheckBox {
                            id: headers
                            objectName: "feriaPrintHeaders"
                            text: qsTr("Headers and footers")
                            onClicked: panel.changeOptions()
                            onActiveFocusChanged: scroll.reveal(this)
                        }
                        FeriaBrowserCheckBox {
                            id: margins
                            objectName: "feriaPrintMargins"
                            text: qsTr("Use margins from the website")
                            onClicked: panel.changeOptions()
                            onActiveFocusChanged: scroll.reveal(this)
                        }
                    }
                }
                Caption {
                    visible: !!text
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    color: theme.gold
                    text: panel.notice || panel.requests.printError
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Item { Layout.fillWidth: true }
                    Action {
                        objectName: "feriaPrintCancel"
                        text: qsTr("Cancel")
                        enabled: !panel.submitting
                        onClicked: panel.close()
                    }
                    Action {
                        objectName: "feriaPrintConfirm"
                        text: panel.submitting ? qsTr("Sending…") : panel.usePrinter ? qsTr("Print") : qsTr("Save PDF")
                        enabled: panel.canSubmit
                        variant: "primary"
                        onClicked: {
                            if (!panel.canSubmit || !panel.requests.currentPrint()) return
                            if (!panel.usePrinter) { panel.requests.choosePdf(); return }
                            panel.submitting = panel.document.print(device.currentText, range.text, Number(copies.text), grayscale.checked)
                            if (!panel.submitting) panel.notice = qsTr("Check the printer and page selection.")
                        }
                    }
                }
            }
        }
    }
}
