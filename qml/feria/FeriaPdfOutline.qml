pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi

ColumnLayout {
    id: panel
    objectName: "feriaPdfOutline"
    required property int pageIndex
    required property var document
    property var headings: null
    readonly property bool editing: filter.activeFocus
    function back() {
        if (filter.activeFocus && filter.text) filter.clear()
        else dismissed()
    }
    signal jump(var entry)
    signal dismissed()
    spacing: 6
    visible: false
    function show() {
        if (!headings) headings = document.outline()
        visible = true
        filter.forceActiveFocus()
        filter.selectAll()
    }
    onVisibleChanged: if (!visible) filter.clear()
    Colosseum.Theme { id: theme }
    RowLayout {
        Layout.fillWidth: true
        Text {
            text: "Document outline"
            Layout.fillWidth: true
            color: theme.ink
            font.family: theme.ui
            font.pixelSize: 15
            font.weight: Font.DemiBold
        }
        FeriaPageToolButton {
            objectName: "feriaCloseOutline"
            iconSource: "../../assets/icons/lucide/x.svg"
            helpText: "Close outline"
            onClicked: panel.dismissed()
        }
    }
    TextField {
        id: filter
        objectName: "feriaPdfOutlineFilter"
        Layout.fillWidth: true
        implicitHeight: 36
        placeholderText: "Find a heading"
        Accessible.name: placeholderText
        placeholderTextColor: theme.inkDimmer
        leftPadding: 12; rightPadding: 10
        selectByMouse: true
        color: theme.ink
        maximumLength: 256
        font.family: theme.ui; font.pixelSize: 13
        background: Rectangle { radius: 9; color: theme.glassTint; border.color: filter.activeFocus ? theme.gold : theme.edge }
        Keys.onDownPressed: list.incrementCurrentIndex()
        Keys.onUpPressed: list.decrementCurrentIndex()
        Keys.onEscapePressed: { if (text) clear(); else panel.dismissed() }
        onAccepted: if (list.currentIndex >= 0) panel.jump(list.model[list.currentIndex])
    }
    ListView {
        id: list
        objectName: "feriaPdfOutlineList"
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 2
        boundsBehavior: Flickable.StopAtBounds
        model: {
            const search = filter.text.trim().toLowerCase()
            return !panel.headings ? [] : search ? panel.headings.filter(x => x.title.toLowerCase().includes(search))
                                                  : panel.headings
        }
        onModelChanged: currentIndex = count ? 0 : -1
        highlightMoveDuration: 70
        ScrollBar.vertical: Colosseum.HouseScrollBar { flick: list }
        Text {
            visible: !list.count
            width: parent.width - 12
            y: 10
            wrapMode: Text.Wrap
            color: theme.inkDim
            font.family: theme.ui
            font.pixelSize: 13
            text: panel.headings?.length ? "No matching headings." : "This PDF has no outline."
        }
        delegate: AccountUi.AccountButton {
            id: entry
            required property int index
            required property var modelData
            objectName: "feriaPdfHeading_" + index
            width: list.width - 12
            height: 38
            leftPadding: 10; rightPadding: 10
            variant: "secondary"
            Accessible.name: modelData.title + ", page " + (modelData.page + 1)
            onActiveFocusChanged: if (activeFocus) list.currentIndex = index
            onClicked: panel.jump(modelData)
            contentItem: RowLayout {
                spacing: 8
                Text {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.leftMargin: Math.min(5, entry.modelData.depth) * 12
                    text: entry.modelData.title
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: entry.modelData.page === panel.pageIndex ? theme.gold : theme.ink
                    font.family: theme.ui; font.pixelSize: 13
                }
                Text {
                    text: entry.modelData.page + 1
                    color: theme.inkDim
                    font.family: theme.ui; font.pixelSize: 12
                }
            }
            background: Rectangle {
                radius: 7
                color: entry.hovered || entry.activeFocus || (filter.activeFocus && entry.ListView.isCurrentItem)
                    ? theme.glassHi : "transparent"
                border.color: entry.activeFocus ? theme.gold : "transparent"
            }
        }
    }
}
