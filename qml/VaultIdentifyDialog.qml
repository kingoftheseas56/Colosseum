// VaultIdentifyDialog — the small explicit identity gesture. The native VaultIdentifier remains
// the certainty gate; this surface is deliberately honest when no single offline candidate exists.
import QtQuick
import "CatalogDelivery.js" as CatalogDelivery
import QtQuick.Controls
import "TheatreApi.js" as TheatreApi
import "account" as Account

Popup {
    id: dialog
    objectName: "vaultIdentifyDialog"
    modal: true
    focus: true
    width: 590
    // Android on-screen keyboard: 0 everywhere else, so desktop geometry is unchanged.
    readonly property real keyboardOverlap: keyboardLoader.item ? keyboardLoader.item.keyboardOverlap : 0
    // Never taller than the window (a landscape phone is ~430 tall), and above the keyboard when it is up.
    height: parent ? Math.min(520, parent.height - keyboardOverlap - 24) : 520
    bottomMargin: keyboardOverlap > 0 ? keyboardOverlap + 12 : -1
    property string groupKey: ""
    property string titleText: ""
    property string kind: ""
    property string feedback: ""
    property string query: ""
    property var results: []
    property var searchProvider: null      // deterministic fixture seam; production uses context catalogues
    property var embeddedIdentity: ({})
    property int searchGeneration: 0
    signal identityChosen(string groupKey, var identity)

    function candidate(source, row) {
        row = row || {}
        var id = row.sourceId || row.id || row.tt || row.imdb_id || row.mal_id || row.gcdId || ""
        var title = row.title || row.name || row.title_english || "Untitled"
        if (source === "MAL") title = row.title_english || row.title || title
        var year = Number(row.year || row.releaseYear || 0)
        if (!year && row.releaseInfo) {
            var m = String(row.releaseInfo).match(/(19|20)\d{2}/)
            if (m) year = Number(m[0])
        }
        var sourceId = String(id)
        if (sourceId && sourceId.indexOf(":") < 0)
            sourceId = source.toLowerCase() + ":" + sourceId
        return {
            source: source,
            sourceId: sourceId,
            title: String(title),
            type: String(row.type || ""),
            year: year,
            synopsis: String(row.synopsis || row.description || row.overview || ""),
            coverUrl: String(row.coverUrl || row.cover || row.poster ||
                             (source === "IMDB" && id ? "https://live.metahub.space/poster/small/" + id + "/img" : "")),
            world: source === "IMDB" ? "Theatre" : source === "MAL" ? "Tankoban" :
                   source === "EPUB" ? "Biblio" : "Tankoban",
            detail: String(row.publisher || row.type || row.medium || source)
        }
    }

    function setRows(rows, source) {
        var out = []
        rows = rows || []
        for (var i = 0; i < rows.length; i++) {
            var row = rows[i]
            if (row && row.source && !source) out.push(row)
            else out.push(candidate(source, row))
        }
        dialog.results = out
        dialog.feedback = out.length ? "Choose the identity that matches this folder. Your files stay in place."
                                       : "No catalogue candidates yet. Try a shorter title."
    }

    function searchNow() {
        var text = String(dialog.query || "").trim()
        var generation = ++dialog.searchGeneration
        if (!text) { dialog.results = []; dialog.feedback = "Type a title to search."; return }
        var provider = dialog.searchProvider
        if (provider && provider.search) {
            var injected = provider.search(text, dialog.kind, function(rows) {
                if (generation === dialog.searchGeneration) setRows(rows)
            })
            if (injected && injected.length !== undefined && generation === dialog.searchGeneration)
                setRows(injected)
            return
        }
        if (dialog.kind === "book") {
            var embedded = dialog.embeddedIdentity || {}
            if (embedded.title) setRows([embedded], "EPUB")
            else setRows([], "EPUB")
            return
        }
        if (dialog.kind === "video") {
            var imdbRows = (typeof ImdbCatalog !== "undefined" && CatalogDelivery.available(ImdbCatalog))
                ? ImdbCatalog.search(text, 20) : []
            if (imdbRows.length) { setRows(imdbRows, "IMDB"); return }
            // Network is deliberately reachable only from this explicit video-miss branch.
            TheatreApi.searchTitle(text, function(metas) {
                if (generation === dialog.searchGeneration) setRows(metas, "IMDB")
            })
            return
        }
        var comicRows = (dialog.kind !== "manga" && typeof ComicsCatalog !== "undefined" && CatalogDelivery.available(ComicsCatalog))
            ? ComicsCatalog.search(text, 20) : []
        if (comicRows.length) { setRows(comicRows, "COMICS"); return }
        var malRows = (typeof MalCatalog !== "undefined" && CatalogDelivery.available(MalCatalog))
            ? MalCatalog.search(text, 20, "manga") : []
        setRows(malRows, "MAL")
    }

    Timer { id: remoteIdentifyTimer; interval: 75; onTriggered: if (dialog.opened) dialog.searchNow() }
    Connections {
        target: typeof ImdbCatalog !== "undefined" ? ImdbCatalog : null
        ignoreUnknownSignals: true
        function onRevisionChanged() { if (dialog.opened) remoteIdentifyTimer.restart() }
    }
    Connections {
        target: typeof ComicsCatalog !== "undefined" ? ComicsCatalog : null
        ignoreUnknownSignals: true
        function onRevisionChanged() { if (dialog.opened) remoteIdentifyTimer.restart() }
    }
    Connections {
        target: typeof MalCatalog !== "undefined" ? MalCatalog : null
        ignoreUnknownSignals: true
        function onRevisionChanged() { if (dialog.opened) remoteIdentifyTimer.restart() }
    }
    onOpened: {
        dialog.query = dialog.titleText
        dialog.searchNow()
        // Touch: the folder name is already searched, so the results show first; tapping the field opens the keyboard.
        if (Qt.platform.os !== "android") {
            queryField.forceActiveFocus()
            queryField.selectAll()
        }
    }

    background: Rectangle {
        radius: 16
        color: theme.panel
        border.width: 1
        border.color: theme.edge
        Loader {
            id: keyboardLoader
            active: dialog.opened && !!Overlay.overlay
            sourceComponent: Account.AccountKeyboardViewport {
                container: Overlay.overlay
                flick: contentFlick
            }
        }
    }
    VaultTheme { id: theme }

    // The content scrolls as one piece so a short window (or the keyboard) never hides the search field.
    contentItem: Flickable {
        id: contentFlick
        clip: true
        contentWidth: width
        contentHeight: contentColumn.implicitHeight + 48
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
    Column {
        id: contentColumn
        x: 24; y: 24
        width: contentFlick.width - 48
        spacing: 10
        Text {
            text: "Identify this Vault folder"
            color: theme.ink; font.family: theme.display; font.pixelSize: 24
        }
        Text {
            width: parent.width
            text: "Folder: " + (dialog.titleText || "Untitled folder")
            color: theme.gold; font.family: theme.ui; font.pixelSize: 14; font.weight: Font.DemiBold
            elide: Text.ElideRight
        }
        Text {
            width: parent.width
            text: dialog.feedback || "Search offline catalogues first. Your files stay in place."
            color: theme.inkDim; font.family: theme.ui; font.pixelSize: 12; wrapMode: Text.WordWrap
        }
        TextField {
            id: queryField
            objectName: "vaultIdentifyQuery"
            width: parent.width
            placeholderText: "Type a title"
            text: dialog.query
            selectByMouse: true
            KeyNavigation.tab: resultList.count > 0 ? resultList : cancelKey
            KeyNavigation.backtab: cancelKey
            Keys.onEscapePressed: (event) => { dialog.close(); event.accepted = true }
            onTextChanged: {
                if (dialog.query !== text) dialog.query = text
                if (dialog.visible) dialog.searchNow()
            }
        }
        ListView {
            id: resultList
            objectName: "vaultIdentifyResults"
            width: parent.width
            // 315 at the desktop height; with the Android keyboard up, leave room so Cancel stays inside.
            height: Math.max(60, dialog.height - 48 - 157 - (dialog.keyboardOverlap > 0 ? 32 : 0))
            clip: true
            spacing: 6
            model: dialog.results
            activeFocusOnTab: count > 0
            onCountChanged: {
                if (count <= 0) currentIndex = -1
                else if (currentIndex < 0) currentIndex = 0
                else if (currentIndex >= count) currentIndex = count - 1
            }
            KeyNavigation.tab: cancelKey
            KeyNavigation.backtab: queryField
            onActiveFocusChanged: if (activeFocus && count > 0 && currentIndex < 0) currentIndex = 0
            Keys.onPressed: (event) => resultKeys.handle(event)
            KeyboardCollectionController {
                id: resultKeys
                view: resultList
                orientation: "vertical"
                pageStep: 4
                onActivated: (index) => {
                    const row = dialog.results[index]
                    if (row) dialog.identityChosen(dialog.groupKey, row)
                }
            }
            delegate: Rectangle {
                objectName: "vaultIdentifyRow_" + index
                width: resultList.width
                height: 58
                radius: 9
                color: Qt.rgba(1, 1, 1, 0.05)
                border.width: resultList.activeFocus && resultList.currentIndex === index ? 2 : 1
                border.color: resultList.activeFocus && resultList.currentIndex === index ? theme.inkDim : theme.edge
                Image {
                    x: 8; y: 7; width: 44; height: 44
                    source: modelData.coverUrl || ""
                    fillMode: Image.PreserveAspectCrop
                    visible: source.length > 0
                    asynchronous: true
                }
                Column {
                    x: 62; y: 8; width: parent.width - 172; spacing: 2
                    Text {
                        width: parent.width
                        text: modelData.title || "Untitled"
                        color: theme.ink; font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        text: (modelData.year ? modelData.year + " · " : "") + (modelData.source || "") +
                              (modelData.detail ? " · " + modelData.detail : "")
                        color: theme.inkDim; font.family: theme.ui; font.pixelSize: 10
                        elide: Text.ElideRight
                    }
                }
                Rectangle {
                    objectName: "vaultIdentifyUse_" + index
                    anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter
                    width: useText.implicitWidth + 18; height: 32; radius: 8; color: theme.gold
                    Text { id: useText; anchors.centerIn: parent; text: "Use this"; color: "#151310"; font.pixelSize: 12; font.weight: Font.DemiBold }
                    MouseArea { anchors.fill: parent; onClicked: dialog.identityChosen(dialog.groupKey, modelData) }
                }
            }
        }
        Item { width: 1; height: 1 }
        Row {
            spacing: 10
            anchors.right: parent.right
            Rectangle {
                objectName: "vaultIdentifyCancel"
                width: cancelText.implicitWidth + 28; height: 36; radius: 9
                color: Qt.rgba(1, 1, 1, 0.06); border.width: 1; border.color: theme.edge
                Text { id: cancelText; anchors.centerIn: parent; text: "Cancel"; color: theme.inkDim; font.family: theme.ui; font.pixelSize: 13 }
                MouseArea { anchors.fill: parent; onClicked: dialog.close() }
                KeyboardAction {
                    id: cancelKey
                    anchors.fill: parent
                    pointerEnabled: false
                    accessibleName: "Cancel Vault identification"
                    KeyNavigation.tab: queryField
                    KeyNavigation.backtab: resultList.count > 0 ? resultList : queryField
                    onTriggered: dialog.close()
                }
            }
        }
    }
}
}
