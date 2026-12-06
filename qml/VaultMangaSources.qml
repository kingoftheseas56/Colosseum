import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "MangaChapterGrouping.js" as Grouping

Item {
    id: sources
    property string groupKey: ""
    property string seriesId: ""
    property string seriesTitle: ""
    property var aliases: []
    property var library
    property var manga
    property var downloader
    property bool tankoyomiEnabled: false
    property bool chapterCatalogueEnabled: true
    readonly property string lookupKey: groupKey.length && seriesId.length && seriesTitle.length
        ? groupKey + "|" + seriesId + "|" + seriesTitle : ""
    readonly property string chapterLookupKey: chapterCatalogueEnabled ? lookupKey : ""
    property string requestId: ""
    property string providerSeriesId: ""
    property var catalogue: []
    property bool loading: false
    property string error: ""
    property int providerRevision: 0
    readonly property bool onlineEnabled: {
        const revision = providerRevision
        return tankoyomiEnabled && manga && typeof manga.chapterProviders === "function"
            && manga.chapterProviders("en").some(row => row.id === "weebcentral" && row.enabled === true)
    }
    readonly property var files: {
        const revision = library ? library.revision : 0
        if (!lookupKey.length || !library || typeof library.shelfItems !== "function") return []
        if (typeof library.matchedMangaFiles === "function") return library.matchedMangaFiles(groupKey, seriesId)
        return (library.shelfItems("comic", groupKey) || []).filter(file =>
            file.identityId === seriesId && !file.identitySuppressed)
    }
    readonly property var chapters: Grouping.withVaultChapterSources(catalogue, files)
    readonly property var volumes: Grouping.vaultVolumeSources(files)
    signal localChapterRequested(string path)
    signal onlineChapterRequested(string chapterId, string label)
    signal setupRequested()

    onChapterLookupKeyChanged: {
        requestId = ""
        catalogue = []
        providerSeriesId = ""
        error = ""
        loading = false
        picker.close()
        if (chapterLookupKey.length) lookupTimer.restart()
        else lookupTimer.stop()
    }
    Timer {
        id: lookupTimer
        interval: 0
        onTriggered: {
            if (!sources.manga || typeof sources.manga.weebChapterCatalogue !== "function") {
                sources.error = qsTr("The chapter catalogue is unavailable.")
                return
            }
            sources.loading = true
            sources.requestId = "vault-tankoban|" + Date.now() + "|" + Math.random()
            sources.manga.weebChapterCatalogue(sources.requestId,
                {title: sources.seriesTitle, aliases: sources.aliases})
        }
    }
    Connections {
        target: sources.manga
        ignoreUnknownSignals: true
        function onChapterConfigurationChanged() { ++sources.providerRevision }
        function onWeebChapterCatalogueResults(id, providerId, rows) {
            if (!sources.requestId.length || id !== sources.requestId) return
            sources.requestId = ""
            sources.providerSeriesId = providerId
            sources.catalogue = rows
            sources.loading = false
        }
        function onWeebChapterCatalogueFailed(id, message) {
            if (!sources.requestId.length || id !== sources.requestId) return
            sources.requestId = ""
            sources.error = message
            sources.loading = false
        }
    }
    function chapter(id) {
        return chapters.find(row => String(row.id) === id)
    }
    function hasDownload(id) {
        return downloader && typeof downloader.statusOf === "function"
            && (downloader.statusOf(id) || ({})).state === "done"
    }
    function readOnline(id, label) {
        if (onlineEnabled || hasDownload(id)) onlineChapterRequested(id, label)
        else setupRequested()
    }
    function selectChapter(id, label) {
        const row = chapter(id)
        if (row && row.vaultSource) {
            picker.chapterId = id
            picker.chapterLabel = label
            picker.open()
        } else {
            readOnline(id, label)
        }
    }

    VaultTheme { id: theme }
    Popup {
        id: picker
        objectName: "vaultMangaChapterSources"
        anchors.centerIn: parent
        width: Math.min(460, parent.width - 32)
        padding: 20
        modal: true
        focus: true
        property string chapterId: ""
        property string chapterLabel: ""
        readonly property var selected: sources.chapter(chapterId)
        readonly property var files: selected ? selected.vaultSources : []
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        background: Rectangle { radius: 16; color: theme.panel; border.color: theme.edge }
        onOpened: localActions.itemAt(0)?.forceActiveFocus(Qt.TabFocusReason)
        contentItem: ColumnLayout {
            spacing: 12
            Text {
                Layout.fillWidth: true
                text: picker.chapterLabel
                color: theme.ink
                font.family: theme.display
                font.pixelSize: 23
                wrapMode: Text.Wrap
            }
            ScrollView {
                id: localScroll
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(copies.implicitHeight, 216)
                contentWidth: availableWidth
                Column {
                    id: copies
                    width: localScroll.availableWidth
                    spacing: 6
                    Repeater {
                        id: localActions
                        model: picker.files
                        delegate: VaultLibraryButton {
                            required property int index
                            required property var modelData
                            objectName: index === 0 ? "vaultMangaMySource" : "vaultMangaMySource_" + index
                            width: copies.width
                            readonly property var parts: String(modelData.path).split(/[\\/]/)
                            text: picker.files.length === 1 ? qsTr("My Source")
                                : qsTr("My Source %1 · %2").arg(index + 1).arg(parts.slice(-2).join(" / "))
                            onClicked: {
                                const path = modelData.path
                                picker.close()
                                sources.localChapterRequested(path)
                            }
                        }
                    }
                }
            }
            VaultLibraryButton {
                Layout.fillWidth: true
                text: sources.hasDownload(picker.chapterId) ? qsTr("Read downloaded chapter")
                    : sources.onlineEnabled ? qsTr("Read from Weeb Central") : qsTr("Set up Tankoyomi")
                onClicked: {
                    picker.close()
                    sources.readOnline(picker.chapterId, picker.chapterLabel)
                }
            }
        }
    }
}
