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
    readonly property string choice: shortcuts ? accountStore?.browserPreferences?.newTabShortcuts || "saved" : ""
    readonly property bool frequent: choice === "frequent"
    readonly property var pinned: !shortcuts || !accountStore || choice === "none" ? []
        : frequent ? accountStore.browserMostVisited?.sites || []
        : accountStore.browserBookmarks.filter(b => b.shortcut === true)
    readonly property bool shown: shortcuts ? pinned.length > 0
        : !!(accountStore && accountStore.browserPreferences && accountStore.browserPreferences.bookmarksBar)
    readonly property bool paged: shortcuts && pinned.length > 5
    property var sourceEntry: null
    signal editRequested(var row)
    signal openRequested(string url, bool newTab)
    signal siteWindowRequested(string url, int generation)
    signal libraryRequested()
    signal readingListRequested()
    signal message(string text)
    function toggleBar() {
        if (shortcuts || !accountStore) return
        if (!accountStore.setBrowserPreference("bookmarksBar", !shown))
            message("Could not toggle the bookmarks bar.")
    }
    property var dragFrom: null
    property var dragTo: null
    readonly property int revision: accountStore?.browserBookmarkRevision || 0
    function cancelDrag() {
        dragFrom = null
        dragTo = null
    }
    function targetAt(button, location) {
        if (!dragFrom) return
        const p = button.mapToItem(list, location.x, location.y)
        const target = p.x >= 0 && p.x < list.width && p.y >= -4 && p.y < list.height + 4
            ? list.itemAt(p.x + list.contentX, list.height / 2) : null
        dragTo = target && target.modelData.url !== dragFrom.url
            ? {url:target.modelData.url, after:p.x + list.contentX > target.x + target.width / 2} : null
    }
    function finishDrag() {
        const from = dragFrom, to = dragTo
        cancelDrag()
        if (!from || !to || !visible || !accountStore) return
        // The write may recreate the button that currently owns the pointer.
        Qt.callLater(function() {
            if (!bar || !bar.visible || !bar.accountStore || bar.accountStore !== from.store) return
            if (!bar.accountStore.organizeBrowserBookmarks(from.generation, from.revision,
                [from.url], to.after ? "after" : "before", to.url))
                bar.message("Couldn't move this bookmark. Check the current list.")
        })
    }
    onRevisionChanged: cancelDrag()
    onChoiceChanged: cancelDrag()
    onAccountStoreChanged: cancelDrag()
    onVisibleChanged: if (!visible) cancelDrag()
    onPinnedChanged: if (sitesMenu?.visible) sitesMenu.close()
    FeriaMenu {
        id: sitesMenu
        objectName: bar.shortcuts ? "feriaFrequentMenu" : ""
        property string site: ""
        property int generation: -1
        function current() {
            return bar.visible && bar.frequent && generation === bar.accountStore?.browserGeneration
                && bar.pinned.some(row => row.url === site)
        }
        FeriaMenuAction {
            objectName: "feriaFrequentNewTab"
            text: "Open in new tab"
            colors: sitesMenu.menuColors
            onTriggered: if (sitesMenu.current()) bar.openRequested(sitesMenu.site, true)
        }
        FeriaMenuAction {
            objectName: "feriaFrequentHide"
            text: "Hide from new tabs"
            colors: sitesMenu.menuColors
            onTriggered: {
                if (!sitesMenu.current()) return
                if (bar.accountStore.hideFrequentSite(sitesMenu.generation, sitesMenu.site))
                    bar.message("Site hidden. Restore it in Settings under New tab shortcuts.")
                else bar.message("Couldn't hide this site.")
            }
        }
    }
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
        interactive: !bar.dragFrom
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
            opacity: bar.dragFrom?.url === modelData.url ? 0.55 : 1
            Accessible.description: siteWindow ? "Open site window. Middle-click to open a tab. Right-click to edit."
                : bar.frequent ? "Frequently visited site. Right-click for options."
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
            ToolTip.visible: hovered && !bar.dragFrom
            ToolTip.delay: 500
            ToolTip.text: (siteWindow ? "Open in site window · " : "") + String(modelData.url).replace(/&/g, "&amp;").replace(/</g, "&lt;")
            onClicked: {
                if (siteWindow) bar.siteWindowRequested(modelData.url, bar.accountStore.browserGeneration)
                else bar.openRequested(modelData.url, false)
            }
            onActiveFocusChanged: if (activeFocus) list.positionViewAtIndex(index, ListView.Contain)
            function options(x, y) {
                if (!bar.frequent) { bar.editRequested(modelData); return }
                if (!bar.visible || !bar.accountStore) return
                const pos = link.mapToItem(bar, x, y)
                sitesMenu.site = modelData.url
                sitesMenu.generation = bar.accountStore.browserGeneration
                sitesMenu.popup(pos.x, pos.y)
            }
            ContextMenu.onRequested: point => options(point.x, point.y)
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && event.modifiers === Qt.ShiftModifier)) {
                    event.accepted = true
                    options(12, height)
                }
            }
            DragHandler {
                id: drag
                target: null
                enabled: !bar.frequent && !!bar.accountStore?.organizeBrowserBookmarks && list.count > 1
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                acceptedButtons: Qt.LeftButton
                acceptedModifiers: Qt.NoModifier
                onActiveChanged: {
                    if (active) {
                        bar.dragFrom = {url:link.modelData.url, store:bar.accountStore,
                            generation:bar.accountStore.browserGeneration, revision:bar.revision}
                        bar.targetAt(link, centroid.position)
                    } else bar.finishDrag()
                }
                onCentroidChanged: if (active) bar.targetAt(link, centroid.position)
                onCanceled: bar.cancelDrag()
            }
            Rectangle {
                visible: bar.dragTo?.url === link.modelData.url
                width: 3
                radius: 1
                height: parent.height
                x: bar.dragTo?.after ? parent.width - width : 0
                color: theme.gold
            }
            FeriaLinkClick {
                sourceEntry: bar.sourceEntry
                linkUrl: link.modelData.url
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
