import QtQuick
import QtTest
import "../../qml" as UI
import "../../qml/vinyl" as Vinyl

TestCase {
    name: "ArtworkTracker"
    when: windowShown
    readonly property string a: String(Qt.resolvedUrl("../../assets/wallpaper/colosseum-folds-thumb.jpg"))
    readonly property string b: String(Qt.resolvedUrl("../../assets/wallpaper/colosseum-silk-thumb.jpg"))
    Window {
        id: shell
        width: 940; height: 650; visible: true
        property string shown: ""
        readonly property string universeArtwork: observer.currentArt
        UI.PosterAtmosphere { id: light; anchors.fill: parent; universeLighting: true }
        property int clicks: 0
        function followPoster(url) { shown = String(url) }
        function cueArtwork(item, url) { if (observer.presented(item)) followPoster(url) }
        Item {
            id: scene
            anchors.fill: parent
            Item {
                id: page
                anchors.fill: parent
                Item {
                    id: rowFocus
                    width: page.width * 4; height: 120; y: 450
                    property string keyboardArtwork: a
                }
                Vinyl.VinylTileArt {
                    id: album
                    artworkSource: a
                    width: 145; height: 145
                    MouseArea { anchors.fill: parent; onClicked: shell.clicks++ }
                }
                Item {
                    id: film
                    x: 190; width: 200; height: 120
                    Image {
                        anchors.fill: parent
                        source: "../../assets/universes/literary/studio-ghibli/film-tt0097814.jpg"
                    }
                }
                Flickable {
                    id: touchShelf
                    x: 420; width: 200; height: 150
                    contentHeight: 550
                    clip: true
                    Item {
                        width: 200; height: 150
                        readonly property string ambientArtwork: b
                    }
                }
                UI.UniverseBanner {
                    id: spine
                    y: 175; height: 84
                    spine: "attack-on-titan"
                    entry: ({name:"Attack on Titan"})
                }
                UI.FeaturedCarousel {
                    id: tribute
                    visible: false
                    y: 275; height: 300
                    slides: [{title:"One",art:a,c1:"#121212",c2:"#222222"},
                             {title:"Two",art:b,c1:"#222222",c2:"#121212"}]
                }
            }
            UI.ArtworkTracker { id: observer; shell: shell; scene: scene; surface: page }
        }
    }
    function init() {
        tribute.visible = false
        tribute.y = 275
        tribute.index = 0
        spine.keyboardSelected = false
        shell.shown = ""
    }
    function test_universe_lighting() {
        mouseMove(film, 40, 40)
        tryVerify(() => light.requested.endsWith("film-tt0097814.jpg"))
        tryVerify(() => light.opacity > 0.3)
        mouseMove(page, 820, 410)
        tryCompare(light, "requested", "")
        tryCompare(light, "opacity", 0)
        shell.requestActivate()
        tryCompare(shell, "active", true)
        rowFocus.forceActiveFocus(Qt.TabFocusReason)
        tryCompare(light, "requested", a)
        rowFocus.keyboardArtwork = b
        tryCompare(light, "requested", b)
        page.forceActiveFocus()
        tryCompare(light, "opacity", 0)
    }
    function test_pointer_and_focus() {
        // The cover only counts as artwork once it has loaded.
        tryCompare(album, "ambientArtwork", a)
        mouseMove(album, 65, 60)
        tryCompare(shell, "shown", a)
        mouseClick(album, 65, 60)
        compare(shell.clicks, 1)
        mouseMove(film, 60, 50)
        tryVerify(() => shell.shown.endsWith("film-tt0097814.jpg"))
        shell.requestActivate()
        tryCompare(shell, "active", true)
        album.forceActiveFocus(Qt.TabFocusReason)
        tryCompare(album, "activeFocus", true)
        tryCompare(shell, "shown", a)
    }
    function test_touch_does_not_steal_scrolling() {
        const finger = touchEvent(touchShelf)
        finger.press(0, touchShelf, 55, 120).commit()
        tryCompare(shell, "shown", b)
        finger.move(0, touchShelf, 55, 86).commit()
        finger.move(0, touchShelf, 55, 25).commit()
        finger.release(0, touchShelf, 55, 22).commit()
        tryVerify(() => touchShelf.contentY > 15)
        touchShelf.cancelFlick()
    }
    function test_spine() {
        spine.keyboardSelected = true
        tryVerify(() => shell.shown.endsWith("attack-on-titan/board.webp"))
    }
    function test_tribute_and_hidden_slides() {
        tribute.visible = true
        tryCompare(shell, "shown", a)
        tribute.index = 1
        tryCompare(shell, "shown", b)
        tribute.y = 900
        tribute.index = 0
        wait(200)
        compare(shell.shown, b)
    }
}
