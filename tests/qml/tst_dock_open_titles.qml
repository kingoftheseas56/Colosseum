import QtQuick
import QtTest
import "../../qml" as App
import "../../qml/DockOpenTitles.js" as Titles

Item {
    id: root
    width: 1280
    height: 720
    property string shots: ""      // a folder to save screenshots in
    Rectangle { id: scene; anchors.fill: parent; color: "#26354e"
        Rectangle { width: 640; height: 720; color: "#c4815f" } }
    FontLoader { source: "../../assets/fonts/Fraunces-Regular.ttf" }
    readonly property url art: Qt.resolvedUrl("../../assets/wallpaper/sagas/dune.jpg")
    function book(id, title, kind) {
        return { id: id, appType: "biblio", contentKind: kind || "book", title: "Mode · " + title,
                 target: { path: "/" + id, recordingKey: id, book: { title: title, cover: root.art } } }
    }
    readonly property var four: [
        { id: "film", appType: "theatre", contentKind: "movie", title: "Project Hail Mary", target: { title: "Project Hail Mary", backdrop: root.art } },
        { id: "comic", appType: "tankoban", contentKind: "comic", title: "Chew", target: { title: "Chew" } },
        book("listen", "The Way of Kings", "audiobook"), book("along", "Slow Horses", "readAlong")]

    Component { id: barComponent; App.Taskbar { pickerScene: scene; localMediaAvailable: true } }
    Component {
        id: flightComponent
        App.DockPageFlight { anchors.fill: parent; page: scene }
    }
    Component { id: spyComponent; SignalSpy {} }

    TestCase {
        name: "DockOpenTitles"
        when: windowShown
        property Item bar
        function init() {
            root.width = 1280
            mouseMove(root, 5, 5)
            bar = createTemporaryObject(barComponent, root)
        }
        function spy(name) { return createTemporaryObject(spyComponent, root, { target: bar, signalName: name }) }
        function title(id) { return findChild(bar, "taskbarTitle_" + id) }
        function shot(name) {
            const folder = root.shots
            if (folder) grabImage(root).save(folder + "/" + name + ".png")
        }

        function test_describe() {
            const store = { get: (kind, id) => kind === "video" && id === "tt1" ? { sub: "1h 49m left", progress: .3, cover: "p.jpg" }
                                             : kind === "manga" && id === "m" ? { id: "m", sub: "Chapter 4", cover: "m.jpg" } : {},
                            recent: () => [{ sub: "31%", resume: { path: "/b" } }] }
            let info = Titles.describe({ appType: "theatre", contentKind: "movie", title: "A", target: { title: "A", subId: "tt1", backdrop: "wide.jpg" } }, store)
            compare([info.name, info.cover, info.place], ["A", "p.jpg", "1h 49m left"])
            info = Titles.describe({ appType: "tankoban", contentKind: "comic", title: "M", target: { seriesId: "m" } }, store)
            compare([info.cover, info.place], ["m.jpg", "Chapter 4"])
            info = Titles.describe({ appType: "biblio", contentKind: "readAlong", title: "Read Along · B", target: { path: "/b", book: { title: "B", cover: "b.jpg" } } }, store)
            compare([info.name, info.mode, info.cover], ["B", "readAlong", "b.jpg"])
            // Played, not read: its own mark and its own place, and the cover stays.
            const both = { get: (kind, id) => id === "m" ? { id: "m", sub: "Chapter 4", cover: "m.jpg" }
                : id === "cinematic:m" && kind === "comic" ? { id: id, sub: "Chapter 2", cover: "m.jpg" } : {} }
            info = Titles.describe({ appType: "tankoban", contentKind: "comic", title: "M", target: { seriesId: "m", cinematic: true } }, both)
            compare([info.cinematic, info.mode, info.cover, info.place], [true, "", "m.jpg", "Chapter 2"])
            verify(!Titles.describe({ contentKind: "comic", target: { seriesId: "m" } }, both).cinematic)
            compare(Titles.describe(null, null).name, "")
        }
        function test_longNamesShrinkFirst() {
            compare(Titles.fitWidths([100, 200], 400, 48), [100, 200])
            compare(Titles.fitWidths([100, 200, 200], 400, 48), [100, 150, 150])
            compare(Titles.fitWidths([200, 200], 60, 48), [48, 48])
        }
        function test_titlesStayOnTheClosedDock() {
            const bare = bar.closedWidth
            verify(!findChild(bar, "taskbarTitlesDivider").visible)
            bar.sessions = root.four
            const dock = findChild(bar, "taskbarDock")
            verify(!bar.open)
            tryVerify(() => title("film").width > 120 && title("comic").width < title("film").width)
            tryVerify(() => bar.closedWidth > bare + 400 && dock.width === bar.closedWidth)
            const last = title("along")
            verify(last.mapToItem(dock, last.width, 0).x <= dock.width - 8)
            verify(findChild(bar, "taskbarTitlesDivider").visible)
            // the cover is exactly the main icons' size
            compare(title("film").artItem.width, 30)
            compare(findChild(title("listen"), "dockTitleName").text, "The Way of Kings")
            tryVerify(() => findChild(title("film"), "dockTitleCover").ready)
            tryVerify(() => findChild(title("listen"), "dockTitleCover").ready)
            wait(400)
            shot("four")
            bar.sessions = []
            tryCompare(dock, "width", bare)
        }
        function test_vinylKeepsItsOwnButton() {
            bar.sessions = [{ id: "v", appType: "vinyl", contentKind: "music", title: "Vinyl", target: {} }]
            verify(bar.titlesShown)          // nothing loaded: the title is the way back
            bar.vinylHudAvailable = true
            verify(!bar.titlesShown)
        }
        function test_musicUsesPreviewClose() {
            bar.vinylHasMedia = bar.vinylHudAvailable = true
            bar.vinylTitle = "Strange Game"
            bar.sessions = root.four
            const closed = spy("closeVinylRequested"), toggled = spy("vinylHudClicked")
            const preview = findChild(bar, "dockPagePreview")
            tryVerify(() => findChild(bar, "taskbarDock").width === bar.closedWidth)
            mouseMove(bar.vinylHudButton, 24, 24)
            tryVerify(() => bar.vinylHudButton.hovered)
            tryVerify(() => preview.shown && preview.opacity === 1)
            compare(findChild(preview, "dockPreviewTitle").text, "Strange Game")
            mouseClick(findChild(preview, "dockPreviewClose"))
            compare(closed.count, 1)
            compare(toggled.count, 0)
            verify(!preview.shown)
        }
        function test_clickOpensDeleteCloses() {
            bar.sessions = root.four
            const opens = spy("switchRequested"), closes = spy("closeRequested")
            tryVerify(() => title("film").width > 120 && findChild(bar, "taskbarDock").width === bar.closedWidth)
            mouseClick(title("comic"))
            compare(opens.signalArguments[0][0], "comic")
            tryVerify(() => findChild(bar, "taskbarToggleAction").activeFocus)
            title("film").children[title("film").children.length - 1].forceActiveFocus()
            keyClick(Qt.Key_Delete)
            compare(closes.signalArguments[0][0], "film")
        }
        function test_hoverRaisesThePage() {
            let saved = null
            scene.grabToImage(result => saved = result)
            tryVerify(() => saved !== null)
            bar.pagePicture = id => id === "comic" ? "" : saved.url
            bar.playableId = "listen"
            bar.sessions = root.four
            const opens = spy("switchRequested"), closes = spy("closeRequested"), plays = spy("playToggleRequested")
            const preview = findChild(bar, "dockPagePreview")
            tryVerify(() => title("listen").width > 120 && findChild(bar, "taskbarDock").width === bar.closedWidth)
            mouseMove(title("listen"), 60, 24)
            tryVerify(() => preview.shown && preview.opacity === 1)
            compare(findChild(preview, "dockPreviewTitle").text, "The Way of Kings")
            tryVerify(() => findChild(preview, "dockPreviewPage").ready)
            shot("hover")
            const play = findChild(preview, "dockPreviewPlay")
            verify(play.visible)
            // the pointer crosses the gap without losing the card
            mouseMove(preview, 136, preview.height + 4)
            mouseClick(play)
            compare(plays.signalArguments[0][0], "listen")
            compare(opens.count, 0)
            bar.playableSounding = true
            tryVerify(() => findChild(title("listen"), "dockTitlePlaying").visible)
            wait(250)
            verify(preview.shown)
            shot("playing")
            mouseClick(findChild(preview, "dockPreviewClose"))
            compare(closes.signalArguments[0][0], "listen")
            compare(opens.count, 0)
            mouseClick(preview, 100, 110)
            compare(opens.signalArguments[0][0], "listen")
            verify(!preview.shown)
            mouseMove(title("comic"), 20, 24)
            tryVerify(() => preview.shown && preview.sessionId === "comic")
            verify(!findChild(preview, "dockPreviewPlay").visible)
            mouseMove(root, 5, 5)
            tryVerify(() => !preview.shown)
            mouseMove(title("comic"), 20, 24)
            tryVerify(() => preview.shown)
            bar.sessions = root.four.filter(each => each.id !== "comic")
            verify(!preview.shown)
        }
        function test_manyTitlesPileUp() {
            const many = []
            for (let i = 0; i < 24; i++) many.push(book("b" + i, "A Study in Scarlet " + i))
            bar.sessions = many
            const dock = findChild(bar, "taskbarDock"), pile = findChild(bar, "taskbarTitlePile")
            verify(pile.visible)
            tryVerify(() => dock.width === bar.closedWidth && bar.closedWidth > 1000 && title("b23") !== null)
            verify(dock.width <= bar.pickerWidth)
            const last = title("b23")
            verify(last.mapToItem(dock, last.width, 0).x <= dock.width)
            compare(title("b0"), null)
            shot("many")
            const closes = spy("closeRequested")
            mouseClick(pile)
            verify(bar.titleArt("b0") !== null)
            bar.sessions = many.slice(0, 7)
            tryVerify(() => !pile.visible && dock.width === bar.closedWidth)
            shot("seven")
        }
        function test_musicCoverKeepsDesktopTitleLabels() {
            bar.vinylHudAvailable = true
            bar.vinylHasMedia = true
            bar.vinylCover = root.art
            bar.sessions = root.four
            tryVerify(() => title("along").width > 48)
            verify(!findChild(bar, "taskbarTitlePile").visible)
            tryVerify(() => findChild(bar, "dockSongCover").ready)
        }
        function test_pageFoldsIntoItsTitleAndGrowsBack() {
            bar.sessions = root.four
            tryVerify(() => title("film").width > 120)
            wait(300)
            const flight = createTemporaryObject(flightComponent, root, {
                landingItem: id => bar.titleArt(id), coverFor: () => root.art })
            let left = 0, opened = 0
            verify(!flight.visible)                            // nothing over the window at rest
            verify(flight.park("along", () => left++))
            compare(left, 0)
            verify(flight.park("along", () => left += 10))     // an impatient second press
            tryCompare(flight, "phase", "landing")
            compare(left, 1)
            const page = findChild(flight, "dockFlightPage")
            tryVerify(() => flight.fold > .45)
            shot("folding")
            const art = title("along").artItem, at = art.mapToItem(root, 0, 0)
            tryVerify(() => flight.fold > .97, 1000)
            fuzzyCompare(page.x, at.x, 26)
            fuzzyCompare(page.y, at.y, 22)
            tryCompare(flight, "phase", "")
            compare(left, 1)
            verify(String(flight.pictureUrl("along")).length > 0)
            verify(!flight.raise("film", () => opened++))      // never photographed: opens plainly
            flight.surfaceReady = false
            verify(flight.raise("along", () => opened++))
            compare(opened, 0)
            tryCompare(flight, "phase", "holding")
            compare(opened, 1)
            wait(250)
            compare(flight.phase, "holding")                   // the page is still loading underneath
            flight.surfaceReady = true
            tryCompare(flight, "phase", "")
            compare(opened, 1)
            verify(!flight.visible)
            flight.keepOnly([])
            compare(String(flight.pictureUrl("along")), "")
            // interrupted half way: the page must still open
            verify(flight.park("film", () => left++))
            tryCompare(flight, "phase", "landing")
            verify(flight.park("comic", () => left++))
            tryCompare(flight, "phase", "", 3000)
            compare(left, 3)
            // a film on Windows hands over the player's own frame
            verify(flight.park("film", () => left++, root.art))
            compare(flight.pictureUrl("film"), root.art)
            tryCompare(flight, "phase", "", 3000)
            compare(left, 4)
            verify(flight.raise("film", () => opened++))
            tryCompare(flight, "phase", "", 3000)
            compare(opened, 2)
            // a page that is slow to close must not swallow the motion
            let steps = 0
            const count = () => { if (flight.fold > 0.05 && flight.fold < 0.95) steps++ }
            flight.foldChanged.connect(count)
            verify(flight.park("comic", () => { const end = Date.now() + 600; while (Date.now() < end); left++ }))
            tryCompare(flight, "phase", "", 4000)
            flight.foldChanged.disconnect(count)
            verify(steps >= 5, "drawn steps: " + steps)
            compare(left, 5)
            flight.reducedMotion = true
            verify(flight.park("comic", () => left++))
            tryCompare(flight, "phase", "")
            compare(left, 6)
            verify(!flight.raise("comic", () => opened++))
        }
    }
}
