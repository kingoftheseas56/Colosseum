import QtQuick
import QtTest
import "../../qml" as App

TestCase {
    name: "TvDownloadsSources"
    when: windowShown

    Window {
        id: tv
        width: 1280; height: 720; visible: true
        property bool televisionMode: true
        property bool androidHost: true
        property Item tvDockOccluder: null
        property real tvDockBottomInset: tvDockOccluder ? 84 : 0
    }
    QtObject {
        id: localDownloads
        signal changed()
        readonly property var totals: ({items: 1, tankoban: 1, bytes: 1000})
        function activeJobs() { return [] }
        function series(world) { return world === "tankoban" ? [{key: "one-piece", title: "One Piece", itemCount: 1}] : [] }
        function items(world, key) {
            return [{id: "vol1", title: "Vol. 1", world: world, seriesId: key, itemKind: "volume"}]
        }
    }
    Component {
        id: downloads
        App.DownloadsPage { managing: true; anchors.fill: parent; downloadsApi: localDownloads; audiobooksApi: null }
    }
    Component { id: dock; Rectangle { y: parent.height - 80; width: parent.width; height: 64; z: 100 } }
    Component {
        id: sources
        App.MangaTankobanSourcesPage { service: volumeService; extensionsRef: extensions }
    }
    QtObject {
        id: extensions
        property bool tankorentMangaEnabled: true
        property int revision: 0
        function installed() { return [] }
    }
    QtObject {
        id: volumeService
        signal sourcesReady(string id, var rows)
        property string selected: ""
        function searchSources(id) {
            sourcesReady(id, [{kind: "nyaa", infoHash: "first", releaseTitle: "First", enabled: true},
                              {kind: "nyaa", infoHash: "second", releaseTitle: "Second", enabled: true}])
        }
        function downloadNyaa(id, hash) { selected = id + ":" + hash }
    }
    function init() { tv.requestActivate(); tryCompare(tv, "active", true) }
    function cleanup() { tv.tvDockOccluder = null }
    function expand(withDock, duringFlick) {
        if (withDock) tv.tvDockOccluder = createTemporaryObject(dock, tv.contentItem)
        const page = createTemporaryObject(downloads, tv.contentItem)
        const card = findChild(page, "downloadsShelfCard_tankoban_one-piece")
        verify(card)
        const rail = card.parent.parent.parent
        rail.forceActiveFocus()
        tryCompare(tv, "activeFocusItem", rail)
        const scroll = findChild(page, "downloadsPageScroll")
        if (duringFlick) {
            tryVerify(() => scroll.contentHeight > scroll.height)
            scroll.flick(0, -700)
            tryCompare(scroll, "flicking", true)
        }
        keyClick(Qt.Key_Select)
        if (duringFlick) compare(scroll.flicking, false, "Expansion stops the previous scroll before the first tap")
        tryCompare(page, "openLedgerKey", "one-piece")
        const read = findChild(page, "downloadsReadAction_vol1")
        verify(read && read.visible)
        tryVerify(() => scroll.contentHeight > scroll.height && read.height > 0)
        return {page, scroll, read, input: read.children[0]}
    }
    function test_firstRead_data() { return [{tag: "ok"}, {tag: "tap"}] }
    function test_firstRead(data) {
        const f = expand(false, data.tag === "tap")
        let opened = []
        f.page.openRequested.connect(item => opened.push(item.id))
        keyClick(Qt.Key_Down)
        tryCompare(tv, "activeFocusItem", f.input)
        if (data.tag === "tap") mouseClick(f.read)
        else keyClick(Qt.Key_Select)
        compare(opened, ["vol1"], "The first activation opens exactly once")
    }
    function test_dockClearance() {
        const f = expand(true)
        const face = tv.tvDockOccluder
        compare(f.scroll.height, tv.height - tv.tvDockBottomInset)
        verify(f.scroll.mapToItem(face, 0, f.scroll.height).y < 0, "Ledger viewport clears the dock")
        let opened = ""
        f.page.openRequested.connect(item => opened = item.id)
        keyClick(Qt.Key_Down)
        tryCompare(tv, "activeFocusItem", f.input)
        tryVerify(() => f.read.mapToItem(face, 0, f.read.height).y < 0)
        keyClick(Qt.Key_Select)
        compare(opened, "vol1")
    }
    function test_sourcesLayoutAndSelection() {
        const sheet = createTemporaryObject(sources, tv.contentItem)
        sheet.show({volumeId: "vol2", volumeTitle: "Volume 2", seriesTitle: "One Piece", volumeNumber: 2})
        const back = findChild(sheet, "tankobanSourcesBack")
        const title = findChild(sheet, "tankobanSourcesTitleBlock")
        const list = findChild(sheet, "tankobanSourcesList")
        tryCompare(list, "count", 2)
        tryCompare(sheet, "opacity", 1)
        tryVerify(() => back.keyboardControl.activeFocus)
        verify(title.x >= back.x + back.width + 8, "Title stays clear of the focus ring")
        compare(title.children[1].text, "Volume 2")
        compare(title.children[1].font.pixelSize, 56)
        keyClick(Qt.Key_Down)
        tryVerify(() => list.activeFocus)
        compare(list.currentIndex, 0)
        keyClick(Qt.Key_Down)
        compare(list.currentIndex, 1)
        keyClick(Qt.Key_Select)
        compare(volumeService.selected, "vol2:second")
    }
}
