import QtQuick
import ".."
import "VinylCardPresentation.js" as Presentation

Item {
    id: root
    objectName:"vinylSpin"
    property var songs: []
    property var albums: []
    property var artists: []
    property string view: "songs"
    property var worldData: null
    property Item backdrop: null
    property Flickable pageFlick: null
    property VinylWallpaperFrost frost: null
    readonly property bool hasSongPanel: !scrolling && pageItems.length > 0
    readonly property real songInsetX: 12
    readonly property real songInsetY: 10
    property int page:0
    readonly property var items: view==="albums" ? albums : view==="artists" ? artists : songs
    readonly property bool narrowPortrait: Window.window?.narrowPortrait === true
    readonly property bool albumGrid: narrowPortrait && view === "albums"
    readonly property bool portraitSongs: narrowPortrait && view === "songs"
    readonly property int columns: !narrowPortrait || view === "artists" ? 3 : albumGrid ? 2 : 1
    readonly property int pageSize: 12
    readonly property int pageCount: Math.ceil((items ? items.length : 0)/pageSize)
    readonly property var pageItems: items ? items.slice(page*pageSize,(page+1)*pageSize) : []
    readonly property int currentPage:page
    // All Spin views share the paged line panel; the rail never scrolls.
    readonly property bool scrolling: false
    readonly property int firstIndex: page*pageSize
    readonly property bool canGoBack: page > 0
    readonly property bool canGoNext: page + 1 < pageCount
    implicitHeight: header.height + (grid.height > 0
        ? 20 + grid.height + (hasSongPanel ? 2 * songInsetY : 0) : 0)
    signal activateRequested(var item, int index)
    signal openRequested(var item, int index)
    signal radioRequested(var item)
    signal feedbackRequested(var item,string action)
    onViewChanged: { if(["songs","albums","artists"].indexOf(view)<0) view="songs"; page=0; rail.contentX=0; }
    function step(direction) { page += direction; }
    onPageCountChanged:clampPage()
    onPageChanged:clampPage()
    function clampPage() { var bounded=Math.max(0,Math.min(page,pageCount-1)); if(page!==bounded) page=bounded; }
    function artwork(value) { return worldData && typeof worldData.artwork==="function" ? worldData.artwork(value) : String(value || ""); }
    function albumYear(item) {
        var record = item.record || item.album || {}, hints = item.hints || {};
        var values = [item.year, item.releaseYear, item.releaseDate,
                      record.year, record.releaseYear, record.releaseDate, hints.year, hints.releaseDate];
        for (var i = 0; i < values.length; ++i) {
            var match = String(values[i] || "").trim().match(/^([1-9]\d{3})(?:$|[-/])/);
            if (match) return match[1];
        }
        return "";
    }
    function firstGenre(values) {
        if (!values) return "";
        if (typeof values === "string") return values.trim();
        if (typeof values.length !== "number") {
            if (values.tag && typeof values.tag !== "string") return firstGenre(values.tag);
            var name = values.name || values.title || values.tag;
            return typeof name === "string" ? name.trim() : "";
        }
        for (var i = 0; i < values.length; ++i) {
            var genre = firstGenre(values[i]);
            if (genre) return genre;
        }
        return "";
    }
    function lineDetail(item) {
        if (view === "songs")
            return Presentation.artist(item)+(item.albumTitle ? " \u00b7 "+item.albumTitle : "");
        if (view === "albums") {
            var artist = Presentation.artist(item) || Presentation.names(item.artists);
            return [artist, albumYear(item)].filter(value => !!value).join(" \u00b7 ");
        }
        return firstGenre(item.tags) || firstGenre(item.genres) || firstGenre(item.genre);
    }
    function secondaryRequested(item, index) {
        if (view === "artists") radioRequested(item);
        else if (view === "albums") activateRequested(item, index);
    }
    Theme { id:theme }
    component PageArrow: KeyboardAction {
        id: arrow
        property string glyph: ""
        implicitWidth: 30; implicitHeight: 30
        focusRadius: 15
        Rectangle {
            anchors.fill: parent; radius: 15
            color: arrow.interactionActive ? theme.glassHi : "#0dffffff"
            border.width: 1; border.color: "#1affffff"
        }
        Text {
            anchors.centerIn: parent; anchors.verticalCenterOffset: -1
            text: arrow.glyph; textFormat: Text.PlainText; color: theme.inkDim
            opacity: arrow.enabled ? 1 : 0.35
            font.family: theme.ui; font.pixelSize: 18
        }
    }
    Item {
        id:header
        width:parent.width; height:root.narrowPortrait ? 74 : 38
        Text { id:spinTitle; y:root.narrowPortrait ? (38-height)/2 : (parent.height-height)/2; text:qsTr("The Spin"); textFormat:Text.PlainText; color:theme.ink; font.family:theme.display; font.pixelSize:24 }
        Rectangle { x:switcher.x-4; y:switcher.y-4; width:switcher.width+8; height:switcher.height+8; radius:12; color:Qt.rgba(1,1,1,0.045); border.width:1; border.color:Qt.rgba(1,1,1,26/255) }
        Row {
            id:switcher
            objectName:"vinylSpinSwitch"
            readonly property string view:root.view
            x:root.narrowPortrait ? 4 : spinTitle.width+22; y:root.narrowPortrait ? 42 : 4
            spacing:6
            Repeater {
                model:[{key:"songs",label:qsTr("Songs")},{key:"albums",label:qsTr("Albums")},{key:"artists",label:qsTr("Artists")}]
                delegate:VinylWorldButton {
                    required property var modelData
                    objectName:"vinylSpinSwitch_"+modelData.key
                    label:modelData.label; selected:root.view===modelData.key; backdrop:root.backdrop
                    height:28
                    onTriggered:root.view=modelData.key
                }
            }
        }
        Row {
            anchors.right:parent.right; y:root.narrowPortrait ? 4 : (parent.height-height)/2; spacing:6
            PageArrow { objectName:"vinylSpinPrevious"; glyph:"\u2039"; accessibleName:qsTr("Previous"); enabled:root.canGoBack; onTriggered:root.step(-1) }
            PageArrow { objectName:"vinylSpinNext"; glyph:"\u203a"; accessibleName:qsTr("Next"); enabled:root.canGoNext; onTriggered:root.step(1) }
        }
    }
    Loader {
        y: header.height + 20
        width: root.width
        height: grid.height + 2 * root.songInsetY
        active: root.hasSongPanel
        sourceComponent: VinylFrostedSurface {
            objectName: "vinylQuickPicksFrost"
            frost: root.frost
            radius: 15
        }
    }
    Flickable {
        id:rail
        objectName:"vinylSpinRail"
        x:0; y:header.height + 20
        width:root.width
        height:grid.y + grid.height + (root.hasSongPanel ? root.songInsetY : 0)
        contentWidth:grid.x + grid.width
        contentHeight:height
        clip:root.scrolling
        interactive:root.scrolling
        flickableDirection:Flickable.HorizontalFlick
        boundsBehavior:Flickable.StopAtBounds
    Grid {
        id:grid
        objectName:"vinylSpinGrid"
        x: root.hasSongPanel ? root.songInsetX : 0
        y: root.hasSongPanel ? root.songInsetY : 0
        columns:root.columns
        columnSpacing:20
        rowSpacing:8
        Repeater {
            model:root.pageItems.length
            delegate:Loader {
                id:entry
                readonly property var modelData: root.pageItems[index] || ({})
                onModelDataChanged: if (item && item.dismissContextMenu) item.dismissContextMenu()
                required property int index
                readonly property int itemIndex:root.firstIndex+index
                width: Math.max(0, (root.width - 2 * root.songInsetX - (root.columns - 1) * grid.columnSpacing) / root.columns)
                height:item ? item.implicitHeight : 0
                sourceComponent:songRow
                Component {
                    id:songRow
                    KeyboardAction {
                        id:song
                        objectName:(root.view === "songs" ? "vinylSpinSong_" : "vinylSpinTile_")+entry.itemIndex
                        readonly property var item: entry.modelData
                        readonly property string presentationKind: root.view
                        readonly property string captionTitle: String(item.title || "")
                        readonly property string captionDetail: root.narrowPortrait && root.view !== "artists"
                            ? Presentation.artist(item) || Presentation.names(item.artists) : root.lineDetail(item)
                        readonly property bool markedUnavailable: root.view !== "songs" && !!root.worldData
                            && !!root.worldData.session && !!root.worldData.session.unavailableCatalogueIds
                            && root.worldData.session.unavailableCatalogueIds[String((item.catalogueItem || item).id || "")] === true
                        readonly property string secondaryLabel: root.view === "artists" ? qsTr("Artist radio")
                            : item.resumeTrack > 0 ? qsTr("Resume album") : qsTr("Play album")
                        implicitHeight:root.albumGrid ? cover.height + 64 : 70
                        showFocusFrame:false // Hemanth 2026-11-28: "the songs in the spin are small"
                        enabled:item.available!==false && item.unavailable!==true && !markedUnavailable
                        accessibleName:root.view === "songs" ? item.title
                            : captionTitle + (captionDetail ? ". " + captionDetail : "")
                        accessibleDescription: {
                            if (root.view === "songs") return "";
                            var secondary = Presentation.secondary(item, Presentation.artist(item));
                            return secondary === captionDetail ? "" : secondary;
                        }
                        focusOnPointer: root.view === "songs"
                        spaceActivates: root.view !== "songs"
                        onTriggered: {
                            if (root.view === "songs") root.activateRequested(item, entry.itemIndex);
                            else root.openRequested(item, entry.itemIndex);
                        }
                        contextEnabled: true
                        onContextRequested: songMenu.popup(!hovered)
                        function dismissContextMenu() { songMenu.dismiss(); }
                        VinylCardContextMenu {
                            id: songMenu
                            feedbackAction: action => root.feedbackRequested(entry.modelData, action)
                            openAction: root.view === "songs" ? () => root.openRequested(entry.modelData, entry.itemIndex) : null
                            playAction: root.view !== "songs" ? () => root.secondaryRequested(entry.modelData, entry.itemIndex) : null
                            playLabel: song.secondaryLabel
                        }
                        Loader {
                            anchors.fill: parent
                            active: song.hovered || song.activeFocus
                            sourceComponent: Rectangle {
                                objectName: song.objectName + "_lineHighlight"
                                radius: 10
                                color: Qt.rgba(1, 1, 1, 0.06)
                                border.width: song.activeFocus ? 1 : 0
                                border.color: theme.gold
                            }
                        }
                        RoundedPosterImage {
                            id: cover
                            objectName: song.objectName + "_cover"
                            x: root.albumGrid ? 0 : 5
                            y: root.albumGrid ? 0 : (parent.height - height) / 2
                            width: root.albumGrid ? parent.width : root.portraitSongs ? 56 : 60
                            height: width
                            radius: root.view === "artists" ? width / 2 : 8
                            sources: [root.artwork(entry.modelData.cover)]
                        }
                        Column {
                            x: root.albumGrid ? 0 : root.portraitSongs ? cover.x + cover.width + 10 : 78
                            y:root.albumGrid ? cover.height + 6 : (parent.height-height)/2
                            width: Math.max(0, parent.width - x - (root.albumGrid ? 0 : root.portraitSongs ? cover.x : 10))
                            spacing: 5
                            Text { objectName: song.objectName + "_captionTitle"; width:parent.width; text:entry.modelData.title; textFormat:Text.PlainText; color:theme.ink; font.family:theme.ui; font.pixelSize:16; font.weight:Font.Bold; elide:Text.ElideRight
                                wrapMode: root.narrowPortrait && root.view !== "artists" ? Text.Wrap : Text.NoWrap
                                maximumLineCount: root.narrowPortrait && root.view !== "artists" ? 2 : 1
                            }
                            Text { objectName: song.objectName + "_captionDetail"; width:parent.width; text:song.captionDetail; visible:root.view === "songs" || text.length > 0; textFormat:Text.PlainText; color:theme.inkDimmer; font.family:theme.ui; font.pixelSize:13; elide:Text.ElideRight }
                        }
                        Loader {
                            objectName: "vinylTileHint"
                            x: 20; y: 20; width: 30; height: 30
                            active: root.view === "songs" && song.enabled && (song.hovered || song.activeFocus)
                            sourceComponent: Rectangle {
                                radius: width / 2
                                color: Qt.rgba(0.025, 0.025, 0.035, 0.58)
                                VinylControlIcon {
                                    anchors.centerIn: parent
                                    width: 14; height: 14
                                    symbol: "play"
                                    color: theme.ink
                                }
                            }
                        }
                        Loader {
                            x:20; y:20; width:30; height:30; z:2
                            active: root.view !== "songs" && song.enabled
                            sourceComponent: VinylFeedbackBadge {
                                objectName: song.objectName + (root.view === "artists" ? "_artistRadio" : "_albumPlay")
                                enabled: song.enabled
                                revealed: song.hovered || song.activeFocus || hovered || activeFocus
                                symbol: "play"
                                accessibleName: song.secondaryLabel
                                spaceActivates: true
                                onTriggered: root.secondaryRequested(entry.modelData, entry.itemIndex)
                            }
                        }
                    }
                }
            }
        }
    }
    }
}
