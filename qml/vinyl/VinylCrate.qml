import QtQuick
import ".."
import "VinylCardPresentation.js" as Presentation

Item {
    id: root
    objectName: "vinylCrate"
    property var items: []
    property var worldData: null
    property Item backdrop: null
    property Flickable pageFlick: null
    property VinylWallpaperFrost frost: null
    // Keep frost and tileSizingWidth as compatibility inputs from VinylHouseShell;
    // only Spin consumes the shared wallpaper frost now.
    readonly property real tilePadding: 0
    property real tileSizingWidth: width
    readonly property bool narrowPortrait: Window.window?.narrowPortrait === true
    property real portraitSizingWidth: width
    property real tileSize: narrowPortrait ? Math.max(0, (portraitSizingWidth - 32) / 2.5) : width >= 760
        ? Math.max(0, Math.min(196, Math.floor((width - 5 * tiles.columnSpacing) / 6))) : 120
    readonly property real tileExtent: tileSize + 2 * tilePadding
    property bool compact: false
    property int page: 0
    readonly property int count: items ? items.length : 0
    readonly property int columns: Math.max(1, Math.min(6, Math.floor((width + tiles.columnSpacing) / (tileExtent + tiles.columnSpacing))))
    readonly property int pageSize: columns // one row (Hemanth, 2026-11-28)
    readonly property real railEnd: Math.max(0, rail.contentWidth - rail.width)
    readonly property real railStep: Math.max(1, columns * (tileExtent + tiles.columnSpacing))
    readonly property int pageCount: narrowPortrait ? (count ? 1 + Math.ceil(railEnd / railStep) : 0)
        : Math.ceil(count / pageSize)
    readonly property var pageItems: items ? items.slice(currentPage * pageSize, (currentPage + 1) * pageSize) : []
    readonly property int currentPage: !narrowPortrait ? page : rail.contentX >= railEnd
        ? Math.max(0, pageCount - 1) : Math.floor(rail.contentX / railStep)
    implicitHeight: header.height + (tiles.height > 0 ? 12 + tiles.height : 0)
    function step(direction) {
        if (!narrowPortrait) {
            page += direction;
            return;
        }
        rail.cancelFlick();
        const position = rail.contentX / railStep;
        const target = direction > 0 ? Math.floor(position) + 1 : Math.ceil(position) - 1;
        rail.contentX = Math.max(0, Math.min(railEnd, target * railStep));
    }
    signal activateRequested(var item)
    signal openRequested(var item)
    signal radioRequested(var item)
    signal pinRequested(var item, bool pinned)
    onPageCountChanged: clampPage()
    onPageChanged: clampPage()
    function clampPage() { var bounded=Math.max(0,Math.min(page, pageCount-1)); if(page!==bounded) page=bounded; }
    function artwork(value) { return worldData && typeof worldData.artwork === "function" ? worldData.artwork(value) : String(value || ""); }
    function presentation(item) {
        var copy=Object.assign({},item);
        copy.unavailable=item.available===false || item.unavailable===true;
        if(Presentation.kind(item)==="albums")copy.reason="";
        return copy;
    }
    Theme { id: theme }
    AdaptiveLayout {
        id: adaptive
        androidHost: Qt.platform.os === "android" || root.Window.window?.androidHost === true
    }
    readonly property real arrowHit: adaptive.androidHost ? 44 : 30
    component PageArrow: KeyboardAction {
        id: arrow
        property string glyph: ""
        implicitWidth: root.arrowHit; implicitHeight: root.arrowHit
        focusRadius: 15
        Rectangle {
            anchors.centerIn: parent; width: 30; height: 30; radius: 15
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
        id: header
        width: parent.width; height: Math.max(root.compact ? 26 : 38, adaptive.androidHost ? root.arrowHit : 0)
        Text { anchors.verticalCenter: parent.verticalCenter; text:qsTr("The Crate"); textFormat:Text.PlainText; color:theme.ink; font.family:theme.display; font.pixelSize:24 }
        Row {
            id: arrows
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing:6
            PageArrow { objectName:"vinylCratePrevious"; glyph:"\u2039"; accessibleName:qsTr("Previous"); enabled:root.narrowPortrait ? rail.contentX > 0 : root.page>0; onTriggered:root.step(-1) }
            PageArrow { objectName:"vinylCrateNext"; glyph:"\u203a"; accessibleName:qsTr("Next"); enabled:root.narrowPortrait ? rail.contentX < root.railEnd : root.page+1<root.pageCount; onTriggered:root.step(1) }
        }
    }
    Flickable {
        id: rail
        objectName: "vinylCrateRail"
        y: header.height + (root.compact ? 8 : 12)
        width: root.width + (root.narrowPortrait ? Math.max(0, (root.portraitSizingWidth - root.width) / 2) : 0)
        height: root.narrowPortrait ? tiles.height : 0
        contentWidth: root.narrowPortrait ? tiles.width : width
        contentHeight: height
        clip: root.narrowPortrait
        interactive: root.narrowPortrait
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        onInteractiveChanged: if (!interactive) contentX = 0
    }
    Grid {
        id: tiles
        parent: root.narrowPortrait ? rail.contentItem : root
        y: root.narrowPortrait ? 0 : rail.y
        columns: root.narrowPortrait ? Math.max(1, root.count) : root.columns
        columnSpacing: 25
        rowSpacing: 12
        Repeater {
            model: root.narrowPortrait ? root.count
                : Math.max(0, Math.min(root.pageSize, root.count - root.page * root.pageSize))
            delegate: Item {
                id: tile
                readonly property var modelData: root.items[itemIndex]
                required property int index
                readonly property int itemIndex: root.narrowPortrait ? index : root.page*root.pageSize+index
                readonly property string kind: Presentation.kind(modelData)
                readonly property bool pinned: modelData.pinned===true
                readonly property var resumeTrack: modelData.resumeTrack
                readonly property bool available: modelData.available!==false && modelData.unavailable!==true
                objectName: "vinylCrateTile_"+itemIndex
                width: root.tileExtent; height: card.implicitHeight + 2 * root.tilePadding
                QtObject {
                    id: actions
                    property var session: root.worldData && root.worldData.session ? root.worldData.session : null
                    function artwork(value) { return root.artwork(value); }
                    function activate(item) {
                        if (tile.kind === "artists" || tile.kind === "albums") root.openRequested(tile.modelData);
                        else root.activateRequested(tile.modelData);
                    }
                    function isCratePinned(item) { return tile.pinned; }
                    function pinCrateItem(item, pinned) { root.pinRequested(tile.modelData, pinned); }
                }
                VinylItemCard {
                    id: card
                    objectName: tile.objectName+"_card"
                    x: root.tilePadding; y: root.tilePadding
                    width: root.tileSize; height: implicitHeight
                    worldData: actions; item: root.presentation(tile.modelData)
                    artistRadioAction: function() { root.radioRequested(tile.modelData); }
                    albumPlayAction: function() { root.activateRequested(tile.modelData); }
                    compactCaption: true
                    bareHomeCard: true
                    backdrop: root.backdrop; pageFlick:root.pageFlick
                    opacity: tile.available ? 1 : 0.38
                    onActiveFocusChanged: if (activeFocus && root.narrowPortrait) {
                        const right = tile.x + tile.width;
                        if (tile.x < rail.contentX) rail.contentX = tile.x;
                        else if (right > rail.contentX + rail.width) rail.contentX = right - rail.width;
                    }
                }
            }
        }
    }
}
