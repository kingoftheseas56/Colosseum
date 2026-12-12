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
    readonly property bool hasSongPanel: pageItems.length > 0
    readonly property real songInsetX: 12
    readonly property real songInsetY: 10
    property int page:0
    readonly property var items: view==="albums" ? albums : view==="artists" ? artists : songs
    readonly property bool narrowPortrait: Window.window?.narrowPortrait === true
    readonly property int columns: narrowPortrait ? 1 : 3
    readonly property int pageSize: columns * 4
    readonly property int pageCount: Math.ceil((items ? items.length : 0)/pageSize)
    readonly property var pageItems: items ? items.slice(page*pageSize,(page+1)*pageSize) : []
    readonly property int currentPage:page
    // Swipes turn the page; the line panel itself does not scroll.
    readonly property bool scrolling: false
    readonly property bool chipsBelow: narrowPortrait
        && spinTitle.width + 22 + switcher.width + 12 + arrows.width > width
    readonly property real panelGap: narrowPortrait ? 12 : 20
    readonly property bool showPager: narrowPortrait && pageCount > 1
    readonly property int firstIndex: page*pageSize
    readonly property bool canGoBack: page > 0
    readonly property bool canGoNext: page + 1 < pageCount
    implicitHeight: header.height + (grid.height > 0
        ? panelGap + grid.height + (hasSongPanel ? 2 * songInsetY : 0) : 0)
        + (showPager ? pager.height + 10 : 0)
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
        return firstGenre(item.tags) || firstGenre(item.genres) || firstGenre(item.genre)
            || (narrowPortrait ? qsTr("Artist") : "");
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
        width:parent.width; height:root.chipsBelow ? 74 : 38
        Text { id:spinTitle; y:(38-height)/2; text:qsTr("The Spin"); textFormat:Text.PlainText; color:theme.ink; font.family:theme.display; font.pixelSize:24 }
        Rectangle { x:switcher.x-4; y:switcher.y-4; width:switcher.width+8; height:switcher.height+8; radius:12; color:Qt.rgba(1,1,1,0.045); border.width:1; border.color:Qt.rgba(1,1,1,26/255) }
        Row {
            id:switcher
            objectName:"vinylSpinSwitch"
            readonly property string view:root.view
            x:root.chipsBelow ? 4 : spinTitle.width+22; y:root.chipsBelow ? 42 : 4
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
            id: arrows
            anchors.right:parent.right; y:(38-height)/2; spacing:6
            PageArrow { objectName:"vinylSpinPrevious"; glyph:"\u2039"; accessibleName:qsTr("Previous"); enabled:root.canGoBack; onTriggered:root.step(-1) }
            PageArrow { objectName:"vinylSpinNext"; glyph:"\u203a"; accessibleName:qsTr("Next"); enabled:root.canGoNext; onTriggered:root.step(1) }
        }
    }
    Loader {
        y: header.height + root.panelGap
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
        x:0; y:header.height + root.panelGap
        width:root.width
        height:grid.y + grid.height + (root.hasSongPanel ? root.songInsetY : 0)
        contentWidth:grid.x + grid.width
        contentHeight:height
        clip:root.scrolling
        interactive:root.scrolling
        flickableDirection:Flickable.HorizontalFlick
        boundsBehavior:Flickable.StopAtBounds
        DragHandler {
            id: swipe
            enabled: root.narrowPortrait && root.pageCount > 1
            target: null
            xAxis.enabled: true
            yAxis.enabled: false
            onGrabChanged: (transition, point) => {
                if (transition !== PointerDevice.UngrabExclusive) return;
                const dx = point.scenePosition.x - point.scenePressPosition.x;
                if (Math.abs(dx) >= 32) root.step(dx < 0 ? 1 : -1);
            }
        }
    Grid {
        id:grid
        objectName:"vinylSpinGrid"
        x: root.hasSongPanel ? root.songInsetX : 0
        y: root.hasSongPanel ? root.songInsetY : 0
        columns:root.columns
        columnSpacing:20
        rowSpacing:root.narrowPortrait ? 0 : 8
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
                        implicitHeight:root.narrowPortrait ? 62 : 70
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
                            x: 5
                            y: (parent.height - height) / 2
                            width: root.narrowPortrait ? 48 : 60
                            height: width
                            radius: root.view === "artists" ? width / 2 : 8
                            sources: [root.artwork(entry.modelData.cover)]
                        }
                        Column {
                            x: root.narrowPortrait ? cover.x + cover.width + 12 : 78
                            y: (parent.height-height)/2
                            width: Math.max(0, parent.width - x - 10)
                            spacing: root.narrowPortrait ? 2 : 5
                            Text { objectName: song.objectName + "_captionTitle"; width:parent.width; text:entry.modelData.title; textFormat:Text.PlainText; color:theme.ink; font.family:theme.ui; font.pixelSize:16; font.weight:Font.Bold; elide:Text.ElideRight
                                wrapMode: root.narrowPortrait ? Text.Wrap : Text.NoWrap
                                maximumLineCount: root.narrowPortrait ? 2 : 1
                            }
                            Text { objectName: song.objectName + "_captionDetail"; width:parent.width; text:song.captionDetail; visible:root.view === "songs" || text.length > 0; textFormat:Text.PlainText; color:theme.inkDimmer; font.family:theme.ui; font.pixelSize:13; elide:Text.ElideRight }
                        }
                        Loader {
                            objectName: "vinylTileHint"
                            x: root.narrowPortrait ? cover.x + (cover.width - width) / 2 : 20
                            y: (song.height - height) / 2; width: 30; height: 30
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
                            x: root.narrowPortrait ? cover.x + (cover.width - width) / 2 : 20
                            y: (song.height - height) / 2; width: 30; height: 30; z: 2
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
    Row {
        id: pager
        objectName: "vinylSpinPager"
        visible: root.showPager
        anchors.horizontalCenter: parent.horizontalCenter
        y: rail.y + rail.height + 10
        spacing: 7
        Repeater {
            model: root.showPager ? root.pageCount : 0
            delegate: Rectangle {
                required property int index
                width: index === root.page ? 22 : 7
                height: 7; radius: 4
                color: index === root.page ? theme.gold : Qt.rgba(1, 1, 1, 0.5)
            }
        }
    }
}
