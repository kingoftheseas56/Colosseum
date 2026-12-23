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
        function followPoster(cover) { ambient.follow(cover) }
        UI.PosterAtmosphere { id: ambient; anchors.fill: parent }
        UI.ContinueTile { id: tile; downloadTile: true; width: 150; height: 225 }
        Item {
            id: shelf
            property string cover: ""
            width: 90; height: 60
            Image { width: 90; height: 60; source: shelf.cover; asynchronous: true; sourceSize.width: 90 }
        }
        UI.CoverFan { id: fan; anchors.centerIn: parent; width: 600 }
    }
    function init() { ambient.held = false; ambient.lit = false; ambient.requested = ""; ambient.shown = ""; ambient.known = ({}) }
    // Covers arriving on a page must not light it. Only the poster in hand does.
    function test_only_a_poster_in_hand_lights_up() {
        const first = String(Qt.resolvedUrl("../../assets/wallpaper/colosseum-folds-thumb.jpg"))
        fan.books = [{cover:first, c1:"#532f49", c2:"#1d121b"}]
        tryVerify(() => pictureIn(fan, first)?.status === Image.Ready)
        wait(60)
        compare(ambient.requested, "")
        verify(!ambient.lit)
        tryCompare(ambient, "opacity", 0, 2500)
        ambient.allowed = false
        ambient.follow(first)
        compare(ambient.requested, "")
        ambient.allowed = true
    }
    function test_returns_to_the_wallpaper() {
        const cover = String(Qt.resolvedUrl("../../assets/wallpaper/colosseum-folds-thumb.jpg"))
        compare(ambient.linger, 5000)
        ambient.linger = 250
        ambient.held = true
        ambient.follow(cover)
        tryCompare(ambient, "lit", true)
        wait(450)
        verify(ambient.lit, "stays while the poster is in hand")
        ambient.held = false
        wait(120)
        ambient.held = true
        wait(300)
        verify(ambient.lit, "touching a poster again starts the wait over")
        ambient.held = false
        tryCompare(ambient, "lit", false, 1000)
        wait(500)
        verify(ambient.opacity > 0.1, "drifts back, not a blink")
        tryCompare(ambient, "opacity", 0, 2500)
        // The same poster lights up again.
        ambient.held = true
        ambient.follow(cover)
        verify(ambient.lit)
        ambient.held = false
        ambient.linger = 5000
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
    // Covers are decoded at a different size on every page. The glow must not ask for its own.
    function test_borrows_a_picture_of_any_size() {
        const cover = String(Qt.resolvedUrl("../../assets/wallpaper/colosseum-silk-thumb.jpg"))
        const lamp = pictureIn(ambient, null)
        lamp.source = ""
        shelf.cover = cover
        ambient.follow(cover, shelf)
        tryCompare(ambient, "shown", cover)
        compare(String(lamp.source), "")
    }
    function test_waits_for_a_cover_still_loading() {
        const cover = String(Qt.resolvedUrl("../../assets/wallpaper/colosseum-folds-thumb.jpg"))
        const lamp = pictureIn(ambient, null)
        lamp.source = ""
        shelf.cover = ""
        shelf.cover = cover
        if (ambient.drawing(shelf, cover).status === Image.Loading) {
            ambient.follow(cover, shelf)
            verify(ambient.waiting)
        } else ambient.follow(cover, shelf)
        tryCompare(ambient, "shown", cover)
        compare(String(lamp.source), "")
    }
    function test_artwork_nothing_draws_still_loads() {
        const cover = String(Qt.resolvedUrl("../../assets/wallpaper/colosseum-tide.jpg"))
        ambient.follow(cover, shelf)
        tryCompare(ambient, "shown", cover)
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
