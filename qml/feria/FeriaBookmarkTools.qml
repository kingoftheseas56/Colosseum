pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs as Dialogs
import ".." as Colosseum
import "../account" as AccountUi

RowLayout {
    id: tools
    required property var accountStore
    required property var deck
    required property int generation
    required property int total
    property bool readingOnly: false
    property string folder: ""
    property bool savingTabs: false
    property int transferGeneration: -1
    readonly property var folders: {
        if (!visible || !accountStore) return []
        const set = new Set()
        for (const row of accountStore.browserBookmarks || [])
            if (row.folder) set.add(row.folder)
        return Array.from(set).sort((a, b) => a.localeCompare(b))
    }
    signal message(string text)
    signal changed()
    spacing: 6
    Colosseum.Theme { id: theme }

    function reset() {
        folder = ""
        readingOnly = false
        savingTabs = false
        transferGeneration = -1
        transfer.close()
        folderMenu.close()
        manage.close()
    }
    function startBatch() {
        if (!accountStore || !deck || accountStore.browserGeneration !== generation) return
        batchFolder.text = folder || Qt.formatDate(new Date(), "yyyy-MM-dd")
        savingTabs = true
        batchFolder.forceActiveFocus()
        batchFolder.selectAll()
    }
    function saveTabs() {
        if (!savingTabs || !accountStore || !deck || accountStore.browserGeneration !== generation) return
        const result = accountStore.bookmarkBrowserTabs(generation, deck.tabDescriptors(), batchFolder.text)
        savingTabs = false
        report(result)
    }
    function report(result) {
        if (!result.ok) {
            message(({
                "read-failed": "Choose a local bookmarks HTML file.",
                "too-large": "Choose a bookmarks file under 32 MB.",
                "invalid-format": "Expected bookmark HTML with up to 20,000 entries.",
                "stale-account": "Profile changed. Open Bookmarks again."
            })[result.reason] || "Could not save bookmarks.")
            return
        }
        changed()
        message("Added " + result.added + " · Skipped " + result.skipped
                + (result.full ? " · Bookmark limit reached." : ""))
    }
    function chooseFile(exporting) {
        transferGeneration = generation
        transfer.fileMode = exporting ? Dialogs.FileDialog.SaveFile : Dialogs.FileDialog.OpenFile
        transfer.title = exporting ? "Export bookmarks" : "Import browser bookmarks"
        transfer.open()
    }
    Dialogs.FileDialog {
        id: transfer
        defaultSuffix: "html"
        nameFilters: ["Bookmark files (*.html *.htm)"]
        onAccepted: {
            const stamp = tools.transferGeneration
            tools.transferGeneration = -1
            if (!tools.visible || !tools.accountStore || stamp !== tools.accountStore.browserGeneration) return
            if (fileMode === Dialogs.FileDialog.SaveFile) {
                tools.message(tools.accountStore.exportBrowserBookmarks(stamp, selectedFile)
                              ? "Bookmarks exported" : "Could not export bookmarks.")
            } else tools.report(tools.accountStore.importBrowserBookmarks(stamp, selectedFile))
        }
        onRejected: tools.transferGeneration = -1
    }

    component ActionButton: AccountUi.AccountButton {
        id: action
        implicitWidth: Math.max(66, contentItem.implicitWidth + 20)
        implicitHeight: 34
        variant: "tab"
        Accessible.name: text
        contentItem: Text {
            textFormat: Text.PlainText
            text: action.text
            color: action.enabled ? theme.ink : theme.inkDimmer
            font.family: theme.ui
            font.pixelSize: 13
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
    }
    ActionButton {
        objectName: "feriaBookmarkReadingFilter"
        text: "Reading list"
        selected: tools.readingOnly
        visible: !tools.savingTabs
        onClicked: tools.readingOnly = !tools.readingOnly
    }
    ActionButton {
        id: chooseFolder
        objectName: "feriaBookmarkFolderFilter"
        text: (tools.folder || "All folders") + "  ▾"
        Layout.fillWidth: true
        Layout.minimumWidth: 60
        selected: !!tools.folder
        visible: !tools.savingTabs
        onClicked: folderMenu.open()
        Popup {
            id: folderMenu
            objectName: "feriaBookmarkFolderMenu"
            y: chooseFolder.height + 3
            width: Math.max(190, chooseFolder.width)
            height: Math.min(208, folderList.contentHeight + 12)
            focus: true
            padding: 6
            background: Rectangle { color: theme.biblioWashTop; border.color: theme.edge; radius: 10 }
            contentItem: ListView {
                id: folderList
                clip: true
                model: [""].concat(tools.folders)
                ScrollBar.vertical: Colosseum.HouseScrollBar { flick: folderList }
                delegate: ActionButton {
                    required property string modelData
                    required property int index
                    width: folderList.width - 12
                    objectName: "feriaBookmarkFolder_" + index
                    text: modelData || "All folders"
                    selected: modelData === tools.folder
                    onClicked: { tools.folder = modelData; folderMenu.close() }
                }
                Keys.onReturnPressed: if (currentItem) currentItem.click()
            }
            onOpened: folderList.forceActiveFocus()
        }
    }
    ActionButton {
        objectName: "feriaBookmarkAll"
        text: "Save all tabs"
        visible: !tools.savingTabs
        onClicked: tools.startBatch()
        ToolTip.visible: hovered
        ToolTip.text: "Save regular tabs to a folder. Private tabs are skipped."
    }
    ActionButton {
        id: manageButton
        objectName: "feriaBookmarkManage"
        text: "Manage  ▾"
        visible: !tools.savingTabs
        onClicked: manage.open()
        Popup {
            id: manage
            x: manageButton.width - width
            y: manageButton.height + 3
            width: 228
            padding: 8
            focus: true
            background: Rectangle { color: theme.biblioWashTop; border.color: theme.edge; radius: 10 }
            contentItem: ColumnLayout {
                spacing: 4
                ActionButton {
                    id: barToggle
                    objectName: "feriaBookmarkBarToggle"
                    Layout.fillWidth: true
                    readonly property bool shown: !!(tools.accountStore && tools.accountStore.browserPreferences.bookmarksBar)
                    text: shown ? "Hide bookmarks bar" : "Show bookmarks bar"
                    onClicked: {
                        manage.close()
                        if (!tools.accountStore.setBrowserPreference("bookmarksBar", !shown))
                            tools.message("Could not update the bookmarks bar.")
                    }
                }
                ActionButton {
                    objectName: "feriaBookmarkImport"
                    Layout.fillWidth: true
                    text: "Import from HTML"
                    onClicked: { manage.close(); tools.chooseFile(false) }
                }
                ActionButton {
                    objectName: "feriaBookmarkExport"
                    Layout.fillWidth: true
                    enabled: tools.total > 0
                    text: "Export to HTML"
                    onClicked: { manage.close(); tools.chooseFile(true) }
                }
            }
            onOpened: barToggle.forceActiveFocus()
        }
    }
    TextField {
        id: batchFolder
        objectName: "feriaBookmarkTabsFolder"
        visible: tools.savingTabs
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        implicitHeight: 34
        maximumLength: 240
        leftPadding: 10
        rightPadding: 10
        font.family: theme.ui
        font.pixelSize: 13
        color: theme.ink
        placeholderTextColor: theme.inkDim
        placeholderText: "Folder for regular tabs"
        Accessible.name: placeholderText
        background: Rectangle { radius: 8; color: theme.glassTint; border.color: batchFolder.activeFocus ? theme.gold : theme.edge }
        onAccepted: tools.saveTabs()
        Keys.onEscapePressed: tools.savingTabs = false
    }
    ActionButton {
        visible: tools.savingTabs
        objectName: "feriaSaveTabBookmarks"
        text: "Save regular tabs"
        onClicked: tools.saveTabs()
    }
    ActionButton { visible: tools.savingTabs; text: "Cancel"; onClicked: tools.savingTabs = false }
}
