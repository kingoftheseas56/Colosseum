pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import ".." as Colosseum
import "../account" as AccountUi

RowLayout {
    id: bar
    required property var accountStore
    property bool shortcuts: false
    readonly property var pinned: shortcuts && accountStore
        ? accountStore.browserBookmarks.filter(b => b.shortcut === true) : []
    readonly property bool shown: shortcuts ? pinned.length > 0
        : !!(accountStore && accountStore.browserPreferences && accountStore.browserPreferences.bookmarksBar)
    readonly property bool paged: shortcuts && pinned.length > 5
    signal editRequested(var row)
    signal openRequested(string url, bool newTab)
    signal siteWindowRequested(string url, int generation)
    signal libraryRequested()
    signal readingListRequested()
    spacing: 4
    Colosseum.Theme { id: theme }
    component BookmarkButton: AccountUi.AccountButton {
        id: button
        variant: bar.shortcuts ? "secondary" : "tab"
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
            leftPadding: 8; rightPadding: 8
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
    BookmarkButton {
        objectName: "feriaBookmarkBarAll"
        visible: !bar.shortcuts
        text: "Bookmarks"
        onClicked: bar.libraryRequested()
    }
    Rectangle { visible: !bar.shortcuts; Layout.preferredHeight: 18; width: 1; color: theme.edge }
    FeriaPageToolButton {
        visible: bar.paged
        iconSource: "../../assets/icons/lucide/arrow-left.svg"
        enabled: !list.atXBeginning
        helpText: "Previous shortcuts"
        onClicked: list.contentX = Math.max(0, list.contentX - list.width)
    }
    ListView {
        id: list
        objectName: bar.shortcuts ? "feriaNewTabShortcuts" : "feriaBookmarkBarList"
        Layout.fillWidth: true
        Layout.preferredHeight: bar.shortcuts ? 80 : 30
        orientation: ListView.Horizontal
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        spacing: bar.shortcuts ? 10 : 4
        model: !bar.visible || !bar.shown ? [] : bar.shortcuts ? bar.pinned : bar.accountStore.browserBookmarks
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
            objectName: (bar.shortcuts ? "feriaNewTabShortcut_" : "feriaBookmarkBar_") + index
            width: bar.shortcuts ? Math.floor((list.width + 10) / Math.max(1, Math.min(5, list.count))) - 10 : implicitWidth
            height: bar.shortcuts ? list.height : 30
            text: modelData.title || modelData.url
            topPadding: bar.shortcuts ? 35 : 0
            readonly property bool siteWindow: bar.shortcuts && modelData.siteWindow === true
            Accessible.description: siteWindow ? "Open site window. Middle-click to open a tab. Right-click to edit."
                : bar.shortcuts ? "Open bookmark. Right-click to edit shortcut." : ""
            Image {
                visible: link.siteWindow
                source: visible ? "../../assets/icons/lucide/picture-in-picture-2.svg" : ""
                sourceSize.width: 15; sourceSize.height: 15
                anchors { top: parent.top; right: parent.right; margins: 7 }
            }
            Text {
                anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 10 }
                visible: bar.shortcuts
                color: theme.gold
                font.family: theme.display
                font.pixelSize: 22
                font.weight: Font.DemiBold
                textFormat: Text.PlainText
                text: Array.from(String((link.siteWindow && link.modelData.title) || link.modelData.url || "")
                    .replace(/^https?:\/\/(www\.)?/i, "").trim())[0]?.toUpperCase() || ""
            }
            ToolTip.visible: hovered
            ToolTip.delay: 500
            ToolTip.text: (siteWindow ? "Open in site window · " : "") + String(modelData.url).replace(/&/g, "&amp;").replace(/</g, "&lt;")
            onClicked: {
                if (siteWindow) bar.siteWindowRequested(modelData.url, bar.accountStore.browserGeneration)
                else bar.openRequested(modelData.url, false)
            }
            onActiveFocusChanged: if (activeFocus) list.positionViewAtIndex(index, ListView.Contain)
            Keys.onMenuPressed: bar.editRequested(modelData)
            TapHandler {
                acceptedButtons: Qt.MiddleButton | Qt.RightButton
                onTapped: (point, button) => {
                    if (button === Qt.RightButton) bar.editRequested(link.modelData)
                    else bar.openRequested(link.modelData.url, true)
                }
            }
        }
        Text {
            visible: !bar.shortcuts && !list.count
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
        visible: !bar.shortcuts
        text: "Reading list"
        onClicked: bar.readingListRequested()
    }
    FeriaPageToolButton {
        visible: bar.paged
        iconSource: "../../assets/icons/lucide/arrow-left.svg"
        iconRotation: 180
        enabled: !list.atXEnd
        helpText: "More shortcuts"
        onClicked: list.contentX = Math.max(0, Math.min(list.contentWidth - list.width, list.contentX + list.width))
    }
}
