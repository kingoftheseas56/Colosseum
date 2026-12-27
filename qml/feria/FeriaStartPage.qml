pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import "../account" as AccountUi
import ".." as Colosseum

// One local new-tab surface for both presentations. The toolbar binds all
// input, suggestions and actions to the tab in this particular window.
Rectangle {
    id: landing
    required property var toolbar
    readonly property bool privateBrowsing: !!toolbar.sourceEntry?.descriptor.privateBrowsing
    readonly property bool compact: width < 420 || height < 280
    signal openRequested(string url, bool newTab)
    signal editRequested(var row)
    signal sectionRequested(string name)
    signal message(string text)
    function focusAddress() { if (visible) field.forceActiveFocus() }
    function clear() { field.clear() }
    color: theme.biblioWashTop
    clip: true
    Colosseum.Theme { id: theme }
    MouseArea { anchors.fill: parent; onClicked: landing.focusAddress() }
    ColumnLayout {
        anchors.centerIn: parent
        width: Math.max(0, Math.min(608, parent.width - (landing.compact ? 24 : 64)))
        spacing: landing.compact ? 12 : 20
        Text {
            Layout.alignment: Qt.AlignHCenter
            Layout.maximumWidth: parent.width
            visible: landing.height >= 156 && landing.width >= 228
            text: landing.privateBrowsing ? "Private browsing" : "Feria Browser"
            elide: Text.ElideRight
            color: theme.ink
            font.family: theme.display
            font.pixelSize: landing.compact ? 23 : landing.width < 700 ? 32 : 40
            font.weight: Font.DemiBold
        }
        FeriaAddressInput {
            id: field
            Layout.fillWidth: true
            z: 1
            start: true
            toolbar: landing.toolbar
            availableHeight: landing.height - parent.y - y - inputHeight - 18
        }
        Text {
            Layout.fillWidth: true
            visible: landing.privateBrowsing && landing.height >= 248 && landing.width >= 256
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            text: "These tabs share a temporary session. History and tabs are not saved. Downloads and bookmarks you choose to keep stay on this device."
            color: theme.inkDim
            font.family: theme.ui
            font.pixelSize: 13
        }
        FeriaBookmarksBar {
            Layout.alignment: Qt.AlignHCenter
            Layout.fillWidth: false
            Layout.preferredWidth: Math.min(Math.max(0, landing.width - 64), 608, Math.max(1, pinned.length) * 146 - 10)
            visible: shown && landing.height >= 370 && landing.width >= 530
            shortcuts: true
            sourceEntry: landing.toolbar.sourceEntry
            accountStore: landing.visible && !landing.privateBrowsing ? landing.toolbar.accountStore : null
            onMessage: text => landing.message(text)
            onSiteWindowRequested: (url, generation) => {
                if (landing.visible && !landing.privateBrowsing
                        && !landing.toolbar.deck.openSiteWindow(url, generation, landing.toolbar.sourceEntry))
                    landing.message("Could not open this site window.")
            }
            onOpenRequested: (url, newTab) => landing.openRequested(url, newTab)
            onEditRequested: row => landing.editRequested(row)
        }
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            visible: implicitWidth <= parent.width && landing.height >= 300
            spacing: 10
            Repeater {
                model: ["Tabs", "Bookmarks", "History", "Settings"]
                delegate: AccountUi.AccountButton {
                    required property string modelData
                    objectName: "feriaStart" + modelData
                    implicitWidth: Math.max(42, contentItem.implicitWidth + 28)
                    implicitHeight: 36
                    Layout.minimumWidth: implicitWidth
                    text: modelData
                    variant: "link"
                    onClicked: landing.sectionRequested(modelData.toLowerCase())
                }
            }
        }
    }
}
