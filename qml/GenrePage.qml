// GenrePage — the genre BROWSE page for the Tankoban / manga lane. Recreates MyAnimeList's genre
// listing (reference: myanimelist.net/manga/genre/2/Adventure) in the house glass. Approved mock:
// mocks/genre.html. Data: GenreApi.js (Jikan / MAL, keyless). Cards route into MangaSeries.qml by title.
//
// PROTOTYPE harness:  qml.exe qml/_genrecheck.qml   (loads this page with a live genre)
//
// Signature: the genre is its OWN art — its top covers wash behind the title (GenreMosaic doctrine),
// and the rank ordinal encodes the by-readers popularity sort (real info, not decoration).
import QtQuick
import QtQuick.Window
import QtQuick.Controls as Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts
import "GenreApi.js" as Api
import "WallpaperApi.js" as Wallpapers

Item {
    id: root
    property real contentBottomInset: 0
    anchors.fill: parent

    // shell contract (mirrors UniversePage / the world-page layers)
    property Item backdrop: null
    property string genreName: "Adventure"
    property string sortMode: "readers"          // "readers" (MAL members) | "score"
    property Component resultDelegate: null
    property real resultHeight: 174
    property real bottomInset: 0
    property var siblingGenres: Api.siblings()
    property string genreContext: "TANKOBAN · MANGA · "
    property string genreKind: "GENRE"
    property string genreTitle: genreName
    property string catalogSummary: ""
    property string filterPlaceholder: ""
    property alias filterText: filterField.text
    signal genreRequested(string name)
    readonly property bool suppliedResults: resultDelegate !== null

    property bool compact: false                  // view toggle: false = detailed cards, true = covers
    // Task 9: global Explicit Content preference (Main.qml binds it on this standalone layer).
    // Sexually-explicit ONLY — Berserk (R+), Ecchi, horror, violent work stay visible; only
    // Policy's EXPLICIT_TAGS (Hentai/Erotica/pornography) gate when the preference is off.
    property bool showExplicitContent: false
    signal backRequested()
    signal minimizeRequested()
    signal fullscreenRequested()
    signal closeRequested()
    signal searchClicked()
    signal seriesRequested(string title, string malId)
    signal exploreRequested()                     // the "Explore" pill → host opens the full genre index

    Theme { id: theme }
    Keys.priority: Keys.AfterItem
    readonly property bool tvMode: root.Window.window?.televisionMode === true
    KeyboardSpatialNavigator {
        id: genreNav
        root: root.tvMode ? parent : null
        editableVerticalExit: true
        titleSections: [genreChrome, genres, filterField, listingControls, grid]
    }
    Keys.onPressed: event => {
        if (root.tvMode && genreNav.handleTitleArrow(event)) event.accepted = true
        else if (!event.accepted) pageScrollKeys.handle(event)
    }
    Keys.onReleased: (event) => pageScrollKeys.handleRelease(event)

    property var genreData: ({ count: 0, desc: "", cards: [], montage: [] })
    property bool loading: true
    property bool ready: false

    function reload() {
        if (!root.ready || root.suppliedResults) return
        root.loading = true
        // MalCatalog passed IN: the API is a .pragma library and can't see context
        // properties — the page has context access, so it hands the object down.
        Api.loadGenre(root.genreName, root.sortMode, function(p) {
            if (p) root.genreData = p
            root.loading = false
        }, typeof MalCatalog !== "undefined" ? MalCatalog : null, root.showExplicitContent)
    }
    Component.onCompleted: { root.ready = true; reload() }
    onGenreNameChanged: {
        if (!root.ready) return
        if (root.suppliedResults) {
            filterField.clear()
            page.contentY = 0
        } else {
            reload()
        }
    }

    function takeKeyboardFocus() { backAction.focusControl() }
    function openGenre(name) {
        if (root.suppliedResults) root.genreRequested(name)
        else root.genreName = name
    }
    function focusFilter() {
        const y = filterField.mapToItem(page.contentItem, 0, 0).y
        if (y < page.contentY + 52 || y + filterField.height > page.contentY + page.height)
            page.contentY = Math.max(0, Math.min(page.contentHeight - page.height, y - 62))
        filterField.forceActiveFocus()
    }
    onSortModeChanged: reload()
    onShowExplicitContentChanged: reload()

    // ---- the page's own wallpaper (it's a layer floating over the shell) ----
    Item {
        id: wall
        anchors.fill: parent
        // Live shell wallpaper (the user's pick), mirrored from the shell's wall item.
        // The bundled default only paints when no backdrop was injected (harness runs).
        ShaderEffectSource {
            anchors.fill: parent
            sourceItem: root.backdrop
            live: true
            hideSource: false
            visible: root.backdrop !== null
        }
        Image { anchors.fill: parent; visible: root.backdrop === null
                source: Wallpapers.defaultBackgroundSource(typeof Content !== "undefined" ? Content : null)
                fillMode: Image.PreserveAspectCrop; cache: true }
        Rectangle { anchors.fill: parent; color: Qt.rgba(0.03,0.04,0.07,0.84) }
    }

    Flickable {
        id: page
        anchors.fill: parent
        anchors.bottomMargin: root.bottomInset
        contentWidth: width
        contentHeight: col.implicitHeight + 44 + root.contentBottomInset
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Controls.ScrollBar.vertical: HouseScrollBar { flick: page }

        Column {
            id: col
            width: page.width
            spacing: 0

            // ===== HERO — the genre as its own art =====
            Item {
                id: hero
                width: parent.width
                height: root.suppliedResults && width < 700 ? 218 : 300

                // montage: the genre's own top covers, washed behind the title
                Row {
                    id: montage
                    anchors.fill: parent
                    Repeater {
                        model: root.genreData.montage
                        delegate: Item {
                            required property string modelData
                            width: montage.width / Math.max(1, root.genreData.montage.length)
                            height: montage.height
                            clip: true
                            Image {
                                anchors.fill: parent; source: modelData
                                fillMode: root.suppliedResults ? Image.PreserveAspectFit : Image.PreserveAspectCrop
                                verticalAlignment: root.suppliedResults ? Image.AlignVCenter : Image.AlignTop
                                cache: true; asynchronous: true
                            }
                        }
                    }
                }
                // legibility scrims — dark left (where text sits) fading right, plus a bottom wash
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0;  color: Qt.rgba(0.03,0.027,0.055,0.97) }
                        GradientStop { position: 0.55; color: Qt.rgba(0.03,0.027,0.055,0.62) }
                        GradientStop { position: 1.0;  color: Qt.rgba(0.03,0.027,0.055,0.40) }
                    }
                }
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.0;  color: "transparent" }
                        GradientStop { position: 0.62; color: "transparent" }
                        GradientStop { position: 1.0;  color: Qt.rgba(0.03,0.027,0.055,0.95) }
                    }
                }

                // hero text
                Column {
                    anchors.left: parent.left; anchors.bottom: parent.bottom
                    anchors.leftMargin: theme.margin; anchors.bottomMargin: 30
                    width: Math.min(parent.width - theme.margin * 2, 760)
                    spacing: 0

                    Row {
                        spacing: 7
                        Text { text: root.genreContext; color: theme.inkDimmer
                               font.family: theme.ui; font.pixelSize: 12; font.letterSpacing: 2.4; font.weight: Font.DemiBold }
                        Text { text: root.genreKind; color: theme.gold
                               font.family: theme.ui; font.pixelSize: 12; font.letterSpacing: 2.4; font.bold: true }
                    }
                    Text {
                        width: parent.width
                        text: root.genreTitle; color: theme.ink
                        textFormat: Text.PlainText
                        font.family: theme.display; font.pixelSize: 72; font.letterSpacing: -1
                        fontSizeMode: root.suppliedResults ? Text.HorizontalFit : Text.FixedSize
                        minimumPixelSize: 26
                        topPadding: 8
                    }
                    Text {
                        text: root.genreData.desc
                        visible: text.length > 0
                        color: theme.inkDim; font.family: theme.display; font.italic: true
                        font.pixelSize: 18; font.weight: Font.Light
                        lineHeight: 1.42; wrapMode: Text.WordWrap
                        width: parent.width; topPadding: 14
                        maximumLineCount: 3; elide: Text.ElideRight
                    }
                    Row {
                        spacing: 16; topPadding: 20
                        Rectangle { width: 34; height: 3; radius: 2; color: theme.gold
                                    anchors.verticalCenter: parent.verticalCenter }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.StyledText
                            font.family: theme.ui; font.pixelSize: 14
                            text: root.suppliedResults ? root.catalogSummary : root.loading
                                  ? "<font color='#9a99a5'>Loading…</font>"
                                  : "<b><font color='#f7f7f5'>" + root.genreData.count.toLocaleString()
                                    + "</font></b> <font color='#c9c8d0'>titles · sorted by "
                                    + (root.sortMode === "score" ? "score" : "readers") + "</font>"
                        }
                    }
                }
            }

            // ===== body =====
            Column {
                id: catalogueBody
                x: theme.margin; width: Math.max(0, parent.width - theme.margin * 2)
                spacing: 0; topPadding: 20

                // ---- sibling-genre hop ----
                Flow {
                    id: genres
                    width: parent.width; spacing: 9
                    Repeater {
                        model: root.siblingGenres
                        delegate: Rectangle {
                            required property string modelData
                            readonly property bool selected: modelData === root.genreName
                            height: 34; radius: 17
                            width: gpl.implicitWidth + 28
                            color: selected ? Qt.rgba(0.94,0.77,0.29,0.16)
                                      : (gpMa.containsMouse ? theme.glassHi : theme.glassTint)
                            border.width: 1
                            border.color: selected ? Qt.rgba(0.94,0.77,0.29,0.5) : theme.edge
                            Text {
                                id: gpl; anchors.centerIn: parent; text: modelData
                                color: selected ? theme.gold : (gpMa.containsMouse ? theme.ink : theme.inkDim)
                                font.family: theme.ui; font.pixelSize: 13
                                font.weight: selected ? Font.DemiBold : Font.Normal
                            }
                            MouseArea {
                                id: gpMa; anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: if (!parent.selected) root.openGenre(modelData)
                            }
                            KeyboardAction {
                                objectName: "genreSibling_" + modelData
                                anchors.fill: parent; pointerEnabled: false
                                focusEnabled: !root.tvMode || !parent.selected
                                accessibleName: "Open " + modelData + " genre"
                                focusRadius: 17
                                onTriggered: if (!parent.selected) root.openGenre(modelData)
                            }
                        }
                    }
                    Rectangle {
                        visible: !root.suppliedResults
                        height: 34; radius: 17
                        width: exploreLabel.implicitWidth + 30
                        color: exploreMa.containsMouse ? Qt.rgba(0.94,0.77,0.29,0.18) : theme.glassTint
                        border.width: 1
                        border.color: exploreMa.containsMouse ? Qt.rgba(0.94,0.77,0.29,0.55) : Qt.rgba(0.94,0.77,0.29,0.32)
                        Text {
                            id: exploreLabel
                            anchors.centerIn: parent
                            text: "Explore"
                            color: theme.gold
                            font.family: theme.ui; font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }
                        MouseArea {
                            id: exploreMa; anchors.fill: parent; hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.exploreRequested()
                        }
                        KeyboardAction {
                            anchors.fill: parent; pointerEnabled: false; accessibleName: "Explore genres"
                            focusRadius: 17; onTriggered: root.exploreRequested()
                        }
                    }
                }

                Item { width: 1; height: 24 }

                Basic.TextField {
                    id: filterField
                    objectName: "genreCategorySearch"
                    visible: root.filterPlaceholder.length > 0
                    width: Math.min(parent.width, 420)
                    height: 44
                    placeholderText: root.filterPlaceholder
                    Accessible.name: placeholderText
                    color: theme.ink
                    placeholderTextColor: theme.inkDim
                    font.family: theme.ui
                    font.pixelSize: 14
                    background: Rectangle {
                        radius: 10
                        color: theme.glassTint
                        border.color: filterField.activeFocus ? theme.gold : theme.edge
                    }
                    Keys.onDownPressed: event => {
                        if (root.tvMode) event.accepted = genreNav.handleTitleArrow(event)
                        else if (grid.currentIndex >= 0) grid.forceActiveFocus()
                        else event.accepted = false
                    }
                    Keys.onSelectPressed: event => {
                        event.accepted = root.tvMode
                        if (event.accepted && !event.isAutoRepeat) Qt.inputMethod.show()
                    }
                    Keys.onEscapePressed: root.backRequested()
                }

                // ---- listing controls ----
                Item {
                    id: listingControls
                    visible: !root.suppliedResults
                    width: parent.width; height: 40; y: 0
                    Item { height: 26 }
                    Text {
                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                        text: root.sortMode === "score" ? "TOP RATED" : "MOST READ"
                        color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                        font.weight: Font.DemiBold; font.letterSpacing: 1.6
                    }
                    Row {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        spacing: 12
                        // sort: readers ⇄ score (real — reloads)
                        Rectangle {
                            height: 36; radius: 10; width: srt.implicitWidth + 28
                            color: srtMa.containsMouse ? theme.glassHi : theme.glassTint
                            border.width: 1; border.color: theme.edge
                            Text {
                                id: srt; anchors.centerIn: parent
                                textFormat: Text.StyledText
                                font.family: theme.ui; font.pixelSize: 13
                                text: "<font color='#c9c8d0'>Sorted by </font><b><font color='#f7f7f5'>"
                                      + (root.sortMode === "score" ? "Score" : "Readers") + "</font></b> ⇅"
                            }
                            MouseArea {
                                id: srtMa; anchors.fill: parent; hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.sortMode = (root.sortMode === "score") ? "readers" : "score"
                            }
                            KeyboardAction {
                                anchors.fill: parent; pointerEnabled: false; accessibleName: "Change sort order"
                                focusRadius: 10; onTriggered: root.sortMode = (root.sortMode === "score") ? "readers" : "score"
                            }
                        }
                        // view: detailed ⇄ covers
                        Row {
                            Repeater {
                                model: [ { c: false, g: "▤" }, { c: true, g: "▦" } ]
                                delegate: Rectangle {
                                    required property var modelData
                                    width: 38; height: 36
                                    color: (root.compact === modelData.c) ? theme.glassHi : theme.glassTint
                                    border.width: 1; border.color: theme.edge
                                    Text { anchors.centerIn: parent; text: modelData.g
                                           color: (root.compact === modelData.c) ? theme.ink : theme.inkDimmer
                                           font.pixelSize: 15 }
                                    MouseArea { id: gridModeHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                                onClicked: root.compact = modelData.c }
                                    KeyboardAction {
                                        anchors.fill: parent; pointerEnabled: false
                                        accessibleName: modelData.c ? "Cover grid view" : "Detailed grid view"
                                        focusRadius: 4; onTriggered: root.compact = modelData.c
                                    }
                                }
                            }
                        }
                    }
                }

                Item { width: 1; height: 18 }

                // ---- the card grid ----
                Grid {
                    id: grid
                    property int currentIndex: root.genreData.cards.length > 0 ? 0 : -1
                    width: parent.width
                    columns: root.compact ? Math.max(2, Math.floor(width / 150))
                                          : Math.max(1, Math.floor(width / 470))
                    focusPolicy: root.genreData.cards.length > 0 ? Qt.TabFocus : Qt.NoFocus
                    Keys.onPressed: (event) => cardKeys.handle(event)
                    KeyboardCollectionController {
                        id: cardKeys
                        view: grid
                        orientation: "grid"
                        columns: Math.max(1, grid.columns)
                        count: root.genreData.cards.length
                        contextEnabled: !root.compact && !root.suppliedResults
                        positionIndexFn: function(index) {
                            const host = cardRepeater.itemAt(index)
                            if (!host) return
                            const p = host.mapToItem(page.contentItem, 0, 0)
                            if (p.y < page.contentY + 56) page.contentY = Math.max(0, p.y - 56)
                            else if (p.y + host.height > page.contentY + page.height - 24)
                                page.contentY = Math.min(Math.max(0, page.contentHeight - page.height), p.y + host.height - page.height + 24)
                        }
                        onActivated: (index) => {
                            const host = cardRepeater.itemAt(index)
                            if (!host || !host.item) return
                            if (root.suppliedResults) host.item.focusActions()
                            else host.item.open(host.item.card.title)
                        }
                        onContextRequested: (index) => { const host = cardRepeater.itemAt(index); if (host && host.item && host.item.toggleLibrary) host.item.toggleLibrary() }
                    }
                    columnSpacing: 18; rowSpacing: 18
                    readonly property real cellW: (width - (columns - 1) * columnSpacing) / columns

                    Repeater {
                        id: cardRepeater
                        model: root.genreData.cards
                        delegate: Loader {
                            id: resultHost
                            required property var modelData
                            required property int index
                            width: grid.cellW
                            Binding on height {
                                when: root.suppliedResults
                                value: root.resultHeight
                            }
                            readonly property real viewportY: catalogueBody.y + grid.y + y - page.contentY
                            active: !root.suppliedResults || (viewportY + height >= -page.height * 0.5
                                                            && viewportY <= page.height * 1.5)
                            sourceComponent: root.resultDelegate || (root.compact ? coverTile : detailCard)
                            onLoaded: {
                                item.card = modelData
                                if (root.suppliedResults)
                                    item.selected = Qt.binding(() => grid.activeFocus && grid.currentIndex === resultHost.index)
                                else
                                    item.rank = index + 1
                            }
                            onModelDataChanged: if (item) item.card = modelData
                            Connections {
                                target: item
                                ignoreUnknownSignals: true
                                function onOpen(t) { root.seriesRequested(t, String(resultHost.modelData.malId || "")) }
                            }
                        }
                    }
                }

                // ---- empty / loading states ----
                Text {
                    visible: !root.loading && root.genreData.cards.length === 0
                    text: root.suppliedResults ? qsTr("No matching add-ons") : "Nothing in this genre yet — try another."
                    color: theme.inkDimmer; font.family: theme.display; font.italic: true; font.pixelSize: 16
                    topPadding: 30
                }

                Item { width: 1; height: 44 }
            }
        }
    }

    ScrollGlide { id: pageGlide; flick: page }
    KeyboardScrollController {
        id: pageScrollKeys
        flick: page
        glide: pageGlide
        arrowScrolling: false
    }

    // ---- fixed back / system controls over the page (mirrors UniversePage) ----
    Item {
        id: genreChrome
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
        height: 52; z: 30
        BackAction {
            id: backAction
            variant: "capsule"; tip: "Back"
            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; anchors.leftMargin: 22
            onTriggered: root.backRequested()
        }
        Row {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; anchors.rightMargin: 26
            spacing: 20
            Image { source: "../assets/icons/search.svg"; width: 17; height: 17; opacity: 0.7
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.suppliedResults ? root.focusFilter() : root.searchClicked()
                    }
                    KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: qsTr("Search"); onTriggered: root.suppliedResults ? root.focusFilter() : root.searchClicked() } }
            Image { visible: Qt.platform.os !== "android" && Window.window?.androidHost !== true; source: "../assets/icons/minimize.svg"; width: 17; height: 17; opacity: 0.7
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.minimizeRequested()
                    }
                    KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: "Minimize"; onTriggered: root.minimizeRequested() } }
            Image { visible: Qt.platform.os !== "android" && Window.window?.androidHost !== true; source: (typeof WindowMode !== "undefined" && WindowMode.shellWindowed) ? "../assets/icons/fullscreen.svg" : "../assets/icons/fullscreen-exit.svg"; width: 17; height: 17; opacity: 0.7
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.fullscreenRequested()
                    }
                    KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: "Toggle fullscreen"; onTriggered: root.fullscreenRequested() } }
            Image { visible: Qt.platform.os !== "android" && Window.window?.androidHost !== true; source: "../assets/icons/power.svg"; width: 17; height: 17; opacity: 0.7
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.closeRequested()
                    }
                    KeyboardAction { anchors.fill: parent; pointerEnabled: false; accessibleName: "Close"; onTriggered: root.closeRequested() } }
        }
    }

    // ════════════ the rich detailed card (MAL's card, in glass) ════════════
    Component {
        id: detailCard
        Rectangle {
            id: dc
            objectName: "genreDetailCard_" + rank
            property var card: ({})
            property int rank: 0
            readonly property bool keyboardSelected: grid.activeFocus && grid.currentIndex === dc.rank - 1
            function toggleLibrary() { libraryButton.added = !libraryButton.added }
            signal open(string title)
            height: 210; radius: 16
            color: dcMa.containsMouse || dc.keyboardSelected ? theme.glassHi : theme.glassTint
            border.width: dc.keyboardSelected ? 2 : 1
            border.color: dc.keyboardSelected ? theme.gold : (dcMa.containsMouse ? Qt.rgba(1,1,1,0.28) : theme.edge)

            Text {
                anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 12
                text: dc.rank < 10 ? "0" + dc.rank : "" + dc.rank
                color: theme.inkDimmer; font.family: theme.display; font.pixelSize: 15
                opacity: 0.7; z: 2
            }

            RowLayout {
                anchors.fill: parent; anchors.margins: 16; spacing: 16
                // cover
                Rectangle {
                    Layout.preferredWidth: 96; Layout.preferredHeight: 140
                    Layout.alignment: Qt.AlignTop
                    radius: 8; clip: true
                    gradient: Gradient {
                        GradientStop { position: 0; color: dc.card.c1 || "#33445d" }
                        GradientStop { position: 1; color: dc.card.c2 || "#0c1118" }
                    }
                    Image { anchors.fill: parent; source: dc.card.cover || ""
                            fillMode: Image.PreserveAspectCrop; cache: true; asynchronous: true }
                }
                // body
                ColumnLayout {
                    Layout.fillWidth: true; Layout.fillHeight: true; spacing: 0
                    Text {
                        Layout.fillWidth: true
                        text: dc.card.title || ""; color: theme.ink
                        font.family: theme.display; font.pixelSize: 18; font.weight: Font.Medium
                        font.letterSpacing: -0.2; lineHeight: 1.08
                        wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                        rightPadding: 22
                    }
                    Text {
                        Layout.fillWidth: true; topPadding: 6
                        text: [dc.card.type, dc.card.year, dc.card.status].filter(function(s){return s}).join(" · ")
                              + "  ·  " + (dc.card.metaCounts || "")
                        color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                        elide: Text.ElideRight
                    }
                    // genre chips (current genre lit gold)
                    Flow {
                        Layout.fillWidth: true; topPadding: 9; spacing: 5
                        Repeater {
                            model: dc.card.genres || []
                            delegate: Rectangle {
                                required property string modelData
                                readonly property bool selected: modelData === root.genreName
                                height: 19; radius: 6; width: chl.implicitWidth + 16
                                color: selected ? Qt.rgba(0.94,0.77,0.29,0.16) : Qt.rgba(1,1,1,0.05)
                                border.width: 1
                                border.color: selected ? Qt.rgba(0.94,0.77,0.29,0.45) : Qt.rgba(1,1,1,0.10)
                                Text { id: chl; anchors.centerIn: parent; text: modelData
                                       color: selected ? theme.gold : theme.inkDim
                                       font.family: theme.ui; font.pixelSize: 11 }
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true; Layout.fillHeight: true; topPadding: 10
                        text: dc.card.synopsis || ""
                        color: theme.inkDim; font.family: theme.display; font.pixelSize: 13
                        font.weight: Font.Light; lineHeight: 1.4
                        wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight
                        clip: true
                    }
                    // foot
                    RowLayout {
                        Layout.fillWidth: true; Layout.topMargin: 12; spacing: 13
                        Row {
                            spacing: 5
                            Text { text: "★"; color: theme.gold; font.pixelSize: 13
                                   anchors.verticalCenter: parent.verticalCenter }
                            Text { text: (dc.card.score !== null && dc.card.score !== undefined) ? dc.card.score : "—"
                                   color: theme.ink; font.family: theme.ui; font.pixelSize: 14; font.weight: Font.DemiBold
                                   anchors.verticalCenter: parent.verticalCenter }
                        }
                        Text { text: (dc.card.members || "0") + " readers"
                               color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 13 }
                        Text { Layout.fillWidth: true; text: dc.card.authors || ""
                               color: theme.inkDimmer; font.family: theme.ui; font.pixelSize: 12
                               elide: Text.ElideRight }
                        // + Library (self-contained added state until the library store lands)
                        Rectangle {
                            id: libraryButton
                            property bool added: false
                            height: 28; radius: 9; width: addl.implicitWidth + 22
                            color: added ? Qt.rgba(0.94,0.77,0.29,0.16)
                                         : (addMa.containsMouse ? theme.glassHi : Qt.rgba(1,1,1,0.05))
                            border.width: 1
                            border.color: added ? Qt.rgba(0.94,0.77,0.29,0.5) : theme.edge
                            Text { id: addl; anchors.centerIn: parent
                                   text: parent.added ? "✓ In Library" : "+ Library"
                                   color: parent.added ? theme.gold : theme.inkDim
                                   font.family: theme.ui; font.pixelSize: 13; font.weight: Font.DemiBold }
                            MouseArea { id: addMa; anchors.fill: parent; hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: dc.toggleLibrary() }
                            KeyboardAction {
                                id: libraryKeyboard
                                anchors.fill: parent
                                pointerEnabled: false
                                accessibleName: "Toggle library for " + String(dc.card.title || "title")
                                onTriggered: dc.toggleLibrary()
                            }
                        }
                    }
                }
            }
            MouseArea {
                id: dcMa; anchors.fill: parent; hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                // don't steal clicks from the in-card buttons
                propagateComposedEvents: true
                onClicked: dc.open(dc.card.title)
            }
            Behavior on color { ColorAnimation { duration: 130 } }
        }
    }

    // ════════════ the compact cover tile (covers view) ════════════
    Component {
        id: coverTile
        Item {
            id: ct
            property var card: ({})
            property int rank: 0
            signal open(string title)
            height: ct.width * 1.46 + 26
            Rectangle {
                id: cv
                width: parent.width; height: parent.width * 1.46
                radius: 10; clip: true
                border.width: 1; border.color: ctMa.containsMouse ? theme.gold : Qt.rgba(1,1,1,0.08)
                scale: ctMa.containsMouse ? 1.03 : 1.0
                Behavior on scale { NumberAnimation { duration: 130 } }
                gradient: Gradient {
                    GradientStop { position: 0; color: ct.card.c1 || "#33445d" }
                    GradientStop { position: 1; color: ct.card.c2 || "#0c1118" }
                }
                Image { anchors.fill: parent; source: ct.card.cover || ""
                        fillMode: Image.PreserveAspectCrop; cache: true; asynchronous: true }
                // score pill
                Rectangle {
                    anchors.top: parent.top; anchors.right: parent.right; anchors.margins: 7
                    height: 20; radius: 6; width: scl.implicitWidth + 14
                    color: Qt.rgba(0,0,0,0.62)
                    Text { id: scl; anchors.centerIn: parent
                           text: "★ " + ((ct.card.score !== null && ct.card.score !== undefined) ? ct.card.score : "—")
                           color: theme.gold; font.family: theme.ui; font.pixelSize: 11; font.weight: Font.DemiBold }
                }
            }
            Text {
                anchors.top: cv.bottom; anchors.topMargin: 7
                width: parent.width; text: ct.card.title || ""
                color: theme.ink; font.family: theme.ui; font.pixelSize: 13
                wrapMode: Text.WordWrap; maximumLineCount: 1; elide: Text.ElideRight
            }
            MouseArea { id: ctMa; anchors.fill: parent; hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor; onClicked: ct.open(ct.card.title) }
        }
    }
}
