import QtQuick
import QtTest
import "../../qml" as UI

TestCase {
    name: "PosterAtmosphere"
    when: windowShown
    Window {
        id: shell
        width: 640; height: 400
        visible: true
        function seedPoster(cover) { ambient.seed(cover) }
        function followPoster(cover) { ambient.follow(cover) }
        UI.PosterAtmosphere { id: ambient; anchors.fill: parent }
        UI.ContinueTile { id: tile; downloadTile: true; width: 150; height: 225 }
        UI.CoverFan { id: fan; anchors.centerIn: parent; width: 600 }
    }
    function init() { ambient.requested = ""; ambient.shown = ""; ambient.known = ({}) }
    function test_first_cover_without_downloads() {
        const first = Qt.resolvedUrl("../../assets/wallpaper/colosseum-folds-thumb.jpg")
        const second = Qt.resolvedUrl("../../assets/wallpaper/colosseum-silk-thumb.jpg")
        ambient.allowed = false
        ambient.seed(second)
        compare(ambient.requested, "")
        ambient.allowed = true
        fan.books = [{cover:first, c1:"#532f49", c2:"#1d121b"}]
        tryCompare(ambient, "shown", String(first))
        compare(ambient.requested, String(first))
        ambient.follow(second)
        ambient.seed(first)
        tryCompare(ambient, "shown", String(second))
        compare(ambient.requested, String(second))
    }
    // A poster already on screen must not be fetched or decoded a second time.
    function test_uses_the_poster_on_screen() {
        const cover = Qt.resolvedUrl("../../assets/wallpaper/colosseum-folds-thumb.jpg")
        tile.entry = {id:"t", kind:"movie", title:"T", cover:String(cover)}
        const art = pictureIn(tile, String(cover))
        verify(art)
        tryCompare(art, "status", Image.Ready)
        const lamp = pictureIn(ambient, null)
        compare(lamp.sourceSize, art.sourceSize)
        compare(lamp.fillMode, art.fillMode)
        ambient.follow(cover)
        compare(lamp.status, Image.Ready)
        tryCompare(ambient, "shown", String(cover))
    }
    function test_resting_glow_has_every_colour() {
        verify(ambient.resting.length > 0)
        for (const c of ambient.resting) verify(/^#[0-9a-f]{6}$/.test(c), "missing colour: " + c)
    }
    function test_changes_its_mind_midway() {
        const a = Qt.resolvedUrl("../../assets/wallpaper/colosseum-folds-thumb.jpg")
        const b = Qt.resolvedUrl("../../assets/wallpaper/colosseum-silk-thumb.jpg")
        ambient.follow(a); tryCompare(ambient, "shown", String(a))
        ambient.follow(b); tryCompare(ambient, "shown", String(b))
        ambient.follow(a)
        compare(ambient.shown, String(a))
        ambient.follow(b)
        compare(ambient.shown, String(b))
    }
    function pictureIn(node, source) {
        for (const child of node.children) {
            // Tiles keep a hidden Home face. Only the visible one is on screen.
            if (source !== null && !child.visible) continue
            if (child instanceof Image && (source === null || String(child.source) === source)) return child
            const hit = pictureIn(child, source)
            if (hit) return hit
        }
        return null
    }
}
