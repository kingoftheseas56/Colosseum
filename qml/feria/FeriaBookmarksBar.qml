pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi

RowLayout {
    id: bar
    required property var accountStore
    readonly property bool shown: !!(accountStore && accountStore.browserPreferences
                                    && accountStore.browserPreferences.bookmarksBar)
    signal openRequested(string url, bool newTab)
    signal libraryRequested()
    signal readingListRequested()
    spacing: 4
    Colosseum.Theme { id: theme }
    component BookmarkButton: AccountUi.AccountButton {
        id: button
        variant: "tab"
        implicitWidth: Math.min(190, contentItem.implicitWidth + 26)
        implicitHeight: 30
        Accessible.name: text
        contentItem: Text {
            text: button.text
            textFormat: Text.PlainText
            font.family: theme.ui
            font.pixelSize: 13
            color: theme.ink
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
    BookmarkButton {
        objectName: "feriaBookmarkBarAll"
        text: "Bookmarks"
        onClicked: bar.libraryRequested()
    }
    Rectangle { Layout.preferredHeight: 18; width: 1; color: theme.edge }
    ListView {
        id: list
        objectName: "feriaBookmarkBarList"
        Layout.fillWidth: true
        Layout.preferredHeight: 30
        orientation: ListView.Horizontal
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        spacing: 4
        model: bar.visible && bar.shown ? bar.accountStore.browserBookmarks : []
        keyNavigationEnabled: true
        WheelHandler {
            onWheel: event => {
                const delta = event.pixelDelta.x || event.pixelDelta.y || event.angleDelta.x || event.angleDelta.y
                list.contentX = Math.max(0, Math.min(list.contentWidth - list.width, list.contentX - delta))
                event.accepted = true
            }
        }
        delegate: BookmarkButton {
            id: link
            required property int index
            required property var modelData
            objectName: "feriaBookmarkBar_" + index
            text: modelData.title || modelData.url
            ToolTip.visible: hovered
            ToolTip.delay: 500
            ToolTip.text: String(modelData.url)
            onClicked: bar.openRequested(modelData.url, false)
            onActiveFocusChanged: if (activeFocus) list.positionViewAtIndex(index, ListView.Contain)
            TapHandler {
                acceptedButtons: Qt.MiddleButton
                onTapped: bar.openRequested(link.modelData.url, true)
            }
        }
        Text {
            visible: !list.count
            anchors.verticalCenter: parent.verticalCenter
            leftPadding: 12
            text: "Save the current page with Ctrl+D"
            color: theme.inkDim
            font.family: theme.ui
            font.pixelSize: 12
        }
    }
    BookmarkButton {
        objectName: "feriaBookmarkBarReading"
        text: "Reading list"
        onClicked: bar.readingListRequested()
    }
}
