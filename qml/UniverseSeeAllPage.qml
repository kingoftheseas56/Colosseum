import QtQuick
import QtQuick.Controls.Basic as Basic

FocusScope {
    id: page

    property var pin: null
    property string titleFamily: ""
    property bool squareArtwork: false
    property bool fitArtwork: false
    property bool focusSearch: false
    property var artworkResolver: null
    signal backRequested()
    signal itemRequested(var item)

    readonly property var items: pin?.items || []
    readonly property var visibleItems: query ? items.filter(item =>
        String(item.title || item.caption || "").toLowerCase().includes(query)) : items
    readonly property bool compact: width < 720
    readonly property real gutter: width <= 480 ? 16 : compact ? 26 : 56
    property string query: ""
    property real unfilteredOffset: 0

    Theme { id: theme }

    function applySearch(value) {
        const next = value.trim().toLowerCase()
        if (next === query) return
        if (next && !query)
            unfilteredOffset = wall.contentY - wall.originY
        query = next
        Qt.callLater(function() {
            if (page.query !== next) return
            wall.forceLayout()
            if (next) {
                wall.currentIndex = wall.count > 0 ? 0 : -1
                wall.positionViewAtBeginning()
            } else {
                const end = Math.max(0, wall.contentHeight - wall.height)
                wall.contentY = wall.originY + Math.max(0, Math.min(page.unfilteredOffset, end))
            }
        })
    }

    Component.onCompleted: {
        if (page.focusSearch)
            Qt.callLater(search.forceActiveFocus, Qt.PopupFocusReason)
        else
            wall.forceActiveFocus()
    }
    Keys.onEscapePressed: page.backRequested()

    Rectangle {
        anchors.fill: parent
        color: "#101017"
    }
    PosterAtmosphere { anchors.fill: parent; universeLighting: true }

    Item {
        id: header
        width: parent.width
        height: Math.max(heading.y + heading.height, search.y + search.height) + (page.compact ? 16 : 23)

        BackAction {
            id: back
            objectName: "universeSeeAllBack"
            variant: "capsule"
            tip: qsTr("Back")
            x: page.gutter
            y: 16
            onTriggered: page.backRequested()
        }

        Column {
            id: heading
            x: page.gutter
            y: back.y + back.height + (page.compact ? 10 : 20)
            width: header.width - page.gutter * 2 - (page.compact ? 0 : search.width + 30)
            spacing: 5

            Text {
                width: parent.width
                text: page.pin?.title || ""
                textFormat: Text.PlainText
                color: theme.ink
                font.family: page.titleFamily || theme.display
                font.pixelSize: theme.fontSize(page.compact ? 29 : 46)
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                Accessible.role: Accessible.Heading
            }

            Text {
                objectName: "universeSeeAllCount"
                color: theme.inkDim
                font.family: theme.ui
                font.pixelSize: theme.fontSize(13)
                text: page.query
                    ? qsTr("%1 of %2 titles").arg(page.visibleItems.length).arg(page.items.length)
                    : page.items.length === 1 ? qsTr("1 title") : qsTr("%1 titles").arg(page.items.length)
            }
        }

        Basic.TextField {
            id: search
            objectName: "universeSeeAllSearch"
            width: page.compact ? header.width - page.gutter * 2 : 260
            height: 42
            x: page.compact ? page.gutter : header.width - page.gutter - width
            y: page.compact ? heading.y + heading.height + 14 : heading.y + heading.height - height
            leftPadding: 15
            rightPadding: clear.visible ? clear.width : 15
            placeholderText: qsTr("Search this shelf")
            placeholderTextColor: theme.inkDim
            color: theme.ink
            selectionColor: theme.gold
            selectedTextColor: "#101017"
            font.family: theme.ui
            font.pixelSize: theme.fontSize(14)
            Accessible.name: placeholderText
            onTextChanged: page.applySearch(text)
            onAccepted: wall.forceActiveFocus()
            Keys.onEscapePressed: event => {
                if (search.length) search.clear()
                else event.accepted = false
            }

            background: Rectangle {
                radius: height / 2
                color: "#1a1b25"
                border.width: 1
                border.color: search.activeFocus ? theme.gold : theme.edge
            }

            KeyboardAction {
                id: clear
                objectName: "universeSeeAllClearSearch"
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: 44
                visible: search.length > 0
                accessibleName: qsTr("Clear search")
                onTriggered: {
                    search.clear()
                    search.forceActiveFocus()
                }
                Text {
                    anchors.centerIn: parent
                    text: "×"
                    color: clear.interactionActive ? theme.gold : theme.inkDim
                    font.pixelSize: theme.fontSize(21)
                }
            }
        }

        Rectangle {
            x: page.gutter
            width: header.width - page.gutter * 2
            anchors.bottom: parent.bottom
            height: 1
            color: theme.edge
        }
    }

    CataloguePosterGrid {
        id: wall
        readonly property string keyboardArtwork: currentItem?.ambientArtwork || ""
        objectName: "universeSeeAllPosterWall"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: header.bottom
        anchors.bottom: parent.bottom
        anchors.leftMargin: page.gutter
        anchors.rightMargin: Math.max(4, page.gutter - 12)
        anchors.topMargin: page.compact ? 14 : 24
        anchors.bottomMargin: 16
        columnCount: Math.max(page.compact ? 2 : 3, Math.floor(width / (page.compact ? 152 : 188)))
        visualProfile: "gallery"
        squareArtwork: page.squareArtwork
        fitArtwork: page.fitArtwork
        artworkResolver: page.artworkResolver
        items: page.visibleItems
        emptyMessage: page.query ? qsTr("No matching titles.") : qsTr("This shelf is empty.")
        onItemRequested: item => page.itemRequested(item)
    }
}
