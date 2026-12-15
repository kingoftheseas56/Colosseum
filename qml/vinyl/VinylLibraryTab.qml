import QtQuick
import ".."
import "VinylLibraryProjection.js" as Projection

// Read model only. The caller supplies rows and owns activation, feedback and history.
Item {
    id: root
    objectName: "vinylLibrary"
    property var rows: []
    property var worldData: null
    property Item backdrop: null
    property Flickable pageFlick: null
    readonly property var presentRows: {
        var source = root.rows && typeof root.rows.length === "number" ? root.rows : [];
        var order = ["playlists", "recently-played", "saved-albums", "saved-songs", "liked-songs", "followed-artists", "downloads"];
        var result = [];
        for (var key of order) {
            var row = null;
            for (var i = 0; i < source.length; ++i) {
                if (source[i] && source[i].key === key) { row = source[i]; break; }
            }
            if (row && row.items && typeof row.items.length === "number" && row.items.length > 0)
                result.push(row);
        }
        return result;
    }
    readonly property string rowKeys: presentRows.map(function(row) { return row.key; }).join(",")
    implicitHeight: page.flowHeight
    readonly property var categories: [
        {key:"",label:qsTr("items")}, {key:"recently-played",label:qsTr("recently played")},
        {key:"saved",label:qsTr("saved")}, {key:"liked-songs",label:qsTr("liked")},
        {key:"followed-artists",label:qsTr("followed")}, {key:"downloads",label:qsTr("downloaded")}
    ]
    readonly property var sorts: [
        {key:"recent",label:qsTr("Last played")}, {key:"az",label:qsTr("A–Z")}, {key:"artist",label:qsTr("Artist")}
    ]
    readonly property var types: [
        {key:"",label:qsTr("All")}, {key:"songs",label:qsTr("Songs")}, {key:"albums",label:qsTr("Albums")},
        {key:"artists",label:qsTr("Artists")}, {key:"playlists",label:qsTr("Playlists")}
    ]
    readonly property var collection: visible ? Projection.libraryGrid(presentRows) : ({entries:[], totals:{}})
    readonly property var entries: collection.entries
    readonly property var totals: collection.totals
    property int revision: 0
    onEntriesChanged: ++revision
    function filterEntries(items, state, kind, query, sort) {
        return Projection.filterGrid(items, state, kind, query, sort);
    }
    readonly property int profileGeneration: cards.session ? cards.session.profileGeneration || 0 : 0
    onProfileGenerationChanged: {
        if (!page) return;
        page.stateFilter = "";
        page.typeFilter = "";
        page.sortMode = "recent";
        page.setLibraryQuery("");
    }
    LibraryPage {
        id: page
        objectName: "vinylLibraryGridPage"
        width: parent.width
        height: flowHeight
        musicLibrary: root
        pageFlick: root.pageFlick
        active: root.visible
    }
    signal itemActivated(var item)
    signal listRequested(var row)

    function forceLayout() { page.layoutWall(); }

    Theme { id: theme }
    QtObject {
        id: cards
        property var session: root.worldData && root.worldData.session ? root.worldData.session : null
        property string persistenceError: root.worldData && root.worldData.persistenceError ? String(root.worldData.persistenceError) : ""
        function artwork(value) {
            return root.worldData && typeof root.worldData.artwork === "function"
                ? root.worldData.artwork(value) : String(value || "");
        }
        function activate(item) { root.itemActivated(item); }
        property var pinCrateItem: root.worldData && typeof root.worldData.pinCrateItem==="function"
            ? function(item,pinned){return root.worldData.pinCrateItem(item,pinned);} : undefined
        property var isCratePinned: root.worldData && typeof root.worldData.isCratePinned==="function"
            ? function(item){return root.worldData.isCratePinned(item);} : undefined
        property var setRecommendationFeedback: root.worldData && typeof root.worldData.setRecommendationFeedback === "function"
            ? function(ref, action, generation) { return root.worldData.setRecommendationFeedback(ref, action, generation); } : undefined
        property var recommendationProfileGeneration: root.worldData && typeof root.worldData.recommendationProfileGeneration === "function"
            ? function() { return root.worldData.recommendationProfileGeneration(); } : undefined
        property var recommendationArtistRef: root.worldData && typeof root.worldData.recommendationArtistRef === "function"
            ? function(item) { return root.worldData.recommendationArtistRef(item); } : undefined
        property var requestRecommendationActions: root.worldData && typeof root.worldData.requestRecommendationActions === "function"
            ? function(item, row) { return root.worldData.requestRecommendationActions(item, row); } : undefined
        property var recordVisibleRecommendation: root.worldData && typeof root.worldData.recordVisibleRecommendation === "function"
            ? function(row, item, generation, visible) { return root.worldData.recordVisibleRecommendation(row, item, generation, visible); } : undefined
    }
    readonly property Component musicCard: VinylItemCard {
        required property var modelData
        required property int index
        objectName: "vinylCard_" + modelData.row.key + "_" + modelData.position
        width: GridView.view ? GridView.view.posterW : 148
        height: implicitHeight
        item: modelData.entry
        worldData: cards
        recommendationRow: modelData.row.recommendation ? modelData.row : null
        pageFlick: root.pageFlick
        backdrop: root.backdrop
        focusEnabled: false
        keyboardFocused: GridView.view && GridView.view.activeFocus && GridView.isCurrentItem
    }
    readonly property Component headerAction: Row {
        spacing: 8
        readonly property var selectedRow: {
            if (page.query.trim() || page.sortMode !== "recent" || !page.visibleRows.length) return null;
            const row = page.visibleRows[0].row;
            return row.items.length === page.visibleRows.length && page.visibleRows.every(v => v.row === row) ? row : null;
        }
        VinylWorldButton {
            visible: !!parent.selectedRow && page.width >= 760
            objectName: "vinylShelfSeeAll_" + (parent.selectedRow ? parent.selectedRow.key : "")
            label: qsTr("See all")
            backdrop: root.backdrop
            onTriggered: {
                if (!parent.selectedRow) return;
                forceActiveFocus(Qt.OtherFocusReason);
                root.listRequested(parent.selectedRow);
            }
        }
        VinylWorldButton {
            objectName: "vinylLibraryImportFolder"
            width: 38
            height: 38
            label: "Add music folder"
            symbol: "musicFolder"
            backdrop: root.backdrop
            onTriggered: {
                if (root.worldData && root.worldData.personalLibrary)
                    root.worldData.personalLibrary.importFolderRequested();
            }
        }
    }
    readonly property bool hasJobs: !!(worldData && worldData.downloadJobs && worldData.downloadJobs.length)
    readonly property Component downloadPanel: Column {
        spacing: 8
        visible: root.hasJobs
        Text { visible: jobs.count>0;text:qsTr("Downloading");color:theme.ink;font.family:theme.display;font.pixelSize:24 }
        Repeater {
            id:jobs
            model: root.worldData && root.worldData.downloadJobs ? root.worldData.downloadJobs : []
            delegate: Row {
                required property var modelData
                objectName:"vinylDownloadJob_"+modelData.id
                readonly property real controlWidth: Math.min(130, width * 0.29)
                width:parent.width;spacing:8
                Text {
                    width:Math.max(0,parent.width-2*parent.controlWidth-16);height:34;verticalAlignment:Text.AlignVCenter
                    text:modelData.title+" · "+(modelData.state==="downloading" ? Math.round(modelData.ratio*100)+"%" : modelData.state)
                    color:theme.inkDim;font.family:theme.ui;font.pixelSize:13;elide:Text.ElideRight
                }
                VinylWorldButton {
                    objectName:"vinylDownloadControl_"+modelData.id
                    width:parent.controlWidth;height:34
                    label:modelData.state==="failed" ? qsTr("Retry") : modelData.state==="paused" ? qsTr("Resume") : qsTr("Pause")
                    onTriggered:root.worldData.controlMusicDownload(modelData.id,modelData.state==="failed" ? "retry" : modelData.state==="paused" ? "resume" : "pause")
                }
                VinylWorldButton { objectName:"vinylDownloadCancel_"+modelData.id;width:parent.controlWidth;height:34;label:qsTr("Cancel");onTriggered:root.worldData.controlMusicDownload(modelData.id,"cancel") }
            }
        }
    }
}
