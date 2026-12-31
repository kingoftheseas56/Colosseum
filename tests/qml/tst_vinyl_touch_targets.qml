import QtQuick
import QtQuick.Window
import QtTest
import "../../qml/vinyl" as Vinyl

TestCase {
    id: test
    name: "VinylTouchTargets"
    when: windowShown
    property var host: null

    Component {
        id: queueFactory
        Window {
            visible: true
            property bool androidHost: false
            property alias session: session
            Item { id: backdrop; anchors.fill: parent }
            QtObject {
                id: session
                property var queue: []
                property int queueIndex: 0
                property real duration: 0
                property bool canPrevious: true
                property bool canNext: true
                property bool shuffleEnabled: false
                property string repeatMode: "off"
                property int played: 0
                property int moved: 0
                property int removed: 0
                property var playingTrack: ({id:"one",title:"Playing song",available:true})
                property string playingEditionId: "playing"
                function artwork(url) { return "" }
                function formatTime(n) { return "3:00" }
                function setShuffle(value) { shuffleEnabled = value }
                function cycleRepeat() {}
                function clearQueue() { queue = [] }
                function next(n) {}
                function playQueue(index) { played++ }
                function moveQueue(from, to) { moved++; var c = queue.slice(), m = c.splice(from, 1)[0]; c.splice(to, 0, m); queue = c }
                function removeQueue(index) { removed++; var c = queue.slice(); c.splice(index, 1); queue = c }
                function enqueuePlayingSong(next) {}
            }
            Vinyl.VinylQueuePanel { pageData: session; backdrop: backdrop }
        }
    }
    Component {
        id: crateFactory
        Window {
            visible: true
            property bool androidHost: false
            property bool narrowPortrait: false
            property alias page: page
            property alias crate: crate
            Flickable {
                id: page
                anchors.fill: parent
                contentWidth: width
                contentHeight: 2000
                Vinyl.VinylCrate {
                    id: crate
                    x: 16; y: 200
                    width: page.width - 32
                    portraitSizingWidth: page.width
                    compact: true
                    pageFlick: page
                    items: Array.from({length: 14}, (_, i) => ({kind: "songs", id: "s" + i, title: "Song " + i, artist: "Artist"}))
                }
            }
        }
    }

    function cleanup() { if (host) { host.close(); host.destroy(); host = null } }

    function find(node, name) {
        if (node.objectName === name) return node
        for (var child of node.children || []) { var match = find(child, name); if (match) return match }
        return null
    }
    function item(name) {
        var panel = findChild(host, "vinylQueuePanel")
        return find(panel ? panel.contentItem : host.contentItem, name)
    }
    function queue(width, height, phone, count) {
        host = queueFactory.createObject(null, {width: width, height: height, androidHost: phone})
        host.session.queue = Array.from({length: count || 3}, (_, i) => ({queueId: String(i), title: "A rather long song title " + i,
            artist: "Artist", seconds: 180, cover: "", edition: {name: "Album", discs: [{}]}}))
        var panel = findChild(host, "vinylQueuePanel")
        panel.open()
        tryCompare(panel, "opened", true)
        tryVerify(() => !!item("vinylQueueRemove_2"))
        waitForRendering(host.contentItem)
    }
    function crate(width, phone, portrait) {
        host = crateFactory.createObject(null, {width: width, height: 700, androidHost: phone, narrowPortrait: portrait})
        verify(waitForRendering(host.contentItem))
        tryVerify(() => !!item("vinylCrateTile_0"))
    }
    function rect(name) { var i = item(name); var p = i.mapToItem(null, 0, 0); return {x: p.x, y: p.y, w: i.width, h: i.height, name: name} }
    function verifyApart(names, windowWidth) {
        var all = names.map(rect)
        for (var a of all) {
            verify(a.x >= 0 && a.x + a.w <= windowWidth + 0.01, a.name + " is off screen")
            for (var b of all)
                if (a !== b) verify(a.x + a.w <= b.x + 0.01 || b.x + b.w <= a.x + 0.01 || a.y + a.h <= b.y + 0.01 || b.y + b.h <= a.y + 0.01,
                    a.name + " overlaps " + b.name)
        }
    }
    readonly property var headerControls: ["vinylQueueClose", "vinylSongNext", "vinylSongQueue", "vinylQueuePrevious",
        "vinylQueueNext", "vinylQueueShuffle", "vinylQueueRepeat", "vinylQueueClear"]
    function rowControls(i) { return ["vinylQueuePlay_" + i, "vinylQueueUp_" + i, "vinylQueueDown_" + i, "vinylQueueRemove_" + i] }

    function test_phoneQueue_data() {
        return [{tag: "320", w: 320, h: 640}, {tag: "360", w: 360, h: 780}, {tag: "412", w: 412, h: 890},
                {tag: "landscape", w: 800, h: 360}, {tag: "tablet", w: 900, h: 1200}]
    }
    function test_phoneQueue(data) {
        queue(data.w, data.h, true)
        var names = headerControls.concat(rowControls(0))
        for (var name of names) {
            verify(item(name).width >= 44, name + " width " + item(name).width)
            verify(item(name).height >= 44, name + " height " + item(name).height)
        }
        verifyApart(names, data.w)
        verifyApart(rowControls(0).concat(rowControls(1)), data.w)
        // The title keeps a readable share of its row.
        verify(item("vinylQueuePlay_0").width - 88 - 58 >= 96, "title width " + (item("vinylQueuePlay_0").width - 146))
        var down = rect("vinylQueueDown_0"), remove = rect("vinylQueueRemove_0")
        verify(remove.x - down.x - down.w >= 8, "removal is not set apart from reorder")
    }
    function test_desktopQueueUnchanged() {
        queue(560, 680, false)
        for (var name of headerControls.filter(n => n.indexOf("Song") < 0).concat(rowControls(1).slice(1))) {
            compare(item(name).width, 34, name); compare(item(name).height, 34, name)
        }
        compare(item("vinylSongNext").height, 36)
        var play = item("vinylQueuePlay_0"), row = play.parent
        compare(row.height, 54)
        compare(play.width, row.width - 110)
        compare(play.height, 54)
        var up = rect("vinylQueueUp_0"), down = rect("vinylQueueDown_0"), at = row.mapToItem(null, 0, 0)
        compare(down.x - up.x - up.w, 2)
        compare(up.y - at.y, 10)
        compare(rect("vinylQueueRemove_0").x + 34, at.x + row.width)
    }

    function texts(node, out) {
        if (node.text !== undefined && node.paintedWidth !== undefined && node.visible && node.text.length) out.push(node)
        for (var child of node.children || []) texts(child, out)
        return out
    }
    // Run with real fonts too: the title must elide before it reaches the duration or a button.
    function test_longTitleStaysClear_data() { return test_phoneQueue_data() }
    function test_longTitleStaysClear(data) {
        queue(data.w, data.h, true)
        var found = texts(item("vinylQueuePlay_0"), [])
        var title = found.find(t => t.text.indexOf("A rather long") === 0)
        var duration = found.find(t => t.text === host.session.formatTime(host.session.queue[0].seconds))
        verify(!!title && !!duration, "the row must display both the title and the formatted duration")
        verify(title.paintedWidth <= title.width + 0.5)
        verify(title.mapToItem(null, 0, 0).x + title.width <= duration.mapToItem(null, 0, 0).x, "title reaches the duration")
        for (var name of rowControls(0).slice(1)) {
            var control = rect(name), at = title.mapToItem(null, 0, 0)
            verify(at.x + title.width <= control.x || at.y + title.height <= control.y, "title runs under " + name)
        }
    }

    function touchTap(name, fx, fy) {
        var target = item(name), x = target.width * fx, y = target.height * fy
        var touch = touchEvent(target)
        touch.press(0, target, x, y).commit()
        touch.release(0, target, x, y).commit()
    }
    function touchDrag(target, dx, dy) {
        var x = target.width / 2, y = target.height / 2
        var origin = target.mapToItem(null, x, y)
        var touch = touchEvent(host.contentItem)
        touch.press(0, null, origin.x, origin.y).commit()
        for (var i = 1; i <= 10; ++i) { touch.move(0, null, origin.x + dx * i / 10, origin.y + dy * i / 10).commit(); wait(16) }
        touch.release(0, null, origin.x + dx, origin.y + dy).commit()
    }
    function test_removeNeverReorders_data() { return [{tag: "320", w: 320}, {tag: "360", w: 360}, {tag: "landscape", w: 800}] }
    function test_removeNeverReorders(data) {
        queue(data.w, 780, true)
        for (var fx of [0.04, 0.96]) {
            var before = host.session.queue.length
            touchTap("vinylQueueRemove_0", fx, 0.5)
            compare(host.session.queue.length, before - 1)
            compare(host.session.moved, 0)
            compare(host.session.played, 0)
            tryVerify(() => !!item("vinylQueueRemove_0"))
        }
    }
    function test_reorderNeverRemoves_data() { return test_removeNeverReorders_data() }
    function test_reorderNeverRemoves(data) {
        queue(data.w, 780, true)
        touchTap("vinylQueueDown_0", 0.96, 0.5)
        compare(host.session.moved, 1)
        compare(host.session.queue[1].queueId, "0")
        touchTap("vinylQueueUp_1", 0.04, 0.5)
        compare(host.session.moved, 2)
        compare(host.session.queue[0].queueId, "0")
        compare(host.session.removed, 0)
        compare(host.session.played, 0)
    }
    function test_dragFromControlScrollsQueue_data() {
        return [{tag: "up", control: "vinylQueueUp_1"}, {tag: "down", control: "vinylQueueDown_1"},
                {tag: "remove", control: "vinylQueueRemove_1"}, {tag: "play", control: "vinylQueuePlay_1"}]
    }
    function test_dragFromControlScrollsQueue(data) {
        queue(360, 780, true, 30)
        var list = item("vinylQueueList")
        compare(list.contentY, 0)
        touchDrag(item(data.control), 0, -120)
        tryVerify(() => list.contentY > 0)
        compare(host.session.moved + host.session.removed + host.session.played, 0)
    }

    function test_phoneCrate_data() {
        return [{tag: "320", w: 320, portrait: true}, {tag: "360", w: 360, portrait: true}, {tag: "landscape", w: 800, portrait: false}]
    }
    function test_phoneCrate(data) {
        crate(data.w, true, data.portrait)
        var names = ["vinylCratePrevious", "vinylCrateNext"]
        for (var name of names) { verify(item(name).width >= 44, name); verify(item(name).height >= 44, name) }
        verifyApart(names, data.w)
        var header = item("vinylCrateNext").parent.parent
        var next = rect("vinylCrateNext"), top = header.mapToItem(null, 0, 0).y
        verify(next.y >= top && next.y + next.h <= top + header.height, "arrow spills out of the header")
        verify(next.y + next.h <= rect("vinylCrateTile_0").y, "arrow overlaps the tiles")
    }
    function test_desktopCrateUnchanged() {
        crate(1000, false, false)
        for (var name of ["vinylCratePrevious", "vinylCrateNext"]) { compare(item(name).width, 30); compare(item(name).height, 30) }
        compare(item("vinylCrateNext").parent.parent.height, 26)
        host.crate.compact = false
        compare(item("vinylCrateNext").parent.parent.height, 38)
    }
    function test_crateTouchPagingAndDrag() {
        crate(360, true, true)
        var rail = item("vinylCrateRail")
        touchTap("vinylCrateNext", 0.05, 0.05)
        tryVerify(() => rail.contentX > 0)
        var paged = rail.contentX
        touchDrag(item("vinylCrateNext"), 0, -120)
        tryVerify(() => host.page.contentY > 0)
        compare(rail.contentX, paged)
        host.page.cancelFlick(); host.page.contentY = 0; rail.contentX = 0
        touchDrag(item("vinylCrateTile_1"), -150, 0)
        tryVerify(() => rail.contentX > 0)
    }
}
